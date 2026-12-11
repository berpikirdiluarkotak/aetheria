import 'package:kana_kit/kana_kit.dart';
import 'package:pinyin/pinyin.dart';

/// Offline multi-script transliteration engine (Japanese, Korean, Chinese, Cyrillic, Greek, Arabic).
class TransliterationEngine {
  static final KanaKit _kanaKit = const KanaKit();

  static final RegExp _hasHiraganaKatakana = RegExp(r'[\u3040-\u30FF]');
  static final RegExp _hasCjk = RegExp(r'[\u4E00-\u9FFF]');
  static final RegExp _hasHangul = RegExp(r'[\uAC00-\uD7A3]');
  static final RegExp _hasCyrillic = RegExp(r'[\u0400-\u04FF]');
  static final RegExp _hasGreek = RegExp(r'[\u0370-\u03FF]');
  static final RegExp _hasArabic = RegExp(r'[\u0600-\u06FF]');

  static bool needsRomanization(String text) {
    return _hasHiraganaKatakana.hasMatch(text) ||
        _hasCjk.hasMatch(text) ||
        _hasHangul.hasMatch(text) ||
        _hasCyrillic.hasMatch(text) ||
        _hasGreek.hasMatch(text) ||
        _hasArabic.hasMatch(text);
  }

  static String? romanizeLine(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !needsRomanization(trimmed)) return null;

    if (_hasHangul.hasMatch(trimmed)) {
      return _romanizeKorean(trimmed);
    }
    if (_hasHiraganaKatakana.hasMatch(trimmed)) {
      return _romanizeJapanese(trimmed);
    }
    if (_hasCjk.hasMatch(trimmed)) {
      return _romanizeMandarin(trimmed);
    }
    if (_hasCyrillic.hasMatch(trimmed)) {
      return _romanizeMap(trimmed, _cyrillicMap);
    }
    if (_hasGreek.hasMatch(trimmed)) {
      return _romanizeMap(trimmed, _greekMap);
    }
    if (_hasArabic.hasMatch(trimmed)) {
      return _romanizeMap(trimmed, _arabicMap);
    }
    return null;
  }

  static String _romanizeJapanese(String input) {
    var result = _kanaKit.toRomaji(input);
    // Replace remaining Kanji compounds with common lyric readings or pinyin fallback
    final buf = StringBuffer();
    for (int i = 0; i < result.length; i++) {
      final ch = result[i];
      if (_hasCjk.hasMatch(ch)) {
        final reading = _commonKanjiReadings[ch];
        if (reading != null) {
          buf.write('$reading ');
        } else {
          buf.write(PinyinHelper.getPinyinE(
            ch,
            separator: ' ',
            format: PinyinFormat.WITHOUT_TONE,
          ));
          buf.write(' ');
        }
      } else {
        buf.write(ch);
      }
    }
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _romanizeMandarin(String input) {
    final py = PinyinHelper.getPinyinE(
      input,
      separator: ' ',
      defPinyin: '',
      format: PinyinFormat.WITH_TONE_MARK,
    );
    return py.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Official Revised Romanization of Korean via Unicode Hangul Jamo decomposition.
  static String _romanizeKorean(String input) {
    const initials = [
      'g', 'kk', 'n', 'd', 'tt', 'r', 'm', 'b', 'pp',
      's', 'ss', '', 'j', 'jj', 'ch', 'k', 't', 'p', 'h',
    ];
    const medials = [
      'a', 'ae', 'ya', 'yae', 'eo', 'e', 'yeo', 'ye', 'o',
      'wa', 'wae', 'oe', 'yo', 'u', 'wo', 'we', 'wi', 'yu',
      'eu', 'ui', 'i',
    ];
    const finals = [
      '', 'k', 'k', 'k', 'n', 'n', 'n', 't', 'l', 'l', 'l',
      'l', 'l', 'l', 'l', 'l', 'm', 'p', 'p', 't', 't', 'ng',
      't', 't', 'k', 't', 'p', 't',
    ];

    final out = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0xAC00 && rune <= 0xD7A3) {
        final code = rune - 0xAC00;
        final initialIdx = code ~/ (21 * 28);
        final medialIdx = (code % (21 * 28)) ~/ 28;
        final finalIdx = code % 28;
        out.write(initials[initialIdx]);
        out.write(medials[medialIdx]);
        out.write(finals[finalIdx]);
      } else {
        out.writeCharCode(rune);
      }
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _romanizeMap(String input, Map<String, String> table) {
    final out = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      out.write(table[ch] ?? ch);
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static const Map<String, String> _commonKanjiReadings = {
    '夜': 'yoru', '駆': 'ka', '君': 'kimi', '僕': 'boku', '私': 'watashi',
    '愛': 'ai', '恋': 'koi', '心': 'kokoro', '夢': 'yume', '空': 'sora',
    '星': 'hoshi', '月': 'tsuki', '花': 'hana', '風': 'kaze', '雨': 'ame',
    '光': 'hikari', '闇': 'yami', '涙': 'namida', '声': 'koe', '手': 'te',
    '目': 'me', '今': 'ima', '時': 'toki', '日': 'hi', '世界': 'sekai',
    '世': 'yo', '界': 'kai', '人': 'hito', '生': 'sei', '死': 'shi',
    '笑': 'wara', '泣': 'na', '走': 'hashi', '歩': 'aru', '見': 'mi',
    '聞': 'ki', '言': 'i', '思': 'omo', '忘': 'wasu', '知': 'shi',
    '来': 'ki', '行': 'i', '帰': 'kae', '待': 'ma', '終': 'o',
    '始': 'haji', '明': 'a', '朝': 'asa', '昼': 'hiru', '夏': 'natsu',
    '冬': 'fuyu', '春': 'haru', '秋': 'aki', '雪': 'yuki', '海': 'umi',
    '山': 'yama', '道': 'michi', '街': 'machi', '色': 'iro', '白': 'shiro',
    '黒': 'kuro', '赤': 'aka', '青': 'ao', '音': 'oto', '歌': 'uta',
    '中': 'naka', '上': 'ue', '下': 'shita', '前': 'mae', '後': 'ato',
    '一': 'ichi', '二': 'ni', '三': 'san', '何': 'nani', '誰': 'dare',
  };

  static const Map<String, String> _cyrillicMap = {
    'А': 'A', 'Б': 'B', 'В': 'V', 'Г': 'G', 'Д': 'D', 'Е': 'Ye', 'Ё': 'Yo',
    'Ж': 'Zh', 'З': 'Z', 'И': 'I', 'Й': 'Y', 'К': 'K', 'Л': 'L', 'М': 'M',
    'Н': 'N', 'О': 'O', 'П': 'P', 'Р': 'R', 'С': 'S', 'Т': 'T', 'У': 'U',
    'Ф': 'F', 'Х': 'Kh', 'Ц': 'Ts', 'Ч': 'Ch', 'Ш': 'Sh', 'Щ': 'Shch',
    'Ъ': '', 'Ы': 'Y', 'Ь': '', 'Э': 'E', 'Ю': 'Yu', 'Я': 'Ya',
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'ye', 'ё': 'yo',
    'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
    'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
    'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'shch',
    'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
  };

  static const Map<String, String> _greekMap = {
    'Α': 'A', 'Β': 'V', 'Γ': 'G', 'Δ': 'D', 'Ε': 'E', 'Ζ': 'Z', 'Η': 'I',
    'Θ': 'Th', 'Ι': 'I', 'Κ': 'K', 'Λ': 'L', 'Μ': 'M', 'Ν': 'N', 'Ξ': 'X',
    'Ο': 'O', 'Π': 'P', 'Ρ': 'R', 'Σ': 'S', 'Τ': 'T', 'Υ': 'Y', 'Φ': 'F',
    'Χ': 'Ch', 'Ψ': 'Ps', 'Ω': 'O',
    'α': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'ζ': 'z', 'η': 'i',
    'θ': 'th', 'ι': 'i', 'κ': 'k', 'λ': 'l', 'μ': 'm', 'ν': 'n', 'ξ': 'x',
    'ο': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'ς': 's', 'τ': 't', 'υ': 'y',
    'φ': 'f', 'χ': 'ch', 'ψ': 'ps', 'ω': 'o',
  };

  static const Map<String, String> _arabicMap = {
    'ا': 'a', 'أ': 'a', 'إ': 'i', 'آ': 'aa', 'ب': 'b', 'ت': 't', 'ث': 'th',
    'ج': 'j', 'ح': 'h', 'خ': 'kh', 'د': 'd', 'ذ': 'dh', 'ر': 'r', 'ز': 'z',
    'س': 's', 'ش': 'sh', 'ص': 's', 'ض': 'd', 'ط': 't', 'ظ': 'z', 'ع': "'a",
    'غ': 'gh', 'ف': 'f', 'ق': 'q', 'ك': 'k', 'ل': 'l', 'م': 'm', 'ن': 'n',
    'ه': 'h', 'و': 'w', 'ي': 'y', 'ى': 'a', 'ة': 'a', 'ء': "'",
    'َ': 'a', 'ِ': 'i', 'ُ': 'u', 'ْ': '',
  };
}
