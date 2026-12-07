# Configuración de OpenRAM para el banco de registros de dos puertos de femto_UN V5, versión baja.
# Macro sky130_sram_32x32_1rw1r: 32 palabras de 32 bits; puerto 0 de lectura/escritura
# (escribe rd o lee rs2) y puerto 1 solo de lectura (lee rs1), en el mismo ciclo.
# Uso: ./generar_macro.sh (en esta carpeta)

tech_name = "sky130"
nominal_corner_only = True        # solo la esquina típica (TT, 1,8 V, 25 °C)

word_size = 32                    # bits por palabra
num_words = 32                    # registros x0..x31
write_size = None                 # sin máscara de escritura

num_rw_ports = 1                  # puerto 0: clk0, csb0, web0, addr0, din0, dout0
num_r_ports = 1                   # puerto 1: clk1, csb1, addr1, dout1
num_w_ports = 0

num_spare_cols = 1                # columna de repuesto (bit 32, spare_wen0), como la de 1 puerto
num_spare_rows = 0
words_per_row = 2                 # 2 palabras por fila: 16 filas en lugar de 32 (macro más baja)

route_supplies = "ring"           # anillo de alimentación vccd1/vssd1 alrededor de la macro
uniquify = True
use_nix = False                   # las herramientas no vienen de Nix
check_lvsdrc = False              # la verificación física la hace LibreLane con el diseño completo
analytical_delay = True           # tiempos del .lib con modelo analítico (sin simular con SPICE)

output_name = "sky130_sram_32x32_1rw1r_w2"
output_path = "build"
