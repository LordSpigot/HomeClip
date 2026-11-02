import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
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

  String get roomHash =>
      sha256.convert(utf8.encode(networkKey)).toString().substring(0, 16);

  AppSettings copyWith({
    String? deviceName,
    String? networkKey,
    String? themeMode,
    int? autoDownloadBytes,
    bool? autoSavePhotos,
    DateTime? autoSaveSince,
    bool? notifyNewItems,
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
    var sinceMs = await _prefs.getInt(_autoSaveSinceKey);
    if (sinceMs == null) {
      // First start with this feature: start from now, not from the history.
      sinceMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _prefs.setInt(_autoSaveSinceKey, sinceMs);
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
    final since = settings.autoSaveSince;
    if (since != null) {
      await _prefs.setInt(_autoSaveSinceKey, since.millisecondsSinceEpoch);
    }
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

  String generateNetworkKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
