# 在同一高密度布局 (dense_noadj 的 4_cts.odb, util=83.3%) 上直接对比 layer_adjustment 0.0 vs 0.6
set ng45_lib "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"
set cts_odb  $::env(CTS_ODB)
set cts_sdc  $::env(CTS_SDC)
set adj_low  $::env(ADJ_LOW)
set adj_high $::env(ADJ_HIGH)

read_liberty $ng45_lib
read_db -hier $cts_odb
read_sdc $cts_sdc
source /OpenROAD-flow-scripts/flow/platforms/nangate45/setRC.tcl

set_routing_layers -signal metal2-metal10 -clock metal4-metal10
set_global_routing_layer_adjustment metal2-metal3 $adj_low
set_global_routing_layer_adjustment metal4-metal10 $adj_high
pin_access
global_route -congestion_iterations 10 -allow_congestion -verbose -use_cugr
set_propagated_clock [all_clocks]
estimate_parasitics -global_routing
report_worst_slack -max
report_tns
exit
