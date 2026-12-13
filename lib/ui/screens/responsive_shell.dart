import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/models/track.dart';
import '../../core/utils/platform_capabilities.dart';
import '../../core/utils/time_formatter.dart';
import '../../data/services/audio_engine.dart';
import '../../providers/app_providers.dart';
import '../theme/liquid_glass_controller.dart';
import '../widgets/ambient_mesh_background.dart';
import '../widgets/eq_bottom_sheet.dart';
import '../widgets/floating_mini_player.dart';
import '../widgets/floating_nav_pill.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/spring_pressable.dart';
import 'detail_screen.dart';
import 'explore_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'lyrics_screen.dart';
import 'now_playing_screen.dart';
import 'search_screen.dart';
import 'you_settings_screen.dart';

class ResponsiveAppShell extends ConsumerWidget {
  const ResponsiveAppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navigationProvider);
    final navNotifier = ref.read(navigationProvider.notifier);
    final palette = ref.watch(playbackProvider.select((p) => p.currentTrack?.palette));
    final hasTrack = ref.watch(playbackProvider.select((p) => p.currentTrack != null));
    final glassCtrl = ref.watch(liquidGlassControllerProvider);
    final size = MediaQuery.sizeOf(context);

    // Always-on-Top Desktop Mini-Player Pop-out Window
    if (PlatformCapabilities.isDesktop &&
        (nav.isDesktopMiniPlayer || size.width < 420 && size.height < 260)) {
      return _DesktopMiniPopoutWindow(
        onRestoreFull: () async {
          await ref.read(desktopIntegrationProvider).toggleMiniPlayerWindow();
          navNotifier.setDesktopMiniPlayer(false);
        },
      );
    }

    final isPhone = size.width < AppConstants.phoneMaxWidth;
    final isTablet = size.width >= AppConstants.phoneMaxWidth &&
        size.width <= AppConstants.tabletMaxWidth;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (nav.lyricsOverlayOpen) {
            navNotifier.toggleLyricsOverlay();
          } else if (nav.nowPlayingOpen) {
            navNotifier.closeNowPlaying();
          }
        },
      },
      child: Listener(
        onPointerHover: (ev) => glassCtrl.updatePointerLight(ev.position, size),
        onPointerMove: (ev) => glassCtrl.updatePointerLight(ev.position, size),
        child: Scaffold(
          body: Stack(
            children: [
              // Dynamic background adapting subtly to current track palette
              Positioned.fill(
                child: AmbientMeshBackground(
                  palette: palette,
                  audioEnergy: 0.0,
                  isNowPlaying: false,
                ),
              ),

              if (isPhone)
                _PhoneShellLayout(nav: nav, hasTrack: hasTrack)
              else if (isTablet)
                _TabletShellLayout(nav: nav, hasTrack: hasTrack)
              else
                _DesktopShellLayout(nav: nav),

              // Animated Full-Screen Now Playing Overlay (Phone & Tablet Split-View)
              if (nav.nowPlayingOpen)
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 1.0, end: 0.0),
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    builder: (context, slide, child) {
                      return FractionalTranslation(
                        translation: Offset(0, slide),
                        child: child,
                      );
                    },
                    child: NowPlayingScreen(
                      splitTabletLayout: isTablet || size.width >= 900,
                      onClose: navNotifier.closeNowPlaying,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget buildDestinationPage(
    AppNavDestination tab, {
    required double bottomPadding,
  }) {
    return RepaintBoundary(
      child: switch (tab) {
        AppNavDestination.home => HomeScreen(bottomContentPadding: bottomPadding),
        AppNavDestination.explore =>
          ExploreScreen(bottomContentPadding: bottomPadding),
        AppNavDestination.search =>
          SearchScreen(bottomContentPadding: bottomPadding),
        AppNavDestination.library =>
          LibraryScreen(bottomContentPadding: bottomPadding),
        AppNavDestination.you =>
          YouSettingsScreen(bottomContentPadding: bottomPadding),
      },
    );
  }
}

// ==================== PHONE LAYOUT (<600dp) ====================

class _PhoneShellLayout extends ConsumerWidget {
  final NavigationState nav;
  final bool hasTrack;

  const _PhoneShellLayout({required this.nav, required this.hasTrack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navNotifier = ref.read(navigationProvider.notifier);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final isSearch = nav.tab == AppNavDestination.search;

    final contentBottomPadding =
        hasTrack ? (isSearch ? 104.0 : 168.0) : (isSearch ? 92.0 : 108.0);

    return Stack(
      children: [
        Positioned.fill(
          child: ResponsiveAppShell.buildDestinationPage(
            nav.tab,
            bottomPadding: contentBottomPadding + bottomInset,
          ),
        ),

        // Floating Mini-Player + Floating Liquid Glass Bottom Bar
        Positioned(
          left: 14,
          right: 14,
          bottom: bottomInset + 10,
          child: isSearch
              // Exact Screenshot 3 bottom bar: Circular Lens Search/Home + Compact Mini-Player
              ? Row(
                  children: [
                    FloatingCircularLensButton(
                      icon: Icons.home_rounded,
                      semanticLabel: 'Kembali ke Beranda',
                      onPressed: () =>
                          navNotifier.selectTab(AppNavDestination.home),
                    ),
                    if (hasTrack) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: FloatingMiniPlayer(
                          compact: true,
                          onExpand: navNotifier.openNowPlaying,
                        ),
                      ),
                    ],
                  ],
                )
              // Exact Screenshot 1 bottom stack: Mini-Player hovering over Morphing Nav Pill
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasTrack) ...[
                      FloatingMiniPlayer(
                        onExpand: navNotifier.openNowPlaying,
                      ),
                      const SizedBox(height: 10),
                    ],
                    FloatingNavPill(
                      currentTab: nav.tab,
                      onSelectTab: navNotifier.selectTab,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ==================== TABLET LAYOUT (600-1024dp) ====================

class _TabletShellLayout extends ConsumerWidget {
  final NavigationState nav;
  final bool hasTrack;

  const _TabletShellLayout({required this.nav, required this.hasTrack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navNotifier = ref.read(navigationProvider.notifier);

    return SafeArea(
      child: Row(
        children: [
          _CollapsibleLiquidSidebar(
            collapsed: nav.sidebarCollapsed,
            currentTab: nav.tab,
            onToggleCollapse: navNotifier.toggleSidebar,
            onSelectTab: navNotifier.selectTab,
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ResponsiveAppShell.buildDestinationPage(
                    nav.tab,
                    bottomPadding: hasTrack ? 110 : 32,
                  ),
                ),
                if (hasTrack)
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 14,
                    child: FloatingMiniPlayer(
                      onExpand: navNotifier.openNowPlaying,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ==================== DESKTOP 3-COLUMN LAYOUT (>1024dp) ====================

class _DesktopShellLayout extends ConsumerWidget {
  final NavigationState nav;

  const _DesktopShellLayout({required this.nav});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navNotifier = ref.read(navigationProvider.notifier);
    final theme = Theme.of(context);

    return Column(
      children: [
        // Frameless Glass Window Top Bar
        _DesktopTitleBar(
          inspectorVisible: nav.inspectorVisible,
          onToggleInspector: navNotifier.toggleInspectorVisible,
          onPopoutMiniPlayer: () async {
            await ref.read(desktopIntegrationProvider).toggleMiniPlayerWindow();
            navNotifier.setDesktopMiniPlayer(true);
          },
        ),
        Expanded(
          child: Row(
            children: [
              // Column 1: Left Collapsible Sidebar (240px)
              _CollapsibleLiquidSidebar(
                collapsed: nav.sidebarCollapsed,
                currentTab: nav.tab,
                showPlaylists: true,
                onToggleCollapse: navNotifier.toggleSidebar,
                onSelectTab: navNotifier.selectTab,
              ),
              // Column 2: Main Fluid Content Area
              Expanded(
                child: ResponsiveAppShell.buildDestinationPage(
                  nav.tab,
                  bottomPadding: 110,
                ),
              ),
              // Column 3: Right Toggleable Inspector Panel (340px)
              if (nav.inspectorVisible)
                Container(
                  width: AppConstants.desktopInspectorWidth,
                  margin: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                  child: LiquidGlassSurface(
                    borderRadius: 24,
                    blurSigma: 24,
                    isElevated: false,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: SegmentedButton<DesktopInspectorMode>(
                            segments: const [
                              ButtonSegment(
                                value: DesktopInspectorMode.lyrics,
                                label: Text('Lirik'),
                              ),
                              ButtonSegment(
                                value: DesktopInspectorMode.queue,
                                label: Text('Antrean'),
                              ),
                              ButtonSegment(
                                value: DesktopInspectorMode.audioEq,
                                label: Text('Audio'),
                              ),
                            ],
                            selected: {nav.desktopInspector},
                            onSelectionChanged: (s) =>
                                navNotifier.setDesktopInspector(s.first),
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: switch (nav.desktopInspector) {
                            DesktopInspectorMode.lyrics =>
                              const LyricsScreen(embedded: true),
                            DesktopInspectorMode.queue =>
                              const QueuePanelContent(),
                            DesktopInspectorMode.audioEq => Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Equalizer & Output',
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 10),
                                    FilledButton.tonalIcon(
                                      onPressed: () =>
                                          AudioEqualizerSheet.show(context),
                                      icon: const Icon(Icons.tune_rounded),
                                      label: const Text('Buka Panel EQ 10-Band'),
                                    ),
                                  ],
                                ),
                              ),
                          },
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Floating Bottom Desktop Control Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: _DesktopBottomControlBar(
            onOpenNowPlaying: navNotifier.openNowPlaying,
            onToggleLyrics: () =>
                navNotifier.setDesktopInspector(DesktopInspectorMode.lyrics),
            onToggleQueue: () =>
                navNotifier.setDesktopInspector(DesktopInspectorMode.queue),
            onPopout: () async {
              await ref.read(desktopIntegrationProvider).toggleMiniPlayerWindow();
              navNotifier.setDesktopMiniPlayer(true);
            },
          ),
        ),
      ],
    );
  }
}

class _CollapsibleLiquidSidebar extends ConsumerWidget {
  final bool collapsed;
  final AppNavDestination currentTab;
  final bool showPlaylists;
  final VoidCallback onToggleCollapse;
  final ValueChanged<AppNavDestination> onSelectTab;

  const _CollapsibleLiquidSidebar({
    required this.collapsed,
    required this.currentTab,
    this.showPlaylists = false,
    required this.onToggleCollapse,
    required this.onSelectTab,
  });

  static const _items = [
    (dest: AppNavDestination.home, label: 'Beranda', icon: Icons.home_rounded),
    (dest: AppNavDestination.explore, label: 'Jelajah', icon: Icons.explore_rounded),
    (dest: AppNavDestination.search, label: 'Cari', icon: Icons.search_rounded),
    (dest: AppNavDestination.library, label: 'Pustaka', icon: Icons.library_music_rounded),
    (dest: AppNavDestination.you, label: 'Kamu', icon: Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final playlists = showPlaylists
        ? (ref.watch(libraryDataProvider).asData?.value.playlists ?? const [])
        : const [];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: collapsed ? 76 : AppConstants.desktopSidebarWidth,
      margin: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: LiquidGlassSurface(
        borderRadius: 24,
        blurSigma: 24,
        isElevated: false,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: collapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.spaceBetween,
              children: [
                if (!collapsed)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  theme.colorScheme.primary,
                                  theme.colorScheme.secondary,
                                ],
                              ),
                            ),
                            child: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              'Aetheria',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: collapsed ? 'Perluas sidebar' : 'Ciutkan sidebar',
                  icon: Icon(
                    collapsed
                        ? Icons.chevron_right_rounded
                        : Icons.chevron_left_rounded,
                  ),
                  onPressed: onToggleCollapse,
                ),
              ],
            ),
            if (!collapsed)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                child: Text(
                  'NAVIGASI',
                  style: theme.textTheme.labelMedium?.copyWith(
                    letterSpacing: 0.8,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  ..._items.map((item) {
                    final selected = currentTab == item.dest;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SpringPressable(
                        semanticLabel: item.label,
                        onPressed: () => onSelectTab(item.dest),
                        child: Container(
                          height: 44,
                          padding: EdgeInsets.symmetric(
                            horizontal: collapsed ? 0 : 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: selected
                                ? theme.colorScheme.primary
                                    .withValues(alpha: isDark ? 0.18 : 0.12)
                                : Colors.transparent,
                          ),
                          child: Row(
                            mainAxisAlignment: collapsed
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              if (!collapsed)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 3,
                                  height: selected ? 18 : 0,
                                  margin: const EdgeInsets.only(right: 8),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(2),
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              Icon(
                                item.icon,
                                size: 20,
                                color: selected
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface,
                              ),
                              if (!collapsed) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  if (!collapsed && showPlaylists && playlists.isNotEmpty) ...[
                    const Divider(height: 22),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        'PLAYLIST',
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                    ...playlists.map(
                      (pl) => ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        leading: AetheriaArtworkImage(
                          url: pl.thumbnailUrl,
                          size: 30,
                          borderRadius: 6,
                          fallbackTitle: pl.title,
                        ),
                        title: Text(
                          pl.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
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
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopTitleBar extends ConsumerWidget {
  final bool inspectorVisible;
  final VoidCallback onToggleInspector;
  final VoidCallback onPopoutMiniPlayer;

  const _DesktopTitleBar({
    required this.inspectorVisible,
    required this.onToggleInspector,
    required this.onPopoutMiniPlayer,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMac = PlatformCapabilities.isMacOS;
    final desktop = ref.read(desktopIntegrationProvider);
    final headerTrack = ref.watch(
      playbackProvider.select((p) => (hasTrack: p.currentTrack != null, badge: p.qualityBadge)),
    );
    final offline = ref.watch(effectiveOfflineProvider);
    final progressSync = ref.watch(progressSyncProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return GestureDetector(
      onPanStart: (_) => desktop.startDragging(),
      child: SizedBox(
        height: 46,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              if (isMac) const SizedBox(width: 68),
              // Quick command / Search trigger in Desktop header
              SpringPressable(
                semanticLabel: 'Cari cepat lagu atau lirik',
                onPressed: () => ref
                    .read(navigationProvider.notifier)
                    .selectTab(AppNavDestination.search),
                child: Container(
                  width: 280,
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.05),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search_rounded,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Cari cepat lagu, artis, atau lirik...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (offline || headerTrack.hasTrack)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: (offline
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary)
                        .withValues(alpha: 0.14),
                  ),
                  child: Text(
                    offline ? 'Mode Offline' : headerTrack.badge,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 11,
                      color: offline
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                  ),
                ),
              const Spacer(),
              SpringPressable(
                semanticLabel: progressSync.isLinked
                    ? 'Progress tersimpan ${progressSync.linkedEmail}'
                    : 'Tautkan email untuk simpan progress',
                onPressed: () => ref
                    .read(navigationProvider.notifier)
                    .selectTab(AppNavDestination.you),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: progressSync.isLinked
                        ? theme.colorScheme.primary.withValues(alpha: 0.14)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.05)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        progressSync.isLinked
                            ? Icons.cloud_done_outlined
                            : Icons.mail_outline_rounded,
                        size: 15,
                        color: progressSync.isLinked
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        progressSync.isLinked
                            ? (progressSync.displayName ?? 'Tersimpan')
                            : 'Simpan Progress',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontSize: 11.5,
                          color: progressSync.isLinked
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Mini-Player Pop-out',
                icon: const Icon(Icons.picture_in_picture_alt_rounded, size: 18),
                onPressed: onPopoutMiniPlayer,
              ),
              IconButton(
                tooltip: inspectorVisible
                    ? 'Sembunyikan Panel Kanan'
                    : 'Tampilkan Panel Kanan',
                icon: Icon(
                  inspectorVisible
                      ? Icons.view_sidebar_rounded
                      : Icons.view_sidebar_outlined,
                  size: 18,
                ),
                onPressed: onToggleInspector,
              ),
              if (!isMac && PlatformCapabilities.isDesktop) ...[
                IconButton(
                  tooltip: 'Perkecil',
                  icon: const Icon(Icons.minimize_rounded, size: 17),
                  onPressed: desktop.minimizeWindow,
                ),
                IconButton(
                  tooltip: 'Maksimalkan',
                  icon: const Icon(Icons.crop_square_rounded, size: 16),
                  onPressed: desktop.toggleMaximizeWindow,
                ),
                IconButton(
                  tooltip: 'Tutup',
                  icon: const Icon(Icons.close_rounded, size: 17),
                  onPressed: desktop.closeWindow,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopBottomControlBar extends ConsumerWidget {
  final VoidCallback onOpenNowPlaying;
  final VoidCallback onToggleLyrics;
  final VoidCallback onToggleQueue;
  final VoidCallback onPopout;

  const _DesktopBottomControlBar({
    required this.onOpenNowPlaying,
    required this.onToggleLyrics,
    required this.onToggleQueue,
    required this.onPopout,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackProvider);
    final engine = ref.read(audioEngineProvider);
    final track = playback.currentTrack;
    final theme = Theme.of(context);
    final totalMs = playback.duration.inMilliseconds > 0
        ? playback.duration.inMilliseconds.toDouble()
        : 1.0;
    final posMs =
        playback.position.inMilliseconds.toDouble().clamp(0.0, totalMs);

    return LiquidGlassSurface(
      borderRadius: 24,
      blurSigma: 28,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // Track identity + inline Favorite & Download controls
          SizedBox(
            width: 300,
            child: track == null
                ? Text('Siap memutar musik', style: theme.textTheme.bodyMedium)
                : Builder(
                    builder: (context) {
                      final queue =
                          ref.watch(downloadQueueProvider).asData?.value ??
                              const [];
                      final activeTask =
                          queue.where((q) => q.trackId == track.id).firstOrNull;
                      final effectiveTrack =
                          ref.read(databaseProvider).getTrack(track.id) ??
                              track;
                      return Row(
                        children: [
                          Expanded(
                            child: SpringPressable(
                              semanticLabel: 'Buka Now Playing',
                              onPressed: onOpenNowPlaying,
                              child: Row(
                                children: [
                                  AetheriaArtworkImage(
                                    url: effectiveTrack.thumbnailUrl,
                                    localPath: effectiveTrack.localThumbnailPath,
                                    size: 46,
                                    borderRadius: 11,
                                    fallbackTitle: effectiveTrack.title,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          effectiveTrack.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyLarge,
                                        ),
                                        Text(
                                          effectiveTrack.artistDisplay,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: effectiveTrack.isLiked
                                ? 'Hapus suka'
                                : 'Sukai lagu',
                            icon: Icon(
                              effectiveTrack.isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 19,
                              color: effectiveTrack.isLiked
                                  ? const Color(0xFFFA2D48)
                                  : null,
                            ),
                            onPressed: () => ref
                                .read(libraryDataProvider.notifier)
                                .toggleLike(effectiveTrack),
                          ),
                          if (activeTask != null &&
                              activeTask.state == DownloadState.downloading)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          else
                            IconButton(
                              tooltip: effectiveTrack.isOfflineAvailable
                                  ? 'Simpan file audio'
                                  : 'Unduh lagu',
                              icon: Icon(
                                effectiveTrack.isOfflineAvailable
                                    ? Icons.offline_pin_rounded
                                    : Icons.download_outlined,
                                size: 19,
                                color: effectiveTrack.isOfflineAvailable
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                              onPressed: () {
                                ref.read(downloadManagerProvider).enqueueTrack(
                                      effectiveTrack,
                                      triggerBrowserSave: true,
                                    );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Mengunduh "${effectiveTrack.title}"...',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                        ],
                      );
                    },
                  ),
          ),

          // Center transport + scrubber
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Acak',
                      icon: Icon(
                        Icons.shuffle_rounded,
                        size: 19,
                        color: playback.shuffleEnabled
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: engine.toggleShuffle,
                    ),
                    IconButton(
                      tooltip: 'Sebelumnya',
                      icon: const Icon(Icons.skip_previous_rounded, size: 26),
                      onPressed: engine.skipPrevious,
                    ),
                    IconButton.filled(
                      tooltip: playback.isPlaying ? 'Jeda' : 'Putar',
                      icon: Icon(
                        playback.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      onPressed: engine.togglePlayPause,
                    ),
                    IconButton(
                      tooltip: 'Berikutnya',
                      icon: const Icon(Icons.skip_next_rounded, size: 26),
                      onPressed: engine.skipNext,
                    ),
                    IconButton(
                      tooltip: 'Ulangi',
                      icon: Icon(
                        playback.repeatMode == RepeatSetting.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        size: 19,
                        color: playback.repeatMode != RepeatSetting.off
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: engine.cycleRepeatMode,
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(
                      TimeFormatter.formatDuration(playback.position),
                      style: theme.textTheme.labelMedium,
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 5,
                          ),
                        ),
                        child: Slider(
                          value: posMs,
                          min: 0.0,
                          max: totalMs,
                          onChanged: (v) =>
                              engine.seek(Duration(milliseconds: v.round())),
                        ),
                      ),
                    ),
                    Text(
                      TimeFormatter.formatDuration(playback.duration),
                      style: theme.textTheme.labelMedium,
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Volume & Inspector toggles
          SizedBox(
            width: 260,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Lirik & Terjemahan',
                  icon: const Icon(Icons.lyrics_outlined, size: 20),
                  onPressed: onToggleLyrics,
                ),
                IconButton(
                  tooltip: 'Antrean',
                  icon: const Icon(Icons.queue_music_rounded, size: 20),
                  onPressed: onToggleQueue,
                ),
                const Icon(Icons.volume_up_rounded, size: 18),
                SizedBox(
                  width: 92,
                  child: Slider(
                    value: playback.volume,
                    onChanged: engine.setVolume,
                  ),
                ),
                IconButton(
                  tooltip: 'Mini-Player Pop-out',
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  onPressed: onPopout,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Always-on-Top Liquid Glass Desktop Mini-Player Pop-out (PRD 3.1.C).
class _DesktopMiniPopoutWindow extends ConsumerWidget {
  final VoidCallback onRestoreFull;

  const _DesktopMiniPopoutWindow({required this.onRestoreFull});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackProvider);
    final engine = ref.read(audioEngineProvider);
    final track = playback.currentTrack;

    return Scaffold(
      body: GestureDetector(
        onPanStart: (_) => ref.read(desktopIntegrationProvider).startDragging(),
        child: Stack(
          children: [
            Positioned.fill(
              child: AmbientMeshBackground(
                palette: track?.palette,
                audioEnergy: playback.audioEnergy,
                isNowPlaying: true,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: LiquidGlassSurface(
                borderRadius: 22,
                blurSigma: 26,
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        AetheriaArtworkImage(
                          url: track?.thumbnailUrl,
                          localPath: track?.localThumbnailPath,
                          size: 48,
                          borderRadius: 10,
                          fallbackTitle: track?.title ?? 'A',
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track?.title ?? 'Aetheria Mini-Player',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                track?.artistDisplay ?? 'Siap diputar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Kembali ke Jendela Penuh',
                          icon: const Icon(Icons.open_in_full_rounded, size: 18),
                          onPressed: onRestoreFull,
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded),
                          onPressed: engine.skipPrevious,
                        ),
                        IconButton(
                          icon: Icon(
                            playback.isPlaying
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded,
                            size: 34,
                          ),
                          onPressed: engine.togglePlayPause,
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded),
                          onPressed: engine.skipNext,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
