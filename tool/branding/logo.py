"""HomeClip logo geometry - the single source of truth.

All coordinates live in a 1024 x 1024 canvas. The same numbers are mirrored in
lib/widgets/homeclip_logo.dart (Flutter CustomPainter) and in the Android
vector drawables written by tool/branding/generate_icons.py.
"""

# House outline (stroked, round joins/caps).
STROKE = 60
HOUSE = 'M300 444 L512 266 L724 444 L724 702 Q724 758 668 758 L356 758 Q300 758 300 702 Z'
# Two "clipboard" text lines inside the house: (x, y, w, h).
LINE1 = (392, 526, 240, 48)
LINE2 = (392, 618, 160, 48)

# Brand palette.
INDIGO = '#4F46E5'
VIOLET = '#7C6CFF'
CYAN = '#5EE7F5'
NIGHT_TOP = '#151A33'
NIGHT_BOTTOM = '#05060B'
GLYPH_DARK_A = '#B9C2FF'
GLYPH_DARK_B = '#7DE9F7'


def _rect(r, fill):
    x, y, w, h = r
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h / 2}" fill="{fill}"/>'


def glyph(stroke, line1, line2):
    return (
        f'<path d="{HOUSE}" fill="none" stroke="{stroke}" stroke-width="{STROKE}" '
        f'stroke-linejoin="round" stroke-linecap="round"/>'
        + _rect(LINE1, line1)
        + _rect(LINE2, line2)
    )


# Rounded tile used for in-app/Windows/README renderings (radius 22.5 %).
TILE_RADIUS = 230
SQUIRCLE = ('M230 0 H794 C921 0 1024 103 1024 230 V794 C1024 921 921 1024 794 1024 '
            'H230 C103 1024 0 921 0 794 V230 C0 103 103 0 230 0 Z')


def svg(variant, *, shape='square', transparent=False, scale=1.0):
    """variant: light | dark | tinted | mono.

    shape: square (full bleed, OS masks it), squircle (rounded, for in-app /
    Windows / README), none (glyph only).
    """
    defs = f'''<defs>
  <linearGradient id="bgL" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="{VIOLET}"/><stop offset="1" stop-color="{INDIGO}"/>
  </linearGradient>
  <radialGradient id="glowL" cx="0.25" cy="0.15" r="0.9">
    <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.28"/><stop offset="0.6" stop-color="#FFFFFF" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="bgD" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="{NIGHT_TOP}"/><stop offset="1" stop-color="{NIGHT_BOTTOM}"/>
  </linearGradient>
  <radialGradient id="glowD" cx="0.5" cy="0.42" r="0.55">
    <stop offset="0" stop-color="{VIOLET}" stop-opacity="0.38"/><stop offset="1" stop-color="{VIOLET}" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="gD" x1="0.2" y1="0.2" x2="0.8" y2="0.85">
    <stop offset="0" stop-color="{GLYPH_DARK_A}"/><stop offset="1" stop-color="{GLYPH_DARK_B}"/>
  </linearGradient>
  <clipPath id="sq"><path d="{SQUIRCLE}"/></clipPath>
</defs>'''
    bg = ''
    if not transparent:
        if variant == 'light':
            bg = '<rect width="1024" height="1024" fill="url(#bgL)"/><rect width="1024" height="1024" fill="url(#glowL)"/>'
        elif variant == 'dark':
            bg = ('<rect width="1024" height="1024" fill="url(#bgD)"/>'
                  '<rect width="1024" height="1024" fill="url(#glowD)"/>')
        elif variant == 'tinted':
            bg = '<rect width="1024" height="1024" fill="#000000"/>'
    if variant == 'light':
        g = glyph('#FFFFFF', CYAN, '#FFFFFF')
    elif variant == 'dark':
        g = glyph('url(#gD)', CYAN, GLYPH_DARK_A)
    elif variant == 'tinted':
        g = glyph('#FFFFFF', '#FFFFFF', '#BDBDBD')
    else:
        g = glyph('#FFFFFF', '#FFFFFF', '#FFFFFF')
    if scale != 1.0:
        g = f'<g transform="translate(512 512) scale({scale}) translate(-512 -512)">{g}</g>'
    body = bg + g
    if shape == 'squircle':
        rim = ''
        if variant == 'dark' and not transparent:
            rim = f'<path d="{SQUIRCLE}" fill="none" stroke="#FFFFFF" stroke-opacity="0.14" stroke-width="10"/>'
        body = f'<g clip-path="url(#sq)">{body}</g>{rim}'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">'
            f'{defs}{body}</svg>')
