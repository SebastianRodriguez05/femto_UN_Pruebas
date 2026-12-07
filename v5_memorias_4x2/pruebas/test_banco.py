# Prueba del banco de registros (regfile_openram.v + modelo de la macro OpenRAM).
# Escribe x1 a x31 y los lee; x0 se lee siempre como 0, aunque se escriba.
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge


async def escribir(dut, reg, dato):
    dut.en.value, dut.we.value, dut.addr.value, dut.din.value = 1, 1, reg, dato
    await RisingEdge(dut.clk)
    dut.en.value, dut.we.value = 0, 0


async def leer(dut, reg):
    dut.en.value, dut.we.value, dut.addr.value = 1, 0, reg
    await RisingEdge(dut.clk)          # la macro toma la dirección
    dut.en.value = 0
    await RisingEdge(dut.clk)          # un ciclo después el dato está en dout
    return int(dut.dout.value)


@cocotb.test()
async def registros_x1_a_x31(dut):
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.en.value, dut.we.value = 0, 0
    await RisingEdge(dut.clk)

    for r in range(1, 32):
        await escribir(dut, r, 0x01010101 * r)
    for r in range(1, 32):
        assert await leer(dut, r) == 0x01010101 * r, f"x{r}"


@cocotb.test()
async def x0_siempre_cero(dut):
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.en.value, dut.we.value = 0, 0
    await RisingEdge(dut.clk)

    await escribir(dut, 0, 0xFFFFFFFF)
    assert await leer(dut, 0) == 0
