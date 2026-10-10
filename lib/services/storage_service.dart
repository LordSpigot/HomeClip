import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/clip_item.dart';
import '../models/hlc.dart';
import '../models/merge_policy.dart';

class StorageService {
  Directory? _root;
  Directory? _payloadDir;
  File? _indexFile;
  final Map<String, ClipItem> _items = {};
  Future<void> _saveChain = Future<void>.value();

  /// Increases on every change. Used to cache the sync digest.
  int version = 0;

  static final RegExp _safeExtension = RegExp(r'^\.[A-Za-z0-9]{1,12}$');
  static final RegExp _unsafeIdChars = RegExp(r'[^A-Za-z0-9-]');

  Future<void> initialize({Directory? baseDirectory}) async {
    final base = baseDirectory ?? await getApplicationSupportDirectory();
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
        final backup = File(
          '${_indexFile!.path}.broken-${DateTime.now().millisecondsSinceEpoch}',
        );
        await _indexFile!.copy(backup.path);
      }
    }
  }

  List<ClipItem> get visibleItems {
    final result = _items.values.where((e) => !e.isDeleted).toList();
    result.sort((a, b) {
      final byClock = HlcStamp.compareEncoded(b.createdHlc, a.createdHlc);
      return byClock != 0 ? byClock : b.id.compareTo(a.id);
    });
    return result;
  }

  List<ClipItem> get allItems => _items.values.toList(growable: false);

  ClipItem? byId(String id) => _items[id];

  String? get maxRevisionHlc {
    String? max;
    for (final item in _items.values) {
      if (max == null || HlcStamp.compareEncoded(item.revisionHlc, max) > 0) {
        max = item.revisionHlc;
      }
    }
    return max;
  }

  String? payloadPath(ClipItem item) {
    if (item.localFileName == null) return null;
    return p.join(_payloadDir!.path, item.localFileName!);
  }

  /// Local payload file name. Ids and extensions come from other peers, so
  /// they are sanitised to keep every payload inside the payload folder.
  String _localNameFor(ClipItem item, [String? sourcePath]) {
    final id = item.id.replaceAll(_unsafeIdChars, '_');
    final ext = p.extension(item.fileName ?? sourcePath ?? '');
    return '$id${_safeExtension.hasMatch(ext) ? ext : '.bin'}';
  }

  Future<void> upsertLocal(ClipItem item) async {
    final existing = _items[item.id];
    if (existing != null &&
        HlcStamp.compareEncoded(item.revisionHlc, existing.revisionHlc) < 0) {
      return;
    }
    _items[item.id] = item;
    await _saveIndex();
  }

  /// Merges one metadata record received from another equal peer.
  ///
  /// There is no master: the record with the newer HLC revision wins. Local
  /// payload availability is device-local and is preserved when the metadata
  /// itself is replaced. Tombstones therefore beat stale live records and stop
  /// an offline peer from resurrecting a deleted item later.
  Future<bool> mergeRemote(ClipItem incoming) async {
    final changed = await mergeRemoteBatch([incoming]);
    return changed.contains(incoming.id);
  }

  Future<Set<String>> mergeRemoteBatch(Iterable<ClipItem> incomingItems) async {
    final changedIds = <String>{};
    for (final incoming in incomingItems) {
      final existing = _items[incoming.id];
      if (existing == null) {
        _items[incoming.id] = incoming.copyWith(clearLocalFileName: true);
        changedIds.add(incoming.id);
        continue;
      }

      if (!MergePolicy.incomingWins(existing, incoming)) continue;

      if (incoming.isDeleted) {
        await _deleteLocalPayload(existing);
        _items[incoming.id] = incoming.copyWith(clearLocalFileName: true);
      } else {
        _items[incoming.id] = ClipItem(
          id: incoming.id,
          kind: incoming.kind,
          createdAt: incoming.createdAt,
          createdHlc: incoming.createdHlc,
          revisionHlc: incoming.revisionHlc,
          originDeviceId: incoming.originDeviceId,
          text: incoming.text,
          fileName: incoming.fileName,
          mimeType: incoming.mimeType,
          sizeBytes: incoming.sizeBytes,
          localFileName: existing.localFileName,
          deletedAt: null,
        );
      }
      changedIds.add(incoming.id);
    }
    if (changedIds.isNotEmpty) await _saveIndex();
    return changedIds;
  }

  Future<ClipItem> importFile(ClipItem metadata, String sourcePath) async {
    final localName = _localNameFor(metadata, sourcePath);
    final destination = File(p.join(_payloadDir!.path, localName));
    await File(sourcePath).copy(destination.path);
    final item = metadata.copyWith(localFileName: localName);
    _items[item.id] = item;
    await _saveIndex();
    return item;
  }

  /// Streams a downloaded payload to disk. Returns null when the item was
  /// deleted or replaced meanwhile. On stream errors the partial file is
  /// removed and the error is rethrown.
  Future<ClipItem?> writePayload(
    ClipItem metadata,
    Stream<List<int>> chunks,
  ) async {
    final localName = _localNameFor(metadata);
    final destination = File(p.join(_payloadDir!.path, localName));
    final temp = File('${destination.path}.part');
    final sink = temp.openWrite();
    try {
      await sink.addStream(chunks);
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
      rethrow;
    }

    final current = _items[metadata.id];
    if (current == null ||
        current.isDeleted ||
        HlcStamp.compareEncoded(current.revisionHlc, metadata.revisionHlc) > 0) {
      if (await temp.exists()) await temp.delete();
      return null;
    }

    if (await destination.exists()) await destination.delete();
    await temp.rename(destination.path);
    final item = current.copyWith(localFileName: localName);
    _items[item.id] = item;
    await _saveIndex();
    return item;
  }

  Future<void> markDeleted(String id, {required String revisionHlc}) async {
    final item = _items[id];
    if (item == null) return;
    if (HlcStamp.compareEncoded(revisionHlc, item.revisionHlc) <= 0) return;
    await _deleteLocalPayload(item);
    _items[id] = item.copyWith(
      clearLocalFileName: true,
      deletedAt: DateTime.now().toUtc(),
      revisionHlc: revisionHlc,
    );
    await _saveIndex();
  }

  Future<void> _deleteLocalPayload(ClipItem item) async {
    final path = payloadPath(item);
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  /// Saves are serialised: several sync sessions may merge at the same time
  /// and must not write the same temp file concurrently.
  Future<void> _saveIndex() {
    version++;
    final next = _saveChain.then((_) => _writeIndex());
    _saveChain = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _writeIndex() async {
    final json = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    final temp = File('${_indexFile!.path}.tmp');
    await temp.writeAsString(json, flush: true);
    if (await _indexFile!.exists()) await _indexFile!.delete();
    await temp.rename(_indexFile!.path);
  }
}
