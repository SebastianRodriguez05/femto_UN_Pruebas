# Prueba cocotb de femto_UN V4 en el flujo de Tiny Tapeout.
# Programa en la flash: hello_v4.hex. Una sola prueba (saludo + RAM de variables
# + 4 IRQ) para no repetir el saludo, que es lo más largo, en la netlist post-layout.
# Corre igual sobre el RTL y sobre la netlist post-layout (GATES=yes).
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer

BIT = 208                    # ciclos de reloj por bit de la UART
SALUDO = ["femto_UN FPGA", "Hello World ", "Esperando IRQ..."]
FRASE = [0x6C6C6548, 0x6F57206F, 0x20646C72]   # "Hell", "o Wo", "rld " en little-endian


def palabra(dut, i):
    """Palabra i de la RAM de variables (macro OpenRAM femto0.sram). tb.v la saca
    a la señal ram_<i>, tanto en RTL como en la netlist post-layout."""
    return int(getattr(dut, f"ram_{i}").value)


async def leer_byte(dut):
    """Recibe un byte por la UART (bit de inicio, 8 datos, LSB primero)."""
    await FallingEdge(dut.txd)
    await ClockCycles(dut.clk, BIT + BIT // 2)   # mitad del primer bit
    valor = 0
    for i in range(8):
        valor |= int(dut.txd.value) << i
        await ClockCycles(dut.clk, BIT)
    return valor


async def leer_linea(dut):
    """Recibe hasta el fin de línea y devuelve el texto sin \\r\\n."""
    linea = ""
    while not linea.endswith("\n"):
        linea += chr(await leer_byte(dut))
    dut._log.info("UART: %r", linea)
    return linea.strip("\r\n")


async def led_despues_de_la_rutina(dut):
    """El LED se escribe al final de la rutina, después del texto."""
    await ClockCycles(dut.clk, 5000)
    return int(dut.led.value)


async def pulso_irq(dut, ciclos=4):
    dut.irq.value = 1
    await ClockCycles(dut.clk, ciclos)
    dut.irq.value = 0


@cocotb.test(timeout_time=30, timeout_unit="ms")
async def saludo_variables_e_interrupciones(dut):
    """Saludo, frase en la RAM de variables y una línea "IRQ n" por cada flanco."""
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())   # 25 MHz
    dut.ena.value = 1
    dut.uio_in.value = 0
    dut.rxd.value = 1        # UART en reposo
    dut.irq.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1

    for esperado in SALUDO:
        assert await leer_linea(dut) == esperado
    for k, valor in enumerate(FRASE):            # frase en las palabras 4 a 6
        assert palabra(dut, 4 + k) == valor, f"sram.mem[{4 + k}]"

    # La lectura de la UART se arranca antes de mover IRQ (start_soon)
    linea = cocotb.start_soon(leer_linea(dut))
    await pulso_irq(dut)                         # pulso corto
    assert await linea == "IRQ 1"
    assert await led_despues_de_la_rutina(dut) == 1

    linea = cocotb.start_soon(leer_linea(dut))
    dut.irq.value = 1                            # 300 µs en 1: un solo flanco
    await Timer(300, unit="us")
    dut.irq.value = 0
    assert await linea == "IRQ 2"
    assert await led_despues_de_la_rutina(dut) == 0

    linea = cocotb.start_soon(leer_linea(dut))
    await pulso_irq(dut)                         # dos pulsos seguidos: el segundo
    await ClockCycles(dut.clk, 2000)             # llega durante la rutina, queda
    await pulso_irq(dut)                         # pendiente y se atiende al salir
    assert await linea == "IRQ 3"
    assert await leer_linea(dut) == "IRQ 4"

    # Variables en la RAM OpenRAM: contador de IRQ = 4 y LED = 0 (cuatro cambios)
    await led_despues_de_la_rutina(dut)
    assert palabra(dut, 0) == 4, "contador_irq"
    assert palabra(dut, 1) == 0, "led"
