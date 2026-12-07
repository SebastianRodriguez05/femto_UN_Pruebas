# Prueba del núcleo con un programa corto (prueba_cpu.S, en la flash):
# una operación de cada tipo y dos interrupciones. Revisa la RAM de variables.
# La llamada a "doble" guarda ra en la pila: si la pila fallara, no volvería.
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

# palabra de la RAM: valor esperado
ESPERADO = {0: 12, 1: 2, 2: 5, 3: 7, 4: 2, 5: 112, 6: 1, 7: 13, 8: 1, 9: 42}


def palabra(dut, i):
    valor = dut.uut.femto0.sram.palabra[i].q.value
    return int(valor) if valor.is_resolvable else None   # None: aún sin escribir


async def iniciar(dut):
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())
    dut.irq.value, dut.rxd.value = 0, 1     # RXD en reposo
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1


async def pulso_irq(dut):
    dut.irq.value = 1
    await ClockCycles(dut.clk, 4)
    dut.irq.value = 0
    await ClockCycles(dut.clk, 3000)    # la rutina termina (4 instrucciones de la flash)


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def instrucciones_e_interrupciones(dut):
    await iniciar(dut)
    while palabra(dut, 15) != 1:        # espera el fin de la parte 1
        await ClockCycles(dut.clk, 500)

    for i, valor in ESPERADO.items():
        assert palabra(dut, i) == valor, f"palabra {i}"

    await pulso_irq(dut)
    assert palabra(dut, 10) == 1, "primera interrupción"
    await pulso_irq(dut)
    assert palabra(dut, 10) == 2, "segunda interrupción"
