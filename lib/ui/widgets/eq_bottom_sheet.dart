import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/equalizer_preset.dart';
import '../../providers/app_providers.dart';

class AudioEqualizerSheet extends ConsumerWidget {
  const AudioEqualizerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const AudioEqualizerSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final playback = ref.watch(playbackProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final engine = ref.read(audioEngineProvider);
    final theme = Theme.of(context);
    final activePreset = settings.effectiveEqPreset;

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.5,
        maxChildSize: 0.94,
        builder: (context, scrollCtrl) {
          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Audio & Equalizer 10-Band',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  Switch(
                    value: settings.equalizerEnabled,
                    onChanged: (v) => notifier.update(
                      (s) => s.copyWith(equalizerEnabled: v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Preset chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ...EqualizerPreset.builtIn.map((preset) {
                      final selected = settings.activeEqPresetId == preset.id;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(preset.name),
                          selected: selected,
                          onSelected: (_) => notifier.update(
                            (s) => s.copyWith(
                              equalizerEnabled: true,
                              activeEqPresetId: preset.id,
                              customEqGains: List<double>.from(preset.gainsDb),
                            ),
                          ),
                        ),
                      );
                    }),
                    ChoiceChip(
                      label: const Text('Custom'),
                      selected: settings.activeEqPresetId == 'custom',
                      onSelected: (_) => notifier.update(
                        (s) => s.copyWith(
                          equalizerEnabled: true,
                          activeEqPresetId: 'custom',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 10-Band Parametric Sliders
              SizedBox(
                height: 210,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: List.generate(10, (idx) {
                    final gain = idx < activePreset.gainsDb.length
                        ? activePreset.gainsDb[idx]
                        : 0.0;
                    return Expanded(
                      child: Column(
                        children: [
                          Text(
                            '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(0)}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 10,
                            ),
                          ),
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                value: gain.clamp(-12.0, 12.0),
                                min: -12.0,
                                max: 12.0,
                                divisions: 24,
                                onChanged: settings.equalizerEnabled
                                    ? (val) {
                                        final updated = List<double>.from(
                                          activePreset.gainsDb,
                                        );
                                        updated[idx] = val;
                                        notifier.update(
                                          (s) => s.copyWith(
                                            activeEqPresetId: 'custom',
                                            customEqGains: updated,
                                          ),
                                        );
                                      }
                                    : null,
                              ),
                            ),
                          ),
                          Text(
                            EqualizerPreset.bandLabels[idx],
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
              const Divider(height: 28),

              // Spatial Audio, Loudness Normalization & Crossfade
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Loudness Normalization'),
                subtitle: const Text('Menjaga volume antar lagu tetap seimbang'),
                value: settings.loudnessNormalization,
                onChanged: (v) => notifier.update(
                  (s) => s.copyWith(loudnessNormalization: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Spatial Audio / Crossfeed'),
                subtitle: const Text('Pelebaran stereo alami untuk headphone'),
                value: settings.spatialAudioEnabled,
                onChanged: (v) => notifier.update(
                  (s) => s.copyWith(spatialAudioEnabled: v),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Smart Crossfade', style: theme.textTheme.bodyLarge),
                  Text(
                    settings.crossfadeSeconds == 0
                        ? 'Mati'
                        : '${settings.crossfadeSeconds} detik',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
              Slider(
                value: settings.crossfadeSeconds.toDouble(),
                min: 0,
                max: 12,
                divisions: 12,
                onChanged: (v) => notifier.update(
                  (s) => s.copyWith(crossfadeSeconds: v.round()),
                ),
              ),

              if (playback.audioDevices.isNotEmpty) ...[
                const Divider(height: 24),
                Text('Perangkat Output Audio', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                ...playback.audioDevices.map((dev) {
                  final isSelected = playback.selectedDevice?.name == dev.name;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isSelected
                          ? Icons.speaker_rounded
                          : Icons.speaker_outlined,
                      color: isSelected ? theme.colorScheme.primary : null,
                    ),
                    title: Text(
                      dev.description.isEmpty ? dev.name : dev.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: isSelected
                        ? Icon(Icons.check_rounded, color: theme.colorScheme.primary)
                        : null,
                    onTap: () => engine.setAudioOutputDevice(dev),
                  );
                }),
              ],
            ],
          );
        },
      ),
    );
  }
}
