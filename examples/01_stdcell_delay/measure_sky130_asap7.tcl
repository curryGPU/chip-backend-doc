# 跨工艺对比：SKY130 (130nm, 1.8V, 25C, TT)，注意 SKY130 .lib 电容单位为 pF (10 fF = 0.01 pF)
set sky_tlef "/OpenROAD-flow-scripts/flow/platforms/sky130hd/lef/sky130_fd_sc_hd.tlef"
set sky_lef  "/OpenROAD-flow-scripts/flow/platforms/sky130hd/lef/sky130_fd_sc_hd_merged.lef"
set sky_lib  "/OpenROAD-flow-scripts/flow/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"

set tmp_sky "/tmp/sky_gates.v"
set fp [open $tmp_sky w]
puts $fp {
module sky_gates (
  input a, input b,
  output y_inv1, output y_nand1, output y_nor1, output y_and1, output y_or1
);
  sky130_fd_sc_hd__inv_1   u_inv1  (.A(a), .Y(y_inv1));
  sky130_fd_sc_hd__nand2_1 u_nand1 (.A(a), .B(b), .Y(y_nand1));
  sky130_fd_sc_hd__nor2_1  u_nor1  (.A(a), .B(b), .Y(y_nor1));
  sky130_fd_sc_hd__and2_1  u_and1  (.A(a), .B(b), .X(y_and1));
  sky130_fd_sc_hd__or2_1   u_or1   (.A(a), .B(b), .X(y_or1));
endmodule
}
close $fp

read_lef $sky_tlef
read_lef $sky_lef
read_liberty $sky_lib
read_verilog $tmp_sky
link_design sky_gates

set_input_transition 0.05 [all_inputs]
set_max_delay 20.0 -from [all_inputs] -to [all_outputs]

puts "=== SKY130HD_GATES (130nm, 1.80V, 25C, TT, units: um2 / fF / ps) ==="
foreach {inst port} {u_inv1 y_inv1 u_nand1 y_nand1 u_nor1 y_nor1 u_and1 y_and1 u_or1 y_or1} {
  set libcell [get_lib_cells -of_objects [get_cells $inst]]
  set cname [get_property $libcell name]
  set area [get_property $libcell area]
  set cap_pf [get_property [get_lib_pins -of_objects $libcell -filter "name == A"] capacitance]
  set_load -pin_load 0.002 [get_ports $port]
  set p2 [lindex [find_timing_paths -from [get_ports a] -to [get_ports $port] -path_delay max] 0]
  set d2 [expr {20.0 - [get_property $p2 slack]}]
  set_load -pin_load 0.010 [get_ports $port]
  set p10 [lindex [find_timing_paths -from [get_ports a] -to [get_ports $port] -path_delay max] 0]
  set d10 [expr {20.0 - [get_property $p10 slack]}]
  puts [format "SKY130 %-26s area=%.4f um2  cap_in=%.4f fF  delay_2fF=%.2f ps  delay_10fF=%.2f ps" \
    $cname $area [expr {$cap_pf * 1000.0}] [expr {$d2 * 1000.0}] [expr {$d10 * 1000.0}]]
}
exit
