from pathlib import Path
import sys

root = Path(sys.argv[1])

# ---------------------------------------------------------
# Android
# ---------------------------------------------------------

manifest = root / "android/app/src/main/AndroidManifest.xml"

if manifest.exists():
    print(f"Patching Android: {manifest}")

    text = manifest.read_text(encoding="utf-8")

    permissions = """
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
    <uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE" />"""

    if "CHANGE_WIFI_MULTICAST_STATE" not in text:
        manifest_start = text.find("<manifest")

        if manifest_start == -1:
            raise RuntimeError("AndroidManifest.xml contains no <manifest> element.")

        manifest_open_end = text.find(">", manifest_start)

        if manifest_open_end == -1:
            raise RuntimeError("Could not find end of <manifest> opening tag.")

        insert_at = manifest_open_end + 1

        text = (
            text[:insert_at]
            + permissions
            + text[insert_at:]
        )

        manifest.write_text(text, encoding="utf-8")
        print("Android network permissions added.")
    else:
        print("Android network permissions already present.")

else:
    print("Android project not present - skipping Android patch.")


# ---------------------------------------------------------
# iOS
# ---------------------------------------------------------

plist = root / "ios/Runner/Info.plist"

if plist.exists():
    print(f"Patching iOS: {plist}")

    text = plist.read_text(encoding="utf-8")

    fragment = """
    <key>NSLocalNetworkUsageDescription</key>
    <string>HomeClip findet deine Geräte im Heimnetz und überträgt ausgewählte Einträge direkt zwischen ihnen.</string>

    <key>NSBonjourServices</key>
    <array>
        <string>_homeclip._tcp</string>
    </array>
"""

    if "_homeclip._tcp" not in text:
        if "</dict>" not in text:
            raise RuntimeError("Info.plist contains no closing </dict> element.")

        text = text.replace(
            "</dict>",
            fragment + "</dict>",
            1,
        )

        plist.write_text(text, encoding="utf-8")
        print("iOS local-network and Bonjour configuration added.")
    else:
        print("iOS Bonjour configuration already present.")

else:
    print("iOS project not present - skipping iOS patch.")

print("Platform patching completed.")
