# Prueba con calculator.S, el programa del repositorio del curso (cicamargoba/VLSI).
# El programa envía "Hello World", recibe por la UART un dígito, un operador y otro
# dígito, devuelve cada uno (eco) y escribe el producto en decimal con 4 cifras.
# Usa la flash (programa y textos), la pila (llamadas anidadas) y la UART en los dos
# sentidos, así que si pasa, el procesador funciona.
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge

BIT = 208                      # ciclos por bit de la UART (115200 baudios)


async def iniciar(dut):
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.irq.value, dut.rxd.value = 0, 1
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1


async def enviar(dut, letra):
    """Envía una letra al chip por RXD: inicio, 8 bits (el menor primero), parada."""
    bits = [0] + [(ord(letra) >> i) & 1 for i in range(8)] + [1]
    for b in bits:
        dut.rxd.value = b
        await ClockCycles(dut.clk, BIT)


async def recibir(dut):
    """Recibe una letra del chip por TXD."""
    await FallingEdge(dut.txd)
    await ClockCycles(dut.clk, BIT + BIT // 2)      # mitad del primer bit
    valor = 0
    for i in range(8):
        valor |= int(dut.txd.value) << i
        await ClockCycles(dut.clk, BIT)
    return chr(valor)


async def recibir_linea(dut):
    """Recibe hasta el fin de línea; devuelve el texto sin \\r ni \\n."""
    linea = ""
    while not linea.endswith("\n"):
        linea += await recibir(dut)
    dut._log.info("UART: %r", linea)
    return linea.strip("\r\n")


async def operar(dut, a, op, b):
    """Envía a, op y b, esperando el eco de cada uno; devuelve la línea completa."""
    for letra in (a, op, b):
        eco = cocotb.start_soon(recibir(dut))
        await enviar(dut, letra)
        assert await eco == letra, f"eco de {letra!r}"
    return await recibir_linea(dut)          # el resto de la línea: el resultado


@cocotb.test(timeout_time=60, timeout_unit="ms")
async def calculadora(dut):
    await iniciar(dut)
    assert await recibir_linea(dut) == "Hello World"

    assert await operar(dut, "7", "*", "5") == "0035"
    assert await recibir_linea(dut) == "Hello World"

    assert await operar(dut, "9", "*", "9") == "0081"
