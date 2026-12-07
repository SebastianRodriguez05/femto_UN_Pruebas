# Primera instrucción del programa: el núcleo no ejecuta la instrucción de la
# dirección 0 después del reset (ver hello_v5.S). Este nop va primero y la
# ejecución sigue en calculator.S, que el enlazador pone a continuación.
.section .text
    nop
