import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;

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

  // Sorted list for the UI, rebuilt only after a mutation. The getter used to
  // sort (and re-parse every HLC stamp) on every single widget rebuild.
  List<ClipItem>? _visibleCache;

  // Full sync happens periodically; serialize unchanged metadata just once
  // per mutation instead of allocating new maps for every peer every 20 s.
  List<Map<String, dynamic>>? _networkCache;

  // Delta sync (protocol 5): every change of an entry's network state
  // (revision or "has file") gets a new sequence number. Peers ask for
  // "everything after number N" instead of the complete list. Numbers live
  // only in memory; [syncEpoch] changes on every start, so peers notice a
  // restart and fall back to one full exchange.
  final String syncEpoch = _randomEpoch();
  int _syncSeq = 0;
  bool _seqDirty = true;
  final Map<String, int> _seqOf = {};
  final Map<String, String> _fingerprintOf = {};

  static String _randomEpoch() {
    final random = Random.secure();
    return List.generate(8, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  void _refreshSeq() {
    if (!_seqDirty) return;
    _seqDirty = false;
    for (final item in _items.values) {
      final fingerprint = jsonEncode(item.toNetworkJson());
      if (_fingerprintOf[item.id] != fingerprint) {
        _fingerprintOf[item.id] = fingerprint;
        _seqOf[item.id] = ++_syncSeq;
      }
    }
  }

  /// Current change number of this device's state.
  int get syncSeq {
    _refreshSeq();
    return _syncSeq;
  }

  /// Network records changed after [seq] (all records for 0).
  List<Map<String, dynamic>> changesSince(int seq) {
    _refreshSeq();
    if (seq <= 0) return networkSnapshot;
    return [
      for (final item in _items.values)
        if ((_seqOf[item.id] ?? 0) > seq) item.toNetworkJson(),
    ];
  }

  // Index writes are serialized and coalesced: concurrent merges, downloads
  // and local edits used to write the same .tmp file in parallel, which on
  // Windows fails with "file in use" and can leave a broken index.
  Future<void>? _saveRunning;
  bool _saveAgain = false;

  /// Called after a payload received from another device was stored
  /// completely (pull or push). Used for "save new photos to the gallery".
  void Function(ClipItem item)? onPayloadWritten;

  /// Called with entries from other devices that were not known before
  /// (used for "neuer Eintrag" notifications).
  void Function(List<ClipItem> items)? onNewRemoteItems;

  // Ids already copied into Photos/Gallery/Pictures (device-local).
  final Set<String> _exported = {};
  File? _exportedFile;

  bool isExported(String id) => _exported.contains(id);

  /// Scratch folder for browser uploads (emptied on every start).
  Future<Directory> webUploadDirectory() async {
    final dir = Directory(p.join(_root!.path, 'web-uploads'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> markExported(String id) async {
    if (!_exported.add(id) || _exportedFile == null) return;
    try {
      await _exportedFile!.writeAsString(jsonEncode(_exported.toList()), flush: true);
    } catch (_) {
      // Worst case a photo is saved twice after a restart.
    }
  }

  Future<void> initialize() async {
    final base = await getApplicationSupportDirectory();
    _root = Directory(p.join(base.path, 'homeclip'));
    _payloadDir = Directory(p.join(_root!.path, 'payloads'));
    _indexFile = File(p.join(_root!.path, 'index.json'));
    await _payloadDir!.create(recursive: true);
    // Leftovers of an interrupted browser upload.
    try {
      final uploads = Directory(p.join(_root!.path, 'web-uploads'));
      if (await uploads.exists()) await uploads.delete(recursive: true);
      final scratch = Directory(p.join(_root!.path, 'scratch'));
      if (await scratch.exists()) await scratch.delete(recursive: true);
    } catch (_) {}
    _exportedFile = File(p.join(_root!.path, 'gallery_saved.json'));
    try {
      if (await _exportedFile!.exists()) {
        final raw = jsonDecode(await _exportedFile!.readAsString()) as List<dynamic>;
        _exported.addAll(raw.whereType<String>());
      }
    } catch (_) {}
    if (await _indexFile!.exists()) {
      try {
        final raw = jsonDecode(await _indexFile!.readAsString()) as List<dynamic>;
        for (final entry in raw) {
          final item = ClipItem.fromJson(Map<String, dynamic>.from(entry as Map));
          _items[item.id] = item;
        }
        _visibleCache = null;
      } catch (_) {
        final backup = File(
          '${_indexFile!.path}.broken-${DateTime.now().millisecondsSinceEpoch}',
        );
        await _indexFile!.copy(backup.path);
      }
    }
  }

  List<ClipItem> get visibleItems =>
      _visibleCache ??= _sortedVisible();

  List<ClipItem> _sortedVisible() {
    final result = _items.values.where((e) => !e.isDeleted).toList();
    result.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      final byClock = HlcStamp.compareEncoded(b.createdHlc, a.createdHlc);
      return byClock != 0 ? byClock : b.id.compareTo(a.id);
    });
    return List.unmodifiable(result);
  }

  List<ClipItem> get allItems => _items.values.toList(growable: false);

  /// Space used on this device by HomeClip entries (files + texts).
  StorageUsage get usage {
    var files = 0;
    var texts = 0;
    var fileCount = 0;
    for (final item in _items.values) {
      if (item.isDeleted) continue;
      if (item.isText) {
        texts += item.text?.length ?? 0;
      } else if (item.localFileName != null) {
        files += item.sizeBytes;
        fileCount++;
      }
    }
    return StorageUsage(fileBytes: files, textBytes: texts, fileCount: fileCount);
  }

  /// Thumbnails (video previews) live here; safe to delete any time.
  Future<Directory> thumbnailDirectory() async {
    final dir = Directory(p.join(_root!.path, 'thumbnails'));
    await dir.create(recursive: true);
    return dir;
  }

  /// Scratch folder for ZIP archives of folders being added.
  Future<Directory> scratchDirectory() async {
    final dir = Directory(p.join(_root!.path, 'scratch'));
    await dir.create(recursive: true);
    return dir;
  }

  List<Map<String, dynamic>> get networkSnapshot =>
      _networkCache ??= List<Map<String, dynamic>>.unmodifiable(
        _items.values.map((item) => item.toNetworkJson()),
      );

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
    final added = <ClipItem>[];
    for (final incoming in incomingItems) {
      final existing = _items[incoming.id];
      if (existing == null) {
        _items[incoming.id] = incoming.copyWith(clearLocalFileName: true);
        changedIds.add(incoming.id);
        if (!incoming.isDeleted) added.add(incoming);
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
          sha256: incoming.sha256 ?? existing.sha256,
          savedBy: incoming.savedBy ?? existing.savedBy,
          savedByName: incoming.savedByName ?? existing.savedByName,
          copiedBy: incoming.copiedBy ?? existing.copiedBy,
          copiedByName: incoming.copiedByName ?? existing.copiedByName,
          pinned: incoming.pinned,
        );
      }
      changedIds.add(incoming.id);
    }
    if (changedIds.isNotEmpty) await _saveIndex();
    if (added.isNotEmpty) {
      try {
        onNewRemoteItems?.call(added);
      } catch (_) {}
    }
    return changedIds;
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

  Future<ClipItem?> writePayload(
    ClipItem metadata,
    Stream<List<int>> chunks,
  ) async {
    final ext = p.extension(metadata.fileName ?? '');
    final localName = '${metadata.id}${ext.isEmpty ? '.bin' : ext}';
    final destination = File(p.join(_payloadDir!.path, localName));
    final temp = File('${destination.path}.part');
    final sink = temp.openWrite();
    final digest = _DigestSink();
    final hasher = crypto.sha256.startChunkedConversion(digest);
    var written = 0;
    Object? failure;
    try {
      await for (final chunk in chunks) {
        sink.add(chunk);
        hasher.add(chunk);
        written += chunk.length;
      }
      await sink.flush();
    } catch (e) {
      failure = e;
    } finally {
      await sink.close();
      hasher.close();
    }

    // Never keep a truncated transfer: an interrupted download must not be
    // shown (or re-shared to other peers) as a complete file.
    if (failure == null &&
        metadata.sizeBytes > 0 &&
        written != metadata.sizeBytes) {
      failure = StateError(
        'Unvollständige Übertragung ($written von ${metadata.sizeBytes} Bytes).',
      );
    }
    // Content check: the bytes must be exactly the file that was added on
    // the other device. Rejects any mix-up between two transfers.
    final expected = metadata.sha256 ?? _items[metadata.id]?.sha256;
    if (failure == null && expected != null && digest.value?.toString() != expected) {
      failure = StateError('Prüfsumme stimmt nicht – Datei wird erneut übertragen.');
    }
    if (failure != null) {
      if (await temp.exists()) await temp.delete();
      throw failure;
    }

    final current = _items[metadata.id];
    if (current == null ||
        current.isDeleted ||
        HlcStamp.compareEncoded(current.revisionHlc, metadata.revisionHlc) > 0) {
      if (await temp.exists()) await temp.delete();
      return null;
    }

    await _replaceFile(temp, destination);
    final item = current.copyWith(localFileName: localName);
    _items[item.id] = item;
    await _saveIndex();
    try {
      onPayloadWritten?.call(item);
    } catch (_) {}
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
    try {
      final thumb = File(p.join(_root!.path, 'thumbnails', '${item.id}.jpg'));
      if (await thumb.exists()) await thumb.delete();
    } catch (_) {}
  }

  Future<void> _saveIndex() {
    _visibleCache = null;
    _networkCache = null;
    _seqDirty = true;
    if (_indexFile == null) return Future<void>.value();
    final running = _saveRunning;
    if (running != null) {
      // A write is in progress: schedule exactly one more with the newest
      // state instead of writing in parallel.
      _saveAgain = true;
      return running;
    }
    final future = _saveLoop();
    _saveRunning = future;
    return future;
  }

  Future<void> _saveLoop() async {
    try {
      do {
        _saveAgain = false;
        await _writeIndexOnce();
      } while (_saveAgain);
    } finally {
      _saveRunning = null;
    }
  }

  Future<void> _writeIndexOnce() async {
    final json = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    final temp = File('${_indexFile!.path}.tmp');
    await temp.writeAsString(json, flush: true);
    await _replaceFile(temp, _indexFile!);
  }

  /// SHA-256 (hex) of a local file, streamed (no full copy in memory).
  /// Runs in a background isolate, so hashing a large video never
  /// stutters the UI.
  static Future<String> hashFile(String path) => Isolate.run(() => _hash(path));

  static Future<String> _hash(String path) async =>
      (await crypto.sha256.bind(File(path).openRead()).first).toString();

  /// Atomic replace where the OS allows it. File.rename replaces an existing
  /// target on Android/iOS (POSIX) and Windows (MoveFileEx); the delete
  /// fallback only runs if a platform refuses to overwrite.
  static Future<void> _replaceFile(File source, File target) async {
    try {
      await source.rename(target.path);
    } on FileSystemException {
      if (await target.exists()) await target.delete();
      await source.rename(target.path);
    }
  }
}

class _DigestSink implements Sink<crypto.Digest> {
  crypto.Digest? value;

  @override
  void add(crypto.Digest data) => value = data;

  @override
  void close() {}
}

class StorageUsage {
  const StorageUsage({required this.fileBytes, required this.textBytes, required this.fileCount});
  final int fileBytes;
  final int textBytes;
  final int fileCount;
  int get totalBytes => fileBytes + textBytes;
}
