import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import '../../core/models/ytm_models.dart';
import '../../providers/app_providers.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/spring_pressable.dart';
import '../widgets/state_views.dart';
import '../widgets/track_tile.dart';
import 'detail_screen.dart';

/// Universal Search screen matching Reference Screenshot 3 & PRD 3.2.4.
class SearchScreen extends ConsumerStatefulWidget {
  final double bottomContentPadding;

  const SearchScreen({super.key, this.bottomContentPadding = 120});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  static const _filters = <({String label, YtmItemKind? kind, bool offline})>[
    (label: 'Semua', kind: null, offline: false),
    (label: 'Lagu', kind: YtmItemKind.song, offline: false),
    (label: 'Video', kind: YtmItemKind.video, offline: false),
    (label: 'Album', kind: YtmItemKind.album, offline: false),
    (label: 'Artis', kind: YtmItemKind.artist, offline: false),
    (label: 'Playlist', kind: YtmItemKind.playlist, offline: false),
    (label: 'Offline', kind: null, offline: true),
  ];

  @override
  void initState() {
    super.initState();
    final currentQuery = ref.read(searchProvider).query;
    if (currentQuery.isNotEmpty) {
      _controller.text = currentQuery;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(searchProvider);
    final notifier = ref.read(searchProvider.notifier);
    final playback = ref.watch(playbackProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Stack(
      children: [
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Floating Liquid Glass Search Bar (Screenshot 3)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: LiquidGlassSurface(
                  borderRadius: 28,
                  blurSigma: 26,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      SpringPressable(
                        semanticLabel: 'Kembali ke Beranda',
                        onPressed: () => ref
                            .read(navigationProvider.notifier)
                            .selectTab(AppNavDestination.home),
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(Icons.chevron_left_rounded, size: 28),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          textInputAction: TextInputAction.search,
                          style: theme.textTheme.bodyLarge,
                          decoration: InputDecoration(
                            hintText: 'Cari lagu, artis, album, playlist...',
                            hintStyle: theme.textTheme.bodyMedium,
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          onChanged: notifier.updateQuery,
                          onSubmitted: (val) => notifier.executeSearch(val),
                        ),
                      ),
                      if (_controller.text.isNotEmpty)
                        SpringPressable(
                          semanticLabel: 'Bersihkan pencarian',
                          onPressed: () {
                            _controller.clear();
                            notifier.clear();
                          },
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(Icons.close_rounded, size: 20),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Filter Chips (Semua, Lagu, Video, Album, Artis, Playlist, Offline)
              SizedBox(
                height: 44,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: _filters.length,
                  separatorBuilder: (c, i) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final f = _filters[idx];
                    final selected = f.offline
                        ? searchState.offlineScope
                        : (!searchState.offlineScope &&
                            searchState.filter == f.kind);
                    return SpringPressable(
                      semanticLabel: 'Filter ${f.label}',
                      focusRadius: BorderRadius.circular(22),
                      onPressed: () => notifier.setFilter(
                        kind: f.kind,
                        offlineScope: f.offline,
                      ),
                      child: selected
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(22),
                                color: isDark
                                    ? Colors.white
                                    : DesignTokens.lightTextPrimary,
                              ),
                              child: Text(
                                f.label,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? DesignTokens.lightTextPrimary
                                      : Colors.white,
                                ),
                              ),
                            )
                          : LiquidGlassSurface(
                              borderRadius: 22,
                              blurSigma: 16,
                              isElevated: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              child: Text(
                                f.label,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),

              // Results / Suggestions / Empty / Loading / Error Body
              Expanded(
                child: _buildBody(context, searchState, notifier, playback.currentTrack?.id),
              ),
            ],
          ),
        ),

        // Floating Mic pill matching Screenshot 3 right edge
        Positioned(
          right: 16,
          bottom: widget.bottomContentPadding,
          child: SpringPressable(
            semanticLabel: 'Fokus input pencarian',
            onPressed: () => _focusNode.requestFocus(),
            child: SizedBox(
              width: 48,
              height: 48,
              child: LiquidGlassSurface(
                borderRadius: 24,
                blurSigma: 24,
                child: Icon(
                  Icons.mic_none_rounded,
                  size: 22,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    SearchState state,
    SearchNotifier notifier,
    String? playingTrackId,
  ) {
    final theme = Theme.of(context);

    if (state.isLoading) {
      return const AetheriaLoadingState(
        message: 'Mencari di YouTube Music...',
      );
    }

    if (state.error != null) {
      return AetheriaErrorState(
        title: 'Pencarian Gagal',
        detail: state.error!,
        onRetry: () => notifier.executeSearch(),
      );
    }

    // Auto-complete suggestions while typing
    if (state.suggestions.isNotEmpty && state.remoteResults == null) {
      return ListView(
        padding: EdgeInsets.only(bottom: widget.bottomContentPadding),
        children: [
          ...state.suggestions.map((sug) => ListTile(
                leading: const Icon(Icons.search_rounded),
                title: Text(sug),
                trailing: const Icon(Icons.north_west_rounded, size: 18),
                onTap: () {
                  _controller.text = sug;
                  notifier.executeSearch(sug);
                },
              )),
          if (state.localResults.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
              child: Text('Dari Pustaka Lokal', style: theme.textTheme.titleMedium),
            ),
            ...state.localResults.map((t) => TrackTile(
                  track: t,
                  isPlayingTrack: t.id == playingTrackId,
                  onPlay: () => ref.read(audioEngineProvider).playTrack(t),
                )),
          ],
        ],
      );
    }

    if (state.offlineScope) {
      if (state.localResults.isEmpty) {
        return const AetheriaEmptyState(
          icon: Icons.offline_pin_outlined,
          title: 'Tidak Ada Lagu Offline Cocok',
          description: 'Ketik judul lagu atau artis yang sudah Anda unduh.',
        );
      }
      return ListView.builder(
        padding: EdgeInsets.only(bottom: widget.bottomContentPadding),
        itemCount: state.localResults.length,
        itemBuilder: (ctx, i) {
          final t = state.localResults[i];
          return TrackTile(
            track: t,
            isPlayingTrack: t.id == playingTrackId,
            onPlay: () => ref
                .read(audioEngineProvider)
                .playTrack(t, queue: state.localResults),
          );
        },
      );
    }

    final remote = state.remoteResults;
    if (remote == null && state.localResults.isEmpty) {
      return const AetheriaEmptyState(
        icon: Icons.search_rounded,
        title: 'Temukan Musik Favorit',
        description:
            'Cari jutaan lagu, remix, live session, album, dan playlist langsung dari YouTube Music.',
      );
    }

    return ListView(
      padding: EdgeInsets.only(bottom: widget.bottomContentPadding),
      children: [
        if (remote?.topResult != null)
          _SearchRowItem(
            item: remote!.topResult!,
            onTap: () => _openItem(context, remote.topResult!, const []),
          ),
        if (state.localResults.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
            child: Text('Di Pustaka Lokal', style: theme.textTheme.titleLarge),
          ),
          ...state.localResults.take(5).map((t) => TrackTile(
                track: t,
                isPlayingTrack: t.id == playingTrackId,
                onPlay: () => ref.read(audioEngineProvider).playTrack(t),
              )),
        ],
        if (remote != null)
          ...remote.sections.map((section) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: Text(section.title, style: theme.textTheme.titleLarge),
                ),
                ...section.items.map(
                  (item) => _SearchRowItem(
                    item: item,
                    onTap: () => _openItem(context, item, section.items),
                  ),
                ),
              ],
            );
          }),
      ],
    );
  }

  void _openItem(
    BuildContext context,
    YtmItem item,
    List<YtmItem> siblings,
  ) {
    if (item.isPlayable) {
      final queue = siblings
          .where((i) => i.isPlayable)
          .map((i) => i.toTrack())
          .toList();
      ref.read(audioEngineProvider).playTrack(
            item.toTrack(),
            queue: queue.isNotEmpty ? queue : null,
          );
    } else if (item.browseId != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CollectionDetailScreen(
            browseId: item.browseId!,
            titleHint: item.title,
            thumbnailHint: item.thumbnailUrl,
          ),
        ),
      );
    }
  }
}

class _SearchRowItem extends ConsumerWidget {
  final YtmItem item;
  final VoidCallback onTap;

  const _SearchRowItem({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (item.isPlayable) {
      return TrackTile(
        track: item.toTrack(),
        onPlay: onTap,
      );
    }
    return SpringPressable(
      semanticLabel: item.title,
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            AetheriaArtworkImage(
              url: item.thumbnailUrl,
              size: 52,
              borderRadius: item.kind == YtmItemKind.artist ? 26 : 10,
              fallbackTitle: item.title,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  if (item.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
