# Pruebas cocotb de femto_UN V2 (programa: hex/hello_irq.hex)
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, Timer

BIT = 208                    # ciclos de reloj por bit de la UART
SALUDO = ["femto_UN FPGA", "Hello World ", "Esperando IRQ..."]


async def iniciar(dut):
    """Reloj de 25 MHz, IRQ en 0 y reset."""
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.irq.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1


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
    """El LED se escribe al final de la rutina, después del texto: se espera a que
    termine (unas 10 instrucciones leídas de la flash) antes de leerlo."""
    await ClockCycles(dut.clk, 5000)
    return int(dut.led.value)


async def pulso_irq(dut, ciclos=4):
    dut.irq.value = 1
    await ClockCycles(dut.clk, ciclos)
    dut.irq.value = 0


@cocotb.test(timeout_time=20, timeout_unit="ms")
async def saludo_flash_y_ram(dut):
    """Las tres líneas del saludo: texto de la flash y frase leída de la RAM."""
    await iniciar(dut)
    for esperado in SALUDO:
        assert await leer_linea(dut) == esperado
    for i, letra in enumerate("Hello World "):   # la frase quedó en la FM25V02
        assert int(dut.ram.mem[i].value) == ord(letra), f"mem[{i}]"


@cocotb.test(timeout_time=30, timeout_unit="ms")
async def interrupciones(dut):
    """Cada flanco de IRQ produce una sola línea "IRQ n" y cambia el LED."""
    await iniciar(dut)
    for _ in SALUDO:
        await leer_linea(dut)

    # La rutina empieza a enviar texto ~100 µs después del flanco, así que la
    # lectura de la UART se arranca antes de mover IRQ (start_soon).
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
