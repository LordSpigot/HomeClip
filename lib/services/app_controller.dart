import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/battery_info.dart';
import '../models/clip_item.dart';
import '../models/hlc.dart';
import '../models/peer.dart';
import 'battery_service.dart';
import 'device_identity_service.dart';
import 'export_service.dart';
import 'p2p_service.dart';
import 'settings_service.dart';
import 'storage_service.dart';
import 'web_server_service.dart';

/// Longest text entry HomeClip accepts (characters). Matches the limit of
/// the clipboard preview and keeps sync frames well below [maxFrameBytes].
const maxTextChars = 200000;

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

  bool _notifyScheduled = false;
  bool _disposed = false;

  // ---- Web server (never persisted: off again after the app was closed).
  WebServerService? _web;
  bool _webWanted = false;
  bool webStarting = false;
  String? webError;
  bool get webRunning => _web?.running ?? false;
  String? get webPin => webRunning ? _web!.pin : null;
  List<String> get webUrls {
    if (!webRunning) return const [];
    final addresses = p2p?.localAddresses ?? const <String>[];
    return [for (final ip in addresses) 'http://$ip:${_web!.port}'];
  }

  // ---- Battery of this device and of the peers.
  final BatteryService battery = BatteryService();
  static const lowBatteryPercent = 15;
  final Set<String> _lowBatteryWarned = {};
  final StreamController<String> _notices = StreamController.broadcast();

  /// Short messages for the UI (e.g. low-battery warnings of other devices).
  Stream<String> get notices => _notices.stream;

  BatteryInfo? get ownBattery => battery.latest;
  BatteryInfo? batteryOf(String deviceId) => p2p?.peerBattery[deviceId];
  bool batteryUnsupported(String deviceId) =>
      p2p?.batteryUnsupported.contains(deviceId) ?? false;

  Future<void> pingBatteries() async {
    await Future.wait([
      battery.refresh(),
      p2p?.pingBatteries() ?? Future<void>.value(),
    ]);
    notifyListeners();
  }

  void _onPeerBattery(PeerEndpoint peer, BatteryInfo info) {
    final level = info.level;
    final discharging = info.state == ChargeState.discharging;
    // Re-arm the warning once the device charges or is back at 20 %+
    // (hysteresis, so 15 % ↔ 16 % does not warn again and again).
    if (level == null || !discharging || level >= 20) {
      _lowBatteryWarned.remove(peer.deviceId);
      return;
    }
    final fresh = DateTime.now().toUtc().difference(info.measuredAt) <
        const Duration(minutes: 10);
    if (fresh && level <= lowBatteryPercent && _lowBatteryWarned.add(peer.deviceId)) {
      _notices.add('Akku von ${peer.name} ist niedrig: nur noch $level %');
    }
  }

  // ---- Automatic photo saving.
  Future<void> _autoSaveChain = Future<void>.value();
  String? lastAutoSave;
  String? autoSaveError;

  /// Network callbacks fire in bursts (one connect = several status updates).
  /// Collapse them into one rebuild per microtask instead of one per event.
  void _notifySoon() {
    if (_notifyScheduled || _disposed) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      _web?.contentChanged();
      if (!_disposed) notifyListeners();
    });
  }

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
  List<PeerEndpoint> get peers => p2p?.peers ?? const <PeerEndpoint>[];

  /// Human label for where an entry was created: this device, a connected
  /// peer's name, or null when the origin device is currently unknown.
  String? originLabel(ClipItem item) {
    final own = settings?.deviceId;
    if (own != null && item.originDeviceId == own) return 'Dieses Gerät';
    for (final peer in peers) {
      if (peer.deviceId == item.originDeviceId) return peer.name;
    }
    return null;
  }

  Future<void> syncNow() async {
    await p2p?.syncNow();
  }

  ThemeMode get themeMode => switch (settings?.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> initialize({void Function(String step)? onStep}) async {
    onStep?.call('Lade Ablage');
    await storage.initialize();
    storage.onPayloadWritten = _onPayloadWritten;
    onStep?.call('Erkenne Gerätenamen');
    // Device info is cosmetic: never let a slow native call block the start.
    detectedDeviceName = await deviceIdentityService
        .detectName()
        .timeout(const Duration(seconds: 5), onTimeout: () => detectedDeviceName);
    onStep?.call('Lade Einstellungen');
    settings = await settingsService.load();
    if (settings != null) {
      clock = HybridLogicalClock(settings!.deviceId);
      clock!.observeEncoded(storage.maxRevisionHlc);
    }

    if (settings != null && settings!.deviceName != detectedDeviceName) {
      onStep?.call('Speichere Einstellungen');
      settings = settings!.copyWith(deviceName: detectedDeviceName);
      await settingsService.save(settings!);
    }
    onStep?.call('Öffne Oberfläche');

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
    p2p?.settings = settings!;
    // DNS-SD service identity stays stable; the human name is exchanged in the handshake.
    notifyListeners();
  }

  Future<void> _startP2P() async {
    if (settings == null || p2p != null) return;
    final service = P2PService(
      settings: settings!,
      storage: storage,
      clock: clock!,
      onChanged: _notifySoon,
      batterySnapshot: () => battery.latest,
      onPeerBattery: _onPeerBattery,
    );
    battery.onChanged = (_) => _notifySoon();
    battery.start();
    p2p = service;
    try {
      service.seedManualTargets(await settingsService.loadManualEndpoints());
      await service.start();
      lastError = null;
    } catch (e) {
      lastError = 'P2P konnte nicht gestartet werden: $e';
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
      return await p2p!.discoverNow().timeout(const Duration(seconds: 6));
    } on TimeoutException {
      throw StateError('Gerätesuche nach 6 Sekunden abgebrochen.');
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
      lastManualConnection = '$e';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> addText(String text) async {
    final value = text.trim();
    if (value.isEmpty || settings == null) return;
    if (value.length > maxTextChars) {
      throw StateError(
        'Text ist zu lang (max. ${maxTextChars ~/ 1000}.000 Zeichen). '
        'Größere Inhalte bitte als Datei hinzufügen.',
      );
    }
    final stamp = clock!.tick();
    final item = ClipItem(
      id: const Uuid().v4(),
      kind: ClipKind.text,
      createdAt: DateTime.now().toUtc(),
      createdHlc: stamp.encode(),
      revisionHlc: stamp.encode(),
      originDeviceId: settings!.deviceId,
      text: value,
      sizeBytes: utf8.encode(value).length,
    );
    await storage.upsertLocal(item);
    _contentChanged();
    unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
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

    // Remove the picker's temp copies first: the iOS photo picker reuses
    // fixed temp names (e.g. for Live Photos), so a leftover from an earlier
    // pick can never be handed out again.
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (_) {}
    final picked = await FilePicker.pickFile(
      type: type,
      // iPhone photos are HEIC by default. Windows (and older Android) can't
      // display HEIC, so such photos arrived as an unusable file. For photos
      // iOS now hands over a broadly compatible JPEG instead.
      darwinOptions: requestedKind == ClipKind.image
          ? const DarwinOptions(
              assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
            )
          : const DarwinOptions(),
    );
    if (picked == null) return;
    if (picked.path == null) {
      throw StateError(
        'Die ausgewählte Datei hat auf diesem Gerät keinen lesbaren Pfad.',
      );
    }

    await addFileFromPath(
      picked.path!,
      fileName: picked.name,
      kind: requestedKind == ClipKind.file ? null : requestedKind,
    );
  }

  /// Adds a file from [sourcePath] (copied into HomeClip's storage). Used by
  /// the picker and by uploads through the web server. [kind] null = infer
  /// from the MIME type.
  Future<void> addFileFromPath(
    String sourcePath, {
    required String fileName,
    String? mimeType,
    ClipKind? kind,
  }) async {
    if (settings == null) throw StateError('HomeClip ist noch nicht eingerichtet.');
    final length = await File(sourcePath).length();
    final mime = mimeType ?? lookupMimeType(fileName) ?? lookupMimeType(sourcePath);
    final resolvedKind = kind ?? _kindFromMime(mime);
    final hash = await StorageService.hashFile(sourcePath);

    // Exactly the same content is already in the list: do not add a copy.
    // (This also makes a picker that hands out a stale file visible.)
    for (final existing in storage.visibleItems) {
      if (existing.sha256 == hash) {
        throw StateError(
          'Diese Datei ist schon in der Ablage („${existing.fileName ?? 'Datei'}“).',
        );
      }
    }

    final now = DateTime.now();
    final stamp = clock!.tick();
    final metadata = ClipItem(
      id: const Uuid().v4(),
      kind: resolvedKind,
      createdAt: now.toUtc(),
      createdHlc: stamp.encode(),
      revisionHlc: stamp.encode(),
      originDeviceId: settings!.deviceId,
      fileName: uniqueFileName(
        fileName,
        kind: resolvedKind,
        now: now,
        taken: {
          for (final item in storage.visibleItems)
            if (item.fileName != null) item.fileName!.toLowerCase(),
        },
      ),
      mimeType: mime,
      sizeBytes: length,
      sha256: hash,
    );
    await storage.importFile(metadata, sourcePath);
    _contentChanged();
    unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
  }

  /// Keeps the original name unless it is already used in the list. Phones
  /// often give every photo the same name ("image.jpg" from Safari, Live
  /// Photos on iOS), which made different photos indistinguishable.
  /// Photos/videos then get a date-time name, other files a "(2)" suffix.
  static String uniqueFileName(
    String original, {
    required ClipKind kind,
    required DateTime now,
    required Set<String> taken,
  }) {
    var name = original.trim().isEmpty ? 'Datei' : original.trim();
    final media = kind == ClipKind.image || kind == ClipKind.video;
    if (!taken.contains(name.toLowerCase()) && !(media && _isGenericName(name))) {
      return name;
    }
    final ext = p.extension(name);
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}.${two(now.minute)}.${two(now.second)}';
    final base = switch (kind) {
      ClipKind.image => 'Foto $stamp',
      ClipKind.video => 'Video $stamp',
      _ => p.basenameWithoutExtension(name),
    };
    name = '$base$ext';
    for (var i = 2; taken.contains(name.toLowerCase()); i++) {
      name = '$base ($i)$ext';
    }
    return name;
  }

  /// Names that say nothing about the photo: Safari ("image.jpg"), iOS
  /// edits ("FullSizeRender"), pickers' temp names, UUIDs.
  static bool _isGenericName(String name) {
    final base = p.basenameWithoutExtension(name).toLowerCase();
    return RegExp(
      r'^(image|images|photo|picture|img|bild|foto|video|movie|fullsizerender|'
      r'public\..*|image_picker.*|tmp.*|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})'
      r'( ?\(\d+\)|[-_ ]\d{1,3})?$',
    ).hasMatch(base);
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
    _contentChanged();
    unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
  }

  Future<void> downloadItem(ClipItem item) async {
    if (item.hasLocalPayload) return;
    final network = p2p;
    if (network == null) {
      throw StateError('Das HomeClip-Netzwerk ist noch nicht gestartet.');
    }
    await network.download(item.id);
    _contentChanged();
  }

  Future<void> resumeNetworking() async {
    if (p2p != null) battery.start();
    await p2p?.refreshAfterResume();
    // iOS/Android close listening sockets of suspended apps: bring the web
    // server back if the user had it on.
    if (_webWanted && !webRunning) unawaited(setWebServer(true));
  }

  /// Called when the app leaves the foreground. Only mobile platforms pause
  /// periodic work; a minimized Windows window keeps syncing (and serving).
  void pauseNetworking() {
    if (Platform.isAndroid || Platform.isIOS) {
      p2p?.pauseForBackground();
      battery.pause();
      // A suspended phone cannot answer anyway; restarted on resume.
      unawaited(_web?.stop());
    }
  }

  /// The app is being closed: the web server must not outlive it.
  Future<void> shutdown() async {
    _webWanted = false;
    await _web?.stop();
    _web = null;
  }

  void _contentChanged() {
    _web?.contentChanged();
    notifyListeners();
  }

  // ------------------------------------------------------------ web server --

  Future<void> setWebServer(bool enabled) async {
    _webWanted = enabled;
    webError = null;
    if (!enabled) {
      await _web?.stop();
      notifyListeners();
      return;
    }
    if (webRunning || webStarting) return;
    webStarting = true;
    notifyListeners();
    try {
      _web ??= WebServerService(
        storage: storage,
        deviceName: () => settings?.deviceName ?? detectedDeviceName,
        onUploadFile: (path, name, mime) =>
            addFileFromPath(path, fileName: name, mimeType: mime),
        onAddText: addText,
        onFetch: downloadItem,
      );
      await _web!.start();
    } catch (e) {
      webError = 'Webserver konnte nicht starten: $e';
      _webWanted = false;
    } finally {
      webStarting = false;
      notifyListeners();
    }
  }

  void regenerateWebPin() {
    _web?.regeneratePin();
    notifyListeners();
  }

  // ------------------------------------------------- automatic photo save --

  void _onPayloadWritten(ClipItem item) {
    final current = settings;
    if (current == null || !current.autoSavePhotos) return;
    if (!ExportService.supportsAutoSave) return;
    if (item.kind != ClipKind.image) return;
    // Own photos already are in this device's gallery.
    if (item.originDeviceId == current.deviceId) return;
    final since = current.autoSaveSince;
    if (since != null && item.createdAt.isBefore(since)) return;
    if (storage.isExported(item.id)) return;
    // One after another: avoids parallel permission dialogs on iOS.
    _autoSaveChain = _autoSaveChain.then((_) async {
      if (storage.isExported(item.id)) return;
      final latest = storage.byId(item.id);
      if (latest == null || latest.isDeleted || !latest.hasLocalPayload) return;
      try {
        await ExportService(storage).autoSavePhoto(latest);
        await storage.markExported(item.id);
        lastAutoSave = latest.fileName ?? 'Foto';
        autoSaveError = null;
      } catch (e) {
        autoSaveError = '$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), '');
      }
      _notifySoon();
    });
  }

  Future<void> setAutoSavePhotos(bool value) async {
    if (settings == null) return;
    settings = settings!.copyWith(
      autoSavePhotos: value,
      // Switching it on again starts from now, not with the whole history.
      autoSaveSince: value ? DateTime.now().toUtc() : null,
    );
    await settingsService.save(settings!);
    p2p?.settings = settings!;
    notifyListeners();
  }

  Future<void> setTheme(String value) async {
    if (settings == null) return;
    settings = settings!.copyWith(themeMode: value);
    await settingsService.save(settings!);
    p2p?.settings = settings!;
    notifyListeners();
  }

  Future<void> setAutoDownloadBytes(int value) async {
    if (settings == null) return;
    settings = settings!.copyWith(autoDownloadBytes: value);
    await settingsService.save(settings!);
    p2p?.settings = settings!;
    notifyListeners();
    // A higher limit applies right away to files that are already listed.
    unawaited(p2p?.syncNow() ?? Future<void>.value());
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(battery.dispose());
    unawaited(_notices.close());
    unawaited(_web?.stop());
    unawaited(p2p?.stop());
    super.dispose();
  }
}
