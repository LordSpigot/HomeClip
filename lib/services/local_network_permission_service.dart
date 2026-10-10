import 'dart:io';

import 'package:flutter/services.dart';

class LocalNetworkPermissionService {
  static const _channel = MethodChannel('homeclip/local_network');

  Future<void> triggerIfNeeded() async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('triggerLocalNetworkPrompt');
    } on MissingPluginException {
      // Old builds do not yet have the native iOS bridge. Bonjour below will
      // still attempt to trigger the permission request.
    } on PlatformException {
      // The actual permission state is owned by iOS. Discovery handles denied
      // access by simply returning no peers, so this preflight must not abort.
    }
  }
}
