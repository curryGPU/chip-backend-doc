# 实测两级反相器级联 RC 耦合延迟（Nangate45，输入转换 20 ps）
set ng45_tlef "/OpenROAD-flow-scripts/flow/platforms/nangate45/lef/NangateOpenCellLibrary.tech.lef"
set ng45_lef  "/OpenROAD-flow-scripts/flow/platforms/nangate45/lef/NangateOpenCellLibrary.macro.mod.lef"
set ng45_lib  "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"

read_lef $ng45_tlef
read_lef $ng45_lef
read_liberty $ng45_lib

# 场景 A：轻负载 (4 fF) 下盲目将门2放大为 X16，总延迟反而比 X1->X1 更慢
foreach top {two_stage_x1_x1 two_stage_x1_x8 two_stage_x1_x16 two_stage_x2_x8} {
  read_verilog /workspace/examples/01_stdcell_delay/two_stage_rc.v
  link_design $top
  set_input_transition 0.02 [get_ports a]
  set_load -pin_load 4.0 [get_ports y]
  set_max_delay 10.0 -from [get_ports a] -to [get_ports y]
  puts "=== CASCADE_4fF: $top ==="
  report_checks -from [get_ports a] -to [get_ports y] -fields {capacitance slew input_pins} -digits 4
}

# 场景 B：较重负载 (15 fF) 下逐级匹配 (X1->X1 vs X1->X8 vs X2->X8 vs X4->X8)
foreach top {two_stage_x1_x1 two_stage_x1_x8 two_stage_x2_x8 two_stage_x4_x8} {
  read_verilog /workspace/examples/01_stdcell_delay/two_stage_rc.v
  link_design $top
  set_input_transition 0.02 [get_ports a]
  set_load -pin_load 15.0 [get_ports y]
  set_max_delay 10.0 -from [get_ports a] -to [get_ports y]
  puts "=== CASCADE_15fF: $top ==="
  report_checks -from [get_ports a] -to [get_ports y] -fields {capacitance slew input_pins} -digits 4
}
exit
