"""HomeClip logo geometry - the single source of truth.

Since 0.11.0: a metal paperclip as the "dot" of a Wi-Fi symbol on an almost
black (OLED) tile. The tile is the same in light and dark mode.

All coordinates live in a 1024 x 1024 canvas. The same numbers are mirrored in
lib/widgets/homeclip_logo.dart (Flutter CustomPainter), lib/services/web_ui.dart
(browser favicon) and in the Android vector drawables written by
tool/branding/generate_icons.py.
"""

# ---- Paperclip (classic "Gem" clip, drawn as one stroked wire).
CLIP_CX = 512
CLIP_TOP = 392
CLIP_H = 410
CLIP_W = 190
CLIP_GAP = 63          # distance between neighbouring legs
WIRE = 44              # wire thickness
OUTLINE = WIRE + 6     # dark edge around the wire
HIGHLIGHT = 9          # specular line on the wire
HIGHLIGHT_SHIFT = (-8, -6)

# ---- Wi-Fi arcs above the clip.
ARC_CX = 512
ARC_CY = 425
ARC_RADII = (172, 298)
ARC_W = 54
ARC_SIN = 0.766        # 50 degrees left/right of vertical
ARC_COS = 0.643

# ---- Palette.
BG_TOP = '#16171C'
BG_BOTTOM = '#000000'
GLOW = '#6D5CFF'
GLOW_OPACITY = 0.22
WAVE_A = '#8E7DFF'
WAVE_B = '#5EE7F5'
METAL = (('0', '#FFFFFF'), ('0.45', '#B7BECD'), ('0.7', '#E9EDF5'), ('1', '#8E96A8'))
EDGE = '#4A5061'
RIM_OPACITY = 0.10

# Kept for the app theme / older callers.
INDIGO = '#4F46E5'
VIOLET = '#7C6CFF'
CYAN = '#5EE7F5'


def clip_points():
    """Numbers of the clip path (also used by the Flutter painter)."""
    r1 = CLIP_W / 2
    r2 = (CLIP_W - CLIP_GAP) / 2
    r3 = (CLIP_W - 2 * CLIP_GAP) / 2
    bottom = CLIP_TOP + CLIP_H
    xl = CLIP_CX - CLIP_W / 2
    xr = CLIP_CX + CLIP_W / 2
    return dict(
        r1=r1, r2=r2, r3=r3,
        xl=xl, xr=xr, xm=xr - CLIP_GAP, xi=xl + CLIP_GAP,
        start=CLIP_TOP + CLIP_H * 0.2,
        yb1=bottom - r1,
        yt=CLIP_TOP + r2,
        yb2=bottom - r1 - 0.2 * CLIP_GAP,
        end=CLIP_TOP + CLIP_H * 0.30,
    )


def clip_path() -> str:
    p = clip_points()
    return (f'M{p["xr"]:g} {p["start"]:g} V{p["yb1"]:g} '
            f'A{p["r1"]:g} {p["r1"]:g} 0 0 1 {p["xl"]:g} {p["yb1"]:g} '
            f'V{p["yt"]:g} A{p["r2"]:g} {p["r2"]:g} 0 0 1 {p["xm"]:g} {p["yt"]:g} '
            f'V{p["yb2"]:g} A{p["r3"]:g} {p["r3"]:g} 0 0 1 {p["xi"]:g} {p["yb2"]:g} '
            f'V{p["end"]:g}')


def arc_path(radius: float) -> str:
    x0 = ARC_CX - radius * ARC_SIN
    x1 = ARC_CX + radius * ARC_SIN
    y = ARC_CY - radius * ARC_COS
    return f'M{x0:.1f} {y:.1f} A{radius:g} {radius:g} 0 0 1 {x1:.1f} {y:.1f}'


def arcs_path() -> str:
    return ' '.join(arc_path(r) for r in ARC_RADII)


# Gradient directions (objectBoundingBox fractions of the 1024 canvas).
WAVE_GRADIENT = (0.2, 0.2, 0.8, 0.5)
METAL_GRADIENT = (0.3, 0.42, 0.7, 0.82)


def _stroke(d, stroke, width, extra=''):
    return (f'<path d="{d}" fill="none" stroke="{stroke}" stroke-width="{width}" '
            f'stroke-linecap="round" stroke-linejoin="round"{extra}/>')


def glyph(variant: str) -> str:
    if variant in ('tinted', 'mono'):
        return (_stroke(arcs_path(), '#FFFFFF', ARC_W)
                + _stroke(clip_path(), '#FFFFFF', WIRE))
    hx, hy = HIGHLIGHT_SHIFT
    return (_stroke(arcs_path(), 'url(#wave)', ARC_W)
            + _stroke(clip_path(), EDGE, OUTLINE)
            + _stroke(clip_path(), 'url(#metal)', WIRE)
            + _stroke(clip_path(), '#FFFFFF', HIGHLIGHT,
                      f' stroke-opacity="0.85" transform="translate({hx} {hy})"'))


# Rounded tile used for in-app/Windows/README renderings (radius 22.5 %).
TILE_RADIUS = 230
SQUIRCLE = ('M230 0 H794 C921 0 1024 103 1024 230 V794 C1024 921 921 1024 794 1024 '
            'H230 C103 1024 0 921 0 794 V230 C0 103 103 0 230 0 Z')


def _gradient(gid, coords, stops):
    x1, y1, x2, y2 = coords
    s = ''.join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return (f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" '
            f'x1="{x1 * 1024:g}" y1="{y1 * 1024:g}" x2="{x2 * 1024:g}" y2="{y2 * 1024:g}">{s}</linearGradient>')


def defs() -> str:
    return ('<defs>'
            f'<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{BG_TOP}"/>'
            f'<stop offset="1" stop-color="{BG_BOTTOM}"/></linearGradient>'
            f'<radialGradient id="glow" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="{GLOW}" '
            f'stop-opacity="{GLOW_OPACITY}"/><stop offset="1" stop-color="{GLOW}" stop-opacity="0"/></radialGradient>'
            + _gradient('wave', WAVE_GRADIENT, (('0', WAVE_A), ('1', WAVE_B)))
            + _gradient('metal', METAL_GRADIENT, METAL)
            + f'<clipPath id="sq"><path d="{SQUIRCLE}"/></clipPath></defs>')


def svg(variant, *, shape='square', transparent=False, scale=1.0):
    """variant: light | dark (identical OLED artwork) | tinted | mono.

    shape: square (full bleed, OS masks it), squircle (rounded, for in-app /
    Windows / README), none (glyph only).
    """
    bg = ''
    if not transparent:
        if variant in ('light', 'dark'):
            bg = ('<rect width="1024" height="1024" fill="url(#bg)"/>'
                  '<rect width="1024" height="1024" fill="url(#glow)"/>')
        elif variant == 'tinted':
            bg = '<rect width="1024" height="1024" fill="#000000"/>'
    g = glyph(variant)
    if scale != 1.0:
        g = f'<g transform="translate(512 512) scale({scale}) translate(-512 -512)">{g}</g>'
    body = bg + g
    if shape == 'squircle':
        rim = ''
        if variant in ('light', 'dark') and not transparent:
            rim = (f'<path d="{SQUIRCLE}" fill="none" stroke="#FFFFFF" '
                   f'stroke-opacity="{RIM_OPACITY}" stroke-width="8"/>')
        body = f'<g clip-path="url(#sq)">{body}</g>{rim}'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">'
            f'{defs()}{body}</svg>')
