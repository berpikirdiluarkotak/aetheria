import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/constants/design_tokens.dart';
import '../../core/models/lyrics_model.dart';
import '../../core/models/track.dart';
import '../../core/utils/time_formatter.dart';
import '../../data/services/audio_engine.dart';
import '../../providers/app_providers.dart';
import '../widgets/ambient_mesh_background.dart';
import '../widgets/eq_bottom_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/lyric_share_card.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/spring_pressable.dart';
import 'detail_screen.dart';
import 'lyrics_screen.dart';

/// Aetheria Prism Stage Now Playing view with framed elevated artwork, live lyric card, and focal controls.
class NowPlayingScreen extends ConsumerStatefulWidget {
  final VoidCallback onClose;
  final bool splitTabletLayout;

  const NowPlayingScreen({
    super.key,
    required this.onClose,
    this.splitTabletLayout = false,
  });

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  double? _scrubDragMs;

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playbackProvider);
    final track = playback.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final lyricsAsync = ref.watch(activeLyricsProvider);
    final nav = ref.watch(navigationProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = isDark ? Colors.white : DesignTokens.lightTextPrimary;
    final subFg = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : DesignTokens.lightTextSecondary;

    final playerContent = _NowPlayingCoreColumn(
      track: track,
      playback: playback,
      lyrics: lyricsAsync.asData?.value,
      fg: fg,
      subFg: subFg,
      isDark: isDark,
      scrubDragMs: _scrubDragMs,
      onScrubChanged: (ms) => setState(() => _scrubDragMs = ms),
      onScrubEnd: (ms) {
        setState(() => _scrubDragMs = null);
        ref
            .read(audioEngineProvider)
            .seek(Duration(milliseconds: ms.round()));
      },
      onClose: widget.onClose,
      onOpenLyrics: () =>
          ref.read(navigationProvider.notifier).toggleLyricsOverlay(),
    );

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 350 && !nav.lyricsOverlayOpen) {
          widget.onClose();
        }
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              child: AmbientMeshBackground(
                palette: track.palette,
                audioEnergy: playback.audioEnergy,
                isNowPlaying: true,
              ),
            ),
            if (widget.splitTabletLayout)
              SafeArea(
                child: Row(
                  children: [
                    Expanded(flex: 5, child: playerContent),
                    Expanded(
                      flex: 5,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: LiquidGlassSurface(
                          borderRadius: 26,
                          blurSigma: 28,
                          isElevated: false,
                          child: const LyricsScreen(embedded: true),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (nav.lyricsOverlayOpen)
              LyricsScreen(
                onClose: () =>
                    ref.read(navigationProvider.notifier).toggleLyricsOverlay(),
              )
            else
              playerContent,
          ],
        ),
      ),
    );
  }
}

class _NowPlayingCoreColumn extends ConsumerWidget {
  final Track track;
  final PlaybackSnapshot playback;
  final SyncedLyrics? lyrics;
  final Color fg;
  final Color subFg;
  final bool isDark;
  final double? scrubDragMs;
  final ValueChanged<double> onScrubChanged;
  final ValueChanged<double> onScrubEnd;
  final VoidCallback onClose;
  final VoidCallback onOpenLyrics;

  const _NowPlayingCoreColumn({
    required this.track,
    required this.playback,
    required this.lyrics,
    required this.fg,
    required this.subFg,
    required this.isDark,
    required this.scrubDragMs,
    required this.onScrubChanged,
    required this.onScrubEnd,
    required this.onClose,
    required this.onOpenLyrics,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.read(audioEngineProvider);
    final dm = ref.read(downloadManagerProvider);
    final theme = Theme.of(context);
    final queue = ref.watch(downloadQueueProvider).asData?.value ?? const [];
    final activeTask = queue.where((q) => q.trackId == track.id).firstOrNull;
    final storedTrack = ref.read(databaseProvider).getTrack(track.id);
    final effectiveTrack = storedTrack ?? track;
    final screenH = MediaQuery.sizeOf(context).height;
    final screenW = MediaQuery.sizeOf(context).width;
    final artBoxSize = ((screenW < 600 ? screenW - 72 : 340.0))
        .clamp(210.0, (screenH * 0.40).clamp(210.0, 350.0));

    final totalMs = playback.duration.inMilliseconds > 0
        ? playback.duration.inMilliseconds.toDouble()
        : (effectiveTrack.durationMs > 0
            ? effectiveTrack.durationMs.toDouble()
            : 1.0);
    final currentMs = (scrubDragMs ?? playback.position.inMilliseconds.toDouble())
        .clamp(0.0, totalMs);

    final pal = effectiveTrack.palette ??
        (isDark ? TrackPalette.defaultDark : TrackPalette.defaultLight);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
        child: Column(
          children: [
            // Clean Header Utility Bar (No overlapping cover text!)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sedang diputar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: subFg,
                        ),
                      ),
                      Text(
                        effectiveTrack.albumName ?? 'Aetheria Prism',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _AudioVideoTogglePill(
                  mode: playback.displayMode,
                  onSelect: engine.setDisplayMode,
                ),
                const SizedBox(width: 8),
                SpringPressable(
                  semanticLabel: 'Tutup pemutar layar penuh',
                  onPressed: onClose,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: LiquidGlassSurface(
                      borderRadius: 14,
                      blurSigma: 18,
                      isElevated: false,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 24,
                        color: fg,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Elevated Framed Artwork Card with ambient color shadow
            AnimatedScale(
              scale: playback.isPlaying ? 1.0 : 0.96,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutBack,
              child: Container(
                width: playback.displayMode == MediaDisplayMode.video
                    ? double.infinity
                    : artBoxSize,
                height: artBoxSize,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: pal.primaryColor.withValues(alpha: isDark ? 0.34 : 0.24),
                      blurRadius: 34,
                      offset: const Offset(0, 14),
                    ),
                  ],
                  border: Border.all(
                    color: Colors.white.withValues(alpha: isDark ? 0.22 : 0.72),
                    width: 1.0,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(23),
                  child: playback.displayMode == MediaDisplayMode.video &&
                          engine.videoController != null
                      ? Video(
                          controller: engine.videoController!,
                          controls: NoVideoControls,
                          fit: BoxFit.cover,
                        )
                      : Hero(
                          tag: 'aetheria_now_playing_art',
                          child: AetheriaArtworkImage(
                            url: effectiveTrack.thumbnailUrl,
                            localPath: effectiveTrack.localThumbnailPath,
                            size: artBoxSize,
                            borderRadius: 23,
                            fallbackTitle: effectiveTrack.title,
                          ),
                        ),
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Track Metadata + Favorite + Download + EQ
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        effectiveTrack.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: effectiveTrack.primaryArtistId != null
                            ? () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CollectionDetailScreen(
                                      browseId: effectiveTrack.primaryArtistId!,
                                      titleHint: effectiveTrack.artistDisplay,
                                    ),
                                  ),
                                )
                            : null,
                        child: Text(
                          effectiveTrack.artistDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: subFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SpringPressable(
                  semanticLabel:
                      effectiveTrack.isLiked ? 'Hapus suka' : 'Sukai lagu',
                  onPressed: () => ref
                      .read(libraryDataProvider.notifier)
                      .toggleLike(effectiveTrack),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: LiquidGlassSurface(
                      borderRadius: 14,
                      blurSigma: 16,
                      isElevated: false,
                      child: Icon(
                        effectiveTrack.isLiked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 20,
                        color: effectiveTrack.isLiked
                            ? const Color(0xFFFA2D48)
                            : fg,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SpringPressable(
                  semanticLabel: effectiveTrack.isOfflineAvailable
                      ? 'Simpan file audio'
                      : 'Unduh lagu offline',
                  onPressed: () {
                    if (activeTask != null &&
                        activeTask.state == DownloadState.downloading) {
                      dm.pauseTask(effectiveTrack.id);
                    } else {
                      dm.enqueueTrack(effectiveTrack, triggerBrowserSave: true);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            effectiveTrack.isOfflineAvailable
                                ? 'Menyiapkan unduhan "${effectiveTrack.title}"...'
                                : 'Mengunduh "${effectiveTrack.title}"...',
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: LiquidGlassSurface(
                      borderRadius: 14,
                      blurSigma: 16,
                      isElevated: false,
                      child: activeTask != null &&
                              activeTask.state == DownloadState.downloading
                          ? Padding(
                              padding: const EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                value: activeTask.progress > 0
                                    ? activeTask.progress
                                    : null,
                                strokeWidth: 2.2,
                                color: fg,
                              ),
                            )
                          : Icon(
                              effectiveTrack.isOfflineAvailable
                                  ? Icons.offline_pin_rounded
                                  : Icons.download_outlined,
                              size: 20,
                              color: effectiveTrack.isOfflineAvailable
                                  ? theme.colorScheme.primary
                                  : fg,
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SpringPressable(
                  semanticLabel: 'Download File MP3',
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Menyiapkan file MP3 "${effectiveTrack.title}"...',
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                    try {
                      final exported = await dm.exportTrackAsMp3(effectiveTrack);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            exported != null
                                ? 'MP3 tersimpan: $exported'
                                : 'Mengunduh & mengonversi "${effectiveTrack.title}" ke MP3...',
                          ),
                          duration: const Duration(seconds: 3),
                        ),
                      );
                    } catch (e) {
                      messenger.showSnackBar(
                        SnackBar(content: Text('Gagal ekspor MP3: $e')),
                      );
                    }
                  },
                  child: SizedBox(
                    width: 48,
                    height: 42,
                    child: LiquidGlassSurface(
                      borderRadius: 14,
                      blurSigma: 16,
                      isElevated: false,
                      child: Center(
                        child: Text(
                          'MP3',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: (effectiveTrack.audioCodec ?? '').toLowerCase() == 'mp3'
                                ? theme.colorScheme.primary
                                : fg,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SpringPressable(
                  semanticLabel: 'Menu lainnya',
                  onPressed: () => AudioEqualizerSheet.show(context),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: LiquidGlassSurface(
                      borderRadius: 14,
                      blurSigma: 16,
                      isElevated: false,
                      child: Icon(Icons.tune_rounded, size: 20, color: fg),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            if (playback.lifecycle == PlaybackLifecycle.error) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colorScheme.error.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        playback.errorMessage?.isNotEmpty == true
                            ? playback.errorMessage!
                            : 'Gagal memutar lagu. Periksa koneksi lalu coba lagi.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () =>
                          engine.playTrack(effectiveTrack, populateRadioIfSingle: false),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            ],

            // Interactive Frosted 2-Line Live Lyric Preview Card
            SpringPressable(
              semanticLabel: 'Pratinjau lirik',
              onPressed: onOpenLyrics,
              child: LiquidGlassSurface(
                borderRadius: 16,
                blurSigma: 18,
                isElevated: false,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: _SingleLineLyricPreview(
                        lyrics: lyrics,
                        positionMs: playback.position.inMilliseconds,
                        fg: fg,
                        subFg: subFg,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.lyrics_outlined,
                      size: 18,
                      color: subFg,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Liquid Scrubber + Codec/Bitrate Badge
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: scrubDragMs != null ? 7.0 : 4.5,
                thumbShape: RoundSliderThumbShape(
                  enabledThumbRadius: scrubDragMs != null ? 7.0 : 4.0,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
                activeTrackColor: theme.colorScheme.primary,
                inactiveTrackColor: fg.withValues(alpha: 0.16),
                thumbColor: theme.colorScheme.primary,
              ),
              child: Slider(
                value: currentMs,
                min: 0.0,
                max: totalMs,
                onChanged: onScrubChanged,
                onChangeEnd: onScrubEnd,
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  TimeFormatter.formatDuration(
                    Duration(milliseconds: currentMs.round()),
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: subFg,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: fg.withValues(alpha: 0.08),
                  ),
                  child: Text(
                    playback.qualityBadge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: subFg,
                    ),
                  ),
                ),
                Text(
                  TimeFormatter.formatRemaining(
                    Duration(milliseconds: currentMs.round()),
                    Duration(milliseconds: totalMs.round()),
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: subFg,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Transport Cluster with Elevated Focal Play/Pause Pill
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SpringPressable(
                  semanticLabel: 'Mode acak',
                  onPressed: engine.toggleShuffle,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.shuffle_rounded,
                      size: 22,
                      color: playback.shuffleEnabled
                          ? theme.colorScheme.primary
                          : subFg,
                    ),
                  ),
                ),
                SpringPressable(
                  semanticLabel: 'Lagu sebelumnya',
                  onPressed: engine.skipPrevious,
                  child: SizedBox(
                    width: 50,
                    height: 50,
                    child: Icon(Icons.skip_previous_rounded, size: 34, color: fg),
                  ),
                ),
                SpringPressable(
                  semanticLabel: playback.isPlaying ? 'Jeda' : 'Putar',
                  onPressed: engine.togglePlayPause,
                  child: Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      color: theme.colorScheme.primary,
                      boxShadow: [
                        BoxShadow(
                          color: theme.colorScheme.primary
                              .withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: playback.isLoading
                        ? const Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.6,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : Icon(
                            playback.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 38,
                            color: Colors.white,
                          ),
                  ),
                ),
                SpringPressable(
                  semanticLabel: 'Lagu berikutnya',
                  onPressed: engine.skipNext,
                  child: SizedBox(
                    width: 50,
                    height: 50,
                    child: Icon(Icons.skip_next_rounded, size: 34, color: fg),
                  ),
                ),
                SpringPressable(
                  semanticLabel: 'Ulangi',
                  onPressed: engine.cycleRepeatMode,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      playback.repeatMode == RepeatSetting.one
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      size: 22,
                      color: playback.repeatMode != RepeatSetting.off
                          ? theme.colorScheme.primary
                          : subFg,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // Volume & Output Row
            Row(
              children: [
                Icon(Icons.volume_down_rounded, size: 19, color: subFg),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 4.0,
                      ),
                      activeTrackColor: fg.withValues(alpha: 0.8),
                      inactiveTrackColor: fg.withValues(alpha: 0.14),
                      thumbColor: fg,
                    ),
                    child: Slider(
                      value: playback.volume,
                      min: 0.0,
                      max: 1.0,
                      onChanged: engine.setVolume,
                    ),
                  ),
                ),
                Icon(Icons.volume_up_rounded, size: 19, color: subFg),
                const SizedBox(width: 6),
                SpringPressable(
                  semanticLabel: 'Perangkat Output Audio & Equalizer',
                  onPressed: () => AudioEqualizerSheet.show(context),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(
                      Icons.bluetooth_audio_rounded,
                      size: 19,
                      color: subFg,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),

            // Bottom Stage Dock
            LiquidGlassSurface(
              borderRadius: 18,
              blurSigma: 18,
              isElevated: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  SpringPressable(
                    semanticLabel: 'Buka Lirik & Terjemahan',
                    onPressed: onOpenLyrics,
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.lyrics_outlined, size: 19, color: fg),
                            const SizedBox(width: 6),
                            Text(
                              'Lirik',
                              style:
                                  theme.textTheme.labelMedium?.copyWith(color: fg),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SpringPressable(
                    semanticLabel: 'Buka Antrean Putar',
                    onPressed: () => QueueSheet.show(context),
                    child: SizedBox(
                      width: 44,
                      height: 40,
                      child: Icon(
                        Icons.format_list_bulleted_rounded,
                        size: 21,
                        color: subFg,
                      ),
                    ),
                  ),
                  SpringPressable(
                    semanticLabel: 'Bagikan Kartu Lirik',
                    onPressed: () => LyricShareCardSheet.show(
                      context,
                      track: effectiveTrack,
                      lines: lyrics?.lines ??
                          [
                            LyricLine(
                              index: 0,
                              startTimeMs: 0,
                              endTimeMs: 3000,
                              text: effectiveTrack.title,
                            ),
                          ],
                    ),
                    child: SizedBox(
                      width: 44,
                      height: 40,
                      child: Icon(
                        Icons.ios_share_rounded,
                        size: 20,
                        color: subFg,
                      ),
                    ),
                  ),
                  SpringPressable(
                    semanticLabel: 'Timer Tidur',
                    onPressed: () => _showSleepTimerDialog(context, engine),
                    child: SizedBox(
                      width: 44,
                      height: 40,
                      child: Icon(
                        Icons.bedtime_outlined,
                        size: 20,
                        color: engine.sleepTimerEndsAt != null
                            ? theme.colorScheme.primary
                            : subFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSleepTimerDialog(
    BuildContext context,
    AetheriaAudioEngine engine,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Sleep Timer'),
              subtitle: Text('Musik berhenti otomatis setelah durasi dipilih'),
            ),
            for (final mins in [15, 30, 45, 60])
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text('$mins menit'),
                onTap: () {
                  engine.setSleepTimer(Duration(minutes: mins));
                  Navigator.pop(ctx);
                },
              ),
            ListTile(
              leading: const Icon(Icons.timer_off_outlined),
              title: const Text('Matikan Timer'),
              onTap: () {
                engine.setSleepTimer(null);
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioVideoTogglePill extends StatelessWidget {
  final MediaDisplayMode mode;
  final ValueChanged<MediaDisplayMode> onSelect;

  const _AudioVideoTogglePill({
    required this.mode,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeBg = theme.colorScheme.primary;
    final inactiveFg =
        isDark ? Colors.white.withValues(alpha: 0.78) : const Color(0xFF454552);

    return LiquidGlassSurface(
      borderRadius: 14,
      blurSigma: 18,
      isElevated: false,
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _seg(
            label: 'Audio',
            active: mode == MediaDisplayMode.audio,
            activeBg: activeBg,
            inactiveFg: inactiveFg,
            onTap: () => onSelect(MediaDisplayMode.audio),
          ),
          _seg(
            label: 'Video',
            active: mode == MediaDisplayMode.video,
            activeBg: activeBg,
            inactiveFg: inactiveFg,
            onTap: () => onSelect(MediaDisplayMode.video),
          ),
        ],
      ),
    );
  }

  Widget _seg({
    required String label,
    required bool active,
    required Color activeBg,
    required Color inactiveFg,
    required VoidCallback onTap,
  }) {
    return SpringPressable(
      semanticLabel: 'Mode $label',
      focusRadius: BorderRadius.circular(11),
      onPressed: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          color: active ? activeBg : Colors.transparent,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : inactiveFg,
          ),
        ),
      ),
    );
  }
}

class _SingleLineLyricPreview extends StatelessWidget {
  final SyncedLyrics? lyrics;
  final int positionMs;
  final Color fg;
  final Color subFg;

  const _SingleLineLyricPreview({
    required this.lyrics,
    required this.positionMs,
    required this.fg,
    required this.subFg,
  });

  @override
  Widget build(BuildContext context) {
    if (lyrics == null || lyrics!.lines.isEmpty) {
      return Text(
        'Ketuk untuk membuka Lirik & Terjemahan',
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: subFg,
        ),
      );
    }
    final idx = lyrics!.activeLineIndexAt(positionMs);
    if (idx < 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Intro instrumen',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          Text(
            'Berikutnya: ${lyrics!.lines.first.text}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: subFg,
            ),
          ),
        ],
      );
    }
    final line = lyrics!.lines[idx];
    final nextLine =
        idx + 1 < lyrics!.lines.length ? lyrics!.lines[idx + 1].text : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (line.words.isNotEmpty)
          Text.rich(
            TextSpan(
              children: List.generate(line.words.length, (wi) {
                final word = line.words[wi];
                final prog = lyrics!.wordProgressAt(line, wi, positionMs);
                return TextSpan(
                  text: word.text,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: prog > 0.3 ? FontWeight.w700 : FontWeight.w500,
                    color: Color.lerp(subFg, fg, prog),
                  ),
                );
              }),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        else
          Text(
            line.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        if (line.translation != null && line.translation!.isNotEmpty)
          Text(
            line.translation!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: subFg),
          )
        else if (nextLine != null && nextLine.isNotEmpty)
          Text(
            nextLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: subFg.withValues(alpha: 0.72)),
          ),
      ],
    );
  }
}
