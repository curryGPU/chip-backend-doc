# 基于 Nangate45 AES 全局布线后数据库 (5_1_grt.odb + 5_1_grt.sdc) 演示签核 ECO 闭环
# 1. 先执行 pin_access + global_route 生成内存中完整 guide，再评估寄生并施加 OCV +-5% derate 与 20 ps uncertainty
# 2. 按 ORFS 增量 ECO 流程执行: global_route -start_incremental -> repair_timing -> detailed_placement -> global_route -end_incremental
set ng45_lib "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"
set odb_file $::env(ODB_FILE)
set sdc_file $::env(SDC_FILE)

read_liberty $ng45_lib
read_db -hier $odb_file
read_sdc $sdc_file
set ::env(MIN_ROUTING_LAYER) metal2
set ::env(MIN_CLK_ROUTING_LAYER) metal4
set ::env(MAX_ROUTING_LAYER) metal10
source /OpenROAD-flow-scripts/flow/platforms/nangate45/setRC.tcl
source /OpenROAD-flow-scripts/flow/platforms/nangate45/fastroute.tcl
set_propagated_clock [all_clocks]

# 重新初始化全局布线指南用于增量 ECO
set_routing_layers -signal metal2-metal10 -clock metal4-metal10
global_route -congestion_iterations 10 -allow_congestion
estimate_parasitics -global_routing

puts "=== 0. BASELINE (period=0.82 ns, no derate) ==="
report_worst_slack -max
report_tns
report_worst_slack -min

# 施加 OCV derate (+-5%) 与 20 ps 时钟 uncertainty，暴露局部签核违例
set_timing_derate -early 0.95
set_timing_derate -late  1.05
set_clock_uncertainty -setup 0.02 [all_clocks]
set_clock_uncertainty -hold  0.02 [all_clocks]

proc report_area_and_cnt {label} {
  set cnt 0
  set area 0.0
  foreach inst [[ord::get_db_block] getInsts] {
    set m [$inst getMaster]
    if {![$m isFiller]} {
      incr cnt
      set lc [get_lib_cell -quiet [$m getName]]
      if {$lc ne ""} {
        set area [expr {$area + [get_property $lc area]}]
      }
    }
  }
  puts [format "%s: Logical_Instances=%d, Logical_Area=%.2f um^2" $label $cnt $area]
}

puts ""
puts "=== 1. BEFORE ECO (period=0.82 ns, OCV +-5% derate, uncertainty=0.02 ns) ==="
report_area_and_cnt "BEFORE"
report_worst_slack -max
report_tns
report_worst_slack -min
report_power
puts "--- Worst Setup Path BEFORE ECO (full_clock_expanded) ---"
report_checks -path_delay max -format full_clock_expanded -fields {slew cap input_pins} -digits 4
puts "--- Top 8 Setup Paths Summary (BEFORE) ---"
report_checks -path_delay max -group_path_count 8 -format summary -digits 4

puts ""
puts "=== RUNNING ECO: incremental global_route + repair_timing -setup/-hold ==="
global_route -start_incremental -allow_congestion
repair_timing -setup -verbose
repair_timing -hold -verbose
detailed_placement
global_route -end_incremental
estimate_parasitics -global_routing

puts ""
puts "=== 2. AFTER ECO (repair_timing -setup/-hold + detailed_placement + incremental grt) ==="
report_area_and_cnt "AFTER"
report_worst_slack -max
report_tns
report_worst_slack -min
report_power
puts "--- Worst Setup Path AFTER ECO (full_clock_expanded) ---"
report_checks -path_delay max -format full_clock_expanded -fields {slew cap input_pins} -digits 4
puts "--- Top 8 Setup Paths Summary (AFTER) ---"
report_checks -path_delay max -group_path_count 8 -format summary -digits 4
exit
