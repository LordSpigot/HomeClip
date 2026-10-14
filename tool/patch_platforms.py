"""Patch fresh `flutter create` output for HomeClip v0.6.

* Networking: HomeClip uses the native platform DNS-SD/Bonjour APIs through
  package:nsd for peer discovery and TCP 45873 for encrypted masterless
  synchronization. No custom UDP broadcast or subnet scan is used.
* Branding (new in 0.6): app icons (Android adaptive + themed/monochrome,
  iOS light/dark/tinted, Windows .ico), light/dark splash screens, display
  name "HomeClip", Windows window title/size/minimum size.

The branding files are pre-rendered under branding/platform/ (see
tool/branding/generate_icons.py) and are copied as an overlay, so CI needs no
image tooling. Every text patch is anchored on the exact Flutter template
content; if an anchor is missing the step is skipped with a warning instead of
breaking the build.
"""
from pathlib import Path
import plistlib
import re
import shutil
import sys

root = Path(sys.argv[1])
BRANDING = Path(__file__).resolve().parent.parent / 'branding' / 'platform'
APP_NAME = 'HomeClip'


def warn(message: str) -> None:
    print(f'WARNING: {message}')


def overlay(relative: str) -> int:
    """Copy branding/platform/<relative> over <root>/<relative>. Returns file count."""
    source = BRANDING / relative
    if not source.exists():
        warn(f'branding overlay {source} missing')
        return 0
    count = 0
    for file in source.rglob('*'):
        if file.is_file():
            target = root / relative / file.relative_to(source)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(file, target)
            count += 1
    return count


def patch_text(path: Path, old: str, new: str, label: str) -> bool:
    if not path.exists():
        warn(f'{label}: {path} not found')
        return False
    text = path.read_text(encoding='utf-8')
    if new in text:
        return True
    if old not in text:
        warn(f'{label}: anchor not found in {path.name}, skipped')
        return False
    path.write_text(text.replace(old, new, 1), encoding='utf-8')
    return True


# ---------------------------------------------------------------- Android --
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
    # Launcher label: "HomeClip" instead of the lower-case project name.
    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_NAME}"', text, count=1)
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

    copied = overlay('android/app/src/main/res')
    print('Android: native DNS-SD permissions configured; targetSdk pinned to 36')
    print(f'Android: branding applied ({copied} files: adaptive/themed icon, light/dark splash)')

# -------------------------------------------------------------------- iOS --
plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    with plist.open('rb') as stream:
        settings = plistlib.load(stream)
    settings['CFBundleDisplayName'] = APP_NAME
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

    assets = root / 'ios/Runner/Assets.xcassets'
    # Replace (not merge) the icon/launch sets so no stale Flutter PNGs remain
    # that Contents.json no longer references (actool would warn about them).
    for name in ('AppIcon.appiconset', 'LaunchImage.imageset'):
        if (assets / name).exists():
            shutil.rmtree(assets / name)
    copied = overlay('ios/Runner/Assets.xcassets')

    storyboard = root / 'ios/Runner/Base.lproj/LaunchScreen.storyboard'
    if storyboard.exists():
        sb = storyboard.read_text(encoding='utf-8')
        white = ('<color key="backgroundColor" red="1" green="1" blue="1" alpha="1" '
                 'colorSpace="custom" customColorSpace="sRGB"/>')
        if 'name="LaunchBackground"' not in sb and white in sb and '<resources>' in sb:
            sb = sb.replace(white, '<color key="backgroundColor" name="LaunchBackground"/>', 1)
            sb = sb.replace(
                '<resources>',
                '<resources>\n        <namedColor name="LaunchBackground">\n'
                '            <color red="0.953" green="0.957" blue="0.973" alpha="1" '
                'colorSpace="custom" customColorSpace="sRGB"/>\n'
                '        </namedColor>',
                1,
            )
            if 'name="Named colors"' not in sb:
                sb = sb.replace(
                    '<dependencies>',
                    '<dependencies>\n        <capability name="Named colors" minToolsVersion="9.0"/>',
                    1,
                )
            sb = re.sub(r'<image name="LaunchImage" width="\d+" height="\d+"/>',
                        '<image name="LaunchImage" width="112" height="112"/>', sb)
            storyboard.write_text(sb, encoding='utf-8')
            print('iOS: launch screen follows light/dark mode')
        elif 'name="LaunchBackground"' not in sb:
            warn('iOS launch screen layout differs from the Flutter template; background not patched')
    print(f'iOS: branding applied ({copied} files: light/dark/tinted icon, launch image)')

# ---------------------------------------------------------------- Windows --
runner = root / 'windows/runner'
if runner.exists():
    copied = overlay('windows/runner/resources')
    main_cpp = runner / 'main.cpp'
    patch_text(main_cpp, 'Win32Window::Size size(1280, 720);',
               'Win32Window::Size size(1040, 760);', 'Windows window size')
    patch_text(main_cpp, 'window.Create(L"homeclip", origin, size)',
               f'window.Create(L"{APP_NAME}", origin, size)', 'Windows window title')
    rc = runner / 'Runner.rc'
    for key in ('FileDescription', 'ProductName'):
        patch_text(rc, f'VALUE "{key}", "homeclip" "\\0"',
                   f'VALUE "{key}", "{APP_NAME}" "\\0"', f'Windows {key}')
    # Minimum window size so the adaptive layout never gets squeezed.
    patch_text(
        runner / 'flutter_window.cpp',
        '    case WM_FONTCHANGE:\n'
        '      flutter_controller_->engine()->ReloadSystemFonts();\n'
        '      break;\n',
        '    case WM_FONTCHANGE:\n'
        '      flutter_controller_->engine()->ReloadSystemFonts();\n'
        '      break;\n'
        '    case WM_GETMINMAXINFO: {\n'
        '      // HomeClip: keep the window large enough for the compact layout.\n'
        '      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);\n'
        '      const UINT dpi = FlutterDesktopGetDpiForHWND(hwnd);\n'
        '      info->ptMinTrackSize.x = MulDiv(380, dpi, 96);\n'
        '      info->ptMinTrackSize.y = MulDiv(560, dpi, 96);\n'
        '      return 0;\n'
        '    }\n',
        'Windows minimum size',
    )
    print(f'Windows: branding applied ({copied} file: app_icon.ico), title "{APP_NAME}", min size 380x560')

if not manifest.exists() and not plist.exists() and not runner.exists():
    print('No Android/iOS/Windows platform in this job: nothing to patch')
