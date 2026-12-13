import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Apple iOS/macOS-style scroll physics & pointer-wheel inertia.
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
    return child;
  }
}

/// Custom [ScrollController] whose [ScrollPosition] overrides `pointerScroll`
/// natively inside Flutter's Scrollable pipeline for silky 60/120Hz glide.
class AppleSmoothScrollController extends ScrollController {
  AppleSmoothScrollController({
    super.initialScrollOffset = 0.0,
    super.keepScrollOffset = true,
    super.debugLabel,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _AppleSmoothScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _AppleSmoothScrollPosition extends ScrollPositionWithSingleContext {
  _AppleSmoothScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  Ticker? _wheelTicker;
  double? _targetPixels;
  Duration _lastTick = Duration.zero;
  bool _updatingFromWheel = false;

  void _cancelWheelGlide() {
    if (_wheelTicker?.isActive ?? false) {
      _wheelTicker!.stop();
    }
    _targetPixels = null;
    _lastTick = Duration.zero;
  }

  @override
  void goIdle() {
    if (!_updatingFromWheel) {
      _cancelWheelGlide();
    }
    super.goIdle();
  }

  @override
  ScrollHoldController hold(VoidCallback holdCancelCallback) {
    _cancelWheelGlide();
    return super.hold(holdCancelCallback);
  }

  @override
  void pointerScroll(double delta) {
    if (delta == 0.0) {
      _cancelWheelGlide();
      super.pointerScroll(0.0);
      return;
    }

    final base = ((_wheelTicker?.isActive ?? false) && _targetPixels != null)
        ? _targetPixels!
        : pixels;
    final nextTarget = (base + delta * 1.35).clamp(
      minScrollExtent,
      maxScrollExtent,
    );
    if (nextTarget == pixels && _targetPixels == null) return;

    _targetPixels = nextTarget;
    _wheelTicker ??= context.vsync.createTicker(_onWheelTick);
    if (!_wheelTicker!.isActive) {
      _lastTick = Duration.zero;
      _wheelTicker!.start();
    }
  }

  void _onWheelTick(Duration elapsed) {
    final target = _targetPixels;
    if (target == null || !hasPixels) {
      _cancelWheelGlide();
      return;
    }

    final dtSec = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final clampedTarget = target.clamp(minScrollExtent, maxScrollExtent);
    final diff = clampedTarget - pixels;
    if (diff.abs() < 0.35) {
      _applyWheelStep(clampedTarget, finished: true);
      _cancelWheelGlide();
      return;
    }

    // Critically damped exponential glide matching macOS Cocoa scroll inertia.
    final alpha = 1.0 - math.exp(-dtSec * 12.0);
    final next = (pixels + diff * alpha).clamp(minScrollExtent, maxScrollExtent);
    _applyWheelStep(next, finished: false);
    if ((next - clampedTarget).abs() < 0.1) {
      _cancelWheelGlide();
    }
  }

  void _applyWheelStep(double nextPixels, {required bool finished}) {
    final oldPixels = pixels;
    if ((nextPixels - oldPixels).abs() < 0.001) return;

    _updatingFromWheel = true;
    try {
      super.goIdle();
      isScrollingNotifier.value = !finished;
      forcePixels(nextPixels);
      didStartScroll();
      didUpdateScrollPositionBy(pixels - oldPixels);
      didEndScroll();
      if (finished) {
        goBallistic(0.0);
      }
    } finally {
      _updatingFromWheel = false;
    }
  }

  @override
  void dispose() {
    _wheelTicker?.dispose();
    _wheelTicker = null;
    super.dispose();
  }
}

/// Reusable helper supplying and disposing an [AppleSmoothScrollController].
class SmoothScrollBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller)
      builder;

  const SmoothScrollBuilder({super.key, required this.builder});

  @override
  State<SmoothScrollBuilder> createState() => _SmoothScrollBuilderState();
}

class _SmoothScrollBuilderState extends State<SmoothScrollBuilder> {
  late final AppleSmoothScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AppleSmoothScrollController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
