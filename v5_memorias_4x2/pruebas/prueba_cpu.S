# =============================================================================
#  prueba_cpu.S - Programa corto para probar el núcleo de femto_UN V5
#
#  Hace una operación de cada tipo y guarda el resultado en una palabra de la
#  RAM de variables (0x0041_0000); test_cpu.py revisa esas palabras.
#    palabra 0  add   7 + 5        = 12        palabra 6  slt   5 < 7      = 1
#    palabra 1  sub   7 - 5        = 2         palabra 7  lw + addi        = 13
#    palabra 2  and   7 & 5        = 5         palabra 8  blt (salta)      = 1
#    palabra 3  or    7 | 5        = 7         palabra 9  call (usa pila)  = 42
#    palabra 4  xor   7 ^ 5        = 2         palabra 10 interrupciones atendidas
#    palabra 5  slli  7 << 4       = 112       palabra 15 = 1: terminó la parte 1
# =============================================================================
.section .text
_start:
    nop                     # el núcleo no ejecuta la primera instrucción tras el reset
    li    s1, 0x00410000    # RAM de variables
    li    sp, 0x00010040    # tope de la pila
    li    t0, 7
    li    t1, 5

    add   t2, t0, t1
    sw    t2, 0(s1)
    sub   t2, t0, t1
    sw    t2, 4(s1)
    and   t2, t0, t1
    sw    t2, 8(s1)
    or    t2, t0, t1
    sw    t2, 12(s1)
    xor   t2, t0, t1
    sw    t2, 16(s1)
    slli  t2, t0, 4
    sw    t2, 20(s1)
    slt   t2, t1, t0
    sw    t2, 24(s1)

    lw    t2, 0(s1)         # lee de la RAM el 12 de la suma
    addi  t2, t2, 1
    sw    t2, 28(s1)

    li    t2, 0
    blt   t1, t0, salto     # 5 < 7: salta
    li    t2, 99
salto:
    addi  t2, t2, 1
    sw    t2, 32(s1)

    li    a0, 21
    call  doble
    sw    a0, 36(s1)

    sw    zero, 40(s1)      # contador de interrupciones = 0
    la    t0, rutina_irq
    csrw  mtvec, t0
    li    t0, 8
    csrs  mstatus, t0       # MIE = 1
    li    t2, 1
    sw    t2, 60(s1)        # fin de la parte 1
bucle:
    j     bucle

# doble: a0 = 2 * a0; guarda ra en la pila
doble:
    addi  sp, sp, -4
    sw    ra, 0(sp)
    add   a0, a0, a0
    lw    ra, 0(sp)
    addi  sp, sp, 4
    ret

# Rutina de interrupción: suma 1 al contador
rutina_irq:
    lw    t0, 40(s1)
    addi  t0, t0, 1
    sw    t0, 40(s1)
    mret
