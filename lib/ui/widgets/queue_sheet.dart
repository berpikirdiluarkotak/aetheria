import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/app_providers.dart';
import 'spring_pressable.dart';
import 'state_views.dart';

class QueueSheet extends ConsumerWidget {
  const QueueSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const QueueSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (context, scrollCtrl) {
          return QueuePanelContent(scrollController: scrollCtrl);
        },
      ),
    );
  }
}

class QueuePanelContent extends ConsumerWidget {
  final ScrollController? scrollController;

  const QueuePanelContent({super.key, this.scrollController});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackProvider);
    final engine = ref.read(audioEngineProvider);
    final theme = Theme.of(context);

    if (playback.queue.isEmpty) {
      return const AetheriaEmptyState(
        icon: Icons.queue_music_rounded,
        title: 'Antrean Kosong',
        description:
            'Putar lagu dari Beranda, Pencarian, atau Pustaka untuk mengisi daftar putar berikutnya.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Berikutnya (Up Next)', style: theme.textTheme.titleLarge),
                    Text(
                      '${playback.queue.length} lagu dalam antrean',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Acak antrean',
                onPressed: engine.toggleShuffle,
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: playback.shuffleEnabled
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            scrollController: scrollController,
            itemCount: playback.queue.length,
            onReorderItem: engine.reorderQueue,
            itemBuilder: (context, index) {
              final track = playback.queue[index];
              final isCurrent = index == playback.currentIndex;
              return ListTile(
                key: ValueKey('queue_${track.id}_$index'),
                leading: AetheriaArtworkImage(
                  url: track.thumbnailUrl,
                  localPath: track.localThumbnailPath,
                  size: 44,
                  borderRadius: 8,
                  fallbackTitle: track.title,
                ),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: isCurrent
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurface,
                  ),
                ),
                subtitle: Text(
                  track.artistDisplay,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isCurrent)
                      IconButton(
                        tooltip: 'Hapus dari antrean',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => engine.removeFromQueue(index),
                      ),
                    const Icon(Icons.drag_handle_rounded),
                  ],
                ),
                onTap: () => engine.skipToQueueIndex(index),
              );
            },
          ),
        ),
      ],
    );
  }
}
