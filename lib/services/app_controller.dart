import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import '../models/clip_item.dart';
import '../models/hlc.dart';
import 'device_identity_service.dart';
import 'p2p_service.dart';
import 'settings_service.dart';
import 'storage_service.dart';

class AppController extends ChangeNotifier {
  AppController(
    this.settingsService, {
    DeviceIdentityService? deviceIdentityService,
  }) : deviceIdentityService =
            deviceIdentityService ?? DeviceIdentityService();

  final SettingsService settingsService;
  final DeviceIdentityService deviceIdentityService;
  final StorageService storage = StorageService();

  HybridLogicalClock? clock;
  AppSettings? settings;
  P2PService? p2p;
  bool initialized = false;
  bool networkStarting = false;
  String? lastError;
  String detectedDeviceName = 'HomeClip-Gerät';
  String? lastManualConnection;
  DateTime? _backgroundSince;

  String get discoveryDiagnostic =>
      p2p?.diagnosticSummary ?? 'Netzwerk noch nicht gestartet';
  List<String> get localEndpoints =>
      p2p == null || p2p!.localPort == 0
          ? const []
          : p2p!.localAddresses
              .map((ip) => '$ip:${p2p!.localPort}')
              .toList();
  List<ClipItem> get items => storage.visibleItems;
  int get peerCount => p2p?.peers.length ?? 0;
  String get networkStatus => p2p?.status ?? 'Noch nicht gestartet';
  bool get scanning => p2p?.scanning ?? false;
  bool get syncing => p2p?.syncing ?? false;

  bool isDownloading(ClipItem item) => p2p?.isDownloading(item.id) ?? false;
  double? downloadProgress(ClipItem item) => p2p?.downloadProgress(item.id);

  /// Human name of the device that created [item], when known.
  String? originLabel(ClipItem item) {
    if (settings != null && item.originDeviceId == settings!.deviceId) {
      return 'Dieses Gerät';
    }
    return p2p?.deviceNameFor(item.originDeviceId);
  }

  static String describeError(Object error) {
    if (error is FormatException) return error.message;
    if (error is StateError) return error.message;
    return '$error';
  }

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
      clock = HybridLogicalClock(settings!.deviceId);
      clock!.observeEncoded(storage.maxRevisionHlc);
    }

    if (settings != null && settings!.deviceName != detectedDeviceName) {
      settings = settings!.copyWith(deviceName: detectedDeviceName);
      await settingsService.save(settings!);
    }

    // Important on iOS: do NOT perform local-network operations before the
    // Flutter UI is visible. Apple may deny an undetermined Local Network
    // request while the app is not active without presenting the permission
    // alert. main.dart starts networking after the first rendered frame.
    initialized = true;
    notifyListeners();
  }

  Future<void> startNetworkingAfterUi() async {
    if (settings == null || p2p != null || networkStarting) return;
    networkStarting = true;
    notifyListeners();
    try {
      await _startP2P();
    } finally {
      networkStarting = false;
      notifyListeners();
    }
  }

  Future<void> configureNetwork({required String key}) async {
    detectedDeviceName = await deviceIdentityService.detectName();
    settings = await settingsService.saveInitial(
      networkKey: key,
      deviceName: detectedDeviceName,
    );
    clock = HybridLogicalClock(settings!.deviceId);
    clock!.observeEncoded(storage.maxRevisionHlc);
    // This is user initiated while the app is foregrounded, so it is also a
    // good moment for iOS to present Local Network privacy.
    await startNetworkingAfterUi();
    notifyListeners();
  }

  Future<void> redetectDeviceName() async {
    if (settings == null) return;
    detectedDeviceName = await deviceIdentityService.detectName();
    settings = settings!.copyWith(deviceName: detectedDeviceName);
    await settingsService.save(settings!);
    // DNS-SD service identity stays stable; the human name is exchanged in the handshake.
    p2p?.updateSettings(settings!);
    notifyListeners();
  }

  Future<void> _startP2P() async {
    if (settings == null || p2p != null) return;
    final service = P2PService(
      settings: settings!,
      storage: storage,
      clock: clock!,
      onChanged: notifyListeners,
    );
    p2p = service;
    try {
      service.seedManualTargets(await settingsService.loadManualEndpoints());
      await service.start();
      lastError = null;
    } catch (e) {
      lastError = 'Netzwerk konnte nicht gestartet werden: ${describeError(e)}';
      p2p = null;
    }
    notifyListeners();
  }

  Future<String> scanLocalNetwork() async {
    if (p2p == null) {
      await startNetworkingAfterUi();
    }
    if (p2p == null) {
      throw StateError(lastError ?? 'P2P-Netzwerk konnte nicht gestartet werden.');
    }
    try {
      return await p2p!.discoverNow().timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw StateError(
        'Prüfung nach 12 Sekunden abgebrochen. Die Suche läuft im Hintergrund weiter.',
      );
    }
  }

  Future<String> connectManual(String address) async {
    if (p2p == null) {
      await startNetworkingAfterUi();
    }
    if (p2p == null) {
      throw StateError('P2P-Netzwerk ist noch nicht gestartet.');
    }
    try {
      final message = await p2p!.connectDirect(address);
      final endpoint = address.trim().replaceFirst(RegExp(r'^homeclip://'), '');
      await settingsService.saveManualEndpoint(
        endpoint.contains(':')
            ? endpoint
            : '$endpoint:${P2PService.fixedPort}',
      );
      lastManualConnection = message;
      notifyListeners();
      return message;
    } catch (e) {
      lastManualConnection = describeError(e);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> addText(String text) async {
    final value = text.trim();
    if (value.isEmpty || settings == null) return;
    final stamp = clock!.tick();
    final item = ClipItem(
      id: const Uuid().v4(),
      kind: ClipKind.text,
      createdAt: DateTime.now().toUtc(),
      createdHlc: stamp.encode(),
      revisionHlc: stamp.encode(),
      originDeviceId: settings!.deviceId,
      text: value,
      sizeBytes: value.length,
    );
    await storage.upsertLocal(item);
    notifyListeners();
    unawaited(p2p?.notifyPeers() ?? Future<void>.value());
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
    final stamp = clock!.tick();
    final metadata = ClipItem(
      id: const Uuid().v4(),
      kind: inferred,
      createdAt: DateTime.now().toUtc(),
      createdHlc: stamp.encode(),
      revisionHlc: stamp.encode(),
      originDeviceId: settings!.deviceId,
      fileName: picked.name,
      mimeType: mime,
      sizeBytes: length,
    );
    await storage.importFile(metadata, picked.path!);
    notifyListeners();
    unawaited(p2p?.notifyPeers() ?? Future<void>.value());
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
    await storage.markDeleted(
      item.id,
      revisionHlc: clock!.tick().encode(),
    );
    notifyListeners();
    unawaited(p2p?.notifyPeers() ?? Future<void>.value());
  }

  Future<void> downloadItem(ClipItem item) async {
    if (item.hasLocalPayload) return;
    final service = p2p;
    if (service == null) {
      throw StateError('Das Netzwerk ist noch nicht gestartet.');
    }
    await service.download(item.id);
    notifyListeners();
  }

  void appBackgrounded() {
    _backgroundSince ??= DateTime.now();
  }

  Future<void> resumeNetworking() async {
    final since = _backgroundSince;
    _backgroundSince = null;
    if (p2p == null) {
      await startNetworkingAfterUi();
      return;
    }
    await p2p!.refreshAfterResume(
      backgroundFor: since == null ? null : DateTime.now().difference(since),
    );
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
    p2p?.updateSettings(settings!);
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(p2p?.stop());
    super.dispose();
  }
}
