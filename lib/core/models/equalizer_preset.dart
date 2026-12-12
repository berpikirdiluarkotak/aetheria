class EqualizerPreset {
  final String id;
  final String name;
  final List<double> gainsDb; // 10 bands: 31, 62, 125, 250, 500, 1k, 2k, 4k, 8k, 16k

  const EqualizerPreset({
    required this.id,
    required this.name,
    required this.gainsDb,
  });

  static const List<int> frequenciesHz = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static const List<String> bandLabels = [
    '31',
    '62',
    '125',
    '250',
    '500',
    '1K',
    '2K',
    '4K',
    '8K',
    '16K',
  ];

  static const List<EqualizerPreset> builtIn = [
    EqualizerPreset(
      id: 'flat',
      name: 'Flat',
      gainsDb: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ),
    EqualizerPreset(
      id: 'bass_boost',
      name: 'Bass Boost',
      gainsDb: [5.5, 4.5, 3.2, 1.5, 0.0, 0.0, 0.5, 1.0, 1.5, 1.0],
    ),
    EqualizerPreset(
      id: 'vocal_clarity',
      name: 'Vocal Clarity',
      gainsDb: [-2.0, -1.5, -0.5, 1.0, 3.0, 4.0, 3.5, 2.0, 0.5, 0.0],
    ),
    EqualizerPreset(
      id: 'late_night',
      name: 'Late Night',
      gainsDb: [2.5, 2.0, 1.0, 0.0, -1.0, -0.5, 0.5, 1.5, 2.0, 1.0],
    ),
    EqualizerPreset(
      id: 'electronic',
      name: 'Electronic',
      gainsDb: [4.5, 3.8, 1.5, -0.5, -1.5, 0.5, 2.0, 3.5, 4.2, 4.5],
    ),
    EqualizerPreset(
      id: 'acoustic',
      name: 'Acoustic',
      gainsDb: [2.0, 1.5, 1.0, 0.5, 1.5, 1.5, 2.0, 2.5, 2.0, 1.5],
    ),
  ];

  EqualizerPreset copyWith({
    String? id,
    String? name,
    List<double>? gainsDb,
  }) =>
      EqualizerPreset(
        id: id ?? this.id,
        name: name ?? this.name,
        gainsDb: gainsDb ?? List<double>.from(this.gainsDb),
      );

  /// Generates an FFmpeg/libmpv lavfi equalizer filter string for real-time DSP.
  ///
  /// Uses only core FFmpeg filters (`equalizer`) guaranteed to exist across
  /// `media_kit` stripped libmpv builds (Windows, Android, Linux, macOS).
  /// Loudness normalization is handled cleanly via player volume compensation.
  String toMpvAudioFilter({bool spatialCrossfeed = false, bool loudnessNorm = true}) {
    final filters = <String>[];
    for (int i = 0; i < frequenciesHz.length && i < gainsDb.length; i++) {
      final g = gainsDb[i].clamp(-12.0, 12.0);
      if (g.abs() >= 0.1) {
        filters.add('equalizer=f=${frequenciesHz[i]}:width_type=o:w=1.2:g=${g.toStringAsFixed(1)}');
      }
    }
    if (spatialCrossfeed) {
      filters.add('equalizer=f=250:width_type=o:w=1.0:g=-1.2');
      filters.add('equalizer=f=8000:width_type=o:w=1.2:g=2.4');
    }
    if (filters.isEmpty) return '';
    return 'lavfi=[${filters.join(',')}]';
  }
}
