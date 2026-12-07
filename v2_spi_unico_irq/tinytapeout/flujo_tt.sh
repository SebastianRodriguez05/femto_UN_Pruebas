#!/usr/bin/env bash
# =============================================================================
#  Flujo de Tiny Tapeout para femto_UN V2, en el computador local.
#  Hace los mismos pasos que las GitHub Actions de TT (tt-gds-action@ttsky25b):
#
#    ./flujo_tt.sh instalar   una sola vez: venv, tt-support-tools, LibreLane
#    ./flujo_tt.sh preparar   arma el proyecto TT en $TT_WORK con el RTL de ../rtl
#    ./flujo_tt.sh test       acción "test":     cocotb sobre el RTL
#    ./flujo_tt.sh gds        acción "gds":      LibreLane (GDS) + resúmenes + PNG
#    ./flujo_tt.sh gl_test    acción "gl_test":  cocotb sobre la netlist post-layout
#    ./flujo_tt.sh copiar     trae los resultados a ../post_layout y llena
#                             las tablas del README (resumen_tt.py)
#    ./flujo_tt.sh todo       preparar + test + gds + gl_test + copiar
#
#  Versiones: las mismas del chip fabricado (TTSKY25b, 5 nov 2025):
#  tt-support-tools 690a4c8, LibreLane 2.4.2 (Docker), PDK sky130A.
#
#  Variables (opcionales):
#    TT_WORK      carpeta de trabajo         (por defecto ~/tt_femto_v2)
#    COCOTB_VENV  venv con cocotb            (por defecto ~/venvs/cocotb)
#    IVERILOG_BIN carpeta de Icarus 12       (por defecto ~/iverilog12/bin)
#    PDK_ROOT     PDK de ciel                (por defecto ~/.ciel)
# =============================================================================
set -eo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # v2_spi_unico_irq/tinytapeout
VER="$(dirname "$AQUI")"                                # v2_spi_unico_irq
TT_WORK="${TT_WORK:-$HOME/tt_femto_v2}"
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
    cp "$VER"/sim/{spiflash.v,spiram_estricto.v,config.v} "$TT_WORK/test/"
    cp "$VER"/sim/hex/hello_irq.hex  "$TT_WORK/test/"

    # tt_tool.py necesita que la carpeta sea un repositorio git con remoto
    cd "$TT_WORK"
    if [ ! -d .git ]; then
        git init -q
        printf 'tt/\n.venv/\nruns/\ntt_submission/\ntest/sim_build/\n*.vcd\n' > .gitignore
        git remote add origin "$(git -C "$VER" remote get-url origin 2>/dev/null || echo https://github.com/dmejiaho/femto_UN_versiones)"
    fi
    git add -A
    git -c user.name=femto -c user.email=femto@local commit -q -m "femto_UN V2 $(date +%F_%T)" --allow-empty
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

    paso "Resúmenes (como el resumen de la acción en GitHub)"
    {
        echo "# femto_UN V2 — resultados del flujo de Tiny Tapeout"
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

    paso "Tablas de resultados en el README (resumen_tt.py, comparando con la V1)"
    COMPARAR="$(dirname "$VER")/v1_base"
    [ -f "$COMPARAR/post_layout/metrics.csv" ] || COMPARAR=""
    python3 "$AQUI/resumen_tt.py" "$VER" $COMPARAR
}

case "${1:-todo}" in
    instalar) instalar ;;
    preparar) preparar ;;
    test)     test_rtl ;;
    gds)      gds ;;
    gl_test)  gl_test ;;
    copiar)   copiar ;;
    todo)     preparar; test_rtl; gds; gl_test; copiar ;;
    *) sed -n 3,13p "$0"; exit 1 ;;
esac
