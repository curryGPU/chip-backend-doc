# 实测 ASAP7 (7nm, 0.7V, 25C, TT) 基本门面积、输入电容与 2fF/10fF 延迟（注意 ASAP7 时间单位为 ps）
set asap_tlef "/OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7_tech_1x_201209.lef"
set asap_lef  "/OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7sc7p5t_28_R_1x_220121a.lef"
set asap_inv  "/OpenROAD-flow-scripts/flow/platforms/asap7/lib/NLDM/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib.gz"
set asap_smp  "/OpenROAD-flow-scripts/flow/platforms/asap7/lib/NLDM/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib.gz"

set tmp_v "/tmp/asap7_gates.v"
set fp [open $tmp_v w]
puts $fp {
module asap7_gates (
  input a, input b,
  output y_inv1, output y_inv2, output y_inv4,
  output y_nand1, output y_nor1, output y_and2, output y_or2
);
  INVx1_ASAP7_75t_R   u_inv1  (.A(a), .Y(y_inv1));
  INVx2_ASAP7_75t_R   u_inv2  (.A(a), .Y(y_inv2));
  INVx4_ASAP7_75t_R   u_inv4  (.A(a), .Y(y_inv4));
  NAND2x1_ASAP7_75t_R u_nand1 (.A(a), .B(b), .Y(y_nand1));
  NOR2x1_ASAP7_75t_R  u_nor1  (.A(a), .B(b), .Y(y_nor1));
  AND2x2_ASAP7_75t_R  u_and2  (.A(a), .B(b), .Y(y_and2));
  OR2x2_ASAP7_75t_R   u_or2   (.A(a), .B(b), .Y(y_or2));
endmodule
}
close $fp

read_lef $asap_tlef
read_lef $asap_lef
read_liberty $asap_inv
read_liberty $asap_smp
read_verilog $tmp_v
link_design asap7_gates

set_input_transition 10.0 [all_inputs]
set_max_delay 1000.0 -from [all_inputs] -to [all_outputs]

puts "=== ASAP7_GATES (7nm, 0.70V, 25C, TT, units: um2 / fF / ps) ==="
foreach {inst port} {u_inv1 y_inv1 u_inv2 y_inv2 u_inv4 y_inv4 u_nand1 y_nand1 u_nor1 y_nor1 u_and2 y_and2 u_or2 y_or2} {
  set libcell [get_lib_cells -of_objects [get_cells $inst]]
  set cname [get_property $libcell name]
  set area [get_property $libcell area]
  set cap_a [get_property [get_lib_pins -of_objects $libcell -filter "name == A"] capacitance]
  set_load -pin_load 2.0 [get_ports $port]
  set p2 [lindex [find_timing_paths -from [get_ports a] -to [get_ports $port] -path_delay max] 0]
  set d2 [expr {1000.0 - [get_property $p2 slack]}]
  set_load -pin_load 10.0 [get_ports $port]
  set p10 [lindex [find_timing_paths -from [get_ports a] -to [get_ports $port] -path_delay max] 0]
  set d10 [expr {1000.0 - [get_property $p10 slack]}]
  puts [format "ASAP7 %-22s area=%.4f um2  cap_in=%.4f fF  delay_2fF=%.2f ps  delay_10fF=%.2f ps" \
    $cname $area $cap_a $d2 $d10]
}
exit
