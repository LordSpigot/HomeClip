import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/clip_item.dart';

/// System notifications for "neuer Eintrag von <Gerät>".
///
/// Only used while HomeClip is not in front (phone in background, Windows
/// window hidden in the notification area or not focused). Entries arriving
/// within a short window are combined into one notification.
class NotificationService {
  NotificationService({this.onOpen});

  /// Called when the user taps a notification (Windows: show the window).
  final void Function()? onOpen;

  static const _channelId = 'homeclip_new_items';
  static const _notificationId = 4711;
  static const _windowsGuid = 'b1c6a4e2-5f0d-4b7e-9a51-6d3c2e8f9a10';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Future<void>? _initializing;

  final List<ClipItem> _pending = [];
  String? _pendingFrom;
  Timer? _flush;

  bool get supported => Platform.isAndroid || Platform.isIOS || Platform.isWindows;

  Future<void> initialize() {
    if (!supported) return Future.value();
    return _initializing ??= _init();
  }

  Future<void> _init() async {
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_homeclip'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        windows: WindowsInitializationSettings(
          appName: 'HomeClip',
          appUserModelId: 'HomeClip.HomeClip',
          guid: _windowsGuid,
        ),
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (_) => onOpen?.call(),
      );
      _ready = true;
    } catch (_) {
      // Notifications are a convenience; never break the app over them.
      _ready = false;
    }
  }

  /// Asks for permission (Android 13+, iOS). Safe to call repeatedly.
  Future<void> requestPermission() async {
    await initialize();
    if (!_ready) return;
    try {
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      } else if (Platform.isIOS) {
        await _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: false, sound: true);
      }
    } catch (_) {}
  }

  /// Queues new entries from [from]; shown together after a short pause.
  void notifyNew(List<ClipItem> items, {String? from}) {
    if (!supported || items.isEmpty) return;
    _pending.addAll(items);
    _pendingFrom = from ?? _pendingFrom;
    _flush?.cancel();
    _flush = Timer(const Duration(milliseconds: 1500), () => unawaited(_show()));
  }

  Future<void> _show() async {
    final items = List<ClipItem>.of(_pending);
    final from = _pendingFrom;
    _pending.clear();
    _pendingFrom = null;
    if (items.isEmpty) return;
    await initialize();
    if (!_ready) return;

    final title = items.length == 1
        ? 'Neu${from == null ? '' : ' von $from'}'
        : '${items.length} neue Einträge${from == null ? '' : ' von $from'}';
    final body = items.length == 1
        ? describe(items.first)
        : items.take(3).map(describe).join(' · ');
    try {
      await _plugin.show(
        id: _notificationId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Neue Einträge',
            channelDescription: 'Wenn ein anderes Gerät etwas zu HomeClip hinzufügt',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            category: AndroidNotificationCategory.message,
          ),
          iOS: DarwinNotificationDetails(presentSound: true),
          windows: WindowsNotificationDetails(),
        ),
      );
    } catch (_) {}
  }

  /// Short one-line description of an entry for the notification text.
  static String describe(ClipItem item) {
    final text = item.text;
    if (text != null && text.trim().isNotEmpty) {
      final line = text.trim().replaceAll(RegExp(r'\s+'), ' ');
      return line.length > 90 ? '${line.substring(0, 89)}…' : line;
    }
    return switch (item.kind) {
      ClipKind.image => '📷 ${item.fileName ?? 'Foto'}',
      ClipKind.video => '🎬 ${item.fileName ?? 'Video'}',
      _ => '📄 ${item.fileName ?? 'Datei'}',
    };
  }

  void dispose() {
    _flush?.cancel();
  }
}
