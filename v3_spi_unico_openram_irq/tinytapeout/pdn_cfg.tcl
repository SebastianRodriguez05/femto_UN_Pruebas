# =============================================================================
#  Red de alimentacion de femto_UN V3 con la macro OpenRAM sky130_sram_32x32.
#
#  Por que hace falta: la red por defecto de LibreLane conecta las macros entre
#  met4 y met5, pero Tiny Tapeout no deja usar met5 (franjas verticales en met4
#  y rieles en met1). Con la red por defecto la macro queda sin conexion
#  (PDN-0232: "does not contain any shapes or vias").
#
#  Como se resuelve (la misma idea del ejemplo tt06-dffram-example de TT):
#    1. Las franjas met4 de VPWR/VGND se alinean con las columnas met4 del
#       anillo de la macro. LEF: vccd1 en x = 0-1,74 y 285,58-287,32 um;
#       vssd1 en x = 3,48-5,22 um (siempre desde la esquina de la macro).
#       Franja de 1,6 um + separacion de 1,88 um = 3,48 um entre VPWR y VGND,
#       y paso de 285,58 um. El desfase se calcula aqui con la posicion real
#       de la macro, asi que no depende de calculos a mano.
#    2. pdngen corta las franjas sobre la macro. Al terminar, se dibujan en met4
#       los tramos que cruzan la macro, encima de sus columnas de alimentacion
#       (mismo metal y misma red): la franja de VPWR queda unida a vccd1 y la
#       de VGND a vssd1.
#    3. No se define una rejilla de macro (-macro), que es la que daba PDN-0232.
# =============================================================================

source $::env(SCRIPTS_DIR)/openroad/common/set_global_connections.tcl
set_global_connections

set_voltage_domain -name CORE -power $::env(VDD_NET) -ground $::env(GND_NET)

# --- Datos de la macro (posicion real despues de colocarla) ------------------
set ::femto_block [ord::get_db_block]
set ::femto_dbu   [$::femto_block getDbUnitsPerMicron]
set ::femto_sram  ""
foreach inst [$::femto_block getInsts] {
    if { [[$inst getMaster] getName] == "sky130_sram_32x32" } { set ::femto_sram $inst }
}
if { $::femto_sram == "" } {
    puts stderr "\[femto\] ERROR: no se encontro la macro sky130_sram_32x32"
    exit 1
}
set caja      [$::femto_sram getBBox]
set nucleo    [$::femto_block getCoreArea]
set paso_dbu  [expr {round($::env(FP_PDN_VPITCH) * $::femto_dbu)}]
set desfase   [expr {(([$caja xMin] - [$nucleo xMin]) % $paso_dbu) / double($::femto_dbu)}]

puts "\[femto\] Macro [$::femto_sram getName] en x = [expr {[$caja xMin] / double($::femto_dbu)}],\
 y = [expr {[$caja yMin] / double($::femto_dbu)}] um (nucleo desde x = [expr {[$nucleo xMin] / double($::femto_dbu)}])"
puts "\[femto\] Franjas met4: ancho $::env(FP_PDN_VWIDTH), separacion $::env(FP_PDN_VSPACING),\
 paso $::env(FP_PDN_VPITCH), desfase $desfase um"

# --- Rejilla de celdas estandar (como la de Tiny Tapeout) --------------------
define_pdn_grid \
    -name stdcell_grid \
    -starts_with POWER \
    -voltage_domain CORE \
    -pins $::env(FP_PDN_VERTICAL_LAYER)

add_pdn_stripe \
    -grid stdcell_grid \
    -layer $::env(FP_PDN_VERTICAL_LAYER) \
    -width $::env(FP_PDN_VWIDTH) \
    -pitch $::env(FP_PDN_VPITCH) \
    -offset $desfase \
    -spacing $::env(FP_PDN_VSPACING) \
    -starts_with POWER

add_pdn_stripe \
    -grid stdcell_grid \
    -layer $::env(FP_PDN_RAIL_LAYER) \
    -width $::env(FP_PDN_RAIL_WIDTH) \
    -followpins \
    -starts_with POWER

add_pdn_connect \
    -grid stdcell_grid \
    -layers "$::env(FP_PDN_RAIL_LAYER) $::env(FP_PDN_VERTICAL_LAYER)"

# --- Tramos sobre la macro, despues de pdngen ---------------------------------
# pdn.tcl de LibreLane llama a pdngen despues de leer este archivo; se envuelve
# para agregar los tramos al final.
rename pdngen femto_pdngen_original
proc pdngen {args} {
    femto_pdngen_original {*}$args
    if {[catch {femto_tramos} err]} {
        puts stderr "\[femto\] ERROR al dibujar los tramos sobre la macro: $err"
        error $err
    }
}

proc femto_tramos {} {
    set block $::femto_block
    set dbu   $::femto_dbu
    set caja  [$::femto_sram getBBox]
    set met4  [[ord::get_db_tech] findLayer met4]
    set ancho [expr {round($::env(FP_PDN_VWIDTH) * $dbu)}]
    set margen [expr {round(10 * $dbu)}]              ;# 10 um por encima y por debajo
    set nucleo [$block getCoreArea]
    set y1 [expr {max([$caja yMin] - $margen, [$nucleo yMin])}]
    set y2 [expr {min([$caja yMax] + $margen, [$nucleo yMax])}]
    set x0 [$caja xMin]

    # red, x de la columna dentro de la macro (um), nombre del pin
    foreach {red dx pin} {VPWR 0 vccd1  VGND 3.48 vssd1  VPWR 285.58 vccd1} {
        set swire [lindex [[$block findNet $red] getSWires] 0]
        set x1 [expr {$x0 + round($dx * $dbu)}]
        odb::dbSBox_create $swire $met4 $x1 $y1 [expr {$x1 + $ancho}] $y2 "STRIPE"
        puts "\[femto\] Tramo $red sobre $pin: x = [expr {$x1 / double($dbu)}] um,\
 y = [expr {$y1 / double($dbu)}] a [expr {$y2 / double($dbu)}] um"
    }

    # Comprobacion: alguna franja de pdngen debe coincidir con cada columna
    foreach {red dx pin} {VPWR 0 vccd1  VGND 3.48 vssd1} {
        set x1 [expr {$x0 + round($dx * $dbu)}]
        set ok 0
        foreach swire [[$block findNet $red] getSWires] {
            foreach caja_f [$swire getWires] {
                set capa [$caja_f getTechLayer]
                if { $capa == "NULL" } { continue }      ;# las vias no tienen capa
                if { [$capa getName] == "met4" &&
                     [$caja_f xMin] == $x1 && [$caja_f yMin] < [$caja yMin] } { set ok 1 }
            }
        }
        if { $ok } {
            puts "\[femto\] OK: la franja $red del nucleo cae sobre la columna $pin de la macro"
        } else {
            puts "\[femto\] ERROR: ninguna franja $red del nucleo cae sobre la columna $pin"
        }
    }
}
