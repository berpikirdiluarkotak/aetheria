import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import '../../core/utils/local_file_helper.dart';
import '../../core/utils/web_proxy_uri.dart';

/// Tactile Spring-Physics interactive button (PRD Section 2.4 + Keyboard Focus R-32).
class SpringPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final BorderRadius? focusRadius;
  final double pressedScale;
  final bool enabled;

  const SpringPressable({
    super.key,
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.semanticLabel,
    this.focusRadius,
    this.pressedScale = 0.92,
    this.enabled = true,
  });

  @override
  State<SpringPressable> createState() => _SpringPressableState();
}

class _SpringPressableState extends State<SpringPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isFocused = false;
  bool _isHovered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    final sim = SpringSimulation(
      DesignTokens.tactilePressSpring,
      _controller.value,
      target,
      0.0,
    );
    _controller.animateWith(sim);
  }

  void _trigger() {
    if (!widget.enabled || widget.onPressed == null) return;
    HapticFeedback.selectionClick();
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final isInteractive = widget.enabled && widget.onPressed != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final focusColor = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : DesignTokens.lightTextPrimary.withValues(alpha: 0.72);

    return Semantics(
      button: true,
      enabled: isInteractive,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: isInteractive,
        mouseCursor: isInteractive
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (f) => setState(() => _isFocused = f),
        onShowHoverHighlight: (h) {
          if (_isHovered != h) setState(() => _isHovered = h);
        },
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _trigger();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: isInteractive
              ? (_) => _animateTo(widget.pressedScale)
              : null,
          onTapUp: isInteractive ? (_) => _animateTo(1.0) : null,
          onTapCancel: isInteractive ? () => _animateTo(1.0) : null,
          onTap: isInteractive ? _trigger : null,
          onLongPress: isInteractive ? widget.onLongPress : null,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Transform.scale(
                scale: _controller.value.clamp(0.84, 1.06),
                child: Opacity(
                  opacity: widget.enabled ? (_isHovered ? 0.92 : 1.0) : 0.45,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius:
                          widget.focusRadius ?? BorderRadius.circular(14),
                      border: _isFocused
                          ? Border.all(color: focusColor, width: 2.0)
                          : null,
                    ),
                    child: child,
                  ),
                ),
              );
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Safe artwork display handling local cached files, network URLs, aspect ratio lock,
/// and deterministic fallback art without layout shift (R-40).
class AetheriaArtworkImage extends StatelessWidget {
  final String? url;
  final String? localPath;
  final double size;
  final double borderRadius;
  final String fallbackTitle;

  const AetheriaArtworkImage({
    super.key,
    this.url,
    this.localPath,
    required this.size,
    this.borderRadius = DesignTokens.radiusArtworkGrid,
    this.fallbackTitle = 'A',
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final letter = fallbackTitle.trim().isNotEmpty
        ? fallbackTitle.trim().characters.first.toUpperCase()
        : 'A';

    Widget fallback() => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? const [Color(0xFF2E2942), Color(0xFF191824)]
                  : const [Color(0xFFE3DDF0), Color(0xFFD5CFE5)],
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            letter,
            style: TextStyle(
              fontSize: (size * 0.34).clamp(14.0, 48.0),
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white70 : const Color(0xFF423E54),
            ),
          ),
        );

    final localImgProvider = localFileImageProvider(localPath);
    final isAssetUrl = url != null && url!.startsWith('asset:');
    final resolvedUrl = (url != null && url!.isNotEmpty && !isAssetUrl)
        ? resolveWebSafeUrl(url!)
        : null;
    final memPx = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(64, 720);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: localImgProvider != null
            ? Image(
                image: ResizeImage.resizeIfNeeded(
                  memPx,
                  memPx,
                  localImgProvider,
                ),
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (c, e, s) => fallback(),
              )
            : isAssetUrl
                ? Image.asset(
                    url!.substring(6),
                    width: size,
                    height: size,
                    cacheWidth: memPx,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (c, e, s) => fallback(),
                  )
                : resolvedUrl != null
                    ? Image.network(
                        resolvedUrl,
                        width: size,
                        height: size,
                        cacheWidth: memPx,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (c, e, s) => fallback(),
                        frameBuilder: (context, child, frame, wasSync) {
                          if (wasSync || frame != null) return child;
                          return fallback();
                        },
                      )
                    : fallback(),
      ),
    );
  }
}
