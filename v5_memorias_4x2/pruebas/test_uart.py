# Prueba de perip_uart.v (a través de tb_uart.v): envía un byte por TX y enciende el LED.
# Registros: 0x08 dato, 0x10 control (bit 3 enviar, bit 2 LED; al leer, bit 9 ocupado).
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

BIT = 208                      # ciclos por bit: 115200 baudios con el divisor del chip


async def iniciar(dut):
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.cs.value, dut.wr.value, dut.uart_rx.value = 0, 0, 1
    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0


async def escribir(dut, addr, dato):
    dut.cs.value, dut.wr.value, dut.addr.value, dut.d_in.value = 1, 1, addr, dato
    await RisingEdge(dut.clk)
    dut.cs.value, dut.wr.value = 0, 0


@cocotb.test()
async def enviar_byte(dut):
    await iniciar(dut)
    await escribir(dut, 0x08, 0x41)              # dato 'A'
    await escribir(dut, 0x10, 0x08)              # enviar

    await FallingEdge(dut.uart_tx)               # bit de inicio
    dut.cs.value, dut.addr.value = 1, 0x10       # mientras envía, ocupado = 1
    await ClockCycles(dut.clk, BIT // 2)
    assert (int(dut.d_out.value) >> 9) & 1 == 1, "ocupado"
    dut.cs.value = 0

    recibido = 0
    for i in range(8):                           # 8 bits, el menos significativo primero
        await ClockCycles(dut.clk, BIT)
        recibido |= int(dut.uart_tx.value) << i
    assert recibido == 0x41
    await ClockCycles(dut.clk, BIT)
    assert int(dut.uart_tx.value) == 1, "bit de parada"


@cocotb.test()
async def led(dut):
    await iniciar(dut)
    await escribir(dut, 0x10, 0x04)              # LED = 1
    await ClockCycles(dut.clk, 3)
    assert int(dut.ledout.value) == 1
    await escribir(dut, 0x10, 0x00)              # LED = 0
    await ClockCycles(dut.clk, 3)
    assert int(dut.ledout.value) == 0
