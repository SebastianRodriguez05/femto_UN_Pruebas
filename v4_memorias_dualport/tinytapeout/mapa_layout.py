#!/usr/bin/env python3
"""Mapa del layout final: cada celda de lógica es un punto y cada memoria
OpenRAM un rectángulo rayado con su nombre y sus medidas (SVG, sin dependencias).

Lee el DEF final de LibreLane (posición de cada celda) y el LEF de cada macro
(tamaño de cada macro, macros/<macro>.lef). No dibuja las celdas de relleno, tap ni diodos.

Uso:  python3 mapa_layout.py                       (corrida en ~/tt_femto_v4)
      python3 mapa_layout.py <def> <salida.svg>
"""
import re
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent
DEF = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "tt_femto_v4/runs/wokwi/final/def/tt_um_femto.def"
SALIDA = Path(sys.argv[2]) if len(sys.argv) > 2 else AQUI.parent / "post_layout/mapa_memoria.svg"
# Nombre que se muestra para cada instancia de macro
NOMBRES = {"femto0.stack": "Pila", "femto0.sram": "RAM de variables",
           "femto0.CPU.banco.regfile_sram": "Banco de registros"}
NO_LOGICA = re.compile(r"__(decap|fill|tapvpwrvgnd|diode)")

texto = DEF.read_text()
dbu = int(re.search(r"UNITS DISTANCE MICRONS (\d+)", texto).group(1))
x0, y0, x1, y1 = (int(v) / dbu for v in re.search(
    r"DIEAREA \( (-?\d+) (-?\d+) \) \( (-?\d+) (-?\d+) \)", texto).groups())


def tamano(macro):
    lef = (AQUI.parent / f"macros/{macro}.lef").read_text()
    return tuple(map(float, re.search(r"SIZE\s+([\d.]+)\s+BY\s+([\d.]+)", lef).groups()))


componentes = texto.split("COMPONENTS", 1)[1].split("END COMPONENTS", 1)[0]
puntos, macros = [], []
for c in componentes.split(";"):
    m = re.search(r"-\s+(\S+)\s+(\S+).*?\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", c, re.S)
    if not m:
        continue
    inst, celda, x, y = m.groups()
    x, y = int(x) / dbu, int(y) / dbu
    if celda.startswith("sky130_sram_"):
        macros.append((inst.replace("\\", ""), celda, x, y) + tamano(celda))
    elif not NO_LOGICA.search(celda):
        puntos.append((x, y))

# Tamaño en tiles de Tiny Tapeout (anchos y altos de tile_sizes.yaml)
ANCHOS = {161.0: 1, 334.88: 2, 508.76: 3, 682.64: 4, 856.52: 5, 1030.4: 6, 1378.16: 8}
ALTOS = {111.52: 1, 225.76: 2, 511.36: 4}
cerca = lambda tabla, v: tabla[min(tabla, key=lambda k: abs(k - v))]
tiles = f"{cerca(ANCHOS, x1 - x0)}×{cerca(ALTOS, y1 - y0)}"

# --- SVG: 1 µm = ESC px, y hacia arriba como en el layout ----------------------
ESC, M = 1.5, 60
W, H = (x1 - x0) * ESC + 2 * M, (y1 - y0) * ESC + 2 * M
px = lambda x: M + (x - x0) * ESC
py = lambda y: M + (y1 - y) * ESC
fmt = lambda v: f"{v:.2f}".replace(".", ",")

s = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" '
     f'viewBox="0 0 {W:.0f} {H:.0f}" font-family="DejaVu Sans, Arial, sans-serif">',
     '<defs><pattern id="rayas" width="8" height="8" patternUnits="userSpaceOnUse" '
     'patternTransform="rotate(45)"><line x1="0" y1="0" x2="0" y2="8" stroke="#555" stroke-width="1.2"/>'
     '</pattern></defs>',
     f'<rect width="{W:.0f}" height="{H:.0f}" fill="white"/>',
     f'<text x="{W / 2:.0f}" y="22" font-size="15" text-anchor="middle">femto_UN V4: memorias OpenRAM '
     f'y celdas de lógica; cada punto es una celda ({len(puntos)} celdas)</text>',
     # bloque 4x2 y cotas
     f'<rect x="{px(x0):.1f}" y="{py(y1):.1f}" width="{(x1 - x0) * ESC:.1f}" height="{(y1 - y0) * ESC:.1f}" '
     'fill="none" stroke="black" stroke-width="2"/>',
     f'<line x1="{px(x0):.1f}" y1="{M - 14}" x2="{px(x1):.1f}" y2="{M - 14}" stroke="black"/>',
     f'<text x="{W / 2:.0f}" y="{M - 19}" font-size="11" text-anchor="middle">{fmt(x1 - x0)} µm ({tiles} tiles)</text>',
     f'<line x1="{W - M + 14}" y1="{py(y1):.1f}" x2="{W - M + 14}" y2="{py(y0):.1f}" stroke="black"/>',
     f'<text x="{W - M + 26}" y="{H / 2:.0f}" font-size="11" text-anchor="middle" '
     f'transform="rotate(90 {W - M + 26} {H / 2:.0f})">{fmt(y1 - y0)} µm</text>']

for x, y in puntos:
    s.append(f'<rect x="{px(x):.1f}" y="{py(y) - 2:.1f}" width="2" height="2" fill="black"/>')

for inst, celda, x, y, ancho_m, alto_m in macros:
    a, b = px(x), py(y + alto_m)
    w, h = ancho_m * ESC, alto_m * ESC
    puertos = "2 puertos" if celda.endswith("1rw1r") else "1 puerto"
    s += [f'<rect x="{a:.1f}" y="{b:.1f}" width="{w:.1f}" height="{h:.1f}" fill="url(#rayas)" '
          'stroke="black" stroke-width="1.5"/>',
          f'<rect x="{a + w / 2 - 175:.1f}" y="{b + h / 2 - 33:.1f}" width="350" height="62" '
          'fill="white" stroke="black"/>',
          f'<text x="{a + w / 2:.1f}" y="{b + h / 2 - 14:.1f}" font-size="13" text-anchor="middle" '
          f'font-weight="bold">{NOMBRES.get(inst, inst)}</text>',
          f'<text x="{a + w / 2:.1f}" y="{b + h / 2 + 3:.1f}" font-size="13" text-anchor="middle">'
          f'OpenRAM {celda} ({puertos})</text>',
          f'<text x="{a + w / 2:.1f}" y="{b + h / 2 + 20:.1f}" font-size="13" text-anchor="middle">'
          f'{fmt(ancho_m)} × {fmt(alto_m)} µm en ({fmt(x)}; {fmt(y)})</text>']

area_bloque = (x1 - x0) * (y1 - y0)
area_macros = sum(m[4] * m[5] for m in macros)
mil = lambda v: f"{v:,.0f}".replace(",", " ")
s.append(f'<text x="{W / 2:.0f}" y="{H - 18:.0f}" font-size="12" text-anchor="middle">Macros: '
         f'{mil(area_macros)} µm², el {fmt(100 * area_macros / area_bloque)} % del bloque '
         f'de {mil(area_bloque)} µm²</text>')
s.append("</svg>")

SALIDA.parent.mkdir(parents=True, exist_ok=True)
SALIDA.write_text("\n".join(s))
print(f"{SALIDA}: {len(puntos)} celdas de lógica, {len(macros)} macros")
