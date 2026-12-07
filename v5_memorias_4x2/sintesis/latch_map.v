// Mapeo de los latches de Yosys a celdas de sky130 (como el latch_map.v de
// LibreLane). dfflibmap no siempre los mapea, y sin esto quedan en la netlist
// como celdas internas de Yosys ($_DLATCH_N_), que no se pueden simular.
// El único latch del diseño es el de icg.v (transparente con el reloj en 0).
module \$_DLATCH_P_ (input E, input D, output Q);
  sky130_fd_sc_hd__dlxtp_1 _TECHMAP_REPLACE_ (.D(D), .GATE(E), .Q(Q));
endmodule

module \$_DLATCH_N_ (input E, input D, output Q);
  sky130_fd_sc_hd__dlxtn_1 _TECHMAP_REPLACE_ (.D(D), .GATE_N(E), .Q(Q));
endmodule
