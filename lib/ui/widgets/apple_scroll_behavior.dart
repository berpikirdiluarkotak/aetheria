import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Apple iOS/macOS-style scroll physics & desktop momentum mouse-wheel behavior.
class AetheriaScrollBehavior extends MaterialScrollBehavior {
  const AetheriaScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      decelerationRate: ScrollDecelerationRate.fast,
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    if (isDesktop && details.controller != null) {
      return _SmoothWheelScrollWrapper(
        controller: details.controller!,
        direction: details.direction,
        child: child,
      );
    }
    return child;
  }
}

class _SmoothWheelScrollWrapper extends StatefulWidget {
  final ScrollController controller;
  final AxisDirection direction;
  final Widget child;

  const _SmoothWheelScrollWrapper({
    required this.controller,
    required this.direction,
    required this.child,
  });

  @override
  State<_SmoothWheelScrollWrapper> createState() =>
      _SmoothWheelScrollWrapperState();
}

class _SmoothWheelScrollWrapperState extends State<_SmoothWheelScrollWrapper> {
  double? _targetOffset;
  int _lastWheelMs = 0;

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (event.kind != PointerDeviceKind.mouse) return;
    if (!widget.controller.hasClients ||
        widget.controller.positions.length != 1) {
      return;
    }

    final rawDelta = axisDirectionToAxis(widget.direction) == Axis.vertical
        ? event.scrollDelta.dy
        : (event.scrollDelta.dx != 0
            ? event.scrollDelta.dx
            : event.scrollDelta.dy);
    if (rawDelta == 0) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (ev) {
      if (!mounted || !widget.controller.hasClients) return;
      final p = widget.controller.position;
      final now = DateTime.now().millisecondsSinceEpoch;
      final base = (_targetOffset != null && (now - _lastWheelMs) < 260)
          ? _targetOffset!
          : p.pixels;
      _lastWheelMs = now;

      final sign = (widget.direction == AxisDirection.up ||
              widget.direction == AxisDirection.left)
          ? -1.0
          : 1.0;
      final next = (base + rawDelta * sign).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      );
      _targetOffset = next;
      if ((next - p.pixels).abs() < 0.5) return;

      widget.controller.animateTo(
        next,
        duration: const Duration(milliseconds: 210),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _handlePointerSignal,
      child: widget.child,
    );
  }
}
