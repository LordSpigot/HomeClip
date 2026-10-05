import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/clip_item.dart';

class StorageService {
  Directory? _root;
  Directory? _payloadDir;
  File? _indexFile;
  final Map<String, ClipItem> _items = {};

  Future<void> initialize() async {
    final base = await getApplicationSupportDirectory();
    _root = Directory(p.join(base.path, 'homeclip'));
    _payloadDir = Directory(p.join(_root!.path, 'payloads'));
    _indexFile = File(p.join(_root!.path, 'index.json'));
    await _payloadDir!.create(recursive: true);
    if (await _indexFile!.exists()) {
      try {
        final raw = jsonDecode(await _indexFile!.readAsString()) as List<dynamic>;
        for (final entry in raw) {
          final item = ClipItem.fromJson(Map<String, dynamic>.from(entry as Map));
          _items[item.id] = item;
        }
      } catch (_) {
        final backup = File('${_indexFile!.path}.broken-${DateTime.now().millisecondsSinceEpoch}');
        await _indexFile!.copy(backup.path);
      }
    }
  }

  List<ClipItem> get visibleItems {
    final result = _items.values.where((e) => !e.isDeleted).toList();
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  List<ClipItem> get allItems => _items.values.toList(growable: false);

  ClipItem? byId(String id) => _items[id];

  String? payloadPath(ClipItem item) {
    if (item.localFileName == null) return null;
    return p.join(_payloadDir!.path, item.localFileName!);
  }

  Future<void> upsert(ClipItem incoming) async {
    final existing = _items[incoming.id];
    if (existing != null) {
      final existingDeleted = existing.deletedAt;
      final incomingDeleted = incoming.deletedAt;
      if (existingDeleted != null && incomingDeleted == null) return;
      if (existingDeleted != null && incomingDeleted != null && !incomingDeleted.isAfter(existingDeleted)) return;

      _items[incoming.id] = ClipItem(
        id: incoming.id,
        kind: incoming.kind,
        createdAt: incoming.createdAt,
        originDeviceId: incoming.originDeviceId,
        text: incoming.text ?? existing.text,
        fileName: incoming.fileName ?? existing.fileName,
        mimeType: incoming.mimeType ?? existing.mimeType,
        sizeBytes: incoming.sizeBytes == 0 ? existing.sizeBytes : incoming.sizeBytes,
        localFileName: incoming.localFileName ?? existing.localFileName,
        deletedAt: incoming.deletedAt,
      );
    } else {
      _items[incoming.id] = incoming;
    }
    await _saveIndex();
  }

  Future<ClipItem> importFile(ClipItem metadata, String sourcePath) async {
    final ext = p.extension(metadata.fileName ?? sourcePath);
    final localName = '${metadata.id}${ext.isEmpty ? '.bin' : ext}';
    final destination = File(p.join(_payloadDir!.path, localName));
    await File(sourcePath).copy(destination.path);
    final item = metadata.copyWith(localFileName: localName);
    _items[item.id] = item;
    await _saveIndex();
    return item;
  }

  Future<ClipItem> writePayload(ClipItem metadata, Stream<List<int>> chunks) async {
    final ext = p.extension(metadata.fileName ?? '');
    final localName = '${metadata.id}${ext.isEmpty ? '.bin' : ext}';
    final destination = File(p.join(_payloadDir!.path, localName));
    final sink = destination.openWrite();
    await for (final chunk in chunks) {
      sink.add(chunk);
    }
    await sink.flush();
    await sink.close();
    final item = metadata.copyWith(localFileName: localName);
    _items[item.id] = item;
    await _saveIndex();
    return item;
  }

  Future<void> markDeleted(String id) async {
    final item = _items[id];
    if (item == null) return;
    final path = payloadPath(item);
    if (path != null) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    _items[id] = item.copyWith(
      clearLocalFileName: true,
      deletedAt: DateTime.now().toUtc(),
    );
    await _saveIndex();
  }

  Future<void> applyRemoteDelete(ClipItem remote) async {
    final local = _items[remote.id];
    if (local == null) {
      _items[remote.id] = remote;
      await _saveIndex();
      return;
    }
    if (remote.deletedAt == null) return;
    if (local.deletedAt != null && !remote.deletedAt!.isAfter(local.deletedAt!)) return;
    final path = payloadPath(local);
    if (path != null) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    _items[remote.id] = remote.copyWith(clearLocalFileName: true);
    await _saveIndex();
  }

  Future<void> _saveIndex() async {
    final json = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    final temp = File('${_indexFile!.path}.tmp');
    await temp.writeAsString(json, flush: true);
    if (await _indexFile!.exists()) await _indexFile!.delete();
    await temp.rename(_indexFile!.path);
  }
}
