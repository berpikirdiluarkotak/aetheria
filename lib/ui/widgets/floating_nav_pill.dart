import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import '../../providers/app_providers.dart';
import 'liquid_glass_surface.dart';
import 'spring_pressable.dart';

/// Articulated Aetheria Liquid Glass Navigation Dock with spring-physics accent bar.
class FloatingNavPill extends StatefulWidget {
  final AppNavDestination currentTab;
  final ValueChanged<AppNavDestination> onSelectTab;

  const FloatingNavPill({
    super.key,
    required this.currentTab,
    required this.onSelectTab,
  });

  @override
  State<FloatingNavPill> createState() => _FloatingNavPillState();
}

class _FloatingNavPillState extends State<FloatingNavPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _indicatorController;

  static const _tabs = [
    (
      dest: AppNavDestination.home,
      label: 'Beranda',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    (
      dest: AppNavDestination.search,
      label: 'Cari',
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
    ),
    (
      dest: AppNavDestination.library,
      label: 'Pustaka',
      icon: Icons.library_music_outlined,
      activeIcon: Icons.library_music_rounded,
    ),
    (
      dest: AppNavDestination.you,
      label: 'Kamu',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
    ),
  ];

  int _indexOf(AppNavDestination dest) {
    final idx = _tabs.indexWhere((t) => t.dest == dest);
    return idx >= 0 ? idx : 0;
  }

  @override
  void initState() {
    super.initState();
    _indicatorController = AnimationController.unbounded(
      vsync: this,
      value: _indexOf(widget.currentTab).toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant FloatingNavPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentTab != widget.currentTab) {
      final target = _indexOf(widget.currentTab).toDouble();
      final sim = SpringSimulation(
        DesignTokens.morphingPillSpring,
        _indicatorController.value,
        target,
        0.0,
      );
      _indicatorController.animateWith(sim);
    }
  }

  @override
  void dispose() {
    _indicatorController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeIdx = _indexOf(widget.currentTab);

    return LiquidGlassSurface(
      borderRadius: 24,
      blurSigma: DesignTokens.blurPill,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: SizedBox(
        height: 54,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth / _tabs.length;
            return Stack(
              children: [
                // Translucent rounded prism plate + top active accent bar
                AnimatedBuilder(
                  animation: _indicatorController,
                  builder: (context, _) {
                    final left = (_indicatorController.value * itemWidth)
                        .clamp(0.0, constraints.maxWidth - itemWidth);
                    return Positioned(
                      left: left,
                      top: 1,
                      bottom: 1,
                      width: itemWidth,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : theme.colorScheme.primary.withValues(alpha: 0.12),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.22)
                                : theme.colorScheme.primary.withValues(alpha: 0.26),
                            width: 1.0,
                          ),
                        ),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            width: 24,
                            height: 2.5,
                            margin: const EdgeInsets.only(top: 3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(2),
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                Row(
                  children: List.generate(_tabs.length, (i) {
                    final tab = _tabs[i];
                    final selected = i == activeIdx;
                    final fg = selected
                        ? (isDark ? Colors.white : theme.colorScheme.primary)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.68)
                            : const Color(0xFF454550));
                    return Expanded(
                      child: SpringPressable(
                        semanticLabel: tab.label,
                        focusRadius: BorderRadius.circular(18),
                        onPressed: () => widget.onSelectTab(tab.dest),
                        child: SizedBox(
                          height: 54,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                selected ? tab.activeIcon : tab.icon,
                                size: 21,
                                color: fg,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tab.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight:
                                      selected ? FontWeight.w700 : FontWeight.w500,
                                  color: fg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Compact circular Glass action button used alongside docked mini-player when needed.
class FloatingCircularLensButton extends StatelessWidget {
  final IconData icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final double size;

  const FloatingCircularLensButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.size = 56,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SpringPressable(
      semanticLabel: semanticLabel,
      focusRadius: BorderRadius.circular(18),
      onPressed: onPressed,
      child: SizedBox(
        width: size,
        height: size,
        child: LiquidGlassSurface(
          borderRadius: 18,
          blurSigma: DesignTokens.blurPill,
          child: Center(
            child: Icon(
              icon,
              size: size * 0.42,
              color: isDark ? Colors.white : DesignTokens.lightTextPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
