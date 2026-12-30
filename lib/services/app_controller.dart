import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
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
import 'desktop_service.dart';
import 'device_identity_service.dart';
import 'export_service.dart';
import 'file_clipboard_service.dart';
import 'keep_alive_service.dart';
import 'notification_service.dart';
import 'share_inbox_service.dart';
import 'p2p_service.dart';
import 'secure_codec.dart';
import 'settings_service.dart';
import 'storage_service.dart';
import 'thumbnail_service.dart';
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

  /// One-time "scan = logged in" address for the QR code (10 min valid).
  String? webQuickLoginUrl(String url) => webRunning ? _web!.quickLoginUrl(url) : null;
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

  // ---- Android: keep serving new files while in the background.
  final KeepAliveService keepAlive = KeepAliveService();
  static const keepAliveLimit = Duration(minutes: 30);
  Timer? _keepAliveTimer;
  DateTime? _keepAliveSince;
  bool _inBackground = false;

  /// Own files added recently that no other device has yet.
  List<ClipItem> get pendingDeliveries {
    final own = settings?.deviceId;
    final network = p2p;
    if (own == null) return const [];
    final cutoff = DateTime.now().toUtc().subtract(keepAliveLimit);
    return [
      for (final item in storage.visibleItems)
        if (!item.isText &&
            item.originDeviceId == own &&
            item.hasLocalPayload &&
            item.savedBy == null &&
            item.createdAt.isAfter(cutoff) &&
            !(network?.deliveredIds.contains(item.id) ?? false))
          item,
    ];
  }

  void _onLocalFileAdded() {
    if (!keepAlive.supported) return;
    // Started while HomeClip is in the foreground: Android does not allow
    // starting a foreground service once the app is in the background.
    _keepAliveSince ??= DateTime.now();
    unawaited(_updateKeepAlive());
    _keepAliveTimer ??= Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_updateKeepAlive()),
    );
  }

  Future<void> _updateKeepAlive() async {
    final pending = pendingDeliveries.length;
    final since = _keepAliveSince;
    final expired = since != null && DateTime.now().difference(since) > keepAliveLimit;
    if (pending == 0 || expired) {
      _keepAliveTimer?.cancel();
      _keepAliveTimer = null;
      _keepAliveSince = null;
      await keepAlive.stop();
      // Delivered while in the background: now pause like usual.
      if (_inBackground) _pauseMobile();
      return;
    }
    await keepAlive.show(pending);
  }

  // ---- Windows: notification area, close-to-tray, autostart.
  DesktopService? desktop;
  bool autostart = false;

  /// Called from main() on Windows. [startedHidden] = autostart with
  /// "--minimized" (only the tray symbol is visible).
  Future<void> startDesktop({required bool startedHidden}) async {
    if (!DesktopService.supported || desktop != null) return;
    desktop = DesktopService(
      onSyncRequested: syncNow,
      onQuit: shutdown,
    );
    await desktop!.start(startedHidden: startedHidden);
    autostart = await desktop!.autostartEnabled();
    notifyListeners();
  }

  Future<void> setAutostart(bool value) async {
    final service = desktop;
    if (service == null) return;
    await service.setAutostart(value);
    autostart = await service.autostartEnabled();
    notifyListeners();
  }

  // ---- Notifications for entries from other devices.
  late final NotificationService notifications =
      NotificationService(onOpen: () => unawaited(desktop?.showWindow()));

  /// HomeClip is visible to the user right now (no notification needed).
  bool get _inFront {
    if (Platform.isWindows) return desktop?.windowActive ?? true;
    return !_inBackground;
  }

  void _onNewRemoteItems(List<ClipItem> added) {
    // Texts and links are complete with their metadata: clipboard right away.
    for (final item in added) {
      if (item.isText) _maybeAutoCopy(item);
    }
    final current = settings;
    if (current == null || !current.notifyNewItems || _inFront) return;
    // The first sync with a new device brings its whole history: only
    // announce entries that were created in the last few minutes.
    final recent = DateTime.now().toUtc().subtract(const Duration(minutes: 10));
    final fresh = added
        .where((i) => i.originDeviceId != current.deviceId && i.createdAt.toUtc().isAfter(recent))
        .toList();
    if (fresh.isEmpty) return;
    final origins = fresh.map((i) => i.originDeviceId).toSet();
    String? from;
    if (origins.length == 1) {
      for (final peer in peers) {
        if (peer.deviceId == origins.first) from = peer.name;
      }
    }
    notifications.notifyNew(fresh, from: from);
  }

  Future<void> setNotifyNewItems(bool value) async {
    if (settings == null) return;
    settings = settings!.copyWith(notifyNewItems: value);
    await settingsService.save(settings!);
    p2p?.settings = settings!;
    notifyListeners();
    if (value) unawaited(notifications.requestPermission());
  }

  /// Prepares notifications once the home screen is visible (the
  /// permission prompt must not appear before the UI).
  void startNotifications() {
    if (settings?.notifyNewItems ?? false) {
      unawaited(notifications.requestPermission());
    } else {
      unawaited(notifications.initialize());
    }
  }

  // ---- "Teilen -> HomeClip" from other apps.
  ShareInboxService? _shareInbox;

  /// Starts receiving shared content (call once the home screen is shown).
  void startShareInbox() {
    if (_shareInbox != null || settings == null) return;
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    _shareInbox = ShareInboxService(onShared: importShared)..start();
  }

  /// Adds everything another app shared with HomeClip.
  Future<void> importShared(List<SharedPayload> items, {String verb = 'geteilt'}) async {
    var files = 0;
    var texts = 0;
    final skipped = <String>[];
    for (final item in items) {
      try {
        if (item.isText) {
          await addText(item.text!);
          texts++;
        } else {
          await addFileFromPath(item.path!, fileName: item.name ?? 'Datei', mimeType: item.mimeType, push: false);
          files++;
        }
      } catch (e) {
        skipped.add('$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), ''));
      }
    }
    if (files > 0) unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
    final parts = <String>[
      if (files == 1) '1 Datei $verb',
      if (files > 1) '$files Dateien $verb',
      if (texts == 1) 'Text $verb',
      if (texts > 1) '$texts Texte $verb',
      if (skipped.isNotEmpty) skipped.first,
    ];
    if (parts.isNotEmpty) _notices.add(parts.join(' · '));
  }

  /// Windows: files dragged into the window.
  Future<void> addDroppedPaths(List<String> paths) async {
    final files = <SharedPayload>[];
    final folders = <String>[];
    for (final path in paths) {
      if (await FileSystemEntity.isDirectory(path)) {
        folders.add(path);
      } else {
        files.add(SharedPayload.file(path, p.basename(path), null));
      }
    }
    if (files.isNotEmpty) await importShared(files, verb: 'hinzugefügt');
    for (final folder in folders) {
      try {
        _notices.add(await addFolder(folder));
      } catch (e) {
        _notices.add('$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), ''));
      }
    }
  }

  /// True while a folder is being packed into a ZIP (shown in the UI).
  String? zipping;

  /// Lets the user pick a folder and adds it as one ZIP entry.
  Future<String?> pickFolder() async {
    if (settings == null) return null;
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Ordner für HomeClip wählen');
    if (path == null) return null;
    return addFolder(path);
  }

  /// Packs [folderPath] into "`Ordnername.zip`" (in a background isolate)
  /// and adds that as a file entry. Photos/videos are stored uncompressed
  /// (they do not get smaller), everything else is compressed.
  Future<String> addFolder(String folderPath) async {
    if (settings == null) throw StateError('HomeClip ist noch nicht eingerichtet.');
    final dir = Directory(folderPath);
    final name = p.basename(p.normalize(folderPath)).trim();
    final zipName = '${name.isEmpty ? 'Ordner' : name}.zip';
    try {
      // Listing fails e.g. for Android folders the app may not read.
      final any = await dir.list(recursive: true).any((e) => e is File);
      if (!any) {
        throw StateError(
          'Im Ordner „$name“ sind keine Dateien, die HomeClip lesen darf. '
          'Wähle stattdessen die Dateien darin aus.',
        );
      }
    } on FileSystemException {
      throw StateError(
        'Auf den Ordner „$name“ darf HomeClip nicht zugreifen. '
        'Wähle stattdessen die Dateien darin aus.',
      );
    }
    final scratch = await storage.scratchDirectory();
    final target = p.join(scratch.path, '${DateTime.now().microsecondsSinceEpoch}', zipName);
    await Directory(p.dirname(target)).create(recursive: true);
    zipping = name;
    notifyListeners();
    try {
      await _zipInBackground(folderPath, target);
      final size = await File(target).length();
      await addFileFromPath(target, fileName: zipName, mimeType: 'application/zip', kind: ClipKind.file);
      return 'Ordner „$name“ als ZIP hinzugefügt (${_formatBytes(size)})';
    } finally {
      zipping = null;
      notifyListeners();
      try {
        await Directory(p.dirname(target)).delete(recursive: true);
      } catch (_) {}
    }
  }

  static Future<void> _zipInBackground(String folder, String target) =>
      Isolate.run(() => _zipFolder(folder, target));

  static Future<void> _zipFolder(String folder, String target) async {
    const stored = {'.jpg', '.jpeg', '.png', '.heic', '.heif', '.webp', '.gif', '.mp4', '.mov',
      '.m4v', '.mkv', '.webm', '.zip', '.7z', '.rar', '.gz', '.mp3', '.m4a', '.aac'};
    final encoder = ZipFileEncoder()..create(target);
    try {
      final root = Directory(folder);
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final relative = p.relative(entity.path, from: folder).replaceAll(r'\', '/');
        // Hidden system files (.DS_Store, Thumbs.db) are not worth sending.
        final base = p.basename(relative);
        if (base == '.DS_Store' || base.toLowerCase() == 'thumbs.db' || base == 'desktop.ini') continue;
        final level = stored.contains(p.extension(base).toLowerCase())
            ? ZipFileEncoder.store
            : ZipFileEncoder.gzip;
        await encoder.addFile(entity, relative, level);
      }
    } finally {
      await encoder.close();
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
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

  /// Sync button / F5 (0.15+): reconnects first, so one tap is enough.
  Future<String> syncInteractive() async {
    if (p2p == null) await startNetworkingAfterUi();
    final network = p2p;
    if (network == null) {
      throw StateError(lastError ?? 'HomeClip-Netzwerk ist nicht gestartet.');
    }
    try {
      return await network.syncInteractive().timeout(const Duration(seconds: 25));
    } on TimeoutException {
      return 'Synchronisierung läuft im Hintergrund weiter.';
    } finally {
      _contentChanged();
    }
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
    storage.onNewRemoteItems = _onNewRemoteItems;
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
    try {
      viewMode = await settingsService.loadViewMode().timeout(const Duration(seconds: 2));
    } catch (_) {}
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

  /// Public room label of the network key (diagnostics).
  String get roomHash => p2p?.keys.roomHash ?? '…';

  /// Argon2-derived network keys, cached per device (derivation takes
  /// about a second on a phone, so it runs only once per key).
  Future<NetworkKeys> _networkKeys(String networkKey) async {
    final fingerprint = NetworkKeys.fingerprint(networkKey);
    final cached = await settingsService.loadDerivedKey(fingerprint);
    if (cached != null) return NetworkKeys.fromCipherKey(Uint8List.fromList(cached));
    final keys = await NetworkKeys.derive(networkKey);
    await settingsService.saveDerivedKey(fingerprint, keys.cipherKey);
    return keys;
  }

  Future<void> _startP2P() async {
    if (settings == null || p2p != null) return;
    _scheduleCleanup();
    final keys = await _networkKeys(settings!.networkKey);
    if (settings == null || p2p != null) return;
    final service = P2PService(
      keys: keys,
      settings: settings!,
      storage: storage,
      clock: clock!,
      onChanged: _notifySoon,
      batterySnapshot: () => battery.latest,
      onPeerBattery: _onPeerBattery,
      onPeersRemembered: (peers) => unawaited(settingsService.saveKnownPeers(peers)),
    );
    battery.onChanged = (_) => _notifySoon();
    battery.start();
    p2p = service;
    try {
      service.seedManualTargets(await settingsService.loadManualEndpoints());
      service.seedRememberedPeers(await settingsService.loadKnownPeers());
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

  Future<String> repairNetworking() async {
    if (p2p == null) await startNetworkingAfterUi();
    if (p2p == null) {
      throw StateError(lastError ?? 'HomeClip-Netzwerk konnte nicht gestartet werden.');
    }
    return p2p!.repairConnections();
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

  /// Lets the user pick one or more photos/videos/files and adds each as its
  /// own entry. Returns a short summary for the UI (null = cancelled).
  Future<String?> pickAndAdd(ClipKind requestedKind) async {
    if (settings == null) return null;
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
    final picked = await FilePicker.pickFiles(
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
    if (picked.isEmpty) return null;

    var added = 0;
    final skipped = <String>[];
    for (final file in picked) {
      final path = file.path;
      if (path == null) {
        skipped.add('${file.name}: kein lesbarer Pfad');
        continue;
      }
      try {
        await addFileFromPath(
          path,
          fileName: file.name,
          kind: requestedKind == ClipKind.file ? null : requestedKind,
          push: false,
        );
        added++;
      } catch (e) {
        skipped.add('$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), ''));
      }
    }
    // One sync for the whole selection instead of one per file.
    if (added > 0) unawaited(p2p?.pushLocalChange() ?? Future<void>.value());

    final noun = switch (requestedKind) {
      ClipKind.image => added == 1 ? 'Foto' : 'Fotos',
      ClipKind.video => added == 1 ? 'Video' : 'Videos',
      _ => added == 1 ? 'Datei' : 'Dateien',
    };
    final parts = <String>[
      if (added > 0) '$added $noun hinzugefügt',
      if (skipped.length == 1) skipped.first,
      if (skipped.length > 1) '${skipped.length} übersprungen (${skipped.first} …)',
    ];
    return parts.join(' · ');
  }

  /// Adds a file from [sourcePath] (copied into HomeClip's storage). Used by
  /// the picker and by uploads through the web server. [kind] null = infer
  /// from the MIME type.
  Future<void> addFileFromPath(
    String sourcePath, {
    required String fileName,
    String? mimeType,
    ClipKind? kind,
    bool push = true,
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
    _onLocalFileAdded();
    if (push) unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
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

  /// Text as text; pictures and files as the file itself (Windows: also as
  /// picture), so it can be pasted with Strg+V / "Einfügen" right away.
  Future<void> copyItem(ClipItem item) async {
    if (item.isText) return copyText(item);
    final current = storage.byId(item.id) ?? item;
    final path = storage.payloadPath(current);
    if (path == null) throw StateError('Die Datei ist noch nicht auf diesem Gerät.');
    await FileClipboardService.copyFile(
      path,
      name: current.fileName,
      mimeType: current.mimeType,
      isImage: current.kind == ClipKind.image,
    );
  }

  bool get canCopyFiles => FileClipboardService.supported;

  static final _linkPattern = RegExp(r'^(https?://|www\.)[^\s]+$', caseSensitive: false);

  /// The link if the entry is a single web address (0.15+), else null.
  static String? linkOf(ClipItem item) {
    final text = item.text?.trim();
    if (!item.isText || text == null || text.length > 4000) return null;
    if (!_linkPattern.hasMatch(text)) return null;
    return text.toLowerCase().startsWith('www.') ? 'https://$text' : text;
  }

  Future<void> openLink(ClipItem item) async {
    final url = linkOf(item);
    if (url == null) throw StateError('Kein Link');
    await FileClipboardService.openUrl(url);
  }

  /// Windows (0.15+): a picture or files in the clipboard are added right
  /// away. Returns what was added, or null when the clipboard holds only
  /// text (then the usual question appears).
  Future<String?> addFromSystemClipboard() async {
    if (!Platform.isWindows || settings == null) return null;
    ClipboardContent? content;
    try {
      content = await FileClipboardService.readWindows().timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
    if (content == null) return null;
    if (content.files.isNotEmpty) {
      await addDroppedPaths(content.files);
      final n = content.files.length;
      return n == 1 ? 'Datei aus der Zwischenablage hinzugefügt' : '$n Dateien aus der Zwischenablage hinzugefügt';
    }
    final png = content.png;
    if (png == null) return null;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final name = 'Bild ${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.png';
    final temp = await Directory.systemTemp.createTemp('homeclip-paste');
    try {
      final file = File('${temp.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(png, flush: true);
      await addFileFromPath(file.path, fileName: name, mimeType: 'image/png', kind: ClipKind.image);
    } finally {
      unawaited(temp.delete(recursive: true).then((_) {}, onError: (Object _) {}));
    }
    return 'Bild aus der Zwischenablage hinzugefügt';
  }

  /// "Laden"-Knopf: fetch the file and put it on the clipboard right away.
  /// Returns whether it was copied (false where files cannot be copied).
  Future<bool> downloadAndCopy(ClipItem item) async {
    _autoCopied.add(item.id); // the automatic copy must not run twice
    await downloadItem(item);
    if (!FileClipboardService.supported) return false;
    final latest = storage.byId(item.id) ?? item;
    if (!latest.hasLocalPayload) return false;
    await copyItem(latest);
    return true;
  }

  // ---- Automatic clipboard (0.13.1+, first device only since 0.15).
  final Set<String> _autoCopied = {};
  String? _pendingAutoCopy;
  Timer? _autoCopyTimer;

  /// Something new from another device is on this device: a text or link,
  /// or a picture/file whose content has arrived. If it is the newest entry,
  /// came alone (not several files at once) and no other device took it into
  /// its clipboard yet, this device does - like the automatic save, only
  /// the first receiving device. Phones do it when HomeClip is in front.
  void _maybeAutoCopy(ClipItem item) {
    final current = settings;
    if (current == null || !current.autoCopyFiles || item.isDeleted) return;
    if (!item.isText && !FileClipboardService.supported) return;
    if (item.originDeviceId == current.deviceId) return;
    final since = current.autoCopySince;
    if (since != null && item.createdAt.isBefore(since)) return;
    if (item.copiedBy != null || _autoCopied.contains(item.id)) return;
    _pendingAutoCopy = item.id;
    // Short pause: entries of a multi-file send arrive within moments, and
    // the decision below must see all of them.
    _autoCopyTimer?.cancel();
    _autoCopyTimer = Timer(const Duration(milliseconds: 1200), () {
      unawaited(_runAutoCopy());
    });
  }

  static const _batchWindow = Duration(seconds: 8);

  Future<void> _runAutoCopy() async {
    final id = _pendingAutoCopy;
    if (id == null || _disposed) return;
    if (_inBackground && (Platform.isAndroid || Platform.isIOS)) return; // on resume
    _pendingAutoCopy = null;
    final current = settings;
    if (current == null) return;
    var item = storage.byId(id);
    if (item == null || item.isDeleted || !item.hasLocalPayload) return;
    if (item.copiedBy != null || _autoCopied.contains(id)) return;
    final found = item;
    final visible = storage.visibleItems;
    // Something newer arrived meanwhile: that is what the user wants now.
    if (visible.any((e) => e.id != id && e.createdAt.isAfter(found.createdAt))) return;
    // Several files sent together (same device, within moments): no copy.
    if (!found.isText) {
      final siblings = visible.where((e) =>
          e.id != id &&
          !e.isText &&
          e.originDeviceId == found.originDeviceId &&
          e.createdAt.difference(found.createdAt).abs() <= _batchWindow);
      if (siblings.isNotEmpty) return;
    }
    _autoCopied.add(id);
    // Pick up a claim of a device that was faster.
    await p2p?.syncNow().timeout(const Duration(seconds: 5), onTimeout: () {});
    item = storage.byId(id);
    if (item == null || item.isDeleted || _disposed) return;
    final claimedBy = item.copiedBy;
    if (claimedBy != null && claimedBy != current.deviceId) return;
    try {
      await copyItem(item);
    } catch (e) {
      debugPrint('HomeClip: auto copy failed: $e');
      return;
    }
    // Claim it, so the other devices leave their clipboard alone.
    final latest = storage.byId(id) ?? item;
    await storage.upsertLocal(latest.copyWith(
      copiedBy: current.deviceId,
      copiedByName: current.deviceName,
      revisionHlc: clock!.tick().encode(),
    ));
    _contentChanged();
    unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
    final what = switch (item.kind) {
      ClipKind.text => linkOf(item) != null ? 'Link' : 'Text',
      ClipKind.image => 'Bild',
      ClipKind.video => 'Video',
      ClipKind.file => item.fileName ?? 'Datei',
    };
    if (!_disposed) _notices.add('$what in die Zwischenablage kopiert');
  }

  Future<void> setAutoCopyFiles(bool value) async {
    if (settings == null) return;
    settings = settings!.copyWith(
      autoCopyFiles: value,
      autoCopySince: value ? DateTime.now().toUtc() : null,
    );
    await settingsService.save(settings!);
    p2p?.settings = settings!;
    notifyListeners();
  }

  Future<void> deleteItem(ClipItem item) async {
    await storage.markDeleted(
      item.id,
      revisionHlc: clock!.tick().encode(),
    );
    _contentChanged();
    unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
  }

  /// Deletes several entries with one sync round.
  Future<int> deleteItems(Iterable<ClipItem> items) async {
    var count = 0;
    for (final item in items) {
      if (item.isDeleted) continue;
      await storage.markDeleted(item.id, revisionHlc: clock!.tick().encode());
      count++;
    }
    if (count > 0) {
      _contentChanged();
      unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
    }
    return count;
  }

  /// Pin/unpin (synced; pinned entries stay on top and survive cleanup).
  Future<void> setPinned(ClipItem item, bool pinned) async {
    final current = storage.byId(item.id);
    if (current == null || current.isDeleted || current.pinned == pinned) return;
    await storage.upsertLocal(current.copyWith(
      pinned: pinned,
      revisionHlc: clock!.tick().encode(),
    ));
    _contentChanged();
    unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
  }

  StorageUsage get storageUsage => storage.usage;

  /// A device with HomeClip 0.11 or older tried to connect (protocol 4).
  String? get legacyPeerHost => p2p?.legacyPeerHost;

  /// Video preview pictures (first frame), created on demand.
  late final ThumbnailService thumbnails = ThumbnailService(storage);

  // ---- Automatic cleanup ("nach 30 Tagen aufräumen").
  Timer? _cleanupTimer;

  /// Deletes unpinned entries older than the chosen number of days.
  /// Returns how many were removed.
  Future<int> runCleanup() async {
    final days = settings?.cleanupDays ?? 0;
    if (days <= 0 || clock == null) return 0;
    final cutoff = DateTime.now().toUtc().subtract(Duration(days: days));
    final old = storage.visibleItems
        .where((i) => !i.pinned && i.createdAt.toUtc().isBefore(cutoff))
        .toList();
    final removed = await deleteItems(old);
    if (removed > 0) {
      _notices.add(removed == 1
          ? '1 alter Eintrag aufgeräumt'
          : '$removed alte Einträge aufgeräumt');
    }
    return removed;
  }

  void _scheduleCleanup() {
    _cleanupTimer?.cancel();
    if ((settings?.cleanupDays ?? 0) <= 0) return;
    unawaited(runCleanup());
    _cleanupTimer = Timer.periodic(const Duration(hours: 1), (_) => unawaited(runCleanup()));
  }

  Future<void> setCleanupDays(int days) async {
    if (settings == null) return;
    settings = settings!.copyWith(cleanupDays: days);
    await settingsService.save(settings!);
    p2p?.settings = settings!;
    notifyListeners();
    _scheduleCleanup();
  }

  // ---- List or gallery (grid) display, remembered per device.
  String viewMode = 'list';

  Future<void> setViewMode(String mode) async {
    if (mode == viewMode) return;
    viewMode = mode;
    notifyListeners();
    await settingsService.saveViewMode(mode);
  }

  Future<void> downloadItem(ClipItem item) async {
    if (item.hasLocalPayload) return;
    final network = p2p;
    if (network == null) {
      throw StateError('Das HomeClip-Netzwerk ist noch nicht gestartet.');
    }
    // Nobody connected (e.g. right after returning to the app): connect
    // first instead of failing with "no other device".
    if (network.peers.isEmpty) {
      try {
        await syncInteractive();
      } catch (_) {}
    }
    await network.download(item.id);
    _contentChanged();
  }

  Future<void> resumeNetworking() async {
    _inBackground = false;
    if (_graceRunning) {
      _graceToken++;
      _graceRunning = false;
      unawaited(FileClipboardService.endBackgroundTask());
    }
    if (_pendingAutoCopy != null) unawaited(_runAutoCopy());
    unawaited(_shareInbox?.check());
    // A transient startup failure (port/network/privacy) must be recoverable
    // just by reopening the app, without killing its process.
    if (p2p == null && settings != null) await startNetworkingAfterUi();
    if (p2p != null) battery.start();
    await p2p?.refreshAfterResume();
    // iOS/Android close listening sockets of suspended apps: bring the web
    // server back if the user had it on.
    if (_webWanted && !webRunning) unawaited(setWebServer(true));
  }

  /// Called when the app leaves the foreground. Only mobile platforms pause
  /// periodic work; a minimized Windows window keeps syncing (and serving).
  void pauseNetworking() {
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    _inBackground = true;
    // Android with files still waiting for another device: keep syncing and
    // serving (the foreground service keeps the process alive) until they
    // arrived, at most 30 minutes.
    if (keepAlive.running && pendingDeliveries.isNotEmpty) return;
    if (Platform.isIOS && ((p2p?.busy ?? false) || pendingDeliveries.isNotEmpty)) {
      unawaited(_iosGrace());
      return;
    }
    _pauseMobile();
  }

  // ---- iOS (0.15+): finish sending after the app was left.
  int _graceToken = 0;
  bool _graceRunning = false;

  /// iOS suspends HomeClip a few seconds after it is left, which used to
  /// cut off a photo on its way to the PC. With a background task iOS gives
  /// up to ~30 s: push now, wait until the transfer is done, then pause.
  Future<void> _iosGrace() async {
    final token = ++_graceToken;
    _graceRunning = true;
    await FileClipboardService.beginBackgroundTask();
    try {
      unawaited(p2p?.syncNow() ?? Future<void>.value());
      final deadline = DateTime.now().add(const Duration(seconds: 25));
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (token != _graceToken || !_inBackground) return; // back in front
        if (!(p2p?.busy ?? false) && pendingDeliveries.isEmpty) break;
        // Retry the push now and then (the PC may just have woken up).
        if (!(p2p?.busy ?? false)) unawaited(p2p?.syncNow() ?? Future<void>.value());
      }
      if (token == _graceToken && _inBackground) _pauseMobile();
    } finally {
      if (token == _graceToken) {
        _graceRunning = false;
        await FileClipboardService.endBackgroundTask();
      }
    }
  }

  void _pauseMobile() {
    p2p?.pauseForBackground();
    battery.pause();
    // A suspended phone cannot answer anyway; restarted on resume.
    unawaited(_web?.stop());
  }

  /// The app is being closed: the web server must not outlive it.
  Future<void> shutdown() async {
    _keepAliveTimer?.cancel();
    _cleanupTimer?.cancel();
    await keepAlive.stop();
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

  /// "Only the first receiving device saves": a received file is saved
  /// (Windows: Downloads\HomeClip, phones: photos to the gallery) unless
  /// another device already did. The claim is synced as [ClipItem.savedBy].
  void _onPayloadWritten(ClipItem item) {
    _maybeAutoCopy(item);
    final current = settings;
    if (current == null || !current.autoSavePhotos) return;
    if (!ExportService.canAutoSave(item)) return;
    // The sender has the file already; it never counts as a receiver.
    if (item.originDeviceId == current.deviceId) return;
    final since = current.autoSaveSince;
    if (since != null && item.createdAt.isBefore(since)) return;
    if (storage.isExported(item.id)) return;
    // One after another: avoids parallel permission dialogs on iOS.
    _autoSaveChain = _autoSaveChain.then((_) async {
      if (storage.isExported(item.id)) return;
      // Pick up a claim that arrived meanwhile.
      await p2p?.syncNow().timeout(const Duration(seconds: 8), onTimeout: () {});
      final latest = storage.byId(item.id);
      if (latest == null || latest.isDeleted || !latest.hasLocalPayload) return;
      if (latest.savedBy != null) return; // another device was first
      try {
        await ExportService(storage).autoSave(latest);
        await storage.markExported(item.id);
        // Re-read: the clipboard claim may have been stored meanwhile.
        await storage.upsertLocal((storage.byId(item.id) ?? latest).copyWith(
          savedBy: current.deviceId,
          savedByName: current.deviceName,
          revisionHlc: clock!.tick().encode(),
        ));
        lastAutoSave = latest.fileName ?? 'Datei';
        autoSaveError = null;
        _contentChanged();
        unawaited(p2p?.pushLocalChange() ?? Future<void>.value());
      } catch (e) {
        autoSaveError = '$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), '');
        _notifySoon();
      }
    });
  }

  /// Where a file was saved / which device took it into its clipboard
  /// automatically, for the list ("gespeichert auf …", "kopiert hier").
  String? savedLabel(ClipItem item) {
    final own = settings?.deviceId;
    final parts = <String>[
      if (item.savedBy != null)
        item.savedBy == own ? 'gespeichert hier' : 'gespeichert auf ${item.savedByName ?? 'anderem Gerät'}',
      if (item.copiedBy != null)
        item.copiedBy == own
            ? 'in der Zwischenablage hier'
            : 'kopiert auf ${item.copiedByName ?? 'anderem Gerät'}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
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
    _keepAliveTimer?.cancel();
    _autoCopyTimer?.cancel();
    unawaited(keepAlive.stop());
    unawaited(battery.dispose());
    unawaited(_notices.close());
    unawaited(_web?.stop());
    unawaited(p2p?.stop());
    super.dispose();
  }
}
