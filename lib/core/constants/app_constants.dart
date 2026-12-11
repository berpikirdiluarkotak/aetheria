/// Core application constants and bounds derived from the Aetheria specification.
class AppConstants {
  AppConstants._();

  static const String appName = 'Aetheria';
  static const String appCodename = 'Project Liquid';
  static const String appVersion = '1.0.2';

  // InnerTube API endpoints & defaults
  static const String ytmBaseUrl = 'https://music.youtube.com';
  static const String ytmApiUrl = 'https://music.youtube.com/youtubei/v1';
  static const String webRemixClientName = 'WEB_REMIX';
  static const String webRemixClientVersion = '1.20241204.01.00';
  static const String androidMusicClientName = 'ANDROID_MUSIC';
  static const String androidMusicClientVersion = '7.29.52';
  static const String iosClientName = 'IOS';
  static const String iosClientVersion = '19.45.4';
  static const String lrclibApiUrl = 'https://lrclib.net/api';
  static const String neteaseSearchUrl = 'https://music.163.com/api/search/get/web';
  static const String neteaseLyricsUrl = 'https://music.163.com/api/song/lyric';

  // Storage & Cache limits
  static const int minFreeStorageBytes = 200 * 1024 * 1024; // 200 MB
  static const int defaultCacheLimitMb = 1024; // 1 GB
  static const int minCacheLimitMb = 500;
  static const int maxCacheLimitMb = 10240; // 10 GB
  static const int defaultConcurrentDownloads = 3;
  static const int minConcurrentDownloads = 1;
  static const int maxConcurrentDownloads = 5;
  static const int streamRefreshMaxRetries = 2;

  // Responsive Breakpoints (dp)
  static const double phoneMaxWidth = 600.0;
  static const double tabletMaxWidth = 1024.0;
  static const double desktopSidebarWidth = 240.0;
  static const double desktopInspectorWidth = 340.0;

  // Supported translation target languages (ISO 639-1 -> display name)
  static const Map<String, String> translationLanguages = {
    'id': 'Bahasa Indonesia',
    'en': 'English',
    'ja': 'Japanese (日本語)',
    'ko': 'Korean (한국어)',
    'zh': 'Chinese (中文)',
    'ms': 'Bahasa Melayu',
    'jv': 'Basa Jawa',
    'su': 'Basa Sunda',
    'es': 'Español',
    'fr': 'Français',
    'de': 'Deutsch',
    'it': 'Italiano',
    'pt': 'Português',
    'ru': 'Русский',
    'ar': 'العربية',
    'hi': 'हिन्दी',
    'th': 'ไทย',
    'vi': 'Tiếng Việt',
    'tl': 'Filipino',
    'tr': 'Türkçe',
    'nl': 'Nederlands',
    'pl': 'Polski',
    'uk': 'Українська',
    'sv': 'Svenska',
    'no': 'Norsk',
    'da': 'Dansk',
    'fi': 'Suomi',
    'el': 'Ελληνικά',
    'he': 'עברית',
    'fa': 'فارسی',
    'bn': 'বাংলা',
    'ta': 'தமிழ்',
    'te': 'తెలుగు',
    'ur': 'اردو',
    'ro': 'Română',
    'cs': 'Čeština',
    'hu': 'Magyar',
    'bg': 'Български',
    'sr': 'Српски',
    'hr': 'Hrvatski',
    'sk': 'Slovenčina',
    'sl': 'Slovenščina',
    'lt': 'Lietuvių',
    'lv': 'Latviešu',
    'et': 'Eesti',
    'ca': 'Català',
    'eu': 'Euskara',
    'sw': 'Kiswahili',
    'af': 'Afrikaans',
    'my': 'မြန်မာ',
    'km': 'ខ្មែរ',
    'lo': 'ລາວ',
  };
}
