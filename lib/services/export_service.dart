import 'dart:io';

import 'package:file_saver/file_saver.dart';
import 'package:path/path.dart' as path;

import '../models/clip_item.dart';
import 'storage_service.dart';

/// Explicit, user-initiated exports only. No automatic media/file copying.
class ExportService {
  const ExportService(this.storage);

  final StorageService storage;

  String _localPath(ClipItem item) {
    final value = storage.payloadPath(item);
    if (value == null || !File(value).existsSync()) {
      throw StateError('Datei ist noch nicht auf diesem Gerät. Zuerst herunterladen.');
    }
    return value;
  }

  String _displayName(ClipItem item) {
    final candidate = path.basename(item.fileName ?? 'homeclip-${item.id}');
    return candidate == '.' || candidate.isEmpty ? 'homeclip-${item.id}.bin' : candidate;
  }

  MimeType _mime(ClipItem item) {
    final type = item.mimeType;
    if (type == 'image/heic') return MimeType.heic;
    if (type == 'image/heif') return MimeType.heif;
    if (type == 'video/quicktime') return MimeType.custom;
    if (type == 'image/png') return MimeType.png;
    if (type == 'image/jpeg') return MimeType.jpeg;
    if (type == 'image/gif') return MimeType.gif;
    if (type == 'image/webp') return MimeType.webp;
    if (type == 'video/mp4') return MimeType.mp4Video;
    return MimeType.custom;
  }

  Future<bool> saveAsFile(ClipItem item) async {
    final fileName = _displayName(item);
    final extension = path.extension(fileName).replaceFirst('.', '');
    final basename = extension.isEmpty ? fileName : fileName.substring(0, fileName.length - extension.length - 1);
    final output = await FileSaver.instance.saveAs(
      name: basename,
      filePath: _localPath(item),
      fileExtension: extension,
      mimeType: _mime(item),
      customMimeType: item.mimeType ?? 'application/octet-stream',
    );
    return output != null;
  }

  Future<void> saveToPhotos(ClipItem item) async {
    if (item.kind != ClipKind.image && item.kind != ClipKind.video) {
      throw StateError('Nur Bilder und Videos können in Fotos gespeichert werden.');
    }
    if (!Platform.isIOS && !Platform.isAndroid) {
      throw UnsupportedError('Fotos-Speichern ist auf mobilen Geräten verfügbar.');
    }
    final fileName = _displayName(item);
    final extension = path.extension(fileName).replaceFirst('.', '');
    final name = extension.isEmpty ? fileName : fileName.substring(0, fileName.length - extension.length - 1);
    final mime = _mime(item);
    await FileSaver.instance.saveToGallery(
      name: name,
      filePath: _localPath(item),
      fileExtension: extension,
      mimeType: mime,
      customMimeType: item.mimeType ?? (item.kind == ClipKind.image ? 'image/jpeg' : 'video/mp4'),
    );
  }
}
