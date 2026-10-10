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
    with plist.open('wb') as stream:
        plistlib.dump(settings, stream)
    # Do not replace AppDelegate. Flutter 3.41+ owns the UIScene migration and
    # HomeClip no longer needs a custom native permission channel. Bonjour and
    # direct TCP operations themselves trigger Local Network privacy on iOS.
    print('iOS: Local Network + Bonjour declarations configured')

if not manifest.exists() and not plist.exists():
    print('No Android/iOS platform in this job: nothing to patch')
