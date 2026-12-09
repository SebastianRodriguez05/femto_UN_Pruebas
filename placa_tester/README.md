# Placa de pruebas femto_UN tester v1.0

Placa para probar el chip **femto_UN** fabricado en Tiny Tapeout (shuttle TTSKY25b). Se conecta a la placa de demostración de Tiny Tapeout por sus tres conectores PMOD y le da al chip lo que necesita para correr: la **flash SPI** con el programa, la **RAM SPI** (FM25V02) para los datos, la **UART** y puntos de prueba en todas las señales de los dos buses SPI.

La placa corresponde a la arquitectura del chip fabricado, la de la [V1](../v1_base/): **dos buses SPI**, uno para la flash y otro para la RAM.

![Foto de la placa femto_UN tester v1.0](img/placa_tester_foto.png)

La placa tester va debajo de la placa de demostración de Tiny Tapeout (ETR), que lleva el chip femto_UN en el QFN breakout. Los conectores IN, BIDIR y OUT de la placa tester entran en los PMOD de entrada, bidireccional y salida de la demo board, y el chip queda conectado directamente a la flash, a la RAM y a la UART. El LED verde (D1) indica que llega la alimentación y el rojo (D2) es el LED del femto (`uo6`).

![Placa tester conectada a la placa de demostración de Tiny Tapeout](img/placa_tester_demoboard.jpeg)

## 1. Conexión con el chip

Los tres conectores PMOD (2 × 6, 2,54 mm) siguen la disposición de la librería de Tiny Tapeout: `ui_in` a la izquierda (**IN**), `uio` en el centro (**BIDIR**) y `uo_out` a la derecha (**OUT**). BIDIR no se usa en el femto_UN.

| Señal del chip | Pin | Va a | Resistencia en serie |
|---|---|---|---|
| MOSI flash | `uo0` | Flash, DI (pin 5) | R3, 33 Ω |
| MOSI RAM | `uo1` | RAM, SI (pin 5) | R8, 33 Ω |
| CS flash | `uo2` | Flash, /CS (pin 1) | R5, 33 Ω |
| CS RAM | `uo3` | RAM, /S (pin 1) | R10, 33 Ω |
| SCK RAM | `uo4` | RAM, C (pin 6) | R9, 33 Ω |
| SCK flash | `uo5` | Flash, CLK (pin 6) | R4, 33 Ω |
| LED | `uo6` | LED D2 | R12, 330 Ω |
| TXD | `uo7` | J_UART pin 2 | — |
| MISO flash | `ui0` | Flash, DO (pin 2) | R2, 33 Ω |
| MISO RAM | `ui1` | RAM, Q (pin 2) | R7, 33 Ω |
| RXD | `ui2` | J_UART pin 1 | — |

- **Resistencias de 33 Ω en serie** en las 8 líneas SPI: amortiguan los rebotes en los flancos.
- **Pull-up de 10 kΩ en los dos CS** (R6 en la flash, R11 en la RAM): las memorias quedan deseleccionadas mientras el chip no maneja sus pines, por ejemplo durante el reset.

## 2. Componentes

| Referencia | Componente | Encapsulado | Función |
|---|---|---|---|
| U1 | Flash SPI ZD25WQ16B (16 Mbit) | SOIC-8 | Programa (desde la dirección 0) |
| U2 | FRAM SPI FM25V02-G (256 Kbit, 32 KB) | SOIC-8 | RAM de datos (`0x0001_0000`) |
| J3, J4, J1 | PMOD IN, BIDIR, OUT | 2 × 6, 2,54 mm | Conexión a la placa de Tiny Tapeout |
| J5 (J_PROG) | Conector 1 × 6: CS, MOSI, MISO, CLK, 3V3, GND | 2,54 mm | Acceso directo al bus de la flash, para programarla o conectar un emulador |
| J2 (J_UART) | Conector 1 × 3: RXD, TXD, GND | 2,54 mm | Terminal serie (adaptador USB-UART) |
| JP1 | Puente de 2 pines | 2,54 mm | Une el 3V3 de la placa de Tiny Tapeout con la alimentación de las memorias |
| D1 + R1 | LED + 330 Ω | 0805 / 0603 | Alimentación presente |
| D2 + R12 | LED + 330 Ω | 0805 / 0603 | LED del femto (`uo6`) |
| C1 | 10 µF | 0603 | Desacople general |
| C2, C3, C4 | 100 nF | 0603 | Desacople (C3 junto a la flash, C4 junto a la RAM) |
| R2–R5, R7–R10 | 33 Ω | 0603 | Serie en las líneas SPI |
| R6, R11 | 10 kΩ | 0603 | Pull-up de los CS |
| TP1–TP12 | Puntos de prueba | 1 pin, 2,54 mm | VCC, GND, bus de la flash, bus de la RAM, TXD y RXD |

### Puntos de prueba

| TP | Señal | TP | Señal |
|---|---|---|---|
| TP1 | VCC (3V3) | TP7 | MISO RAM |
| TP2 | GND | TP8 | MOSI RAM |
| TP3 | CS flash | TP9 | SCK RAM |
| TP4 | SCK flash | TP10 | CS RAM |
| TP5 | MOSI flash | TP11 | RXD |
| TP6 | MISO flash | TP12 | TXD |

Los puntos están en fila, así que un analizador lógico (PulseView) puede tomar los ocho de los dos buses SPI a la vez.

## 3. PCB

![PCB de la placa (pistas, vías y pads)](img/placa_tester_pcb.png)

| Característica | Valor |
|---|---|
| Tamaño | 68,5 × 63,5 mm |
| Capas | 2 (F.Cu y B.Cu) |
| Pistas / vías | 296 / 78 |
| Planos | 2 zonas de cobre (tierra) |
| Componentes | SMD 0603 y 0805, SOIC-8 y conectores de 2,54 mm |

La figura se generó a partir de `femto_UN_tester.kicad_pcb`. Muestra las pistas superiores en rojo y las inferiores en azul, sin los planos de tierra.

## 4. Archivos

```
placa_tester/
├── kicad/
│   ├── femto_UN_tester.kicad_pro     Proyecto (KiCad 10)
│   ├── femto_UN_tester.kicad_sch     Esquemático
│   ├── femto_UN_tester.kicad_pcb     PCB
│   ├── fp-lib-table, sym-lib-table   Librerías del proyecto
│   └── kicad-tinytapeout-pmod-lib-main/   Librería de Tiny Tapeout para los PMOD (Apache 2.0)
└── img/                              Fotos (sola y sobre la demo board) y figura del PCB
```

Para abrirla: KiCad 10 → *Abrir proyecto* → `kicad/femto_UN_tester.kicad_pro`. Las tablas de librerías apuntan a la carpeta `kicad-tinytapeout-pmod-lib-main/` con `${KIPRJMOD}`, así que el proyecto abre sin configurar nada.

## 5. Relación con las versiones del procesador

| Versión | ¿Sirve esta placa? |
|---|---|
| Chip fabricado y [V1](../v1_base/) | Sí: es su pinout (dos buses SPI) |
| [V2](../v2_spi_unico_irq/) y [V3](../v3_spi_unico_openram_irq/) | No directamente: usan un solo bus (SCK en `uo5`, MOSI en `uo0`, MISO en `ui0`) y la IRQ en `ui3`. La V2 se probó en FPGA con la flash y la RAM de esta placa, uniendo los dos buses en una protoboard (ver [V2, sección 9](../v2_spi_unico_irq/README.md#9-prueba-en-fpga-tang-primer-20k-dock)) |
| [V4](../v4_memorias_dualport/) | Solo la flash: la RAM pasa a OpenRAM dentro del chip |
