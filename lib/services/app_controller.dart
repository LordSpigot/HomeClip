import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import '../models/clip_item.dart';
import 'device_identity_service.dart';
import 'local_network_permission_service.dart';
import 'p2p_service.dart';
import 'settings_service.dart';
import 'storage_service.dart';

class AppController extends ChangeNotifier {
  AppController(
    this.settingsService, {
    DeviceIdentityService? deviceIdentityService,
    LocalNetworkPermissionService? localNetworkPermissionService,
  })  : deviceIdentityService =
            deviceIdentityService ?? DeviceIdentityService(),
        localNetworkPermissionService =
            localNetworkPermissionService ?? LocalNetworkPermissionService();

  final SettingsService settingsService;
  final DeviceIdentityService deviceIdentityService;
  final LocalNetworkPermissionService localNetworkPermissionService;
  final StorageService storage = StorageService();

  AppSettings? settings;
  P2PService? p2p;
  bool initialized = false;
  String? lastError;
  String detectedDeviceName = 'HomeClip-Gerät';
  String iosNetworkDiagnostic = 'Noch nicht geprüft';
  String? lastManualConnection;
  String get discoveryDiagnostic => p2p?.diagnosticSummary ?? 'Netzwerk nicht gestartet';
  List<String> get localEndpoints =>
      p2p == null || p2p!.localPort == 0
          ? const []
          : p2p!.localAddresses.map((ip) => '$ip:${p2p!.localPort}').toList();

  Future<String> requestLocalNetworkAccess() async {
    iosNetworkDiagnostic = await localNetworkPermissionService.triggerIfNeeded();
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 850));
    iosNetworkDiagnostic = await localNetworkPermissionService.diagnostic();
    notifyListeners();
    return iosNetworkDiagnostic;
  }

  Future<String> connectManual(String address) async {
    if (p2p == null) throw StateError('P2P-Netzwerk ist noch nicht gestartet.');
    try {
      final message = await p2p!.connectDirect(address);
      final endpoint = address.trim().replaceFirst(RegExp(r'^homeclip://'), '');
      await settingsService.saveManualEndpoint(
        endpoint.contains(':') ? endpoint : '$endpoint:45873',
      );
      lastManualConnection = message;
      notifyListeners();
      return message;
    } catch (e) {
      lastManualConnection = '$e';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> retryDiscovery() async {
    await _startP2P();
    notifyListeners();
  }

  Future<void> refreshLocalNetworkDiagnostic() async {
    iosNetworkDiagnostic = await localNetworkPermissionService.diagnostic();
    notifyListeners();
  }


  List<ClipItem> get items => storage.visibleItems;
  int get peerCount => p2p?.peers.length ?? 0;
  String get networkStatus => p2p?.status ?? 'Nicht gestartet';

  ThemeMode get themeMode => switch (settings?.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> initialize() async {
    await storage.initialize();
    detectedDeviceName = await deviceIdentityService.detectName();
    settings = await settingsService.load();

    if (settings != null) {
      // v0.2 migration: device names are now owned by automatic detection.
      if (settings!.deviceName != detectedDeviceName) {
        settings = settings!.copyWith(deviceName: detectedDeviceName);
        await settingsService.save(settings!);
      }
      await _startP2P();
    }

    initialized = true;
    notifyListeners();
  }

  Future<void> configureNetwork({required String key}) async {
    detectedDeviceName = await deviceIdentityService.detectName();
    settings = await settingsService.saveInitial(
      networkKey: key,
      deviceName: detectedDeviceName,
    );
    await _startP2P();
    notifyListeners();
  }

  Future<void> redetectDeviceName() async {
    if (settings == null) return;
    detectedDeviceName = await deviceIdentityService.detectName();
    settings = settings!.copyWith(deviceName: detectedDeviceName);
    await settingsService.save(settings!);
    await _startP2P();
    notifyListeners();
  }

  Future<void> _startP2P() async {
    if (settings == null) return;
    await p2p?.stop();
    iosNetworkDiagnostic = await localNetworkPermissionService.triggerIfNeeded();
    p2p = P2PService(
      settings: settings!,
      storage: storage,
      onChanged: notifyListeners,
    );
    try {
      p2p!.seedManualTargets(await settingsService.loadManualEndpoints());
      await p2p!.start();
      iosNetworkDiagnostic = await localNetworkPermissionService.diagnostic();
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

    final picked = await FilePicker.pickFile(type: type);
    if (picked == null) return;
    if (picked.path == null) {
      throw StateError(
        'Die ausgewählte Datei hat auf diesem Gerät keinen lesbaren Pfad.',
      );
    }

    final file = File(picked.path!);
    final length = await file.length();
    final mime = lookupMimeType(picked.path!);
    final inferred =
        requestedKind == ClipKind.file ? _kindFromMime(mime) : requestedKind;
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
    if (item.text != null) {
      await Clipboard.setData(ClipboardData(text: item.text!));
    }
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
