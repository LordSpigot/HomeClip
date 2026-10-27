import 'dart:io';

import 'package:flutter/services.dart';

/// Android only: a foreground service ("HomeClip stellt 3 Dateien bereit")
/// keeps the app process running while the user switches to another app,
/// so the other devices can still fetch freshly added files.
///
/// Android freezes background apps within seconds; a foreground service
/// with a visible notification is the official way to keep serving. The
/// native side lives in MainActivity / HomeClipKeepAliveService, written by
/// tool/patch_platforms.py. iOS has no equivalent.
class KeepAliveService {
  static const _channel = MethodChannel('homeclip/keepalive');

  bool _running = false;
  int _count = 0;

  bool get running => _running;

  bool get supported => Platform.isAndroid;

  /// Starts or updates the notification with the number of files.
  Future<void> show(int count) async {
    if (!supported || count <= 0) return;
    if (_running && count == _count) return;
    try {
      await _channel.invokeMethod<void>(_running ? 'update' : 'start', {'count': count});
      _running = true;
      _count = count;
    } on MissingPluginException {
      // Build without the native part: nothing to keep alive.
    } catch (_) {
      // e.g. Android refused to start a foreground service from background.
    }
  }

  Future<void> stop() async {
    if (!supported || !_running) return;
    _running = false;
    _count = 0;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }
}
