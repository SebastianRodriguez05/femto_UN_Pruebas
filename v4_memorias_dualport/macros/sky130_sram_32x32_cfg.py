# Configuración de OpenRAM para la pila y la RAM de variables de femto_UN V4
# (instancias stack y sram): la misma macro del banco de registros de la V3.
# Macro sky130_sram_32x32: 32 palabras de 32 bits, un puerto de lectura/escritura.
# Uso: ./generar_macro.sh (en esta carpeta)

tech_name = "sky130"
nominal_corner_only = True        # solo la esquina típica (TT, 1,8 V, 25 °C)

word_size = 32                    # bits por palabra
num_words = 32                    # 32 palabras (128 bytes)
write_size = None                 # sin máscara de escritura (se escribe la palabra completa)

num_rw_ports = 1                  # 1RW: clk0, csb0, web0, addr0, din0, dout0
num_r_ports = 0
num_w_ports = 0

num_spare_cols = 1                # columna de repuesto (bit 32, spare_wen0): exigida por
num_spare_rows = 0                # la celda de bits de sky130

route_supplies = "ring"           # anillo de alimentación vccd1/vssd1 alrededor de la macro
uniquify = True
use_nix = False                   # las herramientas no vienen de Nix
check_lvsdrc = False              # la verificación física la hace LibreLane con el diseño completo
analytical_delay = True           # tiempos del .lib con modelo analítico (sin simular con SPICE)

output_name = "sky130_sram_32x32"
output_path = "build"
