import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

class DeviceIdentityService {
  DeviceIdentityService({DeviceInfoPlugin? plugin})
      : _plugin = plugin ?? DeviceInfoPlugin();

  final DeviceInfoPlugin _plugin;

  Future<String> detectName() async {
    try {
      if (Platform.isIOS) {
        final info = await _plugin.iosInfo;
        final modelName = info.modelName.trim();
        if (modelName.isNotEmpty && modelName.toLowerCase() != 'unknown') {
          return modelName;
        }
        final model = info.model.trim();
        return model.isEmpty ? 'iPhone / iPad' : model;
      }

      if (Platform.isAndroid) {
        final info = await _plugin.androidInfo;
        final manufacturer = _clean(info.manufacturer);
        final model = _clean(info.model);
        if (manufacturer.isNotEmpty &&
            model.isNotEmpty &&
            !model.toLowerCase().startsWith(manufacturer.toLowerCase())) {
          return '$manufacturer $model';
        }
        if (model.isNotEmpty) return model;
        if (manufacturer.isNotEmpty) return '$manufacturer Android';
        return 'Android-Gerät';
      }

      if (Platform.isWindows) {
        final info = await _plugin.windowsInfo;
        final host = _shortHost(info.computerName);
        return host.isEmpty ? 'Windows-PC' : 'Windows-PC · $host';
      }

      final host = _shortHost(Platform.localHostname);
      if (host.isNotEmpty) return host;
    } catch (_) {
      // Fall through to a platform-specific generic name.
    }

    if (Platform.isIOS) return 'iPhone / iPad';
    if (Platform.isAndroid) return 'Android-Gerät';
    if (Platform.isWindows) return 'Windows-PC';
    return 'HomeClip-Gerät';
  }

  String _clean(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'unknown') return '';
    return trimmed;
  }

  String _shortHost(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'localhost') return '';
    return trimmed.split('.').first;
  }
}
