from pathlib import Path
import sys

root = Path(sys.argv[1])
manifest = root / "android/app/src/main/AndroidManifest.xml"
text = manifest.read_text(encoding="utf-8")
perms = '''\n    <uses-permission android:name="android.permission.INTERNET" />\n    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />\n    <uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />\n    <uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE" />'''
if "CHANGE_WIFI_MULTICAST_STATE" not in text:
    pos = text.find('>') + 1
    text = text[:pos] + perms + text[pos:]
    manifest.write_text(text, encoding="utf-8")

plist = root / "ios/Runner/Info.plist"
text = plist.read_text(encoding="utf-8")
fragment = '''\n\t<key>NSLocalNetworkUsageDescription</key>\n\t<string>HomeClip findet deine gekoppelten Geräte im Heimnetz und überträgt ausgewählte Einträge direkt zwischen ihnen.</string>\n\t<key>NSBonjourServices</key>\n\t<array>\n\t\t<string>_homeclip._tcp</string>\n\t</array>\n'''
if "_homeclip._tcp" not in text:
    text = text.replace("</dict>", fragment + "</dict>")
    plist.write_text(text, encoding="utf-8")
