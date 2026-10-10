from pathlib import Path
import sys

root = Path(sys.argv[1])

# Android ---------------------------------------------------------------------
manifest = root / 'android/app/src/main/AndroidManifest.xml'
if manifest.exists():
    text = manifest.read_text(encoding='utf-8')
    permissions = '''
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
    <uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE" />'''
    if 'CHANGE_WIFI_MULTICAST_STATE' not in text:
        start = text.find('<manifest')
        end = text.find('>', start)
        if start < 0 or end < 0:
            raise RuntimeError('AndroidManifest.xml enthält kein gültiges <manifest>-Element.')
        text = text[:end + 1] + permissions + text[end + 1:]
        manifest.write_text(text, encoding='utf-8')
    print('Android network permissions: OK')
else:
    print('Android project not present - skipping Android patch.')

# iOS -------------------------------------------------------------------------
plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    text = plist.read_text(encoding='utf-8')
    fragment = '''
\t<key>NSLocalNetworkUsageDescription</key>
\t<string>HomeClip findet deine Geräte im Heimnetz und überträgt nur Inhalte, die du bewusst zu HomeClip hinzufügst.</string>
\t<key>NSBonjourServices</key>
\t<array>
\t\t<string>_homeclip._tcp</string>
\t</array>
'''
    if 'NSLocalNetworkUsageDescription' not in text or '_homeclip._tcp' not in text:
        if '</dict>' not in text:
            raise RuntimeError('Info.plist enthält kein abschließendes </dict>.')
        # Remove partial HomeClip additions from earlier MVPs before inserting
        # the complete block only when necessary is intentionally avoided: a
        # generated Flutter project is clean on every CI run.
        text = text.replace('</dict>', fragment + '</dict>', 1)
        plist.write_text(text, encoding='utf-8')
    print('iOS Local Network / Bonjour Info.plist: OK')

    app_delegate = root / 'ios/Runner/AppDelegate.swift'
    if app_delegate.exists():
        app_delegate.write_text('''import Flutter
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var localNetworkBrowser: NWBrowser?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "homeclip/local_network",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "triggerLocalNetworkPrompt" else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.triggerLocalNetworkPrompt()
        result(nil)
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func triggerLocalNetworkPrompt() {
    localNetworkBrowser?.cancel()

    let parameters = NWParameters.tcp
    parameters.includePeerToPeer = true
    let browser = NWBrowser(
      for: .bonjour(type: "_homeclip._tcp", domain: nil),
      using: parameters
    )

    browser.stateUpdateHandler = { [weak self] state in
      switch state {
      case .failed, .cancelled:
        self?.localNetworkBrowser = nil
      default:
        break
      }
    }

    browser.browseResultsChangedHandler = { _, _ in }
    localNetworkBrowser = browser
    browser.start(queue: .main)

    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
      browser.cancel()
      if self?.localNetworkBrowser === browser {
        self?.localNetworkBrowser = nil
      }
    }
  }
}
''', encoding='utf-8')
        print('iOS explicit Local Network prompt bridge: OK')
else:
    print('iOS project not present - skipping iOS patch.')
