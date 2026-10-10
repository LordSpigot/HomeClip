"""Patch fresh flutter create output. Idempotent and platform-independent.

No developer SDK needs to be installed on the user's computer.
"""
from pathlib import Path
import plistlib
import sys

root = Path(sys.argv[1])

manifest = root / 'android/app/src/main/AndroidManifest.xml'
if manifest.exists():
    text = manifest.read_text(encoding='utf-8')
    permissions = {
        'android.permission.INTERNET',
        'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.ACCESS_WIFI_STATE',
        'android.permission.CHANGE_WIFI_MULTICAST_STATE',
    }
    missing = [p for p in sorted(permissions) if f'android:name="{p}"' not in text]
    if missing:
        end = text.find('>', text.find('<manifest'))
        if end < 0:
            raise RuntimeError('Invalid Android manifest')
        insertion = ''.join(f'\n    <uses-permission android:name="{p}" />' for p in missing)
        text = text[:end + 1] + insertion + text[end + 1:]
        manifest.write_text(text, encoding='utf-8')
    print('Android: LAN permissions configured')

plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    with plist.open('rb') as stream:
        settings = plistlib.load(stream)
    settings['NSLocalNetworkUsageDescription'] = (
        'HomeClip sucht deine Geräte im WLAN und überträgt nur bewusst hinzugefügte Inhalte.'
    )
    services = settings.get('NSBonjourServices', [])
    if '_homeclip._tcp' not in services:
        services.append('_homeclip._tcp')
    settings['NSBonjourServices'] = services
    # Flutter 3.41+ and iOS 27 use UIScene. The previous custom AppDelegate
    # prevented the automatic Flutter migration from being dependable.
    settings['UIApplicationSceneManifest'] = {
        'UIApplicationSupportsMultipleScenes': False,
        'UISceneConfigurations': {
            'UIWindowSceneSessionRoleApplication': [{
                'UISceneClassName': 'UIWindowScene',
                'UISceneDelegateClassName': 'FlutterSceneDelegate',
                'UISceneConfigurationName': 'flutter',
                'UISceneStoryboardFile': 'Main',
            }],
        },
    }
    with plist.open('wb') as stream:
        plistlib.dump(settings, stream)

    app_delegate = root / 'ios/Runner/AppDelegate.swift'
    if not app_delegate.exists():
        raise RuntimeError('iOS Runner/AppDelegate.swift not found')
    app_delegate.write_text(r'''import Flutter
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var localNetworkBrowser: NWBrowser?
  private var localNetworkState = "Noch nicht geprüft"
  private var localNetworkChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // As of Flutter 3.41, window?.rootViewController is not usable at launch.
  // Register all plugins + channel with the implicit engine instead.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "homeclip/local_network",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    localNetworkChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "triggerLocalNetworkPrompt":
        self?.triggerLocalNetworkPrompt()
        result(self?.localNetworkState ?? "Bridge nicht verfügbar")
      case "getLocalNetworkDiagnostic":
        result(self?.localNetworkState ?? "Bridge nicht verfügbar")
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func triggerLocalNetworkPrompt() {
    localNetworkBrowser?.cancel()
    localNetworkState = "Bonjour-Berechtigung wird angefordert …"
    let browser = NWBrowser(
      for: .bonjour(type: "_homeclip._tcp", domain: nil),
      using: NWParameters.tcp
    )
    browser.stateUpdateHandler = { [weak self] state in
      // This handler already runs on .main (see browser.start below).
      switch state {
      case .ready:
        self?.localNetworkState = "Bonjour bereit (Netzwerkzugriff möglich)"
      case .waiting(let error):
        self?.localNetworkState = "Bonjour wartet: \(error)"
      case .failed(let error):
        self?.localNetworkState = "Bonjour fehlgeschlagen: \(error)"
      case .cancelled:
        break
      default:
        self?.localNetworkState = "Bonjour: \(state)"
      }
    }
    browser.browseResultsChangedHandler = { _, _ in }
    localNetworkBrowser = browser
    browser.start(queue: .main)
  }
}
''', encoding='utf-8')
    print('iOS: UIScene/implicit engine + native Local Network diagnostic configured')

if not manifest.exists() and not plist.exists():
    print('No Android/iOS platform in this job: nothing to patch')
