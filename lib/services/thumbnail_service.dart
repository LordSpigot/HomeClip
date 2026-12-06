import 'dart:async';
import 'dart:io';

import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:path/path.dart' as p;

import '../models/clip_item.dart';
import 'storage_service.dart';

/// Preview pictures for videos (first frame as a small JPEG), made with the
/// platform's own video decoder (Android, iOS, Windows). Created once per
/// video and kept next to the payloads; deleted together with the entry.
class ThumbnailService {
  ThumbnailService(this.storage);

  final StorageService storage;
  final _plugin = FcNativeVideoThumbnail();

  final Map<String, Future<String?>> _running = {};
  final Set<String> _failed = {};
  Future<void> _queue = Future<void>.value();

  static bool get supported => Platform.isAndroid || Platform.isIOS || Platform.isWindows;

  /// Path of the cached preview if it already exists (no work, for build()).
  String? cached(ClipItem item) => _known[item.id];
  final Map<String, String> _known = {};

  /// Returns the preview of a downloaded video, creating it if needed.
  Future<String?> videoThumbnail(ClipItem item) {
    if (!supported || item.kind != ClipKind.video || _failed.contains(item.id)) {
      return Future.value(null);
    }
    final known = _known[item.id];
    if (known != null) return Future.value(known);
    return _running[item.id] ??= _create(item).whenComplete(() => _running.remove(item.id));
  }

  Future<String?> _create(ClipItem item) async {
    final source = storage.payloadPath(item);
    if (source == null) return null;
    final dir = await storage.thumbnailDirectory();
    final target = p.join(dir.path, '${item.id}.jpg');
    if (await File(target).exists()) return _known[item.id] = target;

    // One video at a time: decoders are heavy, and a gallery full of
    // videos must not start dozens of them at once.
    final done = Completer<String?>();
    _queue = _queue.then((_) async {
      try {
        final ok = await _plugin
            .saveThumbnailToFile(
              srcFile: source,
              destFile: target,
              width: 480,
              height: 480,
              quality: 80,
            )
            .timeout(const Duration(seconds: 20));
        if (ok && await File(target).exists()) {
          _known[item.id] = target;
          done.complete(target);
        } else {
          _failed.add(item.id);
          done.complete(null);
        }
      } catch (_) {
        _failed.add(item.id);
        done.complete(null);
      }
    });
    return done.future;
  }
}
