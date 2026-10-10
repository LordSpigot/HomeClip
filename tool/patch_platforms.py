"""Patch fresh `flutter create` output for HomeClip v0.3.

HomeClip uses normal UDP broadcast (45872) for discovery and TCP (45873)
for encrypted peer traffic. It deliberately does not use Bonjour/mDNS.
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
    gradle = root / 'android/app/build.gradle.kts'
    if gradle.exists():
        gradle_text = gradle.read_text(encoding='utf-8')
        gradle_text = gradle_text.replace(
            'targetSdk = flutter.targetSdkVersion',
            'targetSdk = 36',
        )
        gradle.write_text(gradle_text, encoding='utf-8')
    print('Android: LAN permissions configured; targetSdk pinned to 36')

plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    with plist.open('rb') as stream:
        settings = plistlib.load(stream)
    settings['NSLocalNetworkUsageDescription'] = (
        'HomeClip sucht deine Geräte im WLAN und überträgt nur bewusst hinzugefügte Inhalte.'
    )
    settings.pop('NSBonjourServices', None)
    with plist.open('wb') as stream:
        plistlib.dump(settings, stream)
    print('iOS: Local Network privacy description configured (no Bonjour)')

if not manifest.exists() and not plist.exists():
    print('No Android/iOS platform in this job: nothing to patch')
