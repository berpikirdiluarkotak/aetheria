import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/models/ytm_models.dart';
import '../../providers/app_providers.dart';
import '../widgets/ambient_mesh_background.dart';
import '../widgets/spring_pressable.dart';
import '../widgets/state_views.dart';
import '../widgets/track_tile.dart';

/// Album / Playlist / Artist Detail screen with Play All, Shuffle, Download All & Keep Offline sync.
class CollectionDetailScreen extends ConsumerStatefulWidget {
  final String browseId;
  final String titleHint;
  final String? thumbnailHint;
  final AetheriaPlaylist? localPlaylist;

  const CollectionDetailScreen({
    super.key,
    required this.browseId,
    required this.titleHint,
    this.thumbnailHint,
    this.localPlaylist,
  });

  @override
  ConsumerState<CollectionDetailScreen> createState() =>
      _CollectionDetailScreenState();
}

class _CollectionDetailScreenState
    extends ConsumerState<CollectionDetailScreen> {
  YtmCollectionDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final offline = ref.read(effectiveOfflineProvider);
    if (offline && widget.localPlaylist != null) {
      setState(() {
        _detail = YtmCollectionDetail(
          id: widget.localPlaylist!.id,
          title: widget.localPlaylist!.title,
          subtitle: '${widget.localPlaylist!.tracks.length} lagu lokal',
          description: widget.localPlaylist!.description,
          thumbnailUrl: widget.localPlaylist!.thumbnailUrl ?? '',
          kind: YtmItemKind.playlist,
          tracks: widget.localPlaylist!.tracks,
        );
        _loading = false;
      });
      return;
    }

    try {
      final fetched = await ref
          .read(innerTubeProvider)
          .fetchCollectionDetail(widget.browseId);
      if (mounted) {
        setState(() {
          _detail = fetched;
          _loading = false;
        });
      }
    } catch (e) {
      if (widget.localPlaylist != null && mounted) {
        setState(() {
          _detail = YtmCollectionDetail(
            id: widget.localPlaylist!.id,
            title: widget.localPlaylist!.title,
            subtitle: '${widget.localPlaylist!.tracks.length} lagu lokal',
            thumbnailUrl: widget.localPlaylist!.thumbnailUrl ?? '',
            kind: YtmItemKind.playlist,
            tracks: widget.localPlaylist!.tracks,
          );
          _loading = false;
        });
        return;
      }
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final playback = ref.watch(playbackProvider);
    final offline = ref.watch(effectiveOfflineProvider);

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientMeshBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Kembali',
                        icon: const Icon(Icons.arrow_back_ios_new_rounded),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          _detail?.title ?? widget.titleHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const AetheriaLoadingState(
                          message: 'Memuat daftar lagu...',
                        )
                      : _error != null
                          ? AetheriaErrorState(
                              title: 'Koleksi tidak dapat dimuat',
                              detail: _error!,
                              onRetry: _load,
                            )
                          : _buildContent(
                              context,
                              _detail!,
                              playback.currentTrack?.id,
                              offline,
                            ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    YtmCollectionDetail detail,
    String? playingId,
    bool offline,
  ) {
    final theme = Theme.of(context);
    final tracks = detail.tracks;

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AetheriaArtworkImage(
                url: detail.thumbnailUrl.isNotEmpty
                    ? detail.thumbnailUrl
                    : widget.thumbnailHint,
                size: 132,
                borderRadius: 18,
                fallbackTitle: detail.title,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(detail.title, style: theme.textTheme.headlineMedium),
                    if (detail.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(detail.subtitle, style: theme.textTheme.bodySmall),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: tracks.isEmpty
                              ? null
                              : () => ref.read(audioEngineProvider).playTrack(
                                    tracks.first,
                                    queue: tracks,
                                  ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Putar'),
                        ),
                        OutlinedButton.icon(
                          onPressed: tracks.isEmpty
                              ? null
                              : () {
                                  final shuffled = List<Track>.from(tracks)
                                    ..shuffle();
                                  ref.read(audioEngineProvider).playTrack(
                                        shuffled.first,
                                        queue: shuffled,
                                      );
                                },
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: const Text('Acak'),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Unduh seluruh daftar offline',
                          icon: const Icon(Icons.download_for_offline_outlined),
                          onPressed: tracks.isEmpty
                              ? null
                              : () async {
                                  final pl = AetheriaPlaylist(
                                    id: detail.playlistId ?? detail.id,
                                    title: detail.title,
                                    thumbnailUrl: detail.thumbnailUrl,
                                    keepOffline: true,
                                    trackCount: tracks.length,
                                    updatedAt:
                                        DateTime.now().millisecondsSinceEpoch,
                                    tracks: tracks,
                                  );
                                  await ref
                                      .read(downloadManagerProvider)
                                      .enqueuePlaylist(pl);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Mengunduh ${tracks.length} lagu untuk offline',
                                        ),
                                      ),
                                    );
                                  }
                                },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (tracks.isEmpty)
          const AetheriaEmptyState(
            icon: Icons.music_off_rounded,
            title: 'Tidak Ada Lagu',
            description: 'Koleksi ini belum memiliki daftar putar lagu.',
          )
        else
          ...tracks.map((t) => TrackTile(
                track: t,
                isPlayingTrack: t.id == playingId,
                dimmedIfOffline: offline,
                onPlay: () => ref
                    .read(audioEngineProvider)
                    .playTrack(t, queue: tracks),
              )),
      ],
    );
  }
}
