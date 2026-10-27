import 'dart:io';

import 'package:file_saver/file_saver.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_windows/path_provider_windows.dart';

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

  /// Whether this platform saves received files automatically at all.
  static bool get supportsAutoSave =>
      Platform.isIOS || Platform.isAndroid || Platform.isWindows;

  /// What is saved automatically here: every file on Windows, photos on
  /// the phones (other files stay inside HomeClip there).
  static bool canAutoSave(ClipItem item) {
    if (item.isText) return false;
    if (Platform.isWindows) return true;
    if (Platform.isIOS || Platform.isAndroid) return item.kind == ClipKind.image;
    return false;
  }

  /// Settings text: where automatic saving puts files.
  static String get autoSaveTargetLabel {
    if (Platform.isIOS) return 'Fotos in der Fotos-App';
    if (Platform.isAndroid) return 'Fotos in der Galerie, Album „HomeClip“';
    if (Platform.isWindows) return 'Fotos und Dateien in Downloads\\HomeClip';
    return '–';
  }

  /// Saves a received file: Downloads\HomeClip (Windows), Photos (iOS) or
  /// the Gallery album "HomeClip" (Android).
  Future<void> autoSave(ClipItem item) async {
    if (Platform.isWindows) {
      await saveToDownloadsFolder(item);
    } else {
      await saveToPhotos(item, album: 'HomeClip');
    }
  }

  /// FOLDERID_Downloads. Written out because the analyzer only sees the
  /// non-Windows stub of `WindowsKnownFolder`, which has no getters.
  static const _folderIdDownloads = '{374DE290-123F-4565-9164-39C4925E467B}';

  /// Windows: copies the file into the user's Downloads\HomeClip folder
  /// (follows a redirected Downloads folder). Never overwrites.
  Future<String> saveToDownloadsFolder(ClipItem item) async {
    final source = _localPath(item);
    String? downloads;
    try {
      downloads = await PathProviderWindows().getPath(_folderIdDownloads);
    } catch (_) {}
    if (downloads == null || downloads.isEmpty) {
      downloads = path.join(Platform.environment['USERPROFILE'] ?? '.', 'Downloads');
    }
    final folder = Directory(path.join(downloads, 'HomeClip'));
    await folder.create(recursive: true);
    final name = _displayName(item);
    final base = path.basenameWithoutExtension(name);
    final ext = path.extension(name);
    var target = File(path.join(folder.path, name));
    for (var i = 2; await target.exists(); i++) {
      target = File(path.join(folder.path, '$base ($i)$ext'));
    }
    await File(source).copy(target.path);
    return target.path;
  }

  Future<void> saveToPhotos(ClipItem item, {String? album}) async {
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
      album: album,
    );
  }
}
