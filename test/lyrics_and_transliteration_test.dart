import 'package:aetheria/core/models/lyrics_model.dart';
import 'package:aetheria/core/utils/wcag_contrast.dart';
import 'package:aetheria/data/services/lyrics_engine.dart';
import 'package:aetheria/data/services/transliteration_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Enhanced LRC word-by-word parser extracts words and timing accurately', () {
    const raw = '''
[00:12.40]<00:12.40>When <00:12.85>the <00:13.10>night <00:13.60>has <00:14.00>come
[00:16.20]And the land is dark
''';
    final lines = LyricsEngine.parseLrc(raw, totalDurationMs: 25000);
    expect(lines.length, 2);
    expect(lines[0].startTimeMs, 12400);
    expect(lines[0].endTimeMs, 16200);
    expect(lines[0].words.length, 5);
    expect(lines[0].words[0].text.trim(), 'When');

    final synced = SyncedLyrics(
      trackId: 't1',
      provider: 'lrclib',
      syncType: LyricsSyncType.word,
      lines: lines,
      fetchedAt: 0,
    );
    expect(synced.activeLineIndexAt(13200), 0);
    expect(synced.activeLineIndexAt(17000), 1);
    expect(synced.wordProgressAt(lines[0], 0, 12625), closeTo(0.5, 0.05));
  });

  test('NetEase YRC and TTML parsers support word timing and duet voices', () {
    const yrc = '[12400,3800](12400,700,0)World (13100,400,0)is (13500,900,0)below';
    final yrcLines = LyricsEngine.parseYrc(yrc);
    expect(yrcLines.length, 1);
    expect(yrcLines.first.words.length, 3);
    expect(yrcLines.first.text, 'World is below');

    const ttml = '''
<tt><body><div>
<p begin="00:10.00" end="00:14.00" ttm:agent="v1"><span begin="00:10.00" end="00:11.50">Hello</span><span begin="00:11.50" end="00:14.00">world</span></p>
<p begin="00:14.50" end="00:18.00" ttm:agent="v2">Echoing back</p>
</div></body></tt>
''';
    final ttmlLines = LyricsEngine.parseTtml(ttml);
    expect(ttmlLines.length, 2);
    expect(ttmlLines[0].voice, LyricVoice.primary);
    expect(ttmlLines[1].voice, LyricVoice.secondary);
  });

  test('Transliteration engine romanizes Korean, Japanese, Mandarin, Cyrillic', () {
    expect(TransliterationEngine.needsRomanization('Hello world'), isFalse);
    expect(TransliterationEngine.needsRomanization('사랑해'), isTrue);

    final ko = TransliterationEngine.romanizeLine('사랑해');
    expect(ko, isNotNull);
    expect(ko!.toLowerCase(), contains('saranghae'));

    final ja = TransliterationEngine.romanizeLine('ありがとう');
    expect(ja, isNotNull);
    expect(ja!.toLowerCase(), contains('arigat'));

    final zh = TransliterationEngine.romanizeLine('你好');
    expect(zh, isNotNull);
    expect(zh!.isNotEmpty, isTrue);

    final ru = TransliterationEngine.romanizeLine('Привет');
    expect(ru, isNotNull);
    expect(ru!.toLowerCase(), contains('privyet'));
  });

  test('WCAG AA contrast verifies Light & Dark theme text tokens pass >= 4.5:1', () {
    expect(
      WcagContrast.passesAaNormal(const Color(0xFF141418), const Color(0xFFF7F6FA)),
      isTrue,
    );
    expect(
      WcagContrast.passesAaNormal(const Color(0xFF52525E), const Color(0xFFF7F6FA)),
      isTrue,
    );
    expect(
      WcagContrast.passesAaNormal(const Color(0xFFF6F6FA), const Color(0xFF0A0A0E)),
      isTrue,
    );
    expect(
      WcagContrast.passesAaNormal(const Color(0xFFB4B4C2), const Color(0xFF0A0A0E)),
      isTrue,
    );
  });

  test('Instrumental intro returns -1 and supports wide MV offset alignment', () {
    const raw = '''
[00:10.00]First vocal line
[00:18.00]Second vocal line
''';
    final lines = LyricsEngine.parseLrc(raw, totalDurationMs: 45000);
    final studioLrc = SyncedLyrics(
      trackId: 'mv_track',
      provider: 'lrclib',
      syncType: LyricsSyncType.line,
      matchedDurationMs: 30000,
      lines: lines,
      fetchedAt: 0,
    );

    // Before vocal enters (instrumental intro)
    expect(studioLrc.activeLineIndexAt(5000), -1);
    expect(studioLrc.activeLineIndexAt(10500), 0);

    // Music Video has 15-second longer intro -> delaying lyrics by -15000 ms aligns vocals at 25s
    final delayedForMv = studioLrc.copyWith(offsetMs: -15000);
    expect(delayedForMv.activeLineIndexAt(15000), -1);
    expect(delayedForMv.activeLineIndexAt(24900), -1);
    expect(delayedForMv.activeLineIndexAt(25000), 0);
  });
}
