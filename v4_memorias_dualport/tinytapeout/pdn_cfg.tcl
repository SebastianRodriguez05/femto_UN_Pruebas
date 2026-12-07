# =============================================================================
#  Red de alimentacion de femto_UN V4 con tres macros OpenRAM
#  (pila y RAM de variables: sky130_sram_32x32; banco: sky130_sram_32x32_1rw1r).
#
#  Es la misma idea de la V3, generalizada a varias macros:
#    1. Tiny Tapeout no deja usar met5, y la red por defecto de LibreLane
#       conecta las macros entre met4 y met5 (PDN-0232). No se define rejilla
#       de macro.
#    2. Los anillos de OpenRAM tienen la columna met4 de vccd1 en x = 0-1,74 um
#       y la de vssd1 en x = 3,48-5,22 um (desde la esquina de la macro).
#       Franja de 1,6 um + separacion de 1,88 um = 3,48 um. Cada macro se coloca
#       con su esquina izquierda sobre la rejilla de franjas (config.json), y el
#       desfase se calcula aqui con la macro de mas a la izquierda.
#    3. pdngen corta las franjas sobre las macros. Al terminar, se recortan los
#       extremos que tocan los bordes de las macros (alli estan sus pines de
#       senal) y se dibujan en met4 los tramos que cruzan cada macro encima de
#       sus columnas izquierdas (y de la derecha de vccd1 si cae en la rejilla).
# =============================================================================

source $::env(SCRIPTS_DIR)/openroad/common/set_global_connections.tcl
set_global_connections

set_voltage_domain -name CORE -power $::env(VDD_NET) -ground $::env(GND_NET)

# --- Macros OpenRAM (posicion real despues de colocarlas) ----------------------
set ::femto_block [ord::get_db_block]
set ::femto_dbu   [$::femto_block getDbUnitsPerMicron]
set ::femto_srams {}
foreach inst [$::femto_block getInsts] {
    if { [string match "sky130_sram_*" [[$inst getMaster] getName]] } {
        lappend ::femto_srams $inst
    }
}
if { [llength $::femto_srams] == 0 } {
    puts stderr "\[femto\] ERROR: no se encontraron macros sky130_sram_*"
    exit 1
}
set ::femto_srams [lsort -command {apply {{a b} {
    expr {[[$a getBBox] xMin] - [[$b getBBox] xMin]}}}} $::femto_srams]

set nucleo   [$::femto_block getCoreArea]
set ::femto_paso [expr {round($::env(FP_PDN_VPITCH) * $::femto_dbu)}]
set primera  [lindex $::femto_srams 0]
set ::femto_desfase_dbu [expr {([[$primera getBBox] xMin] - [$nucleo xMin]) % $::femto_paso}]
set desfase  [expr {$::femto_desfase_dbu / double($::femto_dbu)}]

puts "\[femto\] Franjas met4: ancho $::env(FP_PDN_VWIDTH), separacion $::env(FP_PDN_VSPACING),\
 paso $::env(FP_PDN_VPITCH), desfase $desfase um (nucleo desde x = [expr {[$nucleo xMin] / double($::femto_dbu)}])"
foreach inst $::femto_srams {
    set c [$inst getBBox]
    set resto [expr {([$c xMin] - [$nucleo xMin] - $::femto_desfase_dbu) % $::femto_paso}]
    set estado [expr {$resto == 0 ? "alineada" : "NO alineada (sobran [expr {$resto / double($::femto_dbu)}] um)"}]
    puts "\[femto\] [$inst getName] ([[$inst getMaster] getName]): x = [expr {[$c xMin] / double($::femto_dbu)}],\
 y = [expr {[$c yMin] / double($::femto_dbu)}] um, $estado"
}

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

# --- Tramos sobre las macros, despues de pdngen --------------------------------
# pdn.tcl de LibreLane llama a pdngen despues de leer este archivo; se envuelve
# para agregar los tramos al final.
rename pdngen femto_pdngen_original
proc pdngen {args} {
    femto_pdngen_original {*}$args
    if {[catch {femto_tramos} err]} {
        puts stderr "\[femto\] ERROR al dibujar los tramos sobre las macros: $err"
        error $err
    }
}

# Recorta una forma vertical de met4 que termina en el borde de abajo o empieza
# en el borde de arriba de alguna macro. Devuelve {y1 y2 cambio}.
proc femto_recortar {x1 y1 x2 y2 libre toler} {
    set cambio 0
    foreach inst $::femto_srams {
        set c [$inst getBBox]
        if { $x2 <= [$c xMin] || $x1 >= [$c xMax] } { continue }
        if { $y1 < [$c yMin] && $y2 > [$c yMin] - $libre && $y2 <= [$c yMin] + $toler } {
            set y2 [expr {[$c yMin] - $libre}]; set cambio 1
        }
        if { $y2 > [$c yMax] && $y1 < [$c yMax] + $libre && $y1 >= [$c yMax] - $toler } {
            set y1 [expr {[$c yMax] + $libre}]; set cambio 1
        }
    }
    return [list $y1 $y2 $cambio]
}

proc femto_tramos {} {
    set block  $::femto_block
    set dbu    $::femto_dbu
    set met4   [[ord::get_db_tech] findLayer met4]
    set ancho  [expr {round($::env(FP_PDN_VWIDTH) * $dbu)}]
    set margen [expr {round(10 * $dbu)}]              ;# 10 um por encima y por debajo
    set nucleo [$block getCoreArea]

    # pdngen corta las franjas justo en el borde de cada macro, donde estan sus
    # pines de senal (cuadros de met4 en y = 0-0,38 um y en el borde de arriba).
    # Con franjas cada 40,94 um, varias quedaban tocando pines (cortos con VPWR/
    # VGND en el LVS) o sin espacio para sacar su cable. Se recortan los extremos
    # de las franjas que terminan en un borde de macro, dejando 5 um libres.
    # Las filas de celdas ya estan cortadas 10 um alrededor de cada macro, asi que
    # las franjas siguen llegando a todos los rieles.
    set libre  [expr {round(5 * $dbu)}]
    set toler  [expr {round(2 * $dbu)}]
    set recortes {}
    foreach red {VPWR VGND} {
        foreach swire [[$block findNet $red] getSWires] {
            foreach b [$swire getWires] {
                set capa [$b getTechLayer]
                if { $capa == "NULL" || [$capa getName] != "met4" } { continue }
                lassign [femto_recortar [$b xMin] [$b yMin] [$b xMax] [$b yMax] $libre $toler] y1 y2 cambio
                if { $cambio } { lappend recortes [list $swire $b $capa [$b xMin] $y1 [$b xMax] $y2] }
            }
        }
    }
    foreach r $recortes {
        lassign $r swire b capa x1 y1 x2 y2
        odb::dbSBox_destroy $b
        if { $y2 > $y1 } { odb::dbSBox_create $swire $capa $x1 $y1 $x2 $y2 "STRIPE" }
    }
    # Las franjas tambien son pines del bloque (-pins met4) y sus formas tocaban
    # los pines de las memorias igual que las franjas. OpenDB no deja borrar una
    # forma suelta de un pin: se borra el pin (dbBPin) y se crea de nuevo con las
    # formas recortadas.
    set pines_rehechos 0
    foreach red {VPWR VGND} {
        set bterm [$block findBTerm $red]
        if { $bterm == "NULL" } { continue }
        foreach bpin [$bterm getBPins] {
            set formas {}
            set cambio 0
            foreach b [$bpin getBoxes] {
                set capa [$b getTechLayer]
                set x1 [$b xMin]; set y1 [$b yMin]; set x2 [$b xMax]; set y2 [$b yMax]
                if { $capa != "NULL" && [$capa getName] == "met4" } {
                    lassign [femto_recortar $x1 $y1 $x2 $y2 $libre $toler] y1 y2 c
                    if { $c } { set cambio 1 }
                }
                lappend formas [list $capa $x1 $y1 $x2 $y2]
            }
            if { !$cambio } { continue }
            set estado [$bpin getPlacementStatus]
            odb::dbBPin_destroy $bpin
            set nuevo [odb::dbBPin_create $bterm]
            $nuevo setPlacementStatus $estado
            foreach f $formas {
                lassign $f capa x1 y1 x2 y2
                if { $y2 > $y1 } { odb::dbBox_create $nuevo $capa $x1 $y1 $x2 $y2 }
            }
            incr pines_rehechos
        }
    }
    puts "\[femto\] $pines_rehechos pines VPWR/VGND rehechos con las formas recortadas"

    # Comprobacion: ninguna forma met4 de VPWR/VGND (franja o pin) puede llegar
    # a menos de 5 um del borde de arriba o de abajo de una macro, salvo los
    # tramos que la cruzan sobre sus columnas de alimentacion.
    set tocan 0
    foreach red {VPWR VGND} {
        set formas {}
        foreach swire [[$block findNet $red] getSWires] { lappend formas {*}[$swire getWires] }
        set bterm [$block findBTerm $red]
        if { $bterm != "NULL" } {
            foreach bpin [$bterm getBPins] { lappend formas {*}[$bpin getBoxes] }
        }
        foreach b $formas {
            set capa [$b getTechLayer]
            if { $capa == "NULL" || [$capa getName] != "met4" } { continue }
            lassign [femto_recortar [$b xMin] [$b yMin] [$b xMax] [$b yMax] $libre $toler] _ _ c
            if { $c } { incr tocan }
        }
    }
    if { $tocan == 0 } {
        puts "\[femto\] OK: ninguna franja ni pin VPWR/VGND toca los bordes de las macros"
    } else {
        puts "\[femto\] ERROR: $tocan formas VPWR/VGND siguen tocando los bordes de las macros"
        error "formas de alimentacion junto a los pines de las macros"
    }
    puts "\[femto\] [llength $recortes] extremos de franjas recortados junto a los bordes de las macros"

    foreach inst $::femto_srams {
        set caja [$inst getBBox]
        set y1 [expr {max([$caja yMin] - $margen, [$nucleo yMin])}]
        set y2 [expr {min([$caja yMax] + $margen, [$nucleo yMax])}]
        set x0 [$caja xMin]
        set derecha [expr {([$caja xMax] - $x0) / double($dbu) - 1.74}]

        # red, x de la columna dentro de la macro (um), nombre del pin
        set columnas [list VPWR 0 vccd1 VGND 3.48 vssd1]
        set xd [expr {$x0 + round($derecha * $dbu)}]
        if { (($xd - [$nucleo xMin] - $::femto_desfase_dbu) % $::femto_paso) == 0 } {
            lappend columnas VPWR $derecha vccd1
        }
        foreach {red dx pin} $columnas {
            set swire [lindex [[$block findNet $red] getSWires] 0]
            set x1 [expr {$x0 + round($dx * $dbu)}]
            odb::dbSBox_create $swire $met4 $x1 $y1 [expr {$x1 + $ancho}] $y2 "STRIPE"
        }

        # Comprobacion: una franja de pdngen debe coincidir con cada columna izquierda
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
                puts "\[femto\] OK: [$inst getName]: la franja $red cae sobre la columna $pin"
            } else {
                puts "\[femto\] ERROR: [$inst getName]: ninguna franja $red cae sobre la columna $pin"
            }
        }
    }
}
