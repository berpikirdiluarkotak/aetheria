import 'dart:convert';

enum LyricsSyncType {
  word('word'),
  line('line'),
  plain('plain');

  final String value;
  const LyricsSyncType(this.value);

  static LyricsSyncType fromValue(String? val) =>
      LyricsSyncType.values.firstWhere(
        (e) => e.value == val,
        orElse: () => LyricsSyncType.plain,
      );
}

enum LyricVoice {
  primary('primary'),
  secondary('secondary'),
  background('background');

  final String value;
  const LyricVoice(this.value);

  static LyricVoice fromValue(String? val) => LyricVoice.values.firstWhere(
        (e) => e.value == val,
        orElse: () => LyricVoice.primary,
      );
}

class LyricWord {
  final String text;
  final int startTimeMs;
  final int endTimeMs;

  const LyricWord({
    required this.text,
    required this.startTimeMs,
    required this.endTimeMs,
  });

  Map<String, dynamic> toJson() => {
        'text': text,
        'startTimeMs': startTimeMs,
        'endTimeMs': endTimeMs,
      };

  factory LyricWord.fromJson(Map<String, dynamic> json) => LyricWord(
        text: (json['text'] as String?) ?? '',
        startTimeMs: (json['startTimeMs'] as num?)?.toInt() ?? 0,
        endTimeMs: (json['endTimeMs'] as num?)?.toInt() ?? 0,
      );
}

class LyricLine {
  final int index;
  final int startTimeMs;
  final int endTimeMs;
  final LyricVoice voice;
  final String text;
  final String? romanized;
  final String? translation;
  final List<LyricWord> words;

  const LyricLine({
    required this.index,
    required this.startTimeMs,
    required this.endTimeMs,
    this.voice = LyricVoice.primary,
    required this.text,
    this.romanized,
    this.translation,
    this.words = const [],
  });

  bool get isInstrumental => text.trim().isEmpty;

  LyricLine copyWith({
    int? index,
    int? startTimeMs,
    int? endTimeMs,
    LyricVoice? voice,
    String? text,
    String? romanized,
    String? translation,
    List<LyricWord>? words,
  }) =>
      LyricLine(
        index: index ?? this.index,
        startTimeMs: startTimeMs ?? this.startTimeMs,
        endTimeMs: endTimeMs ?? this.endTimeMs,
        voice: voice ?? this.voice,
        text: text ?? this.text,
        romanized: romanized ?? this.romanized,
        translation: translation ?? this.translation,
        words: words ?? this.words,
      );

  Map<String, dynamic> toJson() => {
        'index': index,
        'startTimeMs': startTimeMs,
        'endTimeMs': endTimeMs,
        'voice': voice.value,
        'text': text,
        if (romanized != null) 'romanized': romanized,
        if (translation != null) 'translation': translation,
        if (words.isNotEmpty)
          'words': words.map((w) => w.toJson()).toList(),
      };

  factory LyricLine.fromJson(Map<String, dynamic> json) => LyricLine(
        index: (json['index'] as num?)?.toInt() ?? 0,
        startTimeMs: (json['startTimeMs'] as num?)?.toInt() ?? 0,
        endTimeMs: (json['endTimeMs'] as num?)?.toInt() ?? 0,
        voice: LyricVoice.fromValue(json['voice'] as String?),
        text: (json['text'] as String?) ?? '',
        romanized: json['romanized'] as String?,
        translation: json['translation'] as String?,
        words: (json['words'] as List<dynamic>?)
                ?.map((e) => LyricWord.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
      );
}

class SyncedLyrics {
  final String trackId;
  final String provider; // 'ytm', 'lrclib', 'netease', 'musixmatch'
  final LyricsSyncType syncType;
  final int offsetMs;
  final int? matchedDurationMs;
  final List<LyricLine> lines;
  final int fetchedAt;
  final String? targetLanguage;
  final String? translationEngine;

  const SyncedLyrics({
    required this.trackId,
    required this.provider,
    required this.syncType,
    this.offsetMs = 0,
    this.matchedDurationMs,
    required this.lines,
    required this.fetchedAt,
    this.targetLanguage,
    this.translationEngine,
  });

  bool get isSynced =>
      syncType == LyricsSyncType.word || syncType == LyricsSyncType.line;

  SyncedLyrics copyWith({
    String? trackId,
    String? provider,
    LyricsSyncType? syncType,
    int? offsetMs,
    int? matchedDurationMs,
    List<LyricLine>? lines,
    int? fetchedAt,
    String? targetLanguage,
    String? translationEngine,
  }) =>
      SyncedLyrics(
        trackId: trackId ?? this.trackId,
        provider: provider ?? this.provider,
        syncType: syncType ?? this.syncType,
        offsetMs: offsetMs ?? this.offsetMs,
        matchedDurationMs: matchedDurationMs ?? this.matchedDurationMs,
        lines: lines ?? this.lines,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        targetLanguage: targetLanguage ?? this.targetLanguage,
        translationEngine: translationEngine ?? this.translationEngine,
      );

  /// Finds the active lyric line index for the given playback position.
  int activeLineIndexAt(int positionMs) {
    if (!isSynced || lines.isEmpty) return -1;
    final effective = positionMs + offsetMs;
    if (effective < lines.first.startTimeMs) return -1;
    int match = -1;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].startTimeMs <= effective) {
        if (!lines[i].isInstrumental) {
          match = i;
        }
      } else {
        break;
      }
    }
    return match;
  }

  /// Finds the current active word/progress inside [line] (0.0 .. 1.0).
  double wordProgressAt(LyricLine line, int wordIndex, int positionMs) {
    if (wordIndex < 0 || wordIndex >= line.words.length) return 0.0;
    final word = line.words[wordIndex];
    final effective = positionMs + offsetMs;
    if (effective <= word.startTimeMs) return 0.0;
    if (effective >= word.endTimeMs) return 1.0;
    final span = (word.endTimeMs - word.startTimeMs).clamp(1, 600000);
    return ((effective - word.startTimeMs) / span).clamp(0.0, 1.0);
  }

  String toRawContentJson() => jsonEncode({
        'trackId': trackId,
        'syncType': syncType.value,
        'offsetMs': offsetMs,
        if (matchedDurationMs != null) 'matchedDurationMs': matchedDurationMs,
        'lines': lines.map((l) => l.toJson()).toList(),
      });

  String? toRomanizedJson() {
    final roms = lines.map((l) => l.romanized).toList();
    if (roms.every((r) => r == null || r.isEmpty)) return null;
    return jsonEncode(roms);
  }

  static SyncedLyrics fromDbRows({
    required Map<String, Object?> cacheRow,
    Map<String, Object?>? translationRow,
  }) {
    final raw = jsonDecode(cacheRow['raw_content'] as String) as Map<String, dynamic>;
    final rawLines = (raw['lines'] as List<dynamic>? ?? [])
        .map((e) => LyricLine.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    List<String?>? romanizedList;
    final romJson = cacheRow['romanized_content'] as String?;
    if (romJson != null && romJson.isNotEmpty) {
      romanizedList = (jsonDecode(romJson) as List<dynamic>)
          .map((e) => e as String?)
          .toList();
    }

    List<String?>? translatedList;
    String? targetLang;
    String? engine;
    if (translationRow != null) {
      targetLang = translationRow['target_lang'] as String?;
      engine = translationRow['engine'] as String?;
      final tJson = translationRow['translated_lines'] as String?;
      if (tJson != null && tJson.isNotEmpty) {
        translatedList = (jsonDecode(tJson) as List<dynamic>)
            .map((e) => e as String?)
            .toList();
      }
    }

    final mergedLines = List<LyricLine>.generate(rawLines.length, (i) {
      final base = rawLines[i];
      return base.copyWith(
        romanized: (romanizedList != null && i < romanizedList.length)
            ? (romanizedList[i] ?? base.romanized)
            : base.romanized,
        translation: (translatedList != null && i < translatedList.length)
            ? (translatedList[i] ?? base.translation)
            : base.translation,
      );
    });

    return SyncedLyrics(
      trackId: cacheRow['track_id'] as String,
      provider: cacheRow['provider'] as String,
      syncType: LyricsSyncType.fromValue(cacheRow['sync_type'] as String?),
      offsetMs: (cacheRow['offset_ms'] as num?)?.toInt() ?? 0,
      matchedDurationMs: (raw['matchedDurationMs'] as num?)?.toInt(),
      lines: mergedLines,
      fetchedAt: (cacheRow['fetched_at'] as num?)?.toInt() ?? 0,
      targetLanguage: targetLang,
      translationEngine: engine,
    );
  }
}
