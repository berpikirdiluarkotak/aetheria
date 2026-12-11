import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/platform_capabilities.dart';

/// Handles 120Hz Android display mode, Desktop frameless window, Always-on-Top Mini-Player,
/// System Tray, and Global Hotkeys per PRD Section 9.
class DesktopAndDisplayIntegration with WindowListener, TrayListener {
  final Future<void> Function() onPlayPause;
  final Future<void> Function() onNext;
  final Future<void> Function() onPrevious;
  final void Function(bool isMiniPlayer)? onMiniPlayerModeChanged;

  bool _isMiniPlayerMode = false;
  bool _minimizeToTray = true;
  bool _trayIconReady = false;
  bool _initialized = false;

  DesktopAndDisplayIntegration({
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    this.onMiniPlayerModeChanged,
  });

  bool get isMiniPlayerMode => _isMiniPlayerMode;

  Future<void> initialize({bool minimizeToTray = true}) async {
    if (_initialized) return;
    _initialized = true;
    _minimizeToTray = minimizeToTray;

    if (PlatformCapabilities.isAndroid) {
      try {
        await FlutterDisplayMode.setHighRefreshRate();
      } catch (_) {}
      return;
    }

    if (!PlatformCapabilities.isDesktop) return;

    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);

      const windowOptions = WindowOptions(
        size: Size(1280, 800),
        minimumSize: Size(860, 600),
        center: true,
        title: AppConstants.appName,
        titleBarStyle: TitleBarStyle.hidden,
      );
      await windowManager.waitUntilReadyToShow(windowOptions, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (_) {}

    await _initTray();
    try {
      await windowManager.setPreventClose(_minimizeToTray && _trayIconReady);
    } catch (_) {}
    await _initHotkeys();
  }

  Future<void> setMinimizeToTray(bool value) async {
    _minimizeToTray = value;
    if (PlatformCapabilities.isDesktop) {
      try {
        await windowManager.setPreventClose(value && _trayIconReady);
      } catch (_) {}
    }
  }

  void startDragging() {
    if (PlatformCapabilities.isDesktop) windowManager.startDragging();
  }

  void minimizeWindow() {
    if (PlatformCapabilities.isDesktop) windowManager.minimize();
  }

  Future<void> toggleMaximizeWindow() async {
    if (!PlatformCapabilities.isDesktop) return;
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  void closeWindow() {
    if (PlatformCapabilities.isDesktop) windowManager.close();
  }

  Future<void> toggleMiniPlayerWindow() async {
    if (!PlatformCapabilities.isDesktop) return;
    _isMiniPlayerMode = !_isMiniPlayerMode;
    try {
      if (_isMiniPlayerMode) {
        await windowManager.setMinimumSize(const Size(300, 120));
        await windowManager.setSize(const Size(340, 148));
        await windowManager.setAlwaysOnTop(true);
      } else {
        await windowManager.setAlwaysOnTop(false);
        await windowManager.setMinimumSize(const Size(860, 600));
        await windowManager.setSize(const Size(1280, 800));
        await windowManager.center();
      }
      onMiniPlayerModeChanged?.call(_isMiniPlayerMode);
    } catch (_) {}
  }

  Future<void> _initTray() async {
    try {
      trayManager.addListener(this);
      if (PlatformCapabilities.isWindows) {
        await trayManager.setIcon('assets/images/app_icon.ico');
        _trayIconReady = true;
      }
      await trayManager.setToolTip(AppConstants.appName);
      final menu = Menu(
        items: [
          MenuItem(key: 'show', label: 'Tampilkan Aetheria'),
          MenuItem.separator(),
          MenuItem(key: 'play_pause', label: 'Putar / Jeda'),
          MenuItem(key: 'prev', label: 'Lagu Sebelumnya'),
          MenuItem(key: 'next', label: 'Lagu Berikutnya'),
          MenuItem.separator(),
          MenuItem(key: 'quit', label: 'Keluar'),
        ],
      );
      await trayManager.setContextMenu(menu);
    } catch (_) {}
  }

  Future<void> _initHotkeys() async {
    try {
      await hotKeyManager.unregisterAll();
      final playPauseHotKey = HotKey(
        key: PhysicalKeyboardKey.space,
        modifiers: [HotKeyModifier.control, HotKeyModifier.alt],
        scope: HotKeyScope.system,
      );
      await hotKeyManager.register(
        playPauseHotKey,
        keyDownHandler: (_) => onPlayPause(),
      );
    } catch (_) {}
  }

  @override
  void onWindowClose() async {
    if (_minimizeToTray && _trayIconReady && PlatformCapabilities.isDesktop) {
      await windowManager.hide();
    } else {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    }
  }

  @override
  void onTrayIconMouseDown() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() async {
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'show':
        await windowManager.show();
        await windowManager.focus();
      case 'play_pause':
        await onPlayPause();
      case 'prev':
        await onPrevious();
      case 'next':
        await onNext();
      case 'quit':
        await windowManager.setPreventClose(false);
        await windowManager.destroy();
    }
  }

  Future<void> dispose() async {
    if (PlatformCapabilities.isDesktop) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
      try {
        await hotKeyManager.unregisterAll();
      } catch (_) {}
    }
  }
}
