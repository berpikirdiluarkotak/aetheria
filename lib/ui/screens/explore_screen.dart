import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/app_providers.dart';
import '../widgets/apple_scroll_behavior.dart';
import '../widgets/spring_pressable.dart';
import '../widgets/state_views.dart';
import 'detail_screen.dart';

class ExploreScreen extends ConsumerWidget {
  final double bottomContentPadding;

  const ExploreScreen({super.key, this.bottomContentPadding = 160});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exploreAsync = ref.watch(exploreFeedProvider);
    final offline = ref.watch(effectiveOfflineProvider);
    final theme = Theme.of(context);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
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
                    child: Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                  ),
                ),
                const SizedBox(width: 4),
                Text('Jelajah', style: theme.textTheme.displaySmall),
              ],
            ),
          ),
          Expanded(
            child: offline
                ? AetheriaEmptyState(
                    icon: Icons.wifi_off_rounded,
                    title: 'Jelajah Memerlukan Internet',
                    description:
                        'Anda sedang dalam Offline Mode. Buka Pustaka untuk memutar musik yang telah diunduh.',
                    actionLabel: 'Buka Pustaka',
                    onAction: () => ref
                        .read(navigationProvider.notifier)
                        .selectTab(AppNavDestination.library),
                  )
                : exploreAsync.when(
                    loading: () => const AetheriaLoadingState(
                      message: 'Memuat tangga lagu dan rilis baru...',
                    ),
                    error: (e, _) => AetheriaErrorState(
                      title: 'Gagal memuat Jelajah',
                      detail: e.toString(),
                      onRetry: () => ref.invalidate(exploreFeedProvider),
                    ),
                    data: (feed) {
                      if (feed.shelves.isEmpty) {
                        return const AetheriaEmptyState(
                          icon: Icons.explore_off_rounded,
                          title: 'Belum Ada Konten Jelajah',
                          description: 'Coba muat ulang beberapa saat lagi.',
                        );
                      }
                      return SmoothScrollBuilder(
                        builder: (context, expCtrl) => ListView.builder(
                          controller: expCtrl,
                          padding: EdgeInsets.only(bottom: bottomContentPadding),
                        itemCount: feed.shelves.length,
                        itemBuilder: (context, idx) {
                          final shelf = feed.shelves[idx];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  child: Text(
                                    shelf.title,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 200,
                                  child: SmoothScrollBuilder(
                                    builder: (context, rowCtrl) =>
                                        ListView.separated(
                                      controller: rowCtrl,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                    scrollDirection: Axis.horizontal,
                                    itemCount: shelf.items.length,
                                    separatorBuilder: (c, i) =>
                                        const SizedBox(width: 14),
                                    itemBuilder: (context, i) {
                                      final item = shelf.items[i];
                                      return SizedBox(
                                        width: 144,
                                        child: SpringPressable(
                                          semanticLabel: item.title,
                                          onPressed: () {
                                            if (item.isPlayable) {
                                              ref
                                                  .read(audioEngineProvider)
                                                  .playTrack(item.toTrack());
                                            } else if (item.browseId != null) {
                                              Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      CollectionDetailScreen(
                                                    browseId: item.browseId!,
                                                    titleHint: item.title,
                                                    thumbnailHint:
                                                        item.thumbnailUrl,
                                                  ),
                                                ),
                                              );
                                            }
                                          },
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              AetheriaArtworkImage(
                                                url: item.thumbnailUrl,
                                                size: 144,
                                                borderRadius: 14,
                                                fallbackTitle: item.title,
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                item.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.bodyLarge
                                                    ?.copyWith(fontSize: 14),
                                              ),
                                              if (item.subtitle.isNotEmpty)
                                                Text(
                                                  item.subtitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      theme.textTheme.bodySmall,
                                                ),
                                            ],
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
                        },
                      ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
