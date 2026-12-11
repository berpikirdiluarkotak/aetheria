import 'dart:convert';
import 'package:dio/dio.dart';

import '../../core/models/lyrics_model.dart';
import '../../core/models/user_settings.dart';
import '../../core/utils/web_proxy_uri.dart';
import '../database/aetheria_database.dart';
import '../secure/credential_store.dart';

/// Batch context-aware real-time lyric translation engine with SQLite caching.
class TranslationEngine {
  final AetheriaDatabase db;
  final CredentialStore credentials;
  final Dio _dio;

  TranslationEngine({
    required this.db,
    required this.credentials,
    Dio? dio,
  }) : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ));

  /// Translates all lines of [lyrics] in a batch and persists to SQLite.
  Future<SyncedLyrics> translateLyrics({
    required SyncedLyrics lyrics,
    required String targetLang,
    required TranslationBackend backend,
  }) async {
    if (lyrics.lines.isEmpty) return lyrics;

    // 1. Check SQLite cache for this (track_id, target_lang) pair (<5ms)
    final cached = db.getCachedLyrics(lyrics.trackId, targetLang: targetLang);
    if (cached != null &&
        cached.targetLanguage == targetLang &&
        cached.lines.any((l) => l.translation != null && l.translation!.isNotEmpty)) {
      return cached;
    }

    // 2. Collect non-empty lines for context-preserving batch translation
    final nonEmptyIndices = <int>[];
    final sourceLines = <String>[];
    for (int i = 0; i < lyrics.lines.length; i++) {
      final txt = lyrics.lines[i].text.trim();
      if (txt.isNotEmpty) {
        nonEmptyIndices.add(i);
        sourceLines.add(txt);
      }
    }
    if (sourceLines.isEmpty) return lyrics;

    List<String> translatedNonEmpty;
    String engineUsed = 'nmt_default';

    switch (backend) {
      case TranslationBackend.gemini:
        final key = await credentials.loadApiKey('gemini');
        if (key != null && key.isNotEmpty) {
          translatedNonEmpty = await _translateWithGemini(
            sourceLines,
            targetLang,
            key,
          );
          engineUsed = 'gemini';
          break;
        }
        translatedNonEmpty = await _translateWithNmt(sourceLines, targetLang);
      case TranslationBackend.openai:
        final key = await credentials.loadApiKey('openai');
        if (key != null && key.isNotEmpty) {
          translatedNonEmpty = await _translateWithOpenAi(
            sourceLines,
            targetLang,
            key,
          );
          engineUsed = 'openai';
          break;
        }
        translatedNonEmpty = await _translateWithNmt(sourceLines, targetLang);
      case TranslationBackend.deepl:
        final key = await credentials.loadApiKey('deepl');
        if (key != null && key.isNotEmpty) {
          translatedNonEmpty = await _translateWithDeepL(
            sourceLines,
            targetLang,
            key,
          );
          engineUsed = 'deepl';
          break;
        }
        translatedNonEmpty = await _translateWithNmt(sourceLines, targetLang);
      case TranslationBackend.nmtDefault:
        translatedNonEmpty = await _translateWithNmt(sourceLines, targetLang);
    }

    // Re-align translated lines with original lyric line indices
    final aligned = List<String>.filled(lyrics.lines.length, '');
    for (int j = 0; j < nonEmptyIndices.length; j++) {
      final origIdx = nonEmptyIndices[j];
      aligned[origIdx] = j < translatedNonEmpty.length
          ? translatedNonEmpty[j].trim()
          : '';
    }

    // Persist permanently to SQLite
    db.saveLyricsCache(lyrics);
    db.saveLyricsTranslation(
      trackId: lyrics.trackId,
      targetLang: targetLang,
      translatedLines: aligned,
      engine: engineUsed,
    );

    final merged = List<LyricLine>.generate(lyrics.lines.length, (i) {
      return lyrics.lines[i].copyWith(
        translation: aligned[i].isEmpty ? null : aligned[i],
      );
    });

    return lyrics.copyWith(
      lines: merged,
      targetLanguage: targetLang,
      translationEngine: engineUsed,
    );
  }

  /// Built-in NMT batch translator (free Google Translate endpoint, chunked cleanly).
  Future<List<String>> _translateWithNmt(
    List<String> lines,
    String targetLang,
  ) async {
    final results = <String>[];
    const chunkSize = 24;
    for (int i = 0; i < lines.length; i += chunkSize) {
      final chunk = lines.sublist(i, (i + chunkSize).clamp(0, lines.length));
      final joined = chunk.join('\n');
      try {
        final resp = await _dio.get<dynamic>(
          buildWebSafeUrl('https://translate.googleapis.com/translate_a/single', {
            'client': 'gtx',
            'sl': 'auto',
            'tl': targetLang,
            'dt': 't',
            'q': joined,
          }),
        );
        final data = resp.data;
        if (data is List && data.isNotEmpty && data[0] is List) {
          final translatedJoined = (data[0] as List)
              .map((seg) => (seg is List && seg.isNotEmpty) ? (seg[0] ?? '') : '')
              .join();
          final split = translatedJoined.split('\n');
          if (split.length == chunk.length) {
            results.addAll(split);
          } else {
            // Fallback line mapping if NMT collapsed a line break
            for (int k = 0; k < chunk.length; k++) {
              results.add(k < split.length ? split[k] : chunk[k]);
            }
          }
          continue;
        }
      } catch (_) {}
      results.addAll(chunk);
    }
    return results;
  }

  Future<List<String>> _translateWithGemini(
    List<String> lines,
    String targetLang,
    String apiKey,
  ) async {
    final prompt =
        'Translate these song lyrics poetically and naturally into language code "$targetLang". '
        'Preserve line count strictly and return ONLY a JSON array of strings matching the exact length (${lines.length}):\n${jsonEncode(lines)}';
    final resp = await _dio.post<dynamic>(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent',
      queryParameters: {'key': apiKey},
      data: {
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {'responseMimeType': 'application/json'},
      },
    );
    final text = resp.data?['candidates']?[0]?['content']?['parts']?[0]
        ?['text'] as String?;
    if (text != null) {
      final decoded = jsonDecode(text);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    }
    return _translateWithNmt(lines, targetLang);
  }

  Future<List<String>> _translateWithOpenAi(
    List<String> lines,
    String targetLang,
    String apiKey,
  ) async {
    final resp = await _dio.post<dynamic>(
      'https://api.openai.com/v1/chat/completions',
      options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
      data: {
        'model': 'gpt-4o-mini',
        'messages': [
          {
            'role': 'system',
            'content':
                'Translate the JSON array of song lyric lines naturally into "$targetLang". Return ONLY a JSON array of the exact same length.',
          },
          {'role': 'user', 'content': jsonEncode(lines)},
        ],
      },
    );
    final content =
        resp.data?['choices']?[0]?['message']?['content'] as String?;
    if (content != null) {
      final cleaned = content
          .replaceAll(RegExp(r'^```json\s*|\s*```$'), '')
          .trim();
      final decoded = jsonDecode(cleaned);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    }
    return _translateWithNmt(lines, targetLang);
  }

  Future<List<String>> _translateWithDeepL(
    List<String> lines,
    String targetLang,
    String apiKey,
  ) async {
    final isFree = apiKey.endsWith(':fx');
    final base = isFree
        ? 'https://api-free.deepl.com/v2/translate'
        : 'https://api.deepl.com/v2/translate';
    final resp = await _dio.post<dynamic>(
      base,
      options: Options(headers: {'Authorization': 'DeepL-Auth-Key $apiKey'}),
      data: {
        'text': lines,
        'target_lang': targetLang.toUpperCase(),
      },
    );
    final list = resp.data?['translations'] as List<dynamic>?;
    if (list != null) {
      return list.map((e) => (e as Map)['text']?.toString() ?? '').toList();
    }
    return _translateWithNmt(lines, targetLang);
  }
}
