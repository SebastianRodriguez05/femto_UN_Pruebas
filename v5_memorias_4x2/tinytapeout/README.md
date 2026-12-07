# Flujo de Tiny Tapeout de la V5 (local)

Esta carpeta convierte la V5 en un proyecto de Tiny Tapeout y corre en el computador local los mismos pasos que las GitHub Actions de TT usaron para el chip fabricado (`tt-gds-action@ttsky25b`): pruebas RTL, GDS con LibreLane, resúmenes, imagen del layout y prueba de la netlist post-layout.

| Archivo | Qué es |
|---|---|
| `info.yaml` | Datos del proyecto TT: top `tt_um_femto`, **4×2 tiles** (como el chip fabricado); flash SPI e interrupción en `ui[3]` |
| `config.json` | Configuración de LibreLane de TT más la macro del banco (posición, GDS, LEF, `.lib`), la red de alimentación propia y los avisos aceptados de Magic; igual a la de la V3 |
| `docs/info.md` | Hoja de datos del proyecto |
| `test/` | Prueba cocotb con la plantilla de TT (saludo y cuatro IRQ, mirando solo los pines): `make` (RTL) y `make GATES=yes` (post-layout) |
| `pdn_cfg.tcl` | Red de alimentación propia: alinea las franjas met4 con el anillo de la macro (sin met5) |
| `flujo_tt.sh` | Automatiza todo el flujo; `pdn` y `colocar` son pruebas rápidas antes del ruteo |
| `revisar_drc.py` | Separa los errores de DRC de Magic y las superposiciones ilegales dentro y fuera de las macros |
| `mapa_layout.py` | Dibuja el mapa del layout (celdas y la macro) en `../post_layout/mapa_memoria.svg` |
| `resumen_tt.py` | Lee `metrics.csv` y `resumen.md` y escribe las tablas de resultados en el README de la V5, con la V3 al lado (lo llama `flujo_tt.sh copiar`) |

## Versiones

Las mismas que usó el chip fabricado (TTSKY25b, noviembre de 2025): tt-support-tools `690a4c8`, LibreLane 2.4.2 en Docker y PDK sky130A (lo descarga LibreLane con ciel en `~/.ciel`).

## Requisitos

- Fedora con Docker CE funcionando y el usuario en el grupo `docker`
- `python3.12`
- Icarus Verilog 12 en `~/iverilog12/bin` y cocotb en `~/venvs/cocotb` (se pueden cambiar con `IVERILOG_BIN` y `COCOTB_VENV`)

## Uso

```bash
cd v5_memorias_4x2/tinytapeout
./flujo_tt.sh instalar   # una sola vez
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

Cada paso se puede correr por separado:

| Paso | Acción de TT equivalente | Qué hace |
|---|---|---|
| `preparar` | checkout | Arma el proyecto en `~/tt_femto_v5` con `../rtl`, las macros, sus modelos y `hello_v5.hex` |
| `test` | `test` | cocotb sobre el RTL |
| `gds` | `gds` | `tt_tool.py --create-user-config`, `--harden`, resúmenes (`resumen.md`), `--create-tt-submission`, `--create-png` |
| `gl_test` | `gl_test` | Copia la netlist post-layout a `test/gate_level_netlist.v` y corre las mismas pruebas con `GATES=yes` |
| `pdn` | — | LibreLane solo hasta la red de alimentación, para comprobar la conexión de la macro |
| `colocar` | — | LibreLane hasta la colocación (unos minutos): imprime la densidad de celdas antes del ruteo |
| `continuar <Paso>` | — | Sigue una corrida detenida desde ese paso, en la misma `runs/wokwi` |
| `terminar` | — | Después de `continuar`: metadatos, resúmenes, entrega, imagen, `gl_test` y `copiar` |
| `copiar` | — | Deja en `../post_layout` la netlist, `resumen.md`, `metrics.csv`, `gds_render.png` y `mapa_memoria.svg`, y llena las tablas del README |

Las corridas (`runs/`, `tt_submission/`, el GDS) quedan en `~/tt_femto_v5`, fuera del repositorio.

## Simulación post-layout con el testbench de la V5

Después de `./flujo_tt.sh todo`:

```bash
cd v5_memorias_4x2/sim
make post_layout
```

Simula `../post_layout/tt_um_femto.v` con el mismo testbench, modelos de memoria y programa que la simulación funcional y la post-síntesis: saludo por la UART y, con `GL_ARGS=`, también las cuatro interrupciones.

La macro es la de la V3 (`../macros/sky130_sram_32x32.*`). Si ya existe `~/tt_femto_v1` (flujo de la V1), `instalar` es más rápido: la imagen de Docker y el PDK ya están descargados; solo se crea el entorno de Python de `~/tt_femto_v5`.
