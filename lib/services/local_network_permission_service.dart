import 'dart:io';

import 'package:flutter/services.dart';

class LocalNetworkPermissionService {
  static const _channel = MethodChannel('homeclip/local_network');

  Future<String> triggerIfNeeded() async {
    if (!Platform.isIOS) return 'Berechtigung auf dieser Plattform nicht erforderlich';
    try {
      final result = await _channel.invokeMethod<String>('triggerLocalNetworkPrompt');
      return result ?? 'Bonjour-Anforderung gestartet';
    } on MissingPluginException {
      return 'FEHLER: iOS-Channel nicht registriert. App-Version/Build prüfen.';
    } on PlatformException catch (e) {
      return 'iOS-Berechtigungsfehler: ${e.code} ${e.message ?? ''}';
    }
  }

  Future<String> diagnostic() async {
    if (!Platform.isIOS) return 'iOS-Diagnose nicht erforderlich';
    try {
      return await _channel.invokeMethod<String>('getLocalNetworkDiagnostic')
          ?? 'iOS-Status nicht verfügbar';
    } on MissingPluginException {
      return 'FEHLER: iOS-Channel fehlt. UIScene-/Build-Konfiguration prüfen.';
    } on PlatformException catch (e) {
      return 'iOS-Diagnose fehlgeschlagen: ${e.message ?? e.code}';
    }
  }
}
