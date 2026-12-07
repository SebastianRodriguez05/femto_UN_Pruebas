# Prueba de ram16x32.v (pila y RAM de variables de femto_UN V5).
# Escribe un valor distinto en cada una de las 16 palabras y luego las lee.
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge


async def escribir(dut, addr, dato):
    dut.en.value, dut.we.value, dut.addr.value, dut.din.value = 1, 1, addr, dato
    await RisingEdge(dut.clk)
    dut.en.value, dut.we.value = 0, 0


async def leer(dut, addr):
    dut.en.value, dut.we.value, dut.addr.value = 1, 0, addr
    await RisingEdge(dut.clk)          # la memoria toma la dirección
    dut.en.value = 0
    await RisingEdge(dut.clk)          # un ciclo después el dato está en dout
    return int(dut.dout.value)


@cocotb.test()
async def escribir_y_leer_16_palabras(dut):
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.en.value, dut.we.value = 0, 0
    await RisingEdge(dut.clk)

    for i in range(16):
        await escribir(dut, i, 0x11111111 * i)
    for i in range(16):
        assert await leer(dut, i) == 0x11111111 * i, f"palabra {i}"
