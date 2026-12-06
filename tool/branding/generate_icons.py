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

SPLASH_LIGHT = '#FAFAFA'
SPLASH_DARK = '#000000'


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


# The launcher shows the inner 72 of the 108 dp adaptive canvas. 0.0705 keeps
# the glyph at the same share of the visible icon as on iOS and Windows.
GLYPH_SCALE = 0.0705
GLYPH_SHIFT = 54 - 512 * GLYPH_SCALE


def _argb(hex_color: str, alpha: str = 'FF') -> str:
    return f'#{alpha}{hex_color.lstrip("#").upper()}'


def _gradient_attr(attr: str, coords, stops) -> str:
    x1, y1, x2, y2 = (v * 1024 for v in coords)
    items = ''.join(
        f'\n                    <item android:offset="{o}" android:color="{_argb(c)}" />'
        for o, c in stops)
    return f'''
            <aapt:attr name="{attr}">
                <gradient
                    android:type="linear"
                    android:startX="{x1:.0f}"
                    android:startY="{y1:.0f}"
                    android:endX="{x2:.0f}"
                    android:endY="{y2:.0f}">{items}
                </gradient>
            </aapt:attr>'''


def _stroke_path(data: str, width: float, *, color: str | None = None,
                 gradient: str = '', alpha: float | None = None) -> str:
    attrs = [f'android:pathData="{data}"', f'android:strokeWidth="{width:g}"',
             'android:strokeLineCap="round"', 'android:strokeLineJoin="round"']
    if color:
        attrs.append(f'android:strokeColor="{color}"')
    if alpha is not None:
        attrs.append(f'android:strokeAlpha="{alpha:g}"')
    joined = '\n            '.join(attrs)
    if gradient:
        return f'        <path\n            {joined}>{gradient}\n        </path>'
    return f'        <path\n            {joined} />'


def glyph_paths(mono: bool) -> str:
    """The logo glyph as Android vector paths in the 1024 canvas."""
    if mono:
        return '\n'.join([
            _stroke_path(logo.arcs_path(), logo.ARC_W, color='#FFFFFFFF'),
            _stroke_path(logo.clip_path(), logo.WIRE, color='#FFFFFFFF'),
        ])
    hx, hy = logo.HIGHLIGHT_SHIFT
    return '\n'.join([
        _stroke_path(logo.arcs_path(), logo.ARC_W, gradient=_gradient_attr(
            'android:strokeColor', logo.WAVE_GRADIENT, (('0', logo.WAVE_A), ('1', logo.WAVE_B)))),
        _stroke_path(logo.clip_path(), logo.OUTLINE, color=_argb(logo.EDGE)),
        _stroke_path(logo.clip_path(), logo.WIRE, gradient=_gradient_attr(
            'android:strokeColor', logo.METAL_GRADIENT, logo.METAL)),
        f'        <group android:translateX="{hx}" android:translateY="{hy}">',
        '    ' + _stroke_path(logo.clip_path(), logo.HIGHLIGHT, color='#FFFFFFFF', alpha=0.85)
        .replace('\n', '\n    '),
        '        </group>',
    ])


def vector(size_dp: int, scale: float, shift: float, body: str) -> str:
    return f'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="{size_dp}dp"
    android:height="{size_dp}dp"
    android:viewportWidth="{size_dp}"
    android:viewportHeight="{size_dp}">
    <group
        android:scaleX="{scale:.5f}"
        android:scaleY="{scale:.5f}"
        android:translateX="{shift:.3f}"
        android:translateY="{shift:.3f}">
{body}
    </group>
</vector>
'''


def android_glyph(mono: bool = False) -> str:
    return vector(108, GLYPH_SCALE, GLYPH_SHIFT, glyph_paths(mono))


# Status bar icon for notifications: white glyph filling the 24 dp canvas.
# Glyph incl. stroke spans y 200..824 (624 units), centred on 512.
STAT_SCALE = 22 / 640
STAT_SHIFT = 12 - 512 * STAT_SCALE


def android_status_icon() -> str:
    return vector(24, STAT_SCALE, STAT_SHIFT, glyph_paths(True))


# Drawables only referenced from Dart would be removed by resource shrinking.
KEEP = '''<?xml version="1.0" encoding="utf-8"?>
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/ic_stat_homeclip" />
'''


def android_background() -> str:
    # Same OLED tile as logo.svg(): near-black gradient + faint violet glow.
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
                android:startX="54" android:startY="0" android:endX="54" android:endY="108">
                <item android:offset="0" android:color="{_argb(logo.BG_TOP)}" />
                <item android:offset="1" android:color="{_argb(logo.BG_BOTTOM)}" />
            </gradient>
        </aapt:attr>
    </path>
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="radial"
                android:centerX="54" android:centerY="54" android:gradientRadius="54">
                <item android:offset="0" android:color="{_argb(logo.GLOW, '38')}" />
                <item android:offset="1" android:color="{_argb(logo.GLOW, '00')}" />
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
        dark = r.png(dark_tile, px - 2 * round(px / 12))
        canvas = Image.new('RGBA', (px, px), (0, 0, 0, 0))
        canvas.paste(dark, (round(px / 12), round(px / 12)), dark)
        save_png(canvas, res / f'mipmap-night-{dpi}/ic_launcher.png')
    for dpi, factor in splash.items():
        size = round(112 * factor)
        save_png(r.png(light_tile, size), res / f'drawable-{dpi}/splash_logo.png')
        save_png(r.png(dark_tile, size), res / f'drawable-night-{dpi}/splash_logo.png')
    write(res / 'mipmap-anydpi-v26/ic_launcher.xml', ADAPTIVE)
    # One OLED artwork for light and dark mode.
    write(res / 'drawable/ic_launcher_background.xml', android_background())
    write(res / 'drawable/ic_launcher_foreground.xml', android_glyph())
    write(res / 'drawable/ic_launcher_monochrome.xml', android_glyph(mono=True))
    write(res / 'drawable/ic_stat_homeclip.xml', android_status_icon())
    write(res / 'raw/homeclip_keep.xml', KEEP)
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
    # Dark: the same opaque night tile as Android/Windows (until 0.7.1 it was
    # transparent and looked different from the other platforms).
    save_png(r.png(logo.svg('dark'), 1024, transparent=False), icon / 'AppIcon-Dark.png', opaque=True)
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
    # app_icon.ico (light) is the file/Explorer/installer icon; the runner
    # switches the window/taskbar icon to app_icon_dark.ico in dark mode
    # (see tool/patch_platforms.py). Small sizes get a slightly enlarged
    # glyph so it stays legible at 16-32 px.
    for variant, name in (('light', 'app_icon.ico'), ('dark', 'app_icon_dark.ico')):
        frames = [r.png(logo.svg(variant, shape='squircle', scale=1.15 if s <= 32 else 1.0), s)
                  for s in sizes]
        target = PLATFORM / f'windows/runner/resources/{name}'
        target.parent.mkdir(parents=True, exist_ok=True)
        frames[-1].save(target, format='ICO', sizes=[(s, s) for s in sizes], append_images=frames[:-1])
    # Notification-area (tray) symbol, loaded by tray_manager as a Flutter asset.
    tray = ROOT / 'assets/tray/app_icon.ico'
    tray.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(PLATFORM / 'windows/runner/resources/app_icon.ico', tray)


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
