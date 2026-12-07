# Flujo de Tiny Tapeout de la V1 (local)

Esta carpeta convierte la V1 en un proyecto de Tiny Tapeout y corre en el computador local los mismos pasos que las GitHub Actions de TT usaron para el chip fabricado (`tt-gds-action@ttsky25b`): pruebas RTL, GDS con LibreLane, resúmenes, imagen del layout y prueba de la netlist post-layout.

| Archivo | Qué es |
|---|---|
| `info.yaml` | Datos del proyecto TT: top `tt_um_femto`, 4×2 tiles, pines del chip fabricado |
| `config.json` | Configuración de LibreLane por defecto de TT (la misma del chip fabricado) |
| `docs/info.md` | Hoja de datos del proyecto |
| `test/` | Pruebas cocotb con la plantilla de TT: `make` (RTL) y `make GATES=yes` (post-layout) |
| `flujo_tt.sh` | Automatiza todo el flujo |

## Versiones

Las mismas que usó el chip fabricado (TTSKY25b, noviembre de 2025): tt-support-tools `690a4c8`, LibreLane 2.4.2 en Docker y PDK sky130A (lo descarga LibreLane con ciel en `~/.ciel`).

## Requisitos

- Fedora con Docker CE funcionando y el usuario en el grupo `docker`
- `python3.12`
- Icarus Verilog 12 en `~/iverilog12/bin` y cocotb en `~/venvs/cocotb` (se pueden cambiar con `IVERILOG_BIN` y `COCOTB_VENV`)

## Uso

```bash
cd v1_base/tinytapeout
./flujo_tt.sh instalar   # una sola vez
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

Cada paso se puede correr por separado:

| Paso | Acción de TT equivalente | Qué hace |
|---|---|---|
| `preparar` | checkout | Arma el proyecto en `~/tt_femto_v1` con `../rtl`, los modelos de memoria y `hello_ram.hex` |
| `test` | `test` | cocotb sobre el RTL |
| `gds` | `gds` | `tt_tool.py --create-user-config`, `--harden`, resúmenes (`resumen.md`), `--create-tt-submission`, `--create-png` |
| `gl_test` | `gl_test` | Copia la netlist post-layout a `test/gate_level_netlist.v` y corre las mismas pruebas con `GATES=yes` |
| `copiar` | — | Deja en `../post_layout` la netlist, `resumen.md`, `metrics.csv` y `gds_render.png` |

Las corridas (`runs/`, `tt_submission/`, el GDS) quedan en `~/tt_femto_v1`, fuera del repositorio.

## Simulación post-layout con el testbench de la V1

Después de `./flujo_tt.sh todo`:

```bash
cd v1_base/sim
make post_layout TIEMPO_MS=3
```

Simula `../post_layout/tt_um_femto.v` con el mismo testbench, modelos de memoria y programa que la simulación funcional y la post-síntesis; la UART debe imprimir `Hello World`.
