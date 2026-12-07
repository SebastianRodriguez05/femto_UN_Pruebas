# Prueba de decodificador.v: cada zona del mapa de memoria activa su chip select.
import cocotb
from cocotb.triggers import Timer

#          addr_alta  cs esperado     periférico
MAPA = [(0x0000, 0b0000001),       # flash
        (0x0001, 0b1000000),       # pila
        (0x0040, 0b0100000),       # UART
        (0x0041, 0b0010000),       # RAM de variables
        (0x1234, 0b0000001)]       # dirección sin periférico: flash


@cocotb.test()
async def mapa_de_memoria(dut):
    for addr_alta, cs in MAPA:
        dut.addr_alta.value = addr_alta
        await Timer(1, unit="ns")
        assert int(dut.cs.value) == cs, f"0x{addr_alta:04X}_xxxx"
