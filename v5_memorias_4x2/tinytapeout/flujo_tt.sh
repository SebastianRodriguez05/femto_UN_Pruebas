#!/usr/bin/env bash
# =============================================================================
#  Flujo de Tiny Tapeout para femto_UN V5, en el computador local.
#  Hace los mismos pasos que las GitHub Actions de TT (tt-gds-action@ttsky25b):
#
#    ./flujo_tt.sh instalar   una sola vez: venv, tt-support-tools, LibreLane
#    ./flujo_tt.sh preparar   arma el proyecto TT en $TT_WORK con el RTL de ../rtl
#    ./flujo_tt.sh pdn        prueba rápida: LibreLane solo hasta la red de
#                             alimentación, para ver si la macro queda conectada
#    ./flujo_tt.sh colocar    prueba rápida: LibreLane hasta la colocación, para
#                             ver la ocupación antes del ruteo (el paso largo)
#    ./flujo_tt.sh test       acción "test":     cocotb sobre el RTL
#    ./flujo_tt.sh gds        acción "gds":      LibreLane (GDS) + resúmenes + PNG
#    ./flujo_tt.sh gl_test    acción "gl_test":  cocotb sobre la netlist post-layout
#    ./flujo_tt.sh continuar <Paso>   sigue una corrida detenida desde <Paso>,
#                             y después gl_test y copiar
#    ./flujo_tt.sh terminar   después de un LibreLane terminado con "continuar":
#                             metadatos, resúmenes, entrega, gl_test y copiar
#    ./flujo_tt.sh copiar     trae los resultados a ../post_layout y llena
#                             las tablas del README (resumen_tt.py)
#    ./flujo_tt.sh todo       preparar + test + gds + gl_test + copiar
#
#  Versiones: las mismas del chip fabricado (TTSKY25b, 5 nov 2025):
#  tt-support-tools 690a4c8, LibreLane 2.4.2 (Docker), PDK sky130A.
#
#  Variables (opcionales):
#    TT_WORK      carpeta de trabajo         (por defecto ~/tt_femto_v5)
#    COCOTB_VENV  venv con cocotb            (por defecto ~/venvs/cocotb)
#    IVERILOG_BIN carpeta de Icarus 12       (por defecto ~/iverilog12/bin)
#    PDK_ROOT     PDK de ciel                (por defecto ~/.ciel)
# =============================================================================
set -eo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # v5_memorias_4x2/tinytapeout
VER="$(dirname "$AQUI")"                                # v5_memorias_4x2
TT_WORK="${TT_WORK:-$HOME/tt_femto_v5}"
COCOTB_VENV="${COCOTB_VENV:-$HOME/venvs/cocotb}"
IVERILOG_BIN="${IVERILOG_BIN:-$HOME/iverilog12/bin}"
export PDK_ROOT="${PDK_ROOT:-$HOME/.ciel}"
export PDK=sky130A

TT_TOOLS_REF=690a4c847059646d8c2a5c1da263dfd7175568e3
LIBRELANE_VERSION=2.4.2
TOP=tt_um_femto

paso() { echo -e "\n\033[1;34m==> $*\033[0m"; }

# make termina bien aunque fallen las pruebas: se revisa results.xml (igual que TT)
revisar_resultados() {
    [ -f results.xml ] || { echo "No se generó results.xml"; exit 1; }
    if grep -q "<failure" results.xml; then echo "FALLARON PRUEBAS (ver results.xml)"; exit 1; fi
    echo "PRUEBAS OK"
}

venv_tt()     { source "$TT_WORK/.venv/bin/activate"; }
venv_cocotb() { deactivate 2>/dev/null || true; source "$COCOTB_VENV/bin/activate"; export PATH="$IVERILOG_BIN:$PATH"; }

instalar() {
    paso "Revisando requisitos"
    command -v python3.12 >/dev/null || { echo "Falta python3.12 (sudo dnf install python3.12)"; exit 1; }
    command -v docker     >/dev/null || { echo "Falta Docker"; exit 1; }
    docker info >/dev/null 2>&1      || { echo "Docker no responde: sudo systemctl start docker y agregar el usuario al grupo docker"; exit 1; }

    mkdir -p "$TT_WORK"
    paso "tt-support-tools ($TT_TOOLS_REF)"
    if [ ! -d "$TT_WORK/tt" ]; then
        git clone https://github.com/TinyTapeout/tt-support-tools "$TT_WORK/tt"
    fi
    git -C "$TT_WORK/tt" checkout -q "$TT_TOOLS_REF"

    paso "Entorno de Python ($TT_WORK/.venv) con LibreLane $LIBRELANE_VERSION"
    [ -d "$TT_WORK/.venv" ] || python3.12 -m venv "$TT_WORK/.venv"
    venv_tt
    pip install -q --upgrade pip
    pip install -q -r "$TT_WORK/tt/requirements.txt"
    pip install -q "librelane==$LIBRELANE_VERSION"

    paso "Imagen de Docker de LibreLane"
    docker pull "ghcr.io/librelane/librelane:$LIBRELANE_VERSION"
    echo "Listo. El PDK sky130A lo descarga LibreLane en $PDK_ROOT en la primera corrida."
}

preparar() {
    paso "Armando el proyecto TT en $TT_WORK"
    [ -d "$TT_WORK/tt" ] || { echo "Primero: ./flujo_tt.sh instalar"; exit 1; }
    mkdir -p "$TT_WORK/src" "$TT_WORK/docs" "$TT_WORK/test"
    cp "$AQUI/info.yaml"            "$TT_WORK/"
    cp "$AQUI/config.json"          "$TT_WORK/src/"
    cp "$AQUI/docs/info.md"         "$TT_WORK/docs/"
    cp "$VER"/rtl/*.v                "$TT_WORK/src/"
    cp "$AQUI"/test/{Makefile,tb.v,test.py,requirements.txt} "$TT_WORK/test/"
    cp "$VER"/sim/spiflash.v "$VER"/sim/hex/hello_v5.hex "$TT_WORK/test/"
    cp "$AQUI/pdn_cfg.tcl"          "$TT_WORK/src/"
    # modelo de la macro (simulación); no se sintetiza
    cp "$VER"/rtl/sky130_sram_32x32.v "$TT_WORK/test/"
    rm -f "$TT_WORK/src/sky130_sram_32x32.v"
    mkdir -p "$TT_WORK/macros"
    for f in sky130_sram_32x32.gds sky130_sram_32x32.lef sky130_sram_32x32_TT_1p8V_25C.lib; do
        [ -f "$VER/macros/$f" ] || { echo "Falta macros/$f (es la macro de la V3)"; exit 1; }
        cp "$VER/macros/$f" "$TT_WORK/macros/"
    done

    # tt_tool.py necesita que la carpeta sea un repositorio git con remoto
    cd "$TT_WORK"
    if [ ! -d .git ]; then
        git init -q
        printf 'tt/\n.venv/\nruns/\ntt_submission/\ntest/sim_build/\n*.vcd\n' > .gitignore
        git remote add origin "$(git -C "$VER" remote get-url origin 2>/dev/null || echo https://github.com/dmejiaho/femto_UN_versiones)"
    fi
    git add -A
    git -c user.name=femto -c user.email=femto@local commit -q -m "femto_UN V5 $(date +%F_%T)" --allow-empty
}

pdn() {
    paso "Prueba rápida: LibreLane hasta la red de alimentación (OpenROAD.GeneratePDN)"
    venv_tt
    cd "$TT_WORK"
    ./tt/tt_tool.py --create-user-config
    rm -rf runs/pdn && mkdir -p runs/pdn
    python -m librelane --pdk-root "$PDK_ROOT" --docker-no-tty --dockerized \
        --run-tag pdn --force-run-dir runs/pdn --to OpenROAD.GeneratePDN src/config_merged.json
    paso "Mensajes de pdn_cfg.tcl"
    grep -h "\[femto\]" runs/pdn/*-openroad-generatepdn/*.log
    echo "DEF con la red: $(ls runs/pdn/*-openroad-generatepdn/*.def)"
}

# Prueba rápida antes del ruteo: síntesis, floorplan con la macro, red de
# alimentación y colocación. Si la lógica no cabe, falla aquí en minutos (GPL-0302)
# y no después de horas de ruteo. Imprime la ocupación.
colocar() {
    paso "Prueba rápida: LibreLane hasta la colocación (OpenROAD.DetailedPlacement)"
    venv_tt
    cd "$TT_WORK"
    ./tt/tt_tool.py --create-user-config
    rm -rf runs/colocar && mkdir -p runs/colocar
    python -m librelane --pdk-root "$PDK_ROOT" --docker-no-tty --dockerized \
        --run-tag colocar --force-run-dir runs/colocar --to OpenROAD.DetailedPlacement src/config_merged.json
    paso "Mensajes de pdn_cfg.tcl"
    grep -h "\[femto\]" runs/colocar/*-openroad-generatepdn/*.log
    paso "Ocupación después de colocar"
    python3 - <<'PY'
import json, glob
m = json.load(open(sorted(glob.glob("runs/colocar/*-openroad-detailedplacement/state_out.json"))[-1]))["metrics"]
nucleo = m.get("design__core__area")
celdas = m.get("design__instance__area")
macros = m.get("design__instance__area__macros", 0)
if not nucleo or not celdas:
    print("No están las métricas de área; claves disponibles:", sorted(k for k in m if "area" in k))
else:
    libre = nucleo - macros
    print(f"Núcleo: {nucleo:,.0f} µm²   macro: {macros:,.0f} µm²   celdas estándar: {celdas - macros:,.0f} µm²")
    print(f"Densidad de celdas estándar fuera de la macro: {100 * (celdas - macros) / libre:.1f} %"
          f"   (PL_TARGET_DENSITY_PCT = 70 %)")
PY
}

test_rtl() {
    paso "Acción test: cocotb sobre el RTL"
    venv_cocotb
    cd "$TT_WORK/test"
    rm -f results.xml; make clean >/dev/null
    make
    revisar_resultados
}

gds() {
    paso "Acción gds: LibreLane (tarda varios minutos)"
    venv_tt
    cd "$TT_WORK"
    ./tt/tt_tool.py --create-user-config
    ./tt/tt_tool.py --harden
    resumenes
}

# Sigue una corrida que se detuvo, desde el paso indicado (p. ej. Magic.WriteLEF),
# sin repetir la síntesis, la colocación ni el ruteo. Usa la misma carpeta
# runs/wokwi: LibreLane toma el último estado guardado y numera los pasos nuevos
# a continuación.
continuar() {
    [ -n "$1" ] || { echo "Uso: ./flujo_tt.sh continuar <Paso>   (p. ej. Magic.WriteLEF)"; exit 1; }
    paso "LibreLane desde $1 (misma corrida runs/wokwi)"
    venv_tt
    cd "$TT_WORK"
    ./tt/tt_tool.py --create-user-config
    python -m librelane --pdk-root "$PDK_ROOT" --docker-no-tty --dockerized \
        --run-tag wokwi --force-run-dir runs/wokwi --from "$1" src/config_merged.json
    metadatos
    resumenes
}

# Lo que tt_tool.py --harden escribe al terminar LibreLane (pdk.json y
# final/commit_id.json). Hace falta cuando la corrida se terminó con "continuar".
metadatos() {
    venv_tt
    cd "$TT_WORK"
    python3 - <<'PY'
import json, sys
from git import Repo
sys.path.insert(0, "tt")
from tech import Sky130Tech
ll = json.load(open("runs/wokwi/resolved.json"))
pdk = Sky130Tech().read_pdk_version(ll["PDK_ROOT"])
json.dump({"FLOW_NAME": "LibreLane", "FLOW_VERSION": ll["meta"]["librelane_version"],
           "PDK": ll["PDK"], "PDK_SOURCE": pdk["source"], "PDK_VERSION": pdk["version"]},
          open("runs/wokwi/pdk.json", "w"), indent=2)
proyecto, tt = Repo("."), Repo("tt")
json.dump({"app": f"Tiny Tapeout (detached) {tt.commit().hexsha[:8]}",
           "repo": list(proyecto.remotes[0].urls)[0], "commit": proyecto.commit().hexsha,
           "workflow_url": None}, open("runs/wokwi/final/commit_id.json", "w"), indent=2)
print("pdk.json y final/commit_id.json escritos")
PY
}

resumenes() {
    venv_tt
    cd "$TT_WORK"
    paso "Resúmenes (como el resumen de la acción en GitHub)"
    {
        echo "# femto_UN V5 — resultados del flujo de Tiny Tapeout"
        echo
        ./tt/tt_tool.py --print-warnings
        ./tt/tt_tool.py --print-stats
        ./tt/tt_tool.py --print-cell-category
    } > resumen.md
    cat resumen.md

    ./tt/tt_tool.py --create-tt-submission
    ./tt/tt_tool.py --create-png 2>&1 || echo "AVISO: no se pudo generar el PNG"
}

gl_test() {
    paso "Acción gl_test: cocotb sobre la netlist post-layout"
    venv_cocotb
    cd "$TT_WORK/test"
    cp "$TT_WORK/tt_submission/$TOP.v" gate_level_netlist.v
    rm -f results.xml; make clean >/dev/null
    GATES=yes make
    revisar_resultados
}

copiar() {
    paso "Copiando resultados a $VER/post_layout"
    mkdir -p "$VER/post_layout"
    cp "$TT_WORK/tt_submission/$TOP.v"        "$VER/post_layout/$TOP.v"
    cp "$TT_WORK/resumen.md"                  "$VER/post_layout/"
    cp "$TT_WORK/tt_submission/stats/metrics.csv" "$VER/post_layout/" 2>/dev/null || true
    cp "$TT_WORK/gds_render.png"              "$VER/post_layout/" 2>/dev/null || true
    echo "GDS completo: $TT_WORK/tt_submission/$TOP.gds"

    paso "Mapa del layout (mapa_layout.py)"
    python3 "$AQUI/mapa_layout.py" "$TT_WORK/runs/wokwi/final/def/$TOP.def" "$VER/post_layout/mapa_memoria.svg"

    paso "Tablas de resultados en el README (resumen_tt.py, comparando con la V3)"
    COMPARAR="$(dirname "$VER")/v3_spi_unico_openram_irq"
    [ -f "$COMPARAR/post_layout/metrics.csv" ] || COMPARAR=""
    python3 "$AQUI/resumen_tt.py" "$VER" $COMPARAR
}

case "${1:-todo}" in
    instalar) instalar ;;
    preparar) preparar ;;
    pdn)      preparar; pdn ;;
    colocar)  preparar; colocar ;;
    continuar) preparar; continuar "$2"; gl_test; copiar ;;
    terminar) metadatos; resumenes; gl_test; copiar ;;
    test)     test_rtl ;;
    gds)      gds ;;
    gl_test)  gl_test ;;
    copiar)   copiar ;;
    todo)     preparar; test_rtl; gds; gl_test; copiar ;;
    *) sed -n 3,21p "$0"; exit 1 ;;
esac
