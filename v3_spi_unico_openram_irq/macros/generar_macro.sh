#!/usr/bin/env bash
# =============================================================================
#  Genera la macro OpenRAM sky130_sram_32x32 de femto_UN V3, en este computador.
#
#    ./generar_macro.sh instalar   una sola vez: OpenRAM, entorno de Python y PDK
#    ./generar_macro.sh generar    corre OpenRAM y copia la macro a esta carpeta
#    ./generar_macro.sh todo       instalar + generar
#
#  OpenRAM queda en $OPENRAM_DIR (por defecto ~/OpenRAM), con su propio PDK en
#  $OPENRAM_DIR/pdk: OpenRAM usa una versión del PDK (2022.07.29) distinta de la
#  de LibreLane (~/.ciel), así que no se mezclan.
#
#  Resultado (en esta carpeta): sky130_sram_32x32.gds, .lef, _TT_1p8V_25C.lib,
#  .v (modelo de OpenRAM), .sp y .html (hoja de datos).
# =============================================================================
set -eo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"     # v3_spi_unico_openram_irq/macros
OPENRAM_DIR="${OPENRAM_DIR:-$HOME/OpenRAM}"
OPENRAM_REF=2f7b3866418ac1ce17ad959207a1489033d8c577    # OpenRAM, 27 oct 2026
MACRO=sky130_sram_32x32

export OPENRAM_HOME="$OPENRAM_DIR/compiler"
export OPENRAM_TECH="$OPENRAM_DIR/technology"
export PDK_ROOT="$OPENRAM_DIR/pdk"

paso() { echo -e "\n\033[1;34m==> $*\033[0m"; }

instalar() {
    paso "Revisando requisitos"
    command -v python3.12 >/dev/null || { echo "Falta python3.12 (sudo dnf install python3.12)"; exit 1; }
    command -v git >/dev/null        || { echo "Falta git"; exit 1; }

    paso "OpenRAM ($OPENRAM_REF) en $OPENRAM_DIR"
    [ -d "$OPENRAM_DIR/.git" ] || git clone https://github.com/VLSIDA/OpenRAM.git "$OPENRAM_DIR"
    git -C "$OPENRAM_DIR" checkout -q "$OPENRAM_REF"

    paso "Entorno de Python ($OPENRAM_DIR/.venv)"
    [ -d "$OPENRAM_DIR/.venv" ] || python3.12 -m venv "$OPENRAM_DIR/.venv"
    source "$OPENRAM_DIR/.venv/bin/activate"
    pip install -q --upgrade pip
    pip install -q -e "$OPENRAM_DIR"

    paso "PDK sky130 para OpenRAM en $PDK_ROOT (la primera vez descarga varios GB)"
    mkdir -p "$PDK_ROOT"
    cd "$OPENRAM_DIR"
    make sky130-pdk
    make sky130-install
    echo "Listo. Siguiente paso: ./generar_macro.sh generar"
}

generar() {
    [ -d "$OPENRAM_DIR/.venv" ] || { echo "Primero: ./generar_macro.sh instalar"; exit 1; }
    source "$OPENRAM_DIR/.venv/bin/activate"

    paso "OpenRAM: generando $MACRO (unos minutos)"
    TRABAJO="$OPENRAM_DIR/femto_v3"
    rm -rf "$TRABAJO"; mkdir -p "$TRABAJO"
    cp "$AQUI/${MACRO}_cfg.py" "$TRABAJO/"
    cd "$TRABAJO"
    python3 "$OPENRAM_DIR/sram_compiler.py" -v "${MACRO}_cfg.py" 2>&1 | tee openram.log

    paso "Copiando la macro a $AQUI"
    for f in "$MACRO.gds" "$MACRO.lef" "$MACRO.v" "$MACRO.sp" "$MACRO.html"; do
        cp "build/$f" "$AQUI/"
    done
    cp build/*.lib "$AQUI/"
    cp openram.log "$AQUI/"

    paso "Resumen"
    grep -m1 "SIZE" "$AQUI/$MACRO.lef"
    ls -la "$AQUI"
}

case "${1:-todo}" in
    instalar) instalar ;;
    generar)  generar ;;
    todo)     instalar; generar ;;
    *) sed -n 3,7p "$0"; exit 1 ;;
esac
