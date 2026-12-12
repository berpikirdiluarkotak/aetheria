import '../constants/app_constants.dart';
import 'download_task.dart';
import 'equalizer_preset.dart';

enum AppThemePreference { system, light, dark }

enum PerformanceTierPreference { auto, ultra, balanced, lite }

enum TranslationBackend { nmtDefault, gemini, openai, deepl }

class UserSettings {
  final AppThemePreference themePreference;
  final PerformanceTierPreference performanceTier;
  final bool reduceTransparency;
  final bool reduceMotion;
  final QualityProfile streamQuality;
  final QualityProfile downloadQuality;
  final bool downloadOverWifiOnly;
  final int maxConcurrentDownloads;
  final int smartCacheLimitMb;
  final int crossfadeSeconds;
  final bool loudnessNormalization;
  final bool spatialAudioEnabled;
  final bool equalizerEnabled;
  final String activeEqPresetId;
  final List<double> customEqGains;
  final bool translationEnabled;
  final bool romanizationEnabled;
  final String translationTargetLang;
  final TranslationBackend translationBackend;
  final bool offlineMode;
  final bool autoPreloadHomeTracks;
  final String? customDownloadDir;
  final bool minimizeToTray;
  final String globalPlayPauseHotkey;

  const UserSettings({
    this.themePreference = AppThemePreference.system,
    this.performanceTier = PerformanceTierPreference.auto,
    this.reduceTransparency = false,
    this.reduceMotion = false,
    this.streamQuality = QualityProfile.high,
    this.downloadQuality = QualityProfile.high,
    this.downloadOverWifiOnly = false,
    this.maxConcurrentDownloads = AppConstants.defaultConcurrentDownloads,
    this.smartCacheLimitMb = AppConstants.defaultCacheLimitMb,
    this.crossfadeSeconds = 0,
    this.loudnessNormalization = true,
    this.spatialAudioEnabled = false,
    this.equalizerEnabled = false,
    this.activeEqPresetId = 'flat',
    this.customEqGains = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.translationEnabled = true,
    this.romanizationEnabled = true,
    this.translationTargetLang = 'id',
    this.translationBackend = TranslationBackend.nmtDefault,
    this.offlineMode = false,
    this.autoPreloadHomeTracks = true,
    this.customDownloadDir,
    this.minimizeToTray = true,
    this.globalPlayPauseHotkey = 'Ctrl+Alt+Space',
  });

  EqualizerPreset get effectiveEqPreset {
    if (activeEqPresetId == 'custom') {
      return EqualizerPreset(
        id: 'custom',
        name: 'Custom',
        gainsDb: customEqGains,
      );
    }
    return EqualizerPreset.builtIn.firstWhere(
      (p) => p.id == activeEqPresetId,
      orElse: () => EqualizerPreset.builtIn.first,
    );
  }

  UserSettings copyWith({
    AppThemePreference? themePreference,
    PerformanceTierPreference? performanceTier,
    bool? reduceTransparency,
    bool? reduceMotion,
    QualityProfile? streamQuality,
    QualityProfile? downloadQuality,
    bool? downloadOverWifiOnly,
    int? maxConcurrentDownloads,
    int? smartCacheLimitMb,
    int? crossfadeSeconds,
    bool? loudnessNormalization,
    bool? spatialAudioEnabled,
    bool? equalizerEnabled,
    String? activeEqPresetId,
    List<double>? customEqGains,
    bool? translationEnabled,
    bool? romanizationEnabled,
    String? translationTargetLang,
    TranslationBackend? translationBackend,
    bool? offlineMode,
    bool? autoPreloadHomeTracks,
    String? customDownloadDir,
    bool? minimizeToTray,
    String? globalPlayPauseHotkey,
  }) =>
      UserSettings(
        themePreference: themePreference ?? this.themePreference,
        performanceTier: performanceTier ?? this.performanceTier,
        reduceTransparency: reduceTransparency ?? this.reduceTransparency,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        streamQuality: streamQuality ?? this.streamQuality,
        downloadQuality: downloadQuality ?? this.downloadQuality,
        downloadOverWifiOnly: downloadOverWifiOnly ?? this.downloadOverWifiOnly,
        maxConcurrentDownloads:
            maxConcurrentDownloads ?? this.maxConcurrentDownloads,
        smartCacheLimitMb: smartCacheLimitMb ?? this.smartCacheLimitMb,
        crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
        loudnessNormalization:
            loudnessNormalization ?? this.loudnessNormalization,
        spatialAudioEnabled: spatialAudioEnabled ?? this.spatialAudioEnabled,
        equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
        activeEqPresetId: activeEqPresetId ?? this.activeEqPresetId,
        customEqGains: customEqGains ?? this.customEqGains,
        translationEnabled: translationEnabled ?? this.translationEnabled,
        romanizationEnabled: romanizationEnabled ?? this.romanizationEnabled,
        translationTargetLang:
            translationTargetLang ?? this.translationTargetLang,
        translationBackend: translationBackend ?? this.translationBackend,
        offlineMode: offlineMode ?? this.offlineMode,
        autoPreloadHomeTracks:
            autoPreloadHomeTracks ?? this.autoPreloadHomeTracks,
        customDownloadDir: customDownloadDir ?? this.customDownloadDir,
        minimizeToTray: minimizeToTray ?? this.minimizeToTray,
        globalPlayPauseHotkey:
            globalPlayPauseHotkey ?? this.globalPlayPauseHotkey,
      );

  Map<String, dynamic> toJson() => {
        'themePreference': themePreference.name,
        'performanceTier': performanceTier.name,
        'reduceTransparency': reduceTransparency,
        'reduceMotion': reduceMotion,
        'streamQuality': streamQuality.key,
        'downloadQuality': downloadQuality.key,
        'downloadOverWifiOnly': downloadOverWifiOnly,
        'maxConcurrentDownloads': maxConcurrentDownloads,
        'smartCacheLimitMb': smartCacheLimitMb,
        'crossfadeSeconds': crossfadeSeconds,
        'loudnessNormalization': loudnessNormalization,
        'spatialAudioEnabled': spatialAudioEnabled,
        'equalizerEnabled': equalizerEnabled,
        'activeEqPresetId': activeEqPresetId,
        'customEqGains': customEqGains,
        'translationEnabled': translationEnabled,
        'romanizationEnabled': romanizationEnabled,
        'translationTargetLang': translationTargetLang,
        'translationBackend': translationBackend.name,
        'offlineMode': offlineMode,
        'autoPreloadHomeTracks': autoPreloadHomeTracks,
        'customDownloadDir': customDownloadDir,
        'minimizeToTray': minimizeToTray,
        'globalPlayPauseHotkey': globalPlayPauseHotkey,
      };

  factory UserSettings.fromJson(Map<String, dynamic> json) => UserSettings(
        themePreference: AppThemePreference.values.firstWhere(
          (e) => e.name == json['themePreference'],
          orElse: () => AppThemePreference.system,
        ),
        performanceTier: PerformanceTierPreference.values.firstWhere(
          (e) => e.name == json['performanceTier'],
          orElse: () => PerformanceTierPreference.auto,
        ),
        reduceTransparency: (json['reduceTransparency'] as bool?) ?? false,
        reduceMotion: (json['reduceMotion'] as bool?) ?? false,
        streamQuality: QualityProfile.fromKey(json['streamQuality'] as String?),
        downloadQuality: QualityProfile.fromKey(json['downloadQuality'] as String?),
        downloadOverWifiOnly: (json['downloadOverWifiOnly'] as bool?) ?? false,
        maxConcurrentDownloads:
            (json['maxConcurrentDownloads'] as num?)?.toInt() ??
                AppConstants.defaultConcurrentDownloads,
        smartCacheLimitMb: (json['smartCacheLimitMb'] as num?)?.toInt() ??
            AppConstants.defaultCacheLimitMb,
        crossfadeSeconds: (json['crossfadeSeconds'] as num?)?.toInt() ?? 0,
        loudnessNormalization: (json['loudnessNormalization'] as bool?) ?? true,
        spatialAudioEnabled: (json['spatialAudioEnabled'] as bool?) ?? false,
        equalizerEnabled: (json['equalizerEnabled'] as bool?) ?? false,
        activeEqPresetId: (json['activeEqPresetId'] as String?) ?? 'flat',
        customEqGains: (json['customEqGains'] as List<dynamic>?)
                ?.map((e) => (e as num).toDouble())
                .toList() ??
            const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        translationEnabled: (json['translationEnabled'] as bool?) ?? true,
        romanizationEnabled: (json['romanizationEnabled'] as bool?) ?? true,
        translationTargetLang:
            (json['translationTargetLang'] as String?) ?? 'id',
        translationBackend: TranslationBackend.values.firstWhere(
          (e) => e.name == json['translationBackend'],
          orElse: () => TranslationBackend.nmtDefault,
        ),
        offlineMode: (json['offlineMode'] as bool?) ?? false,
        autoPreloadHomeTracks:
            (json['autoPreloadHomeTracks'] as bool?) ?? true,
        customDownloadDir: json['customDownloadDir'] as String?,
        minimizeToTray: (json['minimizeToTray'] as bool?) ?? true,
        globalPlayPauseHotkey:
            (json['globalPlayPauseHotkey'] as String?) ?? 'Ctrl+Alt+Space',
      );
}
