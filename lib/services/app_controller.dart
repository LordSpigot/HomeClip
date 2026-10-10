import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import '../models/clip_item.dart';
import 'p2p_service.dart';
import 'settings_service.dart';
import 'storage_service.dart';

class AppController extends ChangeNotifier {
  AppController(this.settingsService);

  final SettingsService settingsService;
  final StorageService storage = StorageService();
  AppSettings? settings;
  P2PService? p2p;
  bool initialized = false;
  String? lastError;

  List<ClipItem> get items => storage.visibleItems;
  int get peerCount => p2p?.peers.length ?? 0;

  ThemeMode get themeMode => switch (settings?.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> initialize() async {
    await storage.initialize();
    settings = await settingsService.load();
    if (settings != null) await _startP2P();
    initialized = true;
    notifyListeners();
  }

  Future<void> configureNetwork({required String key, String? deviceName}) async {
    settings = await settingsService.saveInitial(networkKey: key, deviceName: deviceName);
    await _startP2P();
    notifyListeners();
  }

  Future<void> _startP2P() async {
    if (settings == null) return;
    await p2p?.stop();
    p2p = P2PService(settings: settings!, storage: storage, onChanged: notifyListeners);
    try {
      await p2p!.start();
      lastError = null;
    } catch (e) {
      lastError = 'P2P konnte nicht gestartet werden: $e';
    }
  }

  Future<void> addText(String text) async {
    final value = text.trim();
    if (value.isEmpty || settings == null) return;
    final item = ClipItem(
      id: const Uuid().v4(),
      kind: ClipKind.text,
      createdAt: DateTime.now().toUtc(),
      originDeviceId: settings!.deviceId,
      text: value,
      sizeBytes: value.length,
    );
    await storage.upsert(item);
    notifyListeners();
    await p2p?.syncNow();
  }

  Future<bool> pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.trim().isEmpty) return false;
    await addText(text);
    return true;
  }

  Future<void> pickAndAdd(ClipKind requestedKind) async {
    if (settings == null) return;
    final type = switch (requestedKind) {
      ClipKind.image => FileType.image,
      ClipKind.video => FileType.video,
      ClipKind.file => FileType.any,
      ClipKind.text => FileType.any,
    };
    final result = await FilePicker.pickFiles(
    type: type,
    allowMultiple: false,
  );
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    if (picked.path == null) {
      throw StateError('Die ausgewählte Datei hat auf diesem Gerät keinen lesbaren Pfad.');
    }
    final file = File(picked.path!);
    final length = await file.length();
    final mime = lookupMimeType(picked.path!);
    final inferred = requestedKind == ClipKind.file ? _kindFromMime(mime) : requestedKind;
    final metadata = ClipItem(
      id: const Uuid().v4(),
      kind: inferred,
      createdAt: DateTime.now().toUtc(),
      originDeviceId: settings!.deviceId,
      fileName: picked.name,
      mimeType: mime,
      sizeBytes: length,
    );
    await storage.importFile(metadata, picked.path!);
    notifyListeners();
    await p2p?.syncNow();
  }

  ClipKind _kindFromMime(String? mime) {
    if (mime?.startsWith('image/') == true) return ClipKind.image;
    if (mime?.startsWith('video/') == true) return ClipKind.video;
    return ClipKind.file;
  }

  Future<void> copyText(ClipItem item) async {
    if (item.text != null) await Clipboard.setData(ClipboardData(text: item.text!));
  }

  Future<void> deleteItem(ClipItem item) async {
    await storage.markDeleted(item.id);
    notifyListeners();
    await p2p?.syncNow();
  }

  Future<void> downloadItem(ClipItem item) async {
    if (item.hasLocalPayload) return;
    await p2p?.download(item.id);
    notifyListeners();
  }

  Future<void> setTheme(String value) async {
    if (settings == null) return;
    settings = settings!.copyWith(themeMode: value);
    await settingsService.save(settings!);
    notifyListeners();
  }

  Future<void> updateDeviceName(String value) async {
    if (settings == null || value.trim().isEmpty) return;
    settings = settings!.copyWith(deviceName: value.trim());
    await settingsService.save(settings!);
    await _startP2P();
    notifyListeners();
  }

  Future<void> setAutoDownloadBytes(int value) async {
    if (settings == null) return;
    settings = settings!.copyWith(autoDownloadBytes: value);
    await settingsService.save(settings!);
    notifyListeners();
  }

  @override
  void dispose() {
    p2p?.stop();
    super.dispose();
  }
}
