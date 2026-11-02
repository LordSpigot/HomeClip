import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_foundation/path_provider_foundation.dart';

/// One thing another app shared with HomeClip ("Teilen → HomeClip").
class SharedPayload {
  const SharedPayload.file(this.path, this.name, this.mimeType) : text = null;
  const SharedPayload.text(String this.text)
      : path = null,
        name = null,
        mimeType = null;

  final String? path;
  final String? name;
  final String? mimeType;
  final String? text;

  bool get isText => text != null;
}

/// Receives content from the system share sheet.
///
/// * Android: MainActivity (written by tool/patch_platforms.py) handles the
///   SEND/SEND_MULTIPLE intents, copies the shared files into the app cache
///   and hands them over on the channel "homeclip/share".
/// * iOS (experimental): the Share Extension writes into the App Group
///   folder "ShareInbox"; HomeClip imports it when it starts or returns to
///   the foreground.
class ShareInboxService {
  ShareInboxService({required this.onShared});

  static const appGroup = 'group.com.homeclip.homeclip';
  static const _channel = MethodChannel('homeclip/share');

  /// Called with everything that arrived in one share action.
  final Future<void> Function(List<SharedPayload> items) onShared;

  bool _busy = false;

  void start() {
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'shared') await _takeAndroid();
      });
    }
    unawaited(check());
  }

  /// Picks up anything shared while HomeClip was closed or in background.
  Future<void> check() async {
    if (_busy) return;
    _busy = true;
    try {
      if (Platform.isAndroid) await _takeAndroid();
      if (Platform.isIOS) await _takeIosInbox();
    } finally {
      _busy = false;
    }
  }

  Future<void> _takeAndroid() async {
    List<dynamic>? raw;
    try {
      raw = await _channel.invokeMethod<List<dynamic>>('takePending');
    } on MissingPluginException {
      return;
    } catch (_) {
      return;
    }
    if (raw == null || raw.isEmpty) return;
    final items = <SharedPayload>[];
    for (final entry in raw.whereType<Map>()) {
      final text = entry['text'] as String?;
      final path = entry['path'] as String?;
      if (text != null && text.trim().isNotEmpty) {
        items.add(SharedPayload.text(text));
      } else if (path != null) {
        items.add(SharedPayload.file(
          path,
          entry['name'] as String? ?? p.basename(path),
          entry['mime'] as String?,
        ));
      }
    }
    if (items.isEmpty) return;
    try {
      await onShared(items);
    } finally {
      // The copies in the cache are no longer needed after the import.
      for (final item in items) {
        final path = item.path;
        if (path == null) continue;
        try {
          await File(path).parent.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _takeIosInbox() async {
    String? container;
    try {
      container = await PathProviderFoundation()
          .getContainerPath(appGroupIdentifier: appGroup);
    } catch (_) {
      return;
    }
    if (container == null) return;
    final inbox = Directory(p.join(container, 'ShareInbox'));
    if (!await inbox.exists()) return;

    final items = <SharedPayload>[];
    final used = <FileSystemEntity>[];
    await for (final entry in inbox.list()) {
      if (entry is! Directory) continue;
      // The extension writes each item into its own folder and marks it
      // complete with ".done", so half-written files are never imported.
      if (!await File(p.join(entry.path, '.done')).exists()) continue;
      await for (final file in entry.list()) {
        if (file is! File) continue;
        final name = p.basename(file.path);
        if (name == '.done') continue;
        if (name.endsWith('.homecliptext')) {
          final text = await file.readAsString();
          if (text.trim().isNotEmpty) items.add(SharedPayload.text(text));
        } else {
          items.add(SharedPayload.file(file.path, name, null));
        }
      }
      used.add(entry);
    }
    if (items.isEmpty && used.isEmpty) return;
    try {
      if (items.isNotEmpty) await onShared(items);
    } finally {
      for (final dir in used) {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }
}
