import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../core/models/lyrics_model.dart';
import '../../core/models/track.dart';
import '../../core/utils/web_proxy_uri.dart';
import '../database/aetheria_database.dart';
import 'innertube_client.dart';
import 'transliteration_engine.dart';

/// Multi-provider synced lyrics waterfall + TTML / Enhanced LRC / YRC parser.
class LyricsEngine {
  final AetheriaDatabase db;
  final InnerTubeClient innerTube;
  final Dio _dio;

  LyricsEngine({
    required this.db,
    required this.innerTube,
    Dio? dio,
  }) : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ));

  /// Runs the 5-step lyrics waterfall for [track] and caches results locally.
  Future<SyncedLyrics?> getLyrics(
    Track track, {
    String? targetTranslationLang,
    bool forceRefresh = false,
  }) async {
    // Step 1: Local SQLite Offline Cache (<10ms)
    if (!forceRefresh) {
      final cached = db.getCachedLyrics(
        track.id,
        targetLang: targetTranslationLang,
      );
      if (cached != null && cached.lines.isNotEmpty) {
        return _ensureRomanized(cached);
      }
    }

    SyncedLyrics? plainFallback;

    // Step 2: YouTube Music Native Lyrics
    try {
      final next = await innerTube.fetchNext(track.id);
      if (next.lyricsBrowseId != null) {
        final ytm = await innerTube.fetchYtmLyrics(next.lyricsBrowseId!);
        if (ytm != null) {
          if (ytm.timedLines.isNotEmpty) {
            final res = _ensureRomanized(SyncedLyrics(
              trackId: track.id,
              provider: 'ytm',
              syncType: LyricsSyncType.line,
              lines: ytm.timedLines,
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
            ));
            db.saveLyricsCache(res);
            return res;
          }
          if (ytm.plainText != null && ytm.plainText!.isNotEmpty) {
            plainFallback = SyncedLyrics(
              trackId: track.id,
              provider: 'ytm',
              syncType: LyricsSyncType.plain,
              lines: parsePlainText(ytm.plainText!),
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
            );
          }
        }
      }
    } catch (_) {}

    // Step 3: LRCLIB API (Synced LRC / Enhanced LRC)
    try {
      final lrclib = await _fetchFromLrclib(track);
      if (lrclib != null) {
        if (lrclib.isSynced) {
          final res = _ensureRomanized(lrclib);
          db.saveLyricsCache(res);
          return res;
        }
        plainFallback ??= lrclib;
      }
    } catch (_) {}

    // Step 4: NetEase Public Lyrics Provider (YRC word-by-word + LRC)
    try {
      final netease = await _fetchFromNetease(track);
      if (netease != null) {
        if (netease.isSynced) {
          final res = _ensureRomanized(netease);
          db.saveLyricsCache(res);
          return res;
        }
        plainFallback ??= netease;
      }
    } catch (_) {}

    // Step 5: Plain text fallback
    if (plainFallback != null) {
      final res = _ensureRomanized(plainFallback);
      db.saveLyricsCache(res);
      return res;
    }

    return null;
  }

  void saveOffset(String trackId, int offsetMs) {
    db.updateLyricsOffset(trackId, offsetMs.clamp(-60000, 60000));
  }

  /// Fetches alternative synced/plain lyric candidates across providers so user can switch versions.
  Future<List<SyncedLyrics>> fetchCandidateVersions(Track track) async {
    final results = <SyncedLyrics>[];
    final cleanTitle = _cleanTitle(track.title);
    final artist = _cleanArtist(
      track.artists.isNotEmpty ? track.artists.first.name : '',
    );
    final durationSec = (track.durationMs / 1000).round();

    try {
      final resp = await _dio.get<dynamic>(
        buildWebSafeUrl('${AppConstants.lrclibApiUrl}/search', {
          'q': '$cleanTitle $artist'.trim(),
        }),
        options: Options(
          headers: kIsWeb ? null : const {'User-Agent': 'Aetheria/1.0.0'},
        ),
      );
      if (resp.data is List) {
        final candidates = _rankLrclibCandidates(
          (resp.data as List).whereType<Map<String, dynamic>>().toList(),
          cleanTitle: cleanTitle,
          artist: artist,
          durationSec: durationSec,
        );
        for (final hit in candidates.take(6)) {
          final parsed = _lrclibHitToLyrics(track, hit);
          if (parsed != null) results.add(parsed);
        }
      }
    } catch (_) {}

    try {
      final netease = await _fetchFromNetease(track);
      if (netease != null) results.add(netease);
    } catch (_) {}

    return results;
  }

  SyncedLyrics _ensureRomanized(SyncedLyrics lyrics) {
    var changed = false;
    final lines = lyrics.lines.map((l) {
      if ((l.romanized == null || l.romanized!.isEmpty) &&
          TransliterationEngine.needsRomanization(l.text)) {
        final rom = TransliterationEngine.romanizeLine(l.text);
        if (rom != null && rom.isNotEmpty) {
          changed = true;
          return l.copyWith(romanized: rom);
        }
      }
      return l;
    }).toList();
    return changed ? lyrics.copyWith(lines: lines) : lyrics;
  }

  Future<SyncedLyrics?> _fetchFromLrclib(Track track) async {
    final cleanTitle = _cleanTitle(track.title);
    final artist = _cleanArtist(
      track.artists.isNotEmpty ? track.artists.first.name : '',
    );
    final durationSec = (track.durationMs / 1000).round();

    Map<String, dynamic>? hit;
    if (durationSec > 0) {
      try {
        final resp = await _dio.get<dynamic>(
          buildWebSafeUrl('${AppConstants.lrclibApiUrl}/get', {
            'track_name': cleanTitle,
            'artist_name': artist,
            if (track.albumName != null) 'album_name': track.albumName!,
            'duration': durationSec.toString(),
          }),
          options: Options(
            headers: kIsWeb ? null : const {'User-Agent': 'Aetheria/1.0.0'},
          ),
        );
        if (resp.data is Map<String, dynamic>) {
          hit = resp.data as Map<String, dynamic>;
        }
      } catch (_) {}
    }

    if (hit == null || (hit['syncedLyrics'] as String?)?.trim().isNotEmpty != true) {
      final searchResp = await _dio.get<dynamic>(
        buildWebSafeUrl('${AppConstants.lrclibApiUrl}/search', {
          'q': '$cleanTitle $artist'.trim(),
        }),
        options: Options(
          headers: kIsWeb ? null : const {'User-Agent': 'Aetheria/1.0.0'},
        ),
      );
      if (searchResp.data is List && (searchResp.data as List).isNotEmpty) {
        final ranked = _rankLrclibCandidates(
          (searchResp.data as List).whereType<Map<String, dynamic>>().toList(),
          cleanTitle: cleanTitle,
          artist: artist,
          durationSec: durationSec,
        );
        if (ranked.isNotEmpty) {
          hit = ranked.first;
        }
      }
    }

    if (hit == null) return null;
    return _lrclibHitToLyrics(track, hit);
  }

  List<Map<String, dynamic>> _rankLrclibCandidates(
    List<Map<String, dynamic>> candidates, {
    required String cleanTitle,
    required String artist,
    required int durationSec,
  }) {
    final targetTitle = cleanTitle.toLowerCase();
    final targetArtist = artist.toLowerCase();

    int scoreCandidate(Map<String, dynamic> c) {
      int score = 0;
      final synced = (c['syncedLyrics'] as String?)?.trim().isNotEmpty == true;
      final plain = (c['plainLyrics'] as String?)?.trim().isNotEmpty == true;
      if (synced) {
        score += 10000;
      } else if (plain) {
        score += 1000;
      }

      final cTitle = ((c['trackName'] as String?) ?? '').toLowerCase();
      final cArtist = ((c['artistName'] as String?) ?? '').toLowerCase();
      if (cTitle == targetTitle) {
        score += 500;
      } else if (cTitle.contains(targetTitle) || targetTitle.contains(cTitle)) {
        score += 200;
      }
      if (targetArtist.isNotEmpty) {
        if (cArtist == targetArtist) {
          score += 400;
        } else if (cArtist.contains(targetArtist) ||
            targetArtist.contains(cArtist)) {
          score += 200;
        }
      }

      final cDur = (c['duration'] as num?)?.toInt() ?? 0;
      if (durationSec > 0 && cDur > 0) {
        final diff = (cDur - durationSec).abs();
        score -= diff * 18;
      }
      return score;
    }

    final sorted = List<Map<String, dynamic>>.from(candidates)
      ..sort((a, b) => scoreCandidate(b).compareTo(scoreCandidate(a)));
    return sorted;
  }

  SyncedLyrics? _lrclibHitToLyrics(Track track, Map<String, dynamic> hit) {
    final matchedSec = (hit['duration'] as num?)?.toInt();
    final matchedMs = matchedSec != null && matchedSec > 0
        ? matchedSec * 1000
        : null;
    final synced = hit['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final parsed = parseLrc(synced, totalDurationMs: track.durationMs);
      final hasWords = parsed.any((l) => l.words.isNotEmpty);
      return SyncedLyrics(
        trackId: track.id,
        provider: 'lrclib',
        syncType: hasWords ? LyricsSyncType.word : LyricsSyncType.line,
        matchedDurationMs: matchedMs,
        lines: parsed,
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }
    final plain = hit['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) {
      return SyncedLyrics(
        trackId: track.id,
        provider: 'lrclib',
        syncType: LyricsSyncType.plain,
        matchedDurationMs: matchedMs,
        lines: parsePlainText(plain),
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }
    return null;
  }

  static String _cleanArtist(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*(?:feat\.|ft\.|&|,).*', caseSensitive: false), '')
        .trim();
  }

  Future<SyncedLyrics?> _fetchFromNetease(Track track) async {
    final query = '${_cleanTitle(track.title)} ${track.artists.firstOrNull?.name ?? ''}'.trim();
    final searchResp = await _dio.get<dynamic>(
      buildWebSafeUrl(AppConstants.neteaseSearchUrl, {
        's': query,
        'type': '1',
        'limit': '5',
      }),
      options: Options(
        headers: kIsWeb ? null : const {'Referer': 'https://music.163.com/'},
      ),
    );
    final rawSearch = searchResp.data is String
        ? jsonDecode(searchResp.data as String)
        : searchResp.data;
    final songs =
        (rawSearch?['result']?['songs'] as List<dynamic>?) ?? const [];
    if (songs.isEmpty) return null;

    final songId = (songs.first as Map)['id'];
    if (songId == null) return null;

    final lyricResp = await _dio.get<dynamic>(
      buildWebSafeUrl(AppConstants.neteaseLyricsUrl, {
        'id': songId.toString(),
        'lv': '-1',
        'tv': '-1',
        'yv': '-1',
      }),
      options: Options(
        headers: kIsWeb ? null : const {'Referer': 'https://music.163.com/'},
      ),
    );
    final rawLyric = lyricResp.data is String
        ? jsonDecode(lyricResp.data as String)
        : lyricResp.data;
    if (rawLyric is! Map<String, dynamic>) return null;

    final yrc = rawLyric['yrc']?['lyric'] as String?;
    if (yrc != null && yrc.trim().isNotEmpty) {
      final yrcLines = parseYrc(yrc);
      if (yrcLines.isNotEmpty) {
        return SyncedLyrics(
          trackId: track.id,
          provider: 'netease',
          syncType: LyricsSyncType.word,
          lines: yrcLines,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        );
      }
    }

    final lrc = rawLyric['lrc']?['lyric'] as String?;
    if (lrc != null && lrc.trim().isNotEmpty) {
      final parsed = parseLrc(lrc, totalDurationMs: track.durationMs);
      if (parsed.isNotEmpty) {
        return SyncedLyrics(
          trackId: track.id,
          provider: 'netease',
          syncType: LyricsSyncType.line,
          lines: parsed,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        );
      }
    }
    return null;
  }

  // ==================== STATIC PARSERS (LRC, ENHANCED LRC, YRC, TTML) ====================

  /// Parses standard LRC (`[00:12.40]Line`) and Enhanced LRC (`<00:12.40>Word`).
  static List<LyricLine> parseLrc(String raw, {int totalDurationMs = 0}) {
    final lines = <LyricLine>[];
    final tagRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
    final wordRegex = RegExp(r'<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>([^<]*)');

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final matches = tagRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;

      final content = rawLine.replaceAll(tagRegex, '').trim();
      for (final m in matches) {
        final startMs = _toMs(m.group(1)!, m.group(2)!, m.group(3));

        // Check for word-level <mm:ss.xx> tags
        final wordMatches = wordRegex.allMatches(content).toList();
        final words = <LyricWord>[];
        String plainText = content;

        if (wordMatches.isNotEmpty) {
          final textBuf = StringBuffer();
          for (int wi = 0; wi < wordMatches.length; wi++) {
            final wm = wordMatches[wi];
            final wStart = _toMs(wm.group(1)!, wm.group(2)!, wm.group(3));
            final wText = wm.group(4) ?? '';
            final wEnd = wi + 1 < wordMatches.length
                ? _toMs(
                    wordMatches[wi + 1].group(1)!,
                    wordMatches[wi + 1].group(2)!,
                    wordMatches[wi + 1].group(3),
                  )
                : (wStart + 500);
            if (wText.isNotEmpty) {
              words.add(LyricWord(
                text: wText,
                startTimeMs: wStart,
                endTimeMs: wEnd > wStart ? wEnd : wStart + 350,
              ));
              textBuf.write(wText);
            }
          }
          plainText = textBuf.toString().trim();
        }

        // Check duet / backing vocal hints
        var voice = LyricVoice.primary;
        if (plainText.startsWith('v2:') || plainText.startsWith('bg:')) {
          voice = plainText.startsWith('v2:')
              ? LyricVoice.secondary
              : LyricVoice.background;
          plainText = plainText.substring(3).trim();
        }

        lines.add(LyricLine(
          index: lines.length,
          startTimeMs: startMs,
          endTimeMs: startMs + 4000,
          voice: voice,
          text: plainText,
          words: words,
        ));
      }
    }

    lines.sort((a, b) => a.startTimeMs.compareTo(b.startTimeMs));

    // Compute accurate endTimeMs from consecutive start times
    return List<LyricLine>.generate(lines.length, (i) {
      final cur = lines[i];
      final nextStart = i + 1 < lines.length
          ? lines[i + 1].startTimeMs
          : (totalDurationMs > cur.startTimeMs
              ? totalDurationMs
              : cur.startTimeMs + 4500);
      return cur.copyWith(
        index: i,
        endTimeMs: nextStart > cur.startTimeMs ? nextStart : cur.startTimeMs + 3000,
      );
    });
  }

  /// Parses NetEase YRC format: `[12400,3800](12400,700,0)Word (13100,400,0)...`
  static List<LyricLine> parseYrc(String raw) {
    final out = <LyricLine>[];
    final lineRegex = RegExp(r'^\[(\d+),(\d+)\](.*)$');
    final wordRegex = RegExp(r'\((\d+),(\d+),\d+\)([^(]*)');

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final m = lineRegex.firstMatch(rawLine.trim());
      if (m == null) continue;
      final startMs = int.tryParse(m.group(1)!) ?? 0;
      final durMs = int.tryParse(m.group(2)!) ?? 3000;
      final body = m.group(3) ?? '';

      final words = <LyricWord>[];
      final textBuf = StringBuffer();
      for (final wm in wordRegex.allMatches(body)) {
        final wStart = int.tryParse(wm.group(1)!) ?? startMs;
        final wDur = int.tryParse(wm.group(2)!) ?? 300;
        final wText = wm.group(3) ?? '';
        words.add(LyricWord(
          text: wText,
          startTimeMs: wStart,
          endTimeMs: wStart + wDur,
        ));
        textBuf.write(wText);
      }

      final lineText = textBuf.toString().trim();
      if (lineText.isEmpty) continue;

      out.add(LyricLine(
        index: out.length,
        startTimeMs: startMs,
        endTimeMs: startMs + durMs,
        text: lineText,
        words: words,
      ));
    }
    return out;
  }

  /// Parses Apple/W3C TTML synced lyrics with word-level `<span>` tags.
  static List<LyricLine> parseTtml(String xml) {
    final out = <LyricLine>[];
    final pRegex = RegExp(
      r'<p\b([^>]*)>([\s\S]*?)</p>',
      caseSensitive: false,
    );
    final spanRegex = RegExp(
      r'<span\b([^>]*)>([\s\S]*?)</span>',
      caseSensitive: false,
    );

    for (final pm in pRegex.allMatches(xml)) {
      final attrs = pm.group(1) ?? '';
      final inner = pm.group(2) ?? '';
      final beginStr = _attr(attrs, 'begin');
      final endStr = _attr(attrs, 'end');
      if (beginStr == null) continue;

      final startMs = _parseTtmlTime(beginStr);
      final endMs = endStr != null ? _parseTtmlTime(endStr) : startMs + 3500;
      final agent = _attr(attrs, 'ttm:agent') ?? '';
      final voice = agent.contains('v2')
          ? LyricVoice.secondary
          : (agent.contains('bg') ? LyricVoice.background : LyricVoice.primary);

      final words = <LyricWord>[];
      final textBuf = StringBuffer();
      for (final sm in spanRegex.allMatches(inner)) {
        final sAttrs = sm.group(1) ?? '';
        final sText = _stripTags(sm.group(2) ?? '');
        final sBegin = _attr(sAttrs, 'begin');
        final sEnd = _attr(sAttrs, 'end');
        if (sBegin != null && sText.isNotEmpty) {
          final ws = _parseTtmlTime(sBegin);
          final we = sEnd != null ? _parseTtmlTime(sEnd) : ws + 350;
          words.add(LyricWord(text: '$sText ', startTimeMs: ws, endTimeMs: we));
          textBuf.write('$sText ');
        }
      }

      final text = (words.isNotEmpty ? textBuf.toString() : _stripTags(inner))
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;

      out.add(LyricLine(
        index: out.length,
        startTimeMs: startMs,
        endTimeMs: endMs,
        voice: voice,
        text: text,
        words: words,
      ));
    }
    return out;
  }

  static List<LyricLine> parsePlainText(String plain) {
    final rawLines = plain.split(RegExp(r'\r?\n'));
    return List<LyricLine>.generate(rawLines.length, (i) {
      return LyricLine(
        index: i,
        startTimeMs: i * 4000,
        endTimeMs: (i + 1) * 4000,
        text: rawLines[i].trim(),
      );
    }).where((l) => l.text.isNotEmpty).toList();
  }

  static int _toMs(String minStr, String secStr, String? fracStr) {
    final min = int.tryParse(minStr) ?? 0;
    final sec = int.tryParse(secStr) ?? 0;
    int ms = 0;
    if (fracStr != null && fracStr.isNotEmpty) {
      if (fracStr.length == 1) {
        ms = (int.tryParse(fracStr) ?? 0) * 100;
      } else if (fracStr.length == 2) {
        ms = (int.tryParse(fracStr) ?? 0) * 10;
      } else {
        ms = int.tryParse(fracStr.substring(0, 3)) ?? 0;
      }
    }
    return (min * 60 + sec) * 1000 + ms;
  }

  static String? _attr(String attrs, String name) {
    final m = RegExp('$name\\s*=\\s*"([^"]*)"').firstMatch(attrs);
    return m?.group(1);
  }

  static int _parseTtmlTime(String raw) {
    final s = raw.trim();
    if (s.endsWith('s')) {
      final sec = double.tryParse(s.substring(0, s.length - 1)) ?? 0;
      return (sec * 1000).round();
    }
    final parts = s.split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]) ?? 0;
      final sec = double.tryParse(parts[1]) ?? 0;
      return (m * 60 * 1000) + (sec * 1000).round();
    }
    if (parts.length == 3) {
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts[1]) ?? 0;
      final sec = double.tryParse(parts[2]) ?? 0;
      return ((h * 3600 + m * 60) * 1000) + (sec * 1000).round();
    }
    return 0;
  }

  static String _stripTags(String s) =>
      s.replaceAll(RegExp(r'<[^>]*>'), '').trim();

  static String _cleanTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*\((?:Official|Lyrics|Audio|Video|MV|Live)[^)]*\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[[^\]]*\]'), '')
        .trim();
  }
}
