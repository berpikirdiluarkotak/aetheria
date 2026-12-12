import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/download_task.dart';
import '../../core/models/track.dart';
import '../../core/utils/time_formatter.dart';
import '../../providers/app_providers.dart';
import 'spring_pressable.dart';

class TrackTile extends ConsumerWidget {
  final Track track;
  final VoidCallback onPlay;
  final bool isPlayingTrack;
  final bool dimmedIfOffline;
  final Widget? trailing;

  const TrackTile({
    super.key,
    required this.track,
    required this.onPlay,
    this.isPlayingTrack = false,
    this.dimmedIfOffline = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isOffline = ref.watch(effectiveOfflineProvider);
    final available = !isOffline || track.isOfflineAvailable;
    final queue = ref.watch(downloadQueueProvider).asData?.value ?? const [];
    final activeTask =
        queue.where((q) => q.trackId == track.id).firstOrNull;

    final effectiveOpacity =
        (dimmedIfOffline && !available) ? 0.4 : 1.0;

    return Opacity(
      opacity: effectiveOpacity,
      child: SpringPressable(
        enabled: available,
        pressedScale: 0.985,
        semanticLabel: '${track.title} oleh ${track.artistDisplay}',
        onPressed: available ? onPlay : null,
        onLongPress: () => _showTrackOptions(context, ref, activeTask),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          child: Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  AetheriaArtworkImage(
                    url: track.thumbnailUrl,
                    localPath: track.localThumbnailPath,
                    size: 52,
                    borderRadius: 10,
                    fallbackTitle: track.title,
                  ),
                  if (isPlayingTrack)
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: Colors.black.withValues(alpha: 0.45),
                      ),
                      child: const Icon(
                        Icons.equalizer_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (track.isExplicit) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.14),
                            ),
                            child: Text(
                              'E',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: isPlayingTrack
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (track.isOfflineAvailable) ...[
                          Icon(
                            Icons.offline_pin_rounded,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            track.durationMs > 0
                                ? '${track.artistDisplay} · ${TimeFormatter.formatDuration(track.duration)}'
                                : track.artistDisplay,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (activeTask != null &&
                  (track.downloadState == DownloadState.downloading ||
                      track.downloadState == DownloadState.queued))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      value: activeTask.progress > 0
                          ? activeTask.progress
                          : null,
                      strokeWidth: 2.2,
                    ),
                  ),
                )
              else if (trailing == null)
                SpringPressable(
                  semanticLabel: track.isOfflineAvailable
                      ? 'Tersedia offline ${track.title}'
                      : 'Unduh ${track.title}',
                  onPressed: () {
                    final dm = ref.read(downloadManagerProvider);
                    if (track.isOfflineAvailable) {
                      dm.enqueueTrack(track, triggerBrowserSave: true);
                    } else {
                      dm.enqueueTrack(track);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Mengunduh "${track.title}"...'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: Icon(
                      track.isOfflineAvailable
                          ? Icons.offline_pin_rounded
                          : Icons.download_outlined,
                      size: 19,
                      color: track.isOfflineAvailable
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              trailing ??
                  SpringPressable(
                    semanticLabel: 'Menu opsi ${track.title}',
                    onPressed: () => _showTrackOptions(context, ref, activeTask),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        Icons.more_vert_rounded,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTrackOptions(
    BuildContext context,
    WidgetRef ref,
    DownloadTask? activeTask,
  ) {
    final dm = ref.read(downloadManagerProvider);
    final engine = ref.read(audioEngineProvider);
    final lib = ref.read(libraryDataProvider.notifier);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: AetheriaArtworkImage(
                  url: track.thumbnailUrl,
                  localPath: track.localThumbnailPath,
                  size: 46,
                  borderRadius: 8,
                  fallbackTitle: track.title,
                ),
                title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(track.artistDisplay, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: const Text('Putar Berikutnya'),
                onTap: () {
                  engine.addToQueueNext(track);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: const Text('Tambahkan ke Antrean'),
                onTap: () {
                  engine.addToQueueEnd(track);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: Icon(
                  track.isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: track.isLiked ? const Color(0xFFFA2D48) : null,
                ),
                title: Text(
                  track.isLiked ? 'Hapus dari Lagu Disukai' : 'Sukai Lagu',
                ),
                onTap: () {
                  lib.toggleLike(track);
                  Navigator.pop(ctx);
                },
              ),
              if (track.isOfflineAvailable)
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded),
                  title: const Text('Hapus Unduhan Offline'),
                  onTap: () {
                    dm.removeDownload(track.id);
                    Navigator.pop(ctx);
                  },
                )
              else if (activeTask != null &&
                  track.downloadState == DownloadState.downloading)
                ListTile(
                  leading: const Icon(Icons.pause_circle_outline_rounded),
                  title: const Text('Jeda Unduhan'),
                  onTap: () {
                    dm.pauseTask(track.id);
                    Navigator.pop(ctx);
                  },
                )
              else
                ListTile(
                  leading: const Icon(Icons.download_for_offline_outlined),
                  title: const Text('Unduh untuk Offline'),
                  onTap: () {
                    dm.enqueueTrack(track);
                    Navigator.pop(ctx);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.audio_file_outlined),
                title: const Text('Download File MP3 (.mp3)'),
                subtitle: const Text('Simpan MP3 ke folder Downloads'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final messenger = ScaffoldMessenger.of(context);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text('Menyiapkan file MP3 "${track.title}"...'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                  try {
                    final exported = await dm.exportTrackAsMp3(track);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          exported != null
                              ? 'File MP3 tersimpan: $exported'
                              : 'Mengunduh & mengonversi "${track.title}" ke MP3...',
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
              ),
            ],
          ),
        );
      },
    );
  }
}
