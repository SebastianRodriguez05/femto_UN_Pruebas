#!/usr/bin/env python3
"""Tabla de resultados del flujo de Tiny Tapeout (LibreLane).

Lee post_layout/metrics.csv y post_layout/resumen.md de una versión y escribe
las tablas en su README, entre las marcas
    <!-- inicio resultados_tt -->  y  <!-- fin resultados_tt -->
(si el README no tiene las marcas, solo las imprime).

Uso:  python3 resumen_tt.py ../            (carpeta de la versión)
      python3 resumen_tt.py ../ ../../v1_base   (agrega una columna para comparar)
"""
import csv
import re
import sys
from pathlib import Path

PERIODO_NS = 25.0          # CLOCK_PERIOD de config.json (40 MHz)
INICIO, FIN = "<!-- inicio resultados_tt -->", "<!-- fin resultados_tt -->"


def leer(version):
    pl = Path(version) / "post_layout"
    m = {k: v for k, v in csv.reader(open(pl / "metrics.csv"))}
    r = open(pl / "resumen.md").read()
    util = re.search(r"\|\s*([\d.]+)\s*%\s*\|\s*(\d+)\s*\|", r)
    ffs = re.search(r"\|Flip Flops \|.*\|\s*(\d+)\|", r)
    lat = re.search(r"\|Latch\w* \|.*\|\s*(\d+)\|", r)
    total = re.search(r"## (\d+) total cells", r)
    return m, {
        "util": float(util.group(1)), "cable": int(util.group(2)),
        "ff": int(ffs.group(1)) if ffs else 0, "latch": int(lat.group(1)) if lat else 0,
        "celdas": int(total.group(1)),
    }


def coma(x):
    return x.replace(".", ",")


def mil(x):
    return f"{float(x):,.0f}".replace(",", " ")


def filas(version):
    m, r = leer(version)
    die, cel = float(m["design__die__area"]), float(m["design__instance__area"])
    ws = float(m["timing__setup__ws"])
    fmax = 1000 / (PERIODO_NS - ws) if ws < 0 else 1000 / PERIODO_NS
    return [
        ("Área del bloque (4×2 tiles)", f"{mil(die)} µm²"),
        ("Área de celdas", f"{mil(cel)} µm²"),
        ("  de ellas, macros (OpenRAM)", f"{mil(m.get('design__instance__area__macros', 0))} µm²"),
        ("Ocupación del bloque (celdas / bloque)", coma(f"{100 * cel / die:.1f} %")),
        ("Utilización del núcleo (resumen de TT)", coma(f"{r['util']:.1f} %")),
        ("Celdas (sin relleno ni tap)", mil(r["celdas"])),
        ("Flip-flops / latches", f"{mil(r['ff'])} / {r['latch']}"),
        ("Cable ruteado", f"{r['cable'] / 1000:.0f} mm"),
        ("DRC ruteo / Magic", f"{m['route__drc_errors']} / {m['magic__drc_error__count']}"),
        ("LVS", f"{m['design__lvs_error__count']} errores"),
        ("Diodos de antena", m["antenna_diodes_count"]),
        ("Redes con aviso de antena", f"{m['antenna__violating__nets']} ({m['antenna__violating__pins']} pines)"),
        ("Violaciones de hold (todas las esquinas)", m["timing__hold_vio__count"]),
        ("Reloj máximo en la peor esquina", ("≥ " if ws >= 0 else "≈ ") + coma(f"{fmax:.1f} MHz")),
    ], m


def tabla_tiempos(m):
    t = ["| Esquina | Setup (peor holgura) | Hold (peor holgura) | Violaciones de setup |",
         "|---|---|---|---|"]
    for nombre, c in [("tt, 25 °C, 1,80 V", "nom_tt_025C_1v80"),
                      ("ff, −40 °C, 1,95 V", "nom_ff_n40C_1v95"),
                      ("ss, 100 °C, 1,60 V", "nom_ss_100C_1v60")]:
        s = float(m[f"timing__setup__ws__corner:{c}"])
        h = float(m[f"timing__hold__ws__corner:{c}"])
        n = m[f"timing__setup_vio__count__corner:{c}"]
        t.append(coma(f"| {nombre} | {s:+.2f} ns | {h:+.2f} ns | {n} |").replace("-", "−"))
    return "\n".join(t)


def main():
    version = Path(sys.argv[1]).resolve()
    propias, m = filas(version)
    nombre = version.name.split("_")[0].upper()          # v2_spi_unico_irq -> V2
    if len(sys.argv) > 2:
        otra = Path(sys.argv[2]).resolve()
        ajenas, _ = filas(otra)
        lineas = [f"| Resultado | {otra.name.split('_')[0].upper()} | {nombre} |", "|---|---|---|"]
        lineas += [f"| {a} | {b[1]} | {v} |" for (a, v), b in zip(propias, ajenas)]
    else:
        lineas = ["| Resultado | Valor |", "|---|---|"]
        lineas += [f"| {a} | {v} |" for a, v in propias]
    texto = "\n".join(lineas) + "\n\nTiempos con el reloj de 25 ns (40 MHz) que fija el flujo:\n\n" + tabla_tiempos(m)
    print(texto)

    readme = version / "README.md"
    contenido = readme.read_text()
    if INICIO in contenido and FIN in contenido:
        antes, resto = contenido.split(INICIO, 1)
        despues = resto.split(FIN, 1)[1]
        readme.write_text(f"{antes}{INICIO}\n{texto}\n{FIN}{despues}")
        print(f"\nTablas actualizadas en {readme}")


if __name__ == "__main__":
    main()
