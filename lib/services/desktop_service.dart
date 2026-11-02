import 'dart:async';
import 'dart:io';

import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Windows only: symbol in the notification area ("Infobereich"), closing
/// the window keeps HomeClip running there, and optional autostart.
///
/// HomeClip has to keep running to receive and serve entries, so "X" hides
/// the window instead of quitting. "Beenden" in the tray menu really quits.
class DesktopService with WindowListener, TrayListener {
  DesktopService({required this.onSyncRequested, required this.onQuit});

  final Future<void> Function() onSyncRequested;
  final Future<void> Function() onQuit;

  static const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _runValue = 'HomeClip';
  static const startMinimizedArg = '--minimized';

  bool _started = false;
  bool _quitting = false;
  bool _visible = true;
  bool _focused = true;

  static bool get supported => Platform.isWindows;

  /// True while the window is shown and focused (no notifications then).
  bool get windowActive => _visible && _focused;

  /// Must run before runApp().
  static Future<void> ensureInitialized() async {
    if (!supported) return;
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
  }

  Future<void> start({required bool startedHidden}) async {
    if (!supported || _started) return;
    _started = true;
    _visible = !startedHidden;
    _focused = !startedHidden;
    windowManager.addListener(this);
    trayManager.addListener(this);
    try {
      await trayManager.setIcon('assets/tray/app_icon.ico');
      await trayManager.setToolTip('HomeClip');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: 'HomeClip öffnen'),
        MenuItem(key: 'sync', label: 'Jetzt synchronisieren'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Beenden'),
      ]));
    } catch (_) {
      // Without a tray icon the window must not disappear on "X".
      await windowManager.setPreventClose(false);
    }
  }

  Future<void> showWindow() async {
    if (!supported) return;
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
  }

  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    try {
      await onQuit().timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
    try {
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  // ---- Autostart (HKCU Run key, no admin rights needed).

  Future<bool> autostartEnabled() async {
    if (!supported) return false;
    try {
      final result = await Process.run('reg', ['query', _runKey, '/v', _runValue]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setAutostart(bool enabled) async {
    if (!supported) return false;
    try {
      final ProcessResult result;
      if (enabled) {
        final command = '"${Platform.resolvedExecutable}" $startMinimizedArg';
        result = await Process.run('reg', [
          'add', _runKey, '/v', _runValue, '/t', 'REG_SZ', '/d', command, '/f',
        ]);
      } else {
        result = await Process.run('reg', ['delete', _runKey, '/v', _runValue, '/f']);
      }
      return result.exitCode == 0 || !enabled;
    } catch (_) {
      return false;
    }
  }

  // ---- Window events.

  @override
  void onWindowClose() {
    if (_quitting) return;
    _visible = false;
    unawaited(windowManager.hide());
  }

  @override
  void onWindowFocus() {
    _visible = true;
    _focused = true;
  }

  @override
  void onWindowBlur() => _focused = false;

  @override
  void onWindowMinimize() => _focused = false;

  @override
  void onWindowRestore() {
    _visible = true;
  }

  // ---- Tray events.

  @override
  void onTrayIconMouseDown() => unawaited(showWindow());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        unawaited(showWindow());
      case 'sync':
        unawaited(onSyncRequested());
      case 'quit':
        unawaited(quit());
    }
  }
}
