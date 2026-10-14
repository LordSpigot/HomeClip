"""Generate every HomeClip icon/splash asset from tool/branding/logo.py.

Run locally (not needed in CI - the output is committed under branding/):

    pip install playwright pillow   # Chromium must be available to Playwright
    python3 tool/branding/generate_icons.py

Output layout (an overlay that tool/patch_platforms.py copies into the
projects that `flutter create` generates in CI):

    branding/
      homeclip-logo-light.svg / -dark.svg / .png   (README, store listings)
      platform/android/app/src/main/res/...         (adaptive + themed icon, splash)
      platform/ios/Runner/Assets.xcassets/...       (light/dark/tinted icon, launch)
      platform/windows/runner/resources/app_icon.ico
"""
from __future__ import annotations

import base64
import io
import json
import shutil
import sys
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).parent))
import logo  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'branding'
PLATFORM = OUT / 'platform'

SPLASH_LIGHT = '#F3F4F8'
SPLASH_DARK = '#050609'


class Renderer:
    def __init__(self, playwright):
        self.browser = playwright.chromium.launch()
        self.page = self.browser.new_page(viewport={'width': 1024, 'height': 1024})

    def png(self, svg: str, size: int, *, transparent: bool = True) -> Image.Image:
        data = base64.b64encode(svg.encode()).decode()
        self.page.set_viewport_size({'width': size, 'height': size})
        self.page.set_content(
            '<html><body style="margin:0;background:transparent">'
            f'<img style="display:block" width="{size}" height="{size}" '
            f'src="data:image/svg+xml;base64,{data}"></body></html>'
        )
        self.page.wait_for_function('document.images[0].complete')
        raw = self.page.screenshot(omit_background=transparent,
                                   clip={'x': 0, 'y': 0, 'width': size, 'height': size})
        return Image.open(io.BytesIO(raw)).convert('RGBA')

    def close(self):
        self.browser.close()


def write(path: Path, content: str | bytes):
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(content, bytes):
        path.write_bytes(content)
    else:
        path.write_text(content, encoding='utf-8')


def save_png(img: Image.Image, path: Path, *, opaque: bool = False):
    path.parent.mkdir(parents=True, exist_ok=True)
    (img.convert('RGB') if opaque else img).save(path, optimize=True)


# --------------------------------------------------------------------------
# Android vector drawables (glyph in the 1024 canvas, scaled into 108 dp).
# --------------------------------------------------------------------------

def pill(rect) -> str:
    x, y, w, h = rect
    r = h / 2
    return (f'M{x + r:g} {y:g} H{x + w - r:g} A{r:g} {r:g} 0 0 1 {x + w - r:g} {y + h:g} '
            f'H{x + r:g} A{r:g} {r:g} 0 0 1 {x + r:g} {y:g} Z')


GLYPH_SCALE = 0.085  # keeps the glyph inside the 66 dp adaptive-icon safe zone
GLYPH_SHIFT = 54 - 512 * GLYPH_SCALE


def android_glyph(stroke: str, line1: str, line2: str) -> str:
    return f'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <group
        android:scaleX="{GLYPH_SCALE}"
        android:scaleY="{GLYPH_SCALE}"
        android:translateX="{GLYPH_SHIFT:.3f}"
        android:translateY="{GLYPH_SHIFT:.3f}">
        <path
            android:pathData="{logo.HOUSE}"
            android:strokeColor="{stroke}"
            android:strokeWidth="{logo.STROKE}"
            android:strokeLineJoin="round"
            android:strokeLineCap="round" />
        <path android:fillColor="{line1}" android:pathData="{pill(logo.LINE1)}" />
        <path android:fillColor="{line2}" android:pathData="{pill(logo.LINE2)}" />
    </group>
</vector>
'''


def android_background() -> str:
    return f'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="0"
                android:startY="0"
                android:endX="108"
                android:endY="108">
                <item android:offset="0" android:color="#FF{logo.VIOLET[1:]}" />
                <item android:offset="1" android:color="#FF{logo.INDIGO[1:]}" />
            </gradient>
        </aapt:attr>
    </path>
</vector>
'''


ADAPTIVE = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
'''

LAUNCH_BACKGROUND = '''<?xml version="1.0" encoding="utf-8"?>
<!-- HomeClip splash (Android 5-11). Colours and logo switch with values-night / drawable-night. -->
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@color/splash_background" />
    <item>
        <bitmap
            android:gravity="center"
            android:src="@drawable/splash_logo" />
    </item>
</layer-list>
'''


def styles(parent: str, v31: bool) -> str:
    splash = ('\n        <item name="android:windowSplashScreenBackground">@color/splash_background</item>'
              if v31 else '')
    return f'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- Shown while the process starts. Removed when Flutter draws its first frame. -->
    <style name="LaunchTheme" parent="@android:style/{parent}">
        <item name="android:windowBackground">@drawable/launch_background</item>{splash}
    </style>
    <!-- Window colour behind the Flutter UI; matches the HomeClip canvas. -->
    <style name="NormalTheme" parent="@android:style/{parent}">
        <item name="android:windowBackground">@color/splash_background</item>
    </style>
</resources>
'''


def colors(value: str) -> str:
    return f'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="splash_background">{value}</color>
</resources>
'''


def build_android(r: Renderer):
    res = PLATFORM / 'android/app/src/main/res'
    if res.exists():
        shutil.rmtree(res)
    legacy = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
    splash = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    light_tile = logo.svg('light', shape='squircle')
    dark_tile = logo.svg('dark', shape='squircle')
    for dpi, px in legacy.items():
        # Legacy (pre-Android 8) icon: rounded tile with the usual 1/12 margin.
        tile = r.png(light_tile, px - 2 * round(px / 12))
        canvas = Image.new('RGBA', (px, px), (0, 0, 0, 0))
        canvas.paste(tile, (round(px / 12), round(px / 12)), tile)
        save_png(canvas, res / f'mipmap-{dpi}/ic_launcher.png')
    for dpi, factor in splash.items():
        size = round(112 * factor)
        save_png(r.png(light_tile, size), res / f'drawable-{dpi}/splash_logo.png')
        save_png(r.png(dark_tile, size), res / f'drawable-night-{dpi}/splash_logo.png')
    write(res / 'mipmap-anydpi-v26/ic_launcher.xml', ADAPTIVE)
    write(res / 'drawable/ic_launcher_background.xml', android_background())
    write(res / 'drawable/ic_launcher_foreground.xml',
          android_glyph('#FFFFFFFF', f'#FF{logo.CYAN[1:]}', '#FFFFFFFF'))
    write(res / 'drawable/ic_launcher_monochrome.xml',
          android_glyph('#FFFFFFFF', '#FFFFFFFF', '#FFFFFFFF'))
    write(res / 'drawable/launch_background.xml', LAUNCH_BACKGROUND)
    write(res / 'drawable-v21/launch_background.xml', LAUNCH_BACKGROUND)
    write(res / 'values/colors.xml', colors(SPLASH_LIGHT))
    write(res / 'values-night/colors.xml', colors(SPLASH_DARK))
    write(res / 'values/styles.xml', styles('Theme.Light.NoTitleBar', False))
    write(res / 'values-night/styles.xml', styles('Theme.Black.NoTitleBar', False))
    write(res / 'values-v31/styles.xml', styles('Theme.Light.NoTitleBar', True))
    write(res / 'values-night-v31/styles.xml', styles('Theme.Black.NoTitleBar', True))


# --------------------------------------------------------------------------
# iOS asset catalog: single-size icon with Dark and Tinted appearances (iOS 18).
# --------------------------------------------------------------------------

def _srgb(hex_color: str) -> dict:
    h = hex_color.lstrip('#')
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return {'color-space': 'srgb',
            'components': {'alpha': '1.000', 'red': f'{r:.3f}', 'green': f'{g:.3f}', 'blue': f'{b:.3f}'}}


DARK = [{'appearance': 'luminosity', 'value': 'dark'}]
TINTED = [{'appearance': 'luminosity', 'value': 'tinted'}]
INFO = {'author': 'xcode', 'version': 1}


def build_ios(r: Renderer):
    assets = PLATFORM / 'ios/Runner/Assets.xcassets'
    if assets.exists():
        shutil.rmtree(assets)
    icon = assets / 'AppIcon.appiconset'
    # Main icon must be opaque (App Store rejects alpha).
    save_png(r.png(logo.svg('light'), 1024, transparent=False), icon / 'AppIcon.png', opaque=True)
    # Dark: transparent background so iOS supplies its own dark plate.
    save_png(r.png(logo.svg('dark', transparent=True), 1024), icon / 'AppIcon-Dark.png')
    # Tinted: greyscale on black; iOS recolours it.
    save_png(r.png(logo.svg('tinted'), 1024, transparent=False).convert('L').convert('RGB'), icon / 'AppIcon-Tinted.png', opaque=True)
    base = {'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}
    write(icon / 'Contents.json', json.dumps({'images': [
        {**base, 'filename': 'AppIcon.png'},
        {**base, 'appearances': DARK, 'filename': 'AppIcon-Dark.png'},
        {**base, 'appearances': TINTED, 'filename': 'AppIcon-Tinted.png'},
    ], 'info': INFO}, indent=2) + '\n')

    launch = assets / 'LaunchImage.imageset'
    images = []
    for scale in (1, 2, 3):
        suffix = '' if scale == 1 else f'@{scale}x'
        size = 112 * scale
        save_png(r.png(logo.svg('light', shape='squircle'), size), launch / f'LaunchImage{suffix}.png')
        save_png(r.png(logo.svg('dark', shape='squircle'), size), launch / f'LaunchImage-Dark{suffix}.png')
        images.append({'idiom': 'universal', 'filename': f'LaunchImage{suffix}.png', 'scale': f'{scale}x'})
        images.append({'idiom': 'universal', 'appearances': DARK,
                       'filename': f'LaunchImage-Dark{suffix}.png', 'scale': f'{scale}x'})
    write(launch / 'Contents.json', json.dumps({'images': images, 'info': INFO}, indent=2) + '\n')

    color = assets / 'LaunchBackground.colorset'
    write(color / 'Contents.json', json.dumps({'colors': [
        {'idiom': 'universal', 'color': _srgb(SPLASH_LIGHT)},
        {'idiom': 'universal', 'appearances': DARK, 'color': _srgb(SPLASH_DARK)},
    ], 'info': INFO}, indent=2) + '\n')
    write(assets / 'Contents.json', json.dumps({'info': INFO}, indent=2) + '\n')


# --------------------------------------------------------------------------
# Windows .ico (multi-resolution) + README/store renders.
# --------------------------------------------------------------------------

def build_windows(r: Renderer):
    sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
    # Small sizes get an enlarged glyph so it stays legible in Explorer/taskbar.
    frames = [r.png(logo.svg('light', shape='squircle', scale=1.25 if s <= 32 else 1.0), s)
              for s in sizes]
    target = PLATFORM / 'windows/runner/resources/app_icon.ico'
    target.parent.mkdir(parents=True, exist_ok=True)
    frames[-1].save(target, format='ICO', sizes=[(s, s) for s in sizes], append_images=frames[:-1])


def build_marketing(r: Renderer):
    for variant in ('light', 'dark'):
        svg = logo.svg(variant, shape='squircle')
        write(OUT / f'homeclip-logo-{variant}.svg', svg + '\n')
        save_png(r.png(svg, 512), OUT / f'homeclip-logo-{variant}.png')


def main():
    with sync_playwright() as p:
        r = Renderer(p)
        try:
            build_android(r)
            build_ios(r)
            build_windows(r)
            build_marketing(r)
        finally:
            r.close()
    print(f'Branding assets written to {OUT.relative_to(ROOT)}/')


if __name__ == '__main__':
    main()
