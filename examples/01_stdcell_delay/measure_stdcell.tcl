# 使用 OpenROAD (内含 OpenSTA) 实测 Nangate45(45nm)、SKY130(130nm)、ASAP7(7nm) 标准单元特性
set ng45_tlef "/OpenROAD-flow-scripts/flow/platforms/nangate45/lef/NangateOpenCellLibrary.tech.lef"
set ng45_lef  "/OpenROAD-flow-scripts/flow/platforms/nangate45/lef/NangateOpenCellLibrary.macro.mod.lef"
set ng45_lib  "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"

set tmp_v "/tmp/single_gates.v"
set fp [open $tmp_v w]
puts $fp {
module single_gates (
  input a, input b,
  output y_inv1, output y_inv2, output y_inv4, output y_inv8,
  output y_nand1, output y_nand2, output y_nand4,
  output y_nor1, output y_and1, output y_or1
);
  INV_X1   u_inv1  (.A(a), .ZN(y_inv1));
  INV_X2   u_inv2  (.A(a), .ZN(y_inv2));
  INV_X4   u_inv4  (.A(a), .ZN(y_inv4));
  INV_X8   u_inv8  (.A(a), .ZN(y_inv8));
  NAND2_X1 u_nand1 (.A1(a), .A2(b), .ZN(y_nand1));
  NAND2_X2 u_nand2 (.A1(a), .A2(b), .ZN(y_nand2));
  NAND2_X4 u_nand4 (.A1(a), .A2(b), .ZN(y_nand4));
  NOR2_X1  u_nor1  (.A1(a), .A2(b), .ZN(y_nor1));
  AND2_X1  u_and1  (.A1(a), .A2(b), .ZN(y_and1));
  OR2_X1   u_or1   (.A1(a), .A2(b), .ZN(y_or1));
endmodule
}
close $fp

read_lef $ng45_tlef
read_lef $ng45_lef
read_liberty $ng45_lib
read_verilog $tmp_v
link_design single_gates

set_input_transition 0.02 [all_inputs]
set_max_delay 10.0 -from [all_inputs] -to [all_outputs]

puts "=== NANGATE45_GATES (1.1V, 25C, TT, units: um2 / fF / ps) ==="
foreach {inst port} {u_inv1 y_inv1 u_inv2 y_inv2 u_inv4 y_inv4 u_inv8 y_inv8 u_nand1 y_nand1 u_nand2 y_nand2 u_nand4 y_nand4 u_nor1 y_nor1 u_and1 y_and1 u_or1 y_or1} {
  set cell [get_cells $inst]
  set libcell [get_lib_cells -of_objects $cell]
  set cname [get_property $libcell name]
  set area [get_property $libcell area]
  set cap_pin [get_lib_pins -of_objects $libcell -filter "name == A || name == A1"]
  set cap_a [get_property $cap_pin capacitance]
  set_load -pin_load 2.0 [get_ports $port]
  set p2 [lindex [find_timing_paths -from [get_ports a] -to [get_ports $port] -path_delay max] 0]
  set d2 [expr {10.0 - [get_property $p2 slack]}]
  set_load -pin_load 30.0 [get_ports $port]
  set p30 [lindex [find_timing_paths -from [get_ports a] -to [get_ports $port] -path_delay max] 0]
  set d30 [expr {10.0 - [get_property $p30 slack]}]
  puts [format "NG45 %-10s area=%.4f um2  cap_in=%.4f fF  delay_2fF=%.2f ps  delay_30fF=%.2f ps" \
    $cname $area $cap_a [expr {$d2 * 1000.0}] [expr {$d30 * 1000.0}]]
}
exit
