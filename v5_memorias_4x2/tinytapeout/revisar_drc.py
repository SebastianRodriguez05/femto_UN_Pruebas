#!/usr/bin/env python3
"""Separa los errores de Magic de femto_UN V5: dentro o fuera de las macros OpenRAM.

Lee el último reporte de DRC de Magic y las superposiciones ilegales de la
extracción para LVS, y cuenta cuántas caen dentro del rectángulo de alguna macro
(posición de config.json + tamaño del LEF) y cuántas fuera, por regla.

Uso:  python3 revisar_drc.py            (corrida en ~/tt_femto_v5/runs/wokwi)
      python3 revisar_drc.py <carpeta de la corrida>
"""
import json
import re
import shlex
import sys
from collections import Counter
from decimal import Decimal
from pathlib import Path

AQUI = Path(__file__).resolve().parent
corrida = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "tt_femto_v5/runs/wokwi"

# Rectángulos de las macros en µm
cfg = json.load(open(AQUI / "config.json"))
macros = []
for nombre, m in cfg["MACROS"].items():
    lef = (AQUI.parent / f"macros/{nombre}.lef").read_text()
    ancho, alto = map(float, re.search(r"SIZE\s+([\d.]+)\s+BY\s+([\d.]+)", lef).groups())
    for inst, d in m["instances"].items():
        mx, my = d["location"]
        macros.append((mx, my, mx + ancho, my + alto))
        print(f"{inst} ({nombre}): x = {mx:.2f} a {mx + ancho:.2f} µm, y = {my:.2f} a {my + alto:.2f} µm")


def dentro(caja):
    x1, y1, x2, y2 = caja
    return any(x1 >= a - 0.01 and x2 <= c + 0.01 and y1 >= b - 0.01 and y2 <= d + 0.01
               for a, b, c, d in macros)


def ultimo(patron):
    pasos = sorted(corrida.glob(patron))
    return pasos[-1] if pasos else None


# --- DRC de Magic -------------------------------------------------------------
paso = ultimo("*-magic-drc")
reporte = paso / "reports/drc_violations.magic.rpt"
regla, dentro_n, fuera = None, Counter(), Counter()
ejemplos = {}
for linea in open(reporte):
    linea = linea.rstrip()
    m = re.match(r"\s*(-?[\d.]+)um (-?[\d.]+)um (-?[\d.]+)um (-?[\d.]+)um", linea)
    if m:
        caja = tuple(float(v) for v in m.groups())
        if dentro(caja):
            dentro_n[regla] += 1
        else:
            fuera[regla] += 1
            ejemplos.setdefault(regla, linea.strip())
    elif linea and not linea.startswith(("-", "[INFO]")):
        regla = linea

print(f"\nDRC de Magic ({paso.name}): {sum(dentro_n.values())} marcas dentro de las macros,"
      f" {sum(fuera.values())} fuera")
for r, n in fuera.most_common():
    if r != cfg.get("DESIGN_NAME", "tt_um_femto"):
        print(f"  FUERA  {n:6d}  {r}\n           ej.: {ejemplos[r]}")
for r, n in dentro_n.most_common(8):
    print(f"  dentro {n:6d}  {r}")
# Reglas de met4 dentro de las macros: ahí están los tramos de alimentación
met4 = {r: n for r, n in dentro_n.items() if r and ("Metal4" in r or "met4" in r)}
print("  Reglas de met4 dentro de las macros (tramos de alimentación):", met4 or "ninguna")

# --- Superposiciones ilegales de la extracción (LVS) ---------------------------
paso = ultimo("*-magic-spiceextraction")
if paso and (paso / "feedback.txt").exists():
    escala = Decimal((paso / "cif_scale.txt").read_text().strip())
    partes = list(shlex.shlex((paso / "feedback.txt").read_text(), posix=True))
    print(f"\nSuperposiciones ilegales ({paso.name}):")
    caja = None
    while partes:
        p = partes.pop(0)
        if p == "box":
            caja = tuple(float(Decimal(v) * escala) for v in partes[:4])
            partes = partes[4:]
        elif p == "feedback":
            partes.pop(0)
            texto = partes.pop(0)
            partes.pop(0)
            if "Illegal overlap" in texto:
                lugar = "dentro de una macro" if dentro(caja) else "fuera de las macros"
                print(f"  x = {caja[0]:.2f}-{caja[2]:.2f}, y = {caja[1]:.2f}-{caja[3]:.2f} µm ({lugar}): {texto}")
