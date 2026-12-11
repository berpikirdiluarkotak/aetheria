import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/download_task.dart';
import '../../core/models/track.dart';
import '../../core/utils/time_formatter.dart';
import '../../providers/app_providers.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/spring_pressable.dart';
import '../widgets/state_views.dart';
import '../widgets/track_tile.dart';
import 'detail_screen.dart';

/// Library & Offline Downloads screen matching PRD 3.2.5 and Section 6.
class LibraryScreen extends ConsumerStatefulWidget {
  final double bottomContentPadding;

  const LibraryScreen({super.key, this.bottomContentPadding = 160});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String _localFilter = '';
  int _sectionIndex = 0; // 0: Offline, 1: Disukai & Playlist, 2: Antrean Unduh

  @override
  Widget build(BuildContext context) {
    final libAsync = ref.watch(libraryDataProvider);
    final queueAsync = ref.watch(downloadQueueProvider);
    final playback = ref.watch(playbackProvider);
    final offline = ref.watch(effectiveOfflineProvider);
    final theme = Theme.of(context);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (offline) const OfflineModeBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text('Pustaka', style: theme.textTheme.displaySmall),
                ),
                IconButton(
                  tooltip: 'Buat Playlist Baru',
                  icon: const Icon(Icons.playlist_add_rounded),
                  onPressed: () => _showCreatePlaylistDialog(context),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Urutkan lagu',
                  icon: const Icon(Icons.sort_rounded),
                  onSelected: (val) =>
                      ref.read(libraryDataProvider.notifier).setSortBy(val),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'recent', child: Text('Baru Ditambahkan')),
                    PopupMenuItem(value: 'title', child: Text('Judul A-Z')),
                    PopupMenuItem(value: 'artist', child: Text('Artis')),
                    PopupMenuItem(value: 'plays', child: Text('Sering Diputar')),
                  ],
                ),
              ],
            ),
          ),

          // Section Switcher (Offline | Playlist & Suka | Unduhan)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: LiquidGlassSurface(
              borderRadius: 16,
              blurSigma: 18,
              isElevated: false,
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  _LibrarySectionTab(
                    label: 'Offline',
                    selected: _sectionIndex == 0,
                    onTap: () => setState(() => _sectionIndex = 0),
                  ),
                  _LibrarySectionTab(
                    label: 'Playlist & Suka',
                    selected: _sectionIndex == 1,
                    onTap: () => setState(() => _sectionIndex = 1),
                  ),
                  _LibrarySectionTab(
                    label: 'Unduhan (${queueAsync.asData?.value.length ?? 0})',
                    selected: _sectionIndex == 2,
                    onTap: () => setState(() => _sectionIndex = 2),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Local FTS5 filter bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.filter_list_rounded, size: 20),
                hintText: 'Saring pustaka lokal...',
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (v) => setState(() => _localFilter = v.trim()),
            ),
          ),
          const SizedBox(height: 8),

          Expanded(
            child: libAsync.when(
              loading: () => const AetheriaLoadingState(
                message: 'Memuat pustaka lokal & YouTube Music...',
              ),
              error: (e, _) => AetheriaErrorState(
                title: 'Gagal memuat pustaka',
                detail: e.toString(),
                onRetry: () => ref.read(libraryDataProvider.notifier).refresh(),
              ),
              data: (data) {
                if (_sectionIndex == 0) {
                  return _buildOfflineSection(
                    context,
                    data,
                    playback.currentTrack?.id,
                  );
                } else if (_sectionIndex == 1) {
                  return _buildCloudLibrarySection(
                    context,
                    data,
                    playback.currentTrack?.id,
                    offline,
                  );
                } else {
                  return _buildDownloadQueueSection(
                    context,
                    queueAsync.asData?.value ?? const [],
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineSection(
    BuildContext context,
    LibraryData data,
    String? playingId,
  ) {
    final tracks = _filterTracks(data.downloadedTracks);
    final theme = Theme.of(context);
    final report = data.storageReport;

    if (tracks.isEmpty) {
      return AetheriaEmptyState(
        icon: Icons.offline_pin_outlined,
        title: 'Belum Ada Lagu Offline',
        description:
            'Ketuk tombol unduh di halaman lagu atau playlist untuk mendengarkan tanpa koneksi internet.',
        actionLabel: 'Cari Lagu',
        onAction: () => ref
            .read(navigationProvider.notifier)
            .selectTab(AppNavDestination.search),
      );
    }

    return ListView(
      padding: EdgeInsets.only(bottom: widget.bottomContentPadding),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: LiquidGlassSurface(
            borderRadius: 20,
            blurSigma: 18,
            isElevated: false,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${report.downloadedTrackCount} lagu siap offline',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Unduhan: ${TimeFormatter.formatBytes(report.offlineDownloadsBytes)} · '
                        'Cache: ${TimeFormatter.formatBytes(report.playbackCacheBytes)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    ref
                        .read(audioEngineProvider)
                        .playTrack(tracks.first, queue: tracks);
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Putar Semua'),
                ),
              ],
            ),
          ),
        ),
        ...tracks.map((t) => TrackTile(
              track: t,
              isPlayingTrack: t.id == playingId,
              onPlay: () =>
                  ref.read(audioEngineProvider).playTrack(t, queue: tracks),
            )),
      ],
    );
  }

  Widget _buildCloudLibrarySection(
    BuildContext context,
    LibraryData data,
    String? playingId,
    bool offline,
  ) {
    final liked = _filterTracks(data.likedTracks);
    final theme = Theme.of(context);

    return ListView(
      padding: EdgeInsets.only(bottom: widget.bottomContentPadding),
      children: [
        if (data.playlists.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
            child: Text('Playlist Anda', style: theme.textTheme.titleLarge),
          ),
          ...data.playlists.map((pl) {
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 4,
              ),
              leading: AetheriaArtworkImage(
                url: pl.thumbnailUrl,
                size: 52,
                borderRadius: 10,
                fallbackTitle: pl.title,
              ),
              title: Text(pl.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${pl.trackCount} lagu · ${pl.isYtmSynced ? 'Sinkron YT Music' : 'Lokal'}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: pl.keepOffline
                        ? 'Auto-download aktif'
                        : 'Simpan seluruh playlist offline',
                    icon: Icon(
                      pl.keepOffline
                          ? Icons.offline_pin_rounded
                          : Icons.download_for_offline_outlined,
                      color: pl.keepOffline ? theme.colorScheme.primary : null,
                    ),
                    onPressed: () => ref
                        .read(libraryDataProvider.notifier)
                        .toggleKeepPlaylistOffline(pl),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CollectionDetailScreen(
                    browseId: pl.id,
                    titleHint: pl.title,
                    thumbnailHint: pl.thumbnailUrl,
                    localPlaylist: pl,
                  ),
                ),
              ),
            );
          }),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Text('Lagu Disukai', style: theme.textTheme.titleLarge),
        ),
        if (liked.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Text('Belum ada lagu yang disukai.'),
          )
        else
          ...liked.map((t) => TrackTile(
                track: t,
                isPlayingTrack: t.id == playingId,
                dimmedIfOffline: offline,
                onPlay: () =>
                    ref.read(audioEngineProvider).playTrack(t, queue: liked),
              )),
      ],
    );
  }

  Widget _buildDownloadQueueSection(
    BuildContext context,
    List<DownloadTask> tasks,
  ) {
    final dm = ref.read(downloadManagerProvider);
    if (tasks.isEmpty) {
      return const AetheriaEmptyState(
        icon: Icons.download_done_rounded,
        title: 'Antrean Unduhan Kosong',
        description:
            'Semua lagu telah selesai diunduh atau belum ada antrean aktif.',
      );
    }

    return ListView.builder(
      padding: EdgeInsets.only(bottom: widget.bottomContentPadding),
      itemCount: tasks.length,
      itemBuilder: (context, idx) {
        final task = tasks[idx];
        final title = task.track?.title ?? task.trackId;
        final isDownloading = task.state == DownloadState.downloading;
        return ListTile(
          leading: AetheriaArtworkImage(
            url: task.track?.thumbnailUrl,
            size: 46,
            borderRadius: 8,
            fallbackTitle: title,
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: task.totalBytes > 0 ? task.progress : null,
              ),
              const SizedBox(height: 4),
              Text(
                task.errorMessage != null
                    ? 'Gagal: ${task.errorMessage}'
                    : '${TimeFormatter.formatBytes(task.bytesDownloaded)} / '
                        '${task.totalBytes > 0 ? TimeFormatter.formatBytes(task.totalBytes) : '...'} · '
                        '${task.qualityProfile.codecDescription}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: isDownloading ? 'Jeda' : 'Lanjutkan',
                icon: Icon(
                  isDownloading
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
                onPressed: () => isDownloading
                    ? dm.pauseTask(task.trackId)
                    : dm.resumeTask(task.trackId),
              ),
              IconButton(
                tooltip: 'Batalkan',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => dm.removeDownload(task.trackId),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Track> _filterTracks(List<Track> source) {
    if (_localFilter.isEmpty) return source;
    final q = _localFilter.toLowerCase();
    return source.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.artistDisplay.toLowerCase().contains(q) ||
          (t.albumName?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  Future<void> _showCreatePlaylistDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buat Playlist Baru'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama Playlist',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Buat'),
          ),
        ],
      ),
    );
    if (title != null && title.isNotEmpty) {
      await ref.read(libraryDataProvider.notifier).createLocalPlaylist(title);
    }
  }
}

class _LibrarySectionTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LibrarySectionTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: SpringPressable(
        semanticLabel: label,
        focusRadius: BorderRadius.circular(12),
        onPressed: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected ? theme.colorScheme.primary : Colors.transparent,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
