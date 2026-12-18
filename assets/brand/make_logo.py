"""Gera as variações da logo Me Lembra Aí (SVG) a partir de uma única definição."""
import sys, pathlib

OUT = pathlib.Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)

# Monograma "M" geométrico (coordenadas em um quadro de 1024).
M_PATH = ("M286,724 L286,300 L378,300 L512,508 L646,300 L738,300 L738,724 "
          "L642,724 L642,470 L512,672 L382,470 L382,724 Z")
PING = (788, 252)   # centro do ponto de lembrete ("ping")
BITE = 80           # raio do recorte no canto do M (espaço do ponto)

# Deslocamento para centralizar a composição (M + ponto) no quadro.
SHIFT = (-53, 52)

def defs(bg=True):
    BX, BY, BR = PING[0], PING[1], BITE
    d = f'''
  <linearGradient id="gold" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#FFE9AE"/>
    <stop offset="0.45" stop-color="#FFC857"/>
    <stop offset="1" stop-color="#D99A2B"/>
  </linearGradient>
  <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.38"/>
    <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/>
  </linearGradient>
  <mask id="bite" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">
    <rect width="1024" height="1024" fill="#FFFFFF"/>
    <circle cx="{BX}" cy="{BY}" r="{BR}" fill="#000000"/>
  </mask>
  <filter id="lift" x="-20%" y="-20%" width="140%" height="150%">
    <feDropShadow dx="0" dy="16" stdDeviation="16" flood-color="#000000" flood-opacity="0.38"/>
  </filter>'''
    if bg:
        d += '''
  <linearGradient id="tile" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#1D3070"/>
    <stop offset="0.55" stop-color="#101B35"/>
    <stop offset="1" stop-color="#080E22"/>
  </linearGradient>
  <radialGradient id="glow" cx="0.5" cy="0.46" r="0.5">
    <stop offset="0" stop-color="#3157D5" stop-opacity="0.50"/>
    <stop offset="1" stop-color="#3157D5" stop-opacity="0"/>
  </radialGradient>'''
    return d

def mark(scale=1.0, shadow=True, flat=None):
    """O M dourado + ponto de lembrete, centralizados e escalados em torno do centro."""
    cx = cy = 512
    tx, ty = SHIFT
    px, py = PING
    f = f' filter="url(#lift)"' if shadow and not flat else ''
    fill = flat if flat else 'url(#gold)'
    sheen = '' if flat else f'<path d="{M_PATH}" fill="url(#sheen)" mask="url(#bite)"/>'
    ping = (f'<circle cx="{px}" cy="{py}" r="32" fill="{fill}"/>'
            f'<circle cx="{px}" cy="{py}" r="54" fill="none" stroke="{fill}" '
            f'stroke-width="7" opacity="0.55"/>')
    return (f'<g transform="translate({cx},{cy}) scale({scale}) translate({-cx+tx},{-cy+ty})"{f}>'
            f'<path d="{M_PATH}" fill="{fill}" mask="url(#bite)"/>{sheen}{ping}</g>')

def svg(body, d):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" '
            f'width="1024" height="1024"><defs>{d}</defs>{body}</svg>\n')

# 1) Ícone completo (cantos arredondados + filete dourado): ícone legado e logo no app.
tile = (f'<rect width="1024" height="1024" rx="232" fill="url(#tile)"/>'
        f'<rect width="1024" height="1024" rx="232" fill="url(#glow)"/>'
        f'<rect x="34" y="34" width="956" height="956" rx="204" fill="none" '
        f'stroke="#FFC857" stroke-opacity="0.28" stroke-width="3"/>'
        + mark(1.0))
(OUT / 'logo_tile.svg').write_text(svg(tile, defs()))

# 2) Primeiro plano do ícone adaptativo (zona segura: ~66% central).
(OUT / 'logo_foreground.svg').write_text(svg(mark(0.80), defs(bg=False)))

# 3) Fundo do ícone adaptativo (sem cantos nem filete: o sistema aplica a máscara).
bgbody = ('<rect width="1024" height="1024" fill="url(#tile)"/>'
          '<rect width="1024" height="1024" fill="url(#glow)"/>')
(OUT / 'logo_background.svg').write_text(svg(bgbody, defs()))

# 4) Monocromático (ícone temático do Android 13): silhueta sólida, o sistema aplica a cor.
(OUT / 'logo_monochrome.svg').write_text(svg(mark(0.80, shadow=False, flat='#000000'), defs(bg=False)))
print("ok")
