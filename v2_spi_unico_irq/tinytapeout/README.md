# Flujo de Tiny Tapeout de la V2 (local)

Esta carpeta convierte la V2 en un proyecto de Tiny Tapeout y corre en el computador local los mismos pasos que las GitHub Actions de TT usaron para el chip fabricado (`tt-gds-action@ttsky25b`): pruebas RTL, GDS con LibreLane, resúmenes, imagen del layout y prueba de la netlist post-layout.

| Archivo | Qué es |
|---|---|
| `info.yaml` | Datos del proyecto TT: top `tt_um_femto`, 4×2 tiles como el chip fabricado; pines del bus SPI único y la interrupción en `ui[3]` |
| `config.json` | Configuración de LibreLane por defecto de TT (la misma del chip fabricado) |
| `docs/info.md` | Hoja de datos del proyecto |
| `test/` | Prueba cocotb con la plantilla de TT (saludo, RAM y cuatro IRQ): `make` (RTL) y `make GATES=yes` (post-layout) |
| `flujo_tt.sh` | Automatiza todo el flujo |
| `resumen_tt.py` | Lee `metrics.csv` y `resumen.md` y escribe las tablas de resultados en el README de la V2, con la V1 al lado (lo llama `flujo_tt.sh copiar`) |

## Versiones

Las mismas que usó el chip fabricado (TTSKY25b, noviembre de 2025): tt-support-tools `690a4c8`, LibreLane 2.4.2 en Docker y PDK sky130A (lo descarga LibreLane con ciel en `~/.ciel`).

## Requisitos

- Fedora con Docker CE funcionando y el usuario en el grupo `docker`
- `python3.12`
- Icarus Verilog 12 en `~/iverilog12/bin` y cocotb en `~/venvs/cocotb` (se pueden cambiar con `IVERILOG_BIN` y `COCOTB_VENV`)

## Uso

```bash
cd v2_spi_unico_irq/tinytapeout
./flujo_tt.sh instalar   # una sola vez
./flujo_tt.sh todo       # preparar + test + gds + gl_test + copiar
```

Cada paso se puede correr por separado:

| Paso | Acción de TT equivalente | Qué hace |
|---|---|---|
| `preparar` | checkout | Arma el proyecto en `~/tt_femto_v2` con `../rtl`, los modelos de memoria y `hello_irq.hex` |
| `test` | `test` | cocotb sobre el RTL |
| `gds` | `gds` | `tt_tool.py --create-user-config`, `--harden`, resúmenes (`resumen.md`), `--create-tt-submission`, `--create-png` |
| `gl_test` | `gl_test` | Copia la netlist post-layout a `test/gate_level_netlist.v` y corre las mismas pruebas con `GATES=yes` |
| `copiar` | — | Deja en `../post_layout` la netlist, `resumen.md`, `metrics.csv` y `gds_render.png` |

Las corridas (`runs/`, `tt_submission/`, el GDS) quedan en `~/tt_femto_v2`, fuera del repositorio.

## Simulación post-layout con el testbench de la V2

Después de `./flujo_tt.sh todo`:

```bash
cd v2_spi_unico_irq/sim
make post_layout
```

Simula `../post_layout/tt_um_femto.v` con el mismo testbench, modelos de memoria y programa que la simulación funcional y la post-síntesis: saludo por la UART y, con `GL_ARGS=`, también las cuatro interrupciones.

Si ya existe `~/tt_femto_v1` (flujo de la V1), `instalar` es más rápido: la imagen de Docker y el PDK ya están descargados; solo se crea el entorno de Python de `~/tt_femto_v2`.
