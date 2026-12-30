import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class AppSettings {
  const AppSettings({
    required this.deviceId,
    required this.deviceName,
    required this.networkKey,
    required this.themeMode,
    required this.autoDownloadBytes,
    this.autoSavePhotos = true,
    this.autoSaveSince,
    this.notifyNewItems = true,
    this.cleanupDays = 0,
    this.autoCopyFiles = true,
    this.autoCopySince,
  });

  final String deviceId;
  final String deviceName;
  final String networkKey;
  final String themeMode;
  final int autoDownloadBytes;

  /// Save photos from other devices into Photos/Gallery/Pictures on arrival.
  final bool autoSavePhotos;

  /// Only photos created after this moment are saved automatically, so
  /// turning the feature on never floods the gallery with the old history.
  final DateTime? autoSaveSince;

  /// Show a system notification when another device adds something while
  /// HomeClip is in the background.
  final bool notifyNewItems;

  /// Delete entries older than this many days automatically (0 = off).
  /// Pinned entries are never removed.
  final int cleanupDays;

  /// Copy a single file received from another device to the clipboard as
  /// soon as it is on this device (0.13.1+). Several files at once: no.
  final bool autoCopyFiles;

  /// Only files created after this moment are copied automatically, so the
  /// old history downloaded on a new device never ends up in the clipboard.
  final DateTime? autoCopySince;

  static const cleanupChoices = [0, 7, 30, 90];

  AppSettings copyWith({
    String? deviceName,
    String? networkKey,
    String? themeMode,
    int? autoDownloadBytes,
    bool? autoSavePhotos,
    DateTime? autoSaveSince,
    bool? notifyNewItems,
    int? cleanupDays,
    bool? autoCopyFiles,
    DateTime? autoCopySince,
  }) =>
      AppSettings(
        deviceId: deviceId,
        deviceName: deviceName ?? this.deviceName,
        networkKey: networkKey ?? this.networkKey,
        themeMode: themeMode ?? this.themeMode,
        autoDownloadBytes: autoDownloadBytes ?? this.autoDownloadBytes,
        autoSavePhotos: autoSavePhotos ?? this.autoSavePhotos,
        autoSaveSince: autoSaveSince ?? this.autoSaveSince,
        notifyNewItems: notifyNewItems ?? this.notifyNewItems,
        cleanupDays: cleanupDays ?? this.cleanupDays,
        autoCopyFiles: autoCopyFiles ?? this.autoCopyFiles,
        autoCopySince: autoCopySince ?? this.autoCopySince,
      );
}

class SettingsService {
  static const _deviceIdKey = 'device_id';
  static const _deviceNameKey = 'device_name';
  static const _networkKeyKey = 'network_key';
  static const _themeModeKey = 'theme_mode';
  static const _autoDownloadKey = 'auto_download_bytes';
  static const _autoSaveKey = 'auto_save_photos';
  static const _autoSaveSinceKey = 'auto_save_since_ms';
  static const _notifyKey = 'notify_new_items';
  static const _cleanupKey = 'cleanup_days';
  static const _autoCopyKey = 'auto_copy_files';
  static const _autoCopySinceKey = 'auto_copy_since_ms';
  static const _derivedKeyKey = 'network_key_argon2';
  static const _derivedForKey = 'network_key_argon2_for';
  static const _viewModeKey = 'view_mode';

  // Initialize the platform-backed preferences only when settings are used.
  // Widget-only tests can create a controller without touching native plugins.
  late final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  Future<AppSettings?> load() async {
    var deviceId = await _prefs.getString(_deviceIdKey);
    deviceId ??= const Uuid().v4();
    await _prefs.setString(_deviceIdKey, deviceId);

    final networkKey = await _prefs.getString(_networkKeyKey);
    if (networkKey == null || networkKey.isEmpty) return null;

    final name = await _prefs.getString(_deviceNameKey) ?? '';
    final theme = await _prefs.getString(_themeModeKey) ?? 'system';
    final threshold =
        await _prefs.getInt(_autoDownloadKey) ?? 50 * 1024 * 1024;
    final autoSave = await _prefs.getBool(_autoSaveKey) ?? true;
    final notify = await _prefs.getBool(_notifyKey) ?? true;
    final cleanup = await _prefs.getInt(_cleanupKey) ?? 0;
    var sinceMs = await _prefs.getInt(_autoSaveSinceKey);
    if (sinceMs == null) {
      // First start with this feature: start from now, not from the history.
      sinceMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _prefs.setInt(_autoSaveSinceKey, sinceMs);
    }

    final autoCopy = await _prefs.getBool(_autoCopyKey) ?? true;
    var copySinceMs = await _prefs.getInt(_autoCopySinceKey);
    if (copySinceMs == null) {
      copySinceMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _prefs.setInt(_autoCopySinceKey, copySinceMs);
    }

    return AppSettings(
      deviceId: deviceId,
      deviceName: name,
      networkKey: networkKey,
      themeMode: theme,
      autoDownloadBytes: threshold,
      autoSavePhotos: autoSave,
      autoSaveSince: DateTime.fromMillisecondsSinceEpoch(sinceMs, isUtc: true),
      notifyNewItems: notify,
      cleanupDays: AppSettings.cleanupChoices.contains(cleanup) ? cleanup : 0,
      autoCopyFiles: autoCopy,
      autoCopySince: DateTime.fromMillisecondsSinceEpoch(copySinceMs, isUtc: true),
    );
  }

  Future<AppSettings> saveInitial({
    required String networkKey,
    required String deviceName,
  }) async {
    var deviceId = await _prefs.getString(_deviceIdKey);
    deviceId ??= const Uuid().v4();
    await _prefs.setString(_deviceIdKey, deviceId);
    await _prefs.setString(_deviceNameKey, deviceName.trim());
    await _prefs.setString(_networkKeyKey, networkKey.trim());
    await _prefs.setString(_themeModeKey, 'system');
    await _prefs.setInt(_autoDownloadKey, 50 * 1024 * 1024);
    return (await load())!;
  }

  Future<void> save(AppSettings settings) async {
    await _prefs.setString(_deviceNameKey, settings.deviceName);
    await _prefs.setString(_networkKeyKey, settings.networkKey);
    await _prefs.setString(_themeModeKey, settings.themeMode);
    await _prefs.setInt(_autoDownloadKey, settings.autoDownloadBytes);
    await _prefs.setBool(_autoSaveKey, settings.autoSavePhotos);
    await _prefs.setBool(_notifyKey, settings.notifyNewItems);
    await _prefs.setInt(_cleanupKey, settings.cleanupDays);
    await _prefs.setBool(_autoCopyKey, settings.autoCopyFiles);
    final copySince = settings.autoCopySince;
    if (copySince != null) {
      await _prefs.setInt(_autoCopySinceKey, copySince.millisecondsSinceEpoch);
    }
    final since = settings.autoSaveSince;
    if (since != null) {
      await _prefs.setInt(_autoSaveSinceKey, since.millisecondsSinceEpoch);
    }
  }

  /// Argon2 result for [fingerprint], so the slow derivation runs only
  /// once per network key and device. The plain key is stored right next
  /// to it anyway, so the cache does not weaken anything.
  Future<List<int>?> loadDerivedKey(String fingerprint) async {
    try {
      if (await _prefs.getString(_derivedForKey) != fingerprint) return null;
      final raw = await _prefs.getString(_derivedKeyKey);
      if (raw == null) return null;
      final bytes = base64Decode(raw);
      return bytes.length == 32 ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveDerivedKey(String fingerprint, List<int> key) async {
    try {
      await _prefs.setString(_derivedKeyKey, base64Encode(key));
      await _prefs.setString(_derivedForKey, fingerprint);
    } catch (_) {}
  }

  /// "list" or "grid" (local display preference).
  Future<String> loadViewMode() async {
    try {
      return await _prefs.getString(_viewModeKey) ?? 'list';
    } catch (_) {
      return 'list';
    }
  }

  Future<void> saveViewMode(String mode) async {
    try {
      await _prefs.setString(_viewModeKey, mode);
    } catch (_) {}
  }

  static const _manualEndpointsKey = 'manual_endpoints';

  Future<List<String>> loadManualEndpoints() async =>
      (await _prefs.getStringList(_manualEndpointsKey)) ?? <String>[];

  Future<void> saveManualEndpoint(String target) async {
    final endpoints = await loadManualEndpoints();
    if (!endpoints.contains(target)) {
      endpoints.add(target);
      await _prefs.setStringList(_manualEndpointsKey, endpoints);
    }
  }

  static const _knownPeersKey = 'known_peers';

  /// device id -> "host:port" of devices seen before (0.15+).
  Future<Map<String, String>> loadKnownPeers() async {
    try {
      final raw = await _prefs.getString(_knownPeersKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is String) entry.key as String: entry.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> saveKnownPeers(Map<String, String> peers) async {
    try {
      await _prefs.setString(_knownPeersKey, jsonEncode(peers));
    } catch (_) {}
  }

  String generateNetworkKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
