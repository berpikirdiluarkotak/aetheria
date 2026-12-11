class DesktopAndDisplayIntegration {
  final Future<void> Function() onPlayPause;
  final Future<void> Function() onNext;
  final Future<void> Function() onPrevious;
  final void Function(bool isMiniPlayer)? onMiniPlayerModeChanged;

  DesktopAndDisplayIntegration({
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    this.onMiniPlayerModeChanged,
  });

  bool get isMiniPlayerMode => false;

  Future<void> initialize({bool minimizeToTray = true}) async {}

  Future<void> setMinimizeToTray(bool value) async {}

  void startDragging() {}

  void minimizeWindow() {}

  Future<void> toggleMaximizeWindow() async {}

  void closeWindow() {}

  Future<void> toggleMiniPlayerWindow() async {}

  Future<void> dispose() async {}
}
