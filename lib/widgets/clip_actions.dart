import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../services/export_service.dart';

/// User-initiated actions on a clip, shared by list cards, the detail sheet
/// and the media viewer so every surface behaves identically.
class ClipActions {
  const ClipActions(this.controller, this.item);

  final AppController controller;
  final ClipItem item;

  String? get payload => controller.storage.payloadPath(item);

  /// Cheap check used while building list rows: the storage index records a
  /// local payload only after a complete download/import. The synchronous
  /// existsSync() per row and rebuild (0.6) was noticeable on Windows, where
  /// every file probe can be intercepted by the virus scanner.
  bool get isAvailable => item.isText || payload != null;

  /// Thorough check right before an action that opens the file.
  bool get isAvailableOnDisk {
    if (item.isText) return true;
    final path = payload;
    return path != null && File(path).existsSync();
  }

  bool get canSaveToPhotos =>
      !item.isText &&
      (item.kind == ClipKind.image || item.kind == ClipKind.video) &&
      (Platform.isIOS || Platform.isAndroid);

  static void notify(BuildContext context, String message, {SnackBarAction? action}) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> _guard(BuildContext context, Future<void> Function() task) async {
    try {
      await task();
    } catch (e) {
      if (context.mounted) notify(context, 'Fehler: ${_clean(e)}');
    }
  }

  static String _clean(Object e) =>
      '$e'.replaceFirst(RegExp(r'^(Bad state|Exception|Unsupported operation): '), '');

  /// Global rect of [context]'s render box - required by the iPad share popover.
  static Rect? originOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  /// Texts, pictures and files (where the platform can hold files).
  bool get canCopy => item.isText || (isAvailable && controller.canCopyFiles);

  Future<bool> copy(BuildContext context) async {
    var ok = false;
    await _guard(context, () async {
      await controller.copyItem(item);
      await HapticFeedback.lightImpact();
      ok = true;
    });
    return ok;
  }

  /// Loads the file and copies it to the clipboard in one go.
  Future<void> download(BuildContext context, {bool copy = true}) => _guard(context, () async {
        if (!copy) {
          await controller.downloadItem(item);
          return;
        }
        final copied = await controller.downloadAndCopy(item);
        if (context.mounted) {
          notify(context, copied ? 'Geladen und in die Zwischenablage kopiert' : 'Auf dieses Gerät geladen');
        }
      });

  Future<void> saveAs(BuildContext context) => _guard(context, () async {
        final saved = await ExportService(controller.storage).saveAsFile(item);
        if (saved && context.mounted) notify(context, 'Datei gespeichert');
      });

  Future<void> saveToPhotos(BuildContext context) => _guard(context, () async {
        await ExportService(controller.storage).saveToPhotos(item);
        if (context.mounted) notify(context, 'In Fotos gesichert');
      });

  Future<void> share(BuildContext context) => _guard(context, () async {
        final origin = originOf(context);
        if (item.isText) {
          final text = item.text ?? '';
          if (text.trim().isEmpty) return;
          await SharePlus.instance.share(
            ShareParams(text: text, sharePositionOrigin: origin),
          );
          return;
        }
        final path = payload;
        if (path == null) return;
        final name = item.fileName;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            text: (name == null || name.trim().isEmpty) ? null : name,
            sharePositionOrigin: origin,
          ),
        );
      });
}
