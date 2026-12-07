# Pruebas cocotb de femto_UN V1 en el flujo de Tiny Tapeout.
# Programa en la flash: hello_ram.hex (escribe "Hello World\n" en la RAM y lo
# envía por la UART). Las mismas pruebas corren sobre el RTL y sobre la
# netlist post-layout (GATES=yes).
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge

BIT = 208                    # ciclos de reloj por bit de la UART
TEXTO = "Hello World\n"


async def iniciar(dut):
    """Reloj de 25 MHz y reset."""
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.ena.value = 1
    dut.uio_in.value = 0
    dut.rxd.value = 1        # UART en reposo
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


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def hello_world_desde_ram(dut):
    """El texto que sale por la UART se leyó de la RAM."""
    await iniciar(dut)
    recibido = ""
    while not recibido.endswith("\n"):
        recibido += chr(await leer_byte(dut))
    dut._log.info("UART: %r", recibido)
    assert recibido == TEXTO


@cocotb.test(timeout_time=1, timeout_unit="ms")
async def contenido_de_la_ram(dut):
    """La FM25V02 guarda los bytes en orden (sw con WREN)."""
    for i, letra in enumerate(TEXTO):
        assert int(dut.ram.mem[i].value) == ord(letra), f"mem[{i}]"
