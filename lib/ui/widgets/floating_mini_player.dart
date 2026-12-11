import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import '../../data/services/audio_engine.dart' show PlaybackLifecycle;
import '../../providers/app_providers.dart';
import 'liquid_glass_surface.dart';
import 'spring_pressable.dart';

/// Aetheria Compact Floating Player Dock with top hairline progress & rounded-square art.
class FloatingMiniPlayer extends ConsumerWidget {
  final bool compact;
  final VoidCallback onExpand;

  const FloatingMiniPlayer({
    super.key,
    this.compact = false,
    required this.onExpand,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackProvider);
    final track = playback.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    final engine = ref.read(audioEngineProvider);
    final fg = isDark ? Colors.white : DesignTokens.lightTextPrimary;
    final subFg = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : DesignTokens.lightTextSecondary;

    final progress = playback.duration.inMilliseconds > 0
        ? (playback.position.inMilliseconds / playback.duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        if (vx < -220) {
          engine.skipNext();
        } else if (vx > 220) {
          engine.skipPrevious();
        }
      },
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -200) {
          onExpand();
        }
      },
      child: SpringPressable(
        semanticLabel: 'Buka pemutar ${track.title}',
        pressedScale: 0.98,
        focusRadius: BorderRadius.circular(20),
        onPressed: onExpand,
        child: LiquidGlassSurface(
          borderRadius: 20,
          blurSigma: DesignTokens.blurPill,
          padding: EdgeInsets.fromLTRB(
            compact ? 9 : 11,
            8,
            compact ? 9 : 11,
            6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Hero(
                    tag: 'aetheria_now_playing_art',
                    child: AetheriaArtworkImage(
                      url: track.thumbnailUrl,
                      localPath: track.localThumbnailPath,
                      size: 44,
                      borderRadius: 11,
                      fallbackTitle: track.title,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: fg,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          playback.lifecycle == PlaybackLifecycle.error
                              ? 'Gagal memutar · Ketuk Putar untuk coba lagi'
                              : track.artistDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: playback.lifecycle == PlaybackLifecycle.error
                                ? theme.colorScheme.error
                                : subFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!compact) ...[
                    SpringPressable(
                      semanticLabel: track.isLiked
                          ? 'Hapus suka'
                          : 'Sukai lagu',
                      onPressed: () => ref
                          .read(libraryDataProvider.notifier)
                          .toggleLike(track),
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: Icon(
                          track.isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 20,
                          color: track.isLiked ? const Color(0xFFFA2D48) : fg,
                        ),
                      ),
                    ),
                  ],
                  SpringPressable(
                    semanticLabel:
                        playback.isPlaying ? 'Jeda musik' : 'Putar musik',
                    focusRadius: BorderRadius.circular(14),
                    onPressed: () => engine.togglePlayPause(),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: theme.colorScheme.primary,
                      ),
                      child: playback.isLoading
                          ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.0,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              playback.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 22,
                              color: Colors.white,
                            ),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 2),
                    SpringPressable(
                      semanticLabel: 'Lagu berikutnya',
                      onPressed: engine.skipNext,
                      child: SizedBox(
                        width: 34,
                        height: 38,
                        child: Icon(
                          Icons.skip_next_rounded,
                          size: 22,
                          color: fg.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 2.2,
                  backgroundColor: fg.withValues(alpha: 0.12),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
