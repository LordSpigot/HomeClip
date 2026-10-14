"""Patch fresh `flutter create` output for HomeClip v0.4.

HomeClip uses the native platform DNS-SD/Bonjour APIs through package:nsd
for peer discovery and TCP 45873 for encrypted masterless synchronization.
No custom UDP broadcast or subnet scan is used.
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
        insertion = ''.join(
            f'\n    <uses-permission android:name="{p}" />' for p in missing
        )
        text = text[:end + 1] + insertion + text[end + 1:]
        manifest.write_text(text, encoding='utf-8')

    # Keep target 36 for this private build. Android's new local-network runtime
    # permission applies to apps targeting 37+, while DNS-SD still uses the
    # native NSD stack here.
    gradle = root / 'android/app/build.gradle.kts'
    if gradle.exists():
        gradle_text = gradle.read_text(encoding='utf-8')
        gradle_text = gradle_text.replace(
            'targetSdk = flutter.targetSdkVersion',
            'targetSdk = 36',
        )
        gradle.write_text(gradle_text, encoding='utf-8')
    print('Android: native DNS-SD permissions configured; targetSdk pinned to 36')

plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    with plist.open('rb') as stream:
        settings = plistlib.load(stream)
    settings['NSLocalNetworkUsageDescription'] = (
        'HomeClip findet deine eigenen Geräte im Heimnetz und synchronisiert '
        'nur Inhalte, die du bewusst zu HomeClip hinzufügst.'
    )
    settings['NSBonjourServices'] = ['_homeclip._tcp']
    settings['NSPhotoLibraryAddUsageDescription'] = (
        'HomeClip speichert Bilder und Videos nur auf deine ausdrückliche Auswahl in Fotos.'
    )
    settings['NSPhotoLibraryUsageDescription'] = (
        'HomeClip greift nur beim gewünschten Speichern auf die Fotomediathek zu.'
    )
    settings['UIFileSharingEnabled'] = True
    settings['LSSupportsOpeningDocumentsInPlace'] = True
    with plist.open('wb') as stream:
        plistlib.dump(settings, stream)
    print('iOS: Local Network privacy and _homeclip._tcp Bonjour service configured')

if not manifest.exists() and not plist.exists():
    print('No Android/iOS platform in this job: nothing to patch')
