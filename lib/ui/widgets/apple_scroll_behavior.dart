import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Apple iOS/macOS-style scroll physics & 60/120 FPS Ticker-driven momentum wheel glide.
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
    if (isDesktop) {
      return _SmoothWheelScrollWrapper(
        controller: details.controller,
        direction: details.direction,
        child: child,
      );
    }
    return child;
  }
}

class _SmoothWheelScrollWrapper extends StatefulWidget {
  final ScrollController? controller;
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

class _SmoothWheelScrollWrapperState extends State<_SmoothWheelScrollWrapper>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double? _targetOffset;
  Duration _lastTick = Duration.zero;
  ScrollPosition? _activePosition;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  ScrollPosition? _resolvePosition(BuildContext ctx) {
    final scrollablePos = Scrollable.maybeOf(ctx)?.position;
    if (scrollablePos != null && scrollablePos.hasPixels) return scrollablePos;
    final ctrl = widget.controller;
    if (ctrl != null && ctrl.hasClients && ctrl.positions.length == 1) {
      return ctrl.position;
    }
    return null;
  }

  void _onTick(Duration elapsed) {
    final pos = _activePosition;
    final target = _targetOffset;
    if (!mounted || pos == null || target == null || !pos.hasPixels) {
      _stopTicker();
      return;
    }

    final dtSec = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final current = pos.pixels;
    final diff = target - current;
    if (diff.abs() < 0.35) {
      pos.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      _stopTicker();
      return;
    }

    // Critically-damped exponential glide for buttery 60/120Hz wheel inertia.
    final alpha = 1.0 - math.exp(-dtSec * 16.5);
    final next = (current + diff * alpha).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    pos.jumpTo(next);
    if ((next - current).abs() < 0.01) {
      _stopTicker();
    }
  }

  void _stopTicker() {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _targetOffset = null;
    _lastTick = Duration.zero;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (event.kind != PointerDeviceKind.mouse) return;

    final pos = _resolvePosition(context);
    if (pos == null) return;

    final axis = axisDirectionToAxis(widget.direction);
    // Let vertical wheel over horizontal shelves bubble cleanly up to the vertical page.
    if (axis == Axis.horizontal && event.scrollDelta.dx == 0) return;

    final rawDelta = axis == Axis.vertical
        ? event.scrollDelta.dy
        : event.scrollDelta.dx;
    if (rawDelta == 0) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (ev) {
      if (!mounted || !pos.hasPixels) return;
      _activePosition = pos;
      final base = (_ticker.isActive && _targetOffset != null)
          ? _targetOffset!
          : pos.pixels;
      final sign = (widget.direction == AxisDirection.up ||
              widget.direction == AxisDirection.left)
          ? -1.0
          : 1.0;
      _targetOffset = (base + rawDelta * 1.15 * sign).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if (!_ticker.isActive) {
        _lastTick = Duration.zero;
        _ticker.start();
      }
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
