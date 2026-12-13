import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/track.dart';
import '../../core/models/ytm_models.dart';
import '../../core/utils/time_formatter.dart';
import '../../providers/app_providers.dart';
import '../widgets/apple_scroll_behavior.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/spring_pressable.dart';
import '../widgets/state_views.dart';
import 'detail_screen.dart';

class HomeScreen extends ConsumerWidget {
  final double bottomContentPadding;

  const HomeScreen({super.key, this.bottomContentPadding = 160});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homeAsync = ref.watch(homeFeedProvider);
    final libAsync = ref.watch(libraryDataProvider);
    final downloadedTracks = libAsync.asData?.value.downloadedTracks ?? const <Track>[];
    final selectedMood =
        ref.watch(homeFeedProvider.notifier).selectedMoodTitle;
    final offline = ref.watch(effectiveOfflineProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;

    return RefreshIndicator(
      onRefresh: () => ref.read(homeFeedProvider.notifier).refresh(),
      child: SmoothScrollBuilder(
        builder: (context, scrollCtrl) => CustomScrollView(
          controller: scrollCtrl,
          slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (offline)
                    OfflineModeBanner(
                      onOpenDownloads: () => ref
                          .read(navigationProvider.notifier)
                          .selectTab(AppNavDestination.library),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                TimeFormatter.timeGreeting(),
                                style: theme.textTheme.displaySmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Kurasi audio & video siap putar',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (homeAsync.hasValue &&
                            homeAsync.value!.shelves.isNotEmpty) ...[
                          SpringPressable(
                            semanticLabel: 'Acak Andalan Kamu',
                            focusRadius: BorderRadius.circular(14),
                            onPressed: () {
                              final shelves = homeAsync.value!.shelves;
                              final playable = shelves
                                  .expand((s) => s.items)
                                  .where((i) => i.isPlayable)
                                  .map((i) => i.toTrack())
                                  .toList()
                                ..shuffle();
                              if (playable.isNotEmpty) {
                                ref.read(audioEngineProvider).playTrack(
                                      playable.first,
                                      queue: playable,
                                    );
                              }
                            },
                            child: LiquidGlassSurface(
                              borderRadius: 14,
                              blurSigma: 18,
                              isElevated: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.shuffle_rounded,
                                    size: 18,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  if (width >= 520) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      'Acak',
                                      style: theme.textTheme.labelMedium,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        SpringPressable(
                          semanticLabel: 'Jelajah Tangga Lagu & Rilis Baru',
                          focusRadius: BorderRadius.circular(14),
                          onPressed: () => ref
                              .read(navigationProvider.notifier)
                              .selectTab(AppNavDestination.explore),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: LiquidGlassSurface(
                              borderRadius: 14,
                              blurSigma: 18,
                              isElevated: false,
                              child: Icon(
                                Icons.explore_outlined,
                                size: 20,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          homeAsync.when(
            loading: () => downloadedTracks.isNotEmpty
                ? SliverList.list(
                    children: [
                      _OfflineInstantStrip(
                        tracks: downloadedTracks,
                        viewportWidth: width,
                        isSyncingRemote: !offline,
                        onTapTrack: (track) => ref
                            .read(audioEngineProvider)
                            .playTrack(
                              track,
                              queue: downloadedTracks,
                              populateRadioIfSingle: false,
                            ),
                      ),
                      SizedBox(height: bottomContentPadding),
                    ],
                  )
                : const SliverFillRemaining(
                    child: AetheriaLoadingState(
                      message: 'Menyinkronkan beranda YouTube Music...',
                    ),
                  ),
            error: (err, _) => downloadedTracks.isNotEmpty
                ? SliverList.list(
                    children: [
                      _OfflineInstantStrip(
                        tracks: downloadedTracks,
                        viewportWidth: width,
                        isSyncingRemote: false,
                        onTapTrack: (track) => ref
                            .read(audioEngineProvider)
                            .playTrack(
                              track,
                              queue: downloadedTracks,
                              populateRadioIfSingle: false,
                            ),
                      ),
                      SizedBox(height: bottomContentPadding),
                    ],
                  )
                : SliverFillRemaining(
                    child: AetheriaErrorState(
                      title: 'Beranda belum dapat dimuat',
                      detail: err.toString(),
                      onRetry: () => ref.read(homeFeedProvider.notifier).refresh(),
                    ),
                  ),
            data: (feed) {
              if (feed.shelves.isEmpty) {
                return SliverFillRemaining(
                  child: AetheriaEmptyState(
                    icon: Icons.music_note_rounded,
                    title: offline
                        ? 'Belum Ada Musik Offline'
                        : 'Katalog Masih Kosong',
                    description: offline
                        ? 'Unduh lagu saat online agar tetap muncul dan bisa diputar tanpa internet.'
                        : 'Cari lagu favorit Anda atau hubungkan akun YouTube Music.',
                    actionLabel: 'Buka Pencarian',
                    onAction: () => ref
                        .read(navigationProvider.notifier)
                        .selectTab(AppNavDestination.search),
                  ),
                );
              }

              final spotlightItem = feed.shelves
                  .expand((s) => s.items)
                  .cast<YtmItem?>()
                  .firstWhere((i) => i != null && i.isPlayable, orElse: () => null);
              final spotlightSiblings = spotlightItem != null
                  ? feed.shelves
                      .firstWhere((s) => s.items.contains(spotlightItem))
                      .items
                  : const <YtmItem>[];

              return SliverList.list(
                children: [
                  if (!offline &&
                      downloadedTracks.isNotEmpty &&
                      !feed.shelves.any((s) => s.title == 'Andalan Offline'))
                    _OfflineInstantStrip(
                      tracks: downloadedTracks,
                      viewportWidth: width,
                      isSyncingRemote: false,
                      onTapTrack: (track) => ref
                          .read(audioEngineProvider)
                          .playTrack(
                            track,
                            queue: downloadedTracks,
                            populateRadioIfSingle: false,
                          ),
                    ),
                  if (feed.moods.isNotEmpty)
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: feed.moods.length,
                        separatorBuilder: (c, i) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          final chip = feed.moods[idx];
                          final active =
                              selectedMood == chip.title || chip.isSelected;
                          return SpringPressable(
                            semanticLabel: 'Suasana ${chip.title}',
                            focusRadius: BorderRadius.circular(14),
                            onPressed: () => ref
                                .read(homeFeedProvider.notifier)
                                .selectMood(chip),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                color: active
                                    ? theme.colorScheme.primary
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.05)),
                                border: Border.all(
                                  color: active
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.outlineVariant
                                          .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                chip.title,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? Colors.white
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 16),

                  // Editorial Asymmetric Spotlight Card (Signature Aetheria Hierarchy)
                  if (spotlightItem != null)
                    _HomeSpotlightBanner(
                      item: spotlightItem,
                      onPlay: () => _handleItemTap(
                        context,
                        ref,
                        spotlightItem,
                        spotlightSiblings,
                      ),
                      onDownload: () {
                        final track = spotlightItem.toTrack();
                        ref.read(downloadManagerProvider).enqueueTrack(track);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Mengunduh "${track.title}"...'),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                    ),

                  // Shelves: Quick-Listen Strip Cards & Editorial Carousels
                  ...feed.shelves.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final shelf = entry.value;
                    if (idx == 0 || shelf.isQuickPicks) {
                      return _QuickListenStripSection(
                        shelf: shelf,
                        viewportWidth: width,
                        onTapItem: (item) =>
                            _handleItemTap(context, ref, item, shelf.items),
                      );
                    }
                    return _EditorialShelfSection(
                      shelf: shelf,
                      onTapItem: (item) =>
                          _handleItemTap(context, ref, item, shelf.items),
                    );
                  }),
                  SizedBox(height: bottomContentPadding),
                ],
              );
            },
          ),
        ],
      ),
      ),
    );
  }

  void _handleItemTap(
    BuildContext context,
    WidgetRef ref,
    YtmItem item,
    List<YtmItem> siblingItems,
  ) {
    if (item.isPlayable) {
      final queue = siblingItems
          .where((i) => i.isPlayable)
          .map((i) => i.toTrack())
          .toList();
      ref.read(audioEngineProvider).playTrack(
            item.toTrack(),
            queue: queue,
            populateRadioIfSingle: queue.length <= 1,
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

class _OfflineInstantStrip extends StatelessWidget {
  final List<Track> tracks;
  final double viewportWidth;
  final bool isSyncingRemote;
  final ValueChanged<Track> onTapTrack;

  const _OfflineInstantStrip({
    required this.tracks,
    required this.viewportWidth,
    required this.isSyncingRemote,
    required this.onTapTrack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardWidth = viewportWidth >= 700 ? 228.0 : 196.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Icon(
                  Icons.offline_pin_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Putar Instan Offline (${tracks.length})',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (isSyncingRemote) ...[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Sinkronisasi...',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            child: SmoothScrollBuilder(
              builder: (context, stripCtrl) => ListView.separated(
                controller: stripCtrl,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
              itemCount: tracks.length,
              separatorBuilder: (c, i) => const SizedBox(width: 10),
              itemBuilder: (context, idx) {
                final t = tracks[idx];
                return SizedBox(
                  width: cardWidth,
                  child: SpringPressable(
                    semanticLabel: 'Putar instan ${t.title}',
                    focusRadius: BorderRadius.circular(16),
                    onPressed: () => onTapTrack(t),
                    child: LiquidGlassSurface(
                      borderRadius: 16,
                      blurSigma: 18,
                      isElevated: false,
                      enableBlur: false,
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          AetheriaArtworkImage(
                            url: t.thumbnailUrl,
                            localPath: t.localThumbnailPath,
                            size: 56,
                            borderRadius: 12,
                            fallbackTitle: t.title,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  t.artistDisplay,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.68)
                                        : Colors.black.withValues(alpha: 0.62),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeSpotlightBanner extends StatelessWidget {
  final YtmItem item;
  final VoidCallback onPlay;
  final VoidCallback onDownload;

  const _HomeSpotlightBanner({
    required this.item,
    required this.onPlay,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 680;
    final artSize = wide ? 112.0 : 84.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: LiquidGlassSurface(
        borderRadius: 22,
        blurSigma: 24,
        enableBlur: false,
        padding: EdgeInsets.all(wide ? 18 : 14),
        child: Row(
          children: [
            AetheriaArtworkImage(
              url: item.thumbnailUrl,
              size: artSize,
              borderRadius: 16,
              fallbackTitle: item.title,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sorotan Pilihan',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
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
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.icon(
                        onPressed: onPlay,
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Putar'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onDownload,
                        icon: const Icon(Icons.download_outlined, size: 17),
                        label: const Text('Unduh'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickListenStripSection extends ConsumerWidget {
  final YtmShelf shelf;
  final double viewportWidth;
  final ValueChanged<YtmItem> onTapItem;

  const _QuickListenStripSection({
    required this.shelf,
    required this.viewportWidth,
    required this.onTapItem,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final currentTrackId =
        ref.watch(playbackProvider.select((p) => p.currentTrack?.id));
    final queue = ref.watch(downloadQueueProvider).asData?.value ?? const [];
    final offlineTrackIds = ref
            .watch(libraryDataProvider.select((v) => v.asData?.value.downloadedTracks))
            ?.map((t) => t.id)
            .toSet() ??
        const <String>{};
    final cols = viewportWidth >= 1060 ? 3 : (viewportWidth >= 660 ? 2 : 1);
    final displayItems = shelf.items.take(cols == 1 ? 6 : cols * 4).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 22),
      child: RepaintBoundary(
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  shelf.title == 'Rekomendasi' ? 'Andalan kamu' : shelf.title,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(
                '${displayItems.length} item',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Direct Column-of-Rows avoids nested ShrinkWrap GridView layout passes
          ...List.generate((displayItems.length / cols).ceil(), (rowIdx) {
            return Padding(
              padding: EdgeInsets.only(bottom: rowIdx + 1 < (displayItems.length / cols).ceil() ? 10 : 0),
              child: Row(
                children: List.generate(cols, (colIdx) {
                  final idx = rowIdx * cols + colIdx;
                  if (idx >= displayItems.length) {
                    return const Expanded(child: SizedBox(height: 70));
                  }
                  final item = displayItems[idx];
                  final isPlaying =
                      item.isPlayable && currentTrackId == item.videoId;
                  final activeTask = item.videoId != null
                      ? queue.where((q) => q.trackId == item.videoId).firstOrNull
                      : null;
                  final isOffline = item.videoId != null &&
                      offlineTrackIds.contains(item.videoId);

                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: colIdx > 0 ? 12 : 0),
                      child: SizedBox(
                        height: 70,
                        child: SpringPressable(
                          semanticLabel: item.title,
                          focusRadius: BorderRadius.circular(16),
                          onPressed: () => onTapItem(item),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              color: isPlaying
                                  ? theme.colorScheme.primary
                                      .withValues(alpha: 0.16)
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.white.withValues(alpha: 0.56)),
                              border: Border.all(
                                color: isPlaying
                                    ? theme.colorScheme.primary
                                        .withValues(alpha: 0.50)
                                    : Colors.white.withValues(
                                        alpha: isDark ? 0.16 : 0.72,
                                      ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  AetheriaArtworkImage(
                                    url: item.thumbnailUrl,
                                    size: 50,
                                    borderRadius: 11,
                                    fallbackTitle: item.title,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyLarge
                                              ?.copyWith(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: isPlaying
                                                ? theme.colorScheme.primary
                                                : theme.colorScheme.onSurface,
                                          ),
                                        ),
                                        if (item.subtitle.isNotEmpty)
                                          Text(
                                            item.subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall,
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (item.isPlayable)
                                    if (activeTask != null &&
                                        activeTask.state ==
                                            DownloadState.downloading)
                                      const Padding(
                                        padding:
                                            EdgeInsets.symmetric(horizontal: 8),
                                        child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      )
                                    else
                                      IconButton(
                                        tooltip: isOffline
                                            ? 'Simpan file'
                                            : 'Unduh lagu',
                                        icon: Icon(
                                          isOffline
                                              ? Icons.offline_pin_rounded
                                              : Icons.download_outlined,
                                          size: 18,
                                          color: isOffline
                                              ? theme.colorScheme.primary
                                              : theme
                                                  .colorScheme.onSurfaceVariant,
                                        ),
                                        onPressed: () {
                                          final t = item.toTrack();
                                          ref
                                              .read(downloadManagerProvider)
                                              .enqueueTrack(t);
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Mengunduh "${t.title}"...',
                                              ),
                                              duration:
                                                  const Duration(seconds: 2),
                                            ),
                                          );
                                        },
                                      ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            );
          }),
        ],
      ),
      ),
    );
  }
}

class _EditorialShelfSection extends StatelessWidget {
  final YtmShelf shelf;
  final ValueChanged<YtmItem> onTapItem;

  const _EditorialShelfSection({
    required this.shelf,
    required this.onTapItem,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (shelf.strapline != null)
                  Text(
                    shelf.strapline!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                Text(shelf.title, style: theme.textTheme.titleLarge),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 222,
            child: SmoothScrollBuilder(
              builder: (context, shelfCtrl) => ListView.separated(
                controller: shelfCtrl,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
              itemCount: shelf.items.length,
              separatorBuilder: (c, i) => const SizedBox(width: 14),
              itemBuilder: (context, idx) {
                final item = shelf.items[idx];
                return RepaintBoundary(
                  child: SizedBox(
                    width: 162,
                  child: SpringPressable(
                    semanticLabel: '${item.title} ${item.subtitle}',
                    focusRadius: BorderRadius.circular(18),
                    onPressed: () => onTapItem(item),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? [
                                  Colors.white.withValues(alpha: 0.12),
                                  const Color(0xFF1D1C28).withValues(alpha: 0.56),
                                  Colors.white.withValues(alpha: 0.04),
                                ]
                              : [
                                  Colors.white.withValues(alpha: 0.82),
                                  Colors.white.withValues(alpha: 0.54),
                                  Colors.white.withValues(alpha: 0.64),
                                ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: isDark ? 0.18 : 0.78),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              AetheriaArtworkImage(
                                url: item.thumbnailUrl,
                                size: 142,
                                borderRadius:
                                    item.kind == YtmItemKind.artist ? 71 : 12,
                                fallbackTitle: item.title,
                              ),
                              if (item.isPlayable)
                                Positioned(
                                  right: 6,
                                  bottom: 6,
                                  child: Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black.withValues(alpha: 0.65),
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge
                                ?.copyWith(fontSize: 13.5),
                          ),
                          if (item.subtitle.isNotEmpty)
                            Text(
                              item.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    ),
                  ),
                ),
                );
              },
            ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
