# 对比 asap7/ethmac 在缺少 set_clock_groups 与完整 SDC 下的 OpenSTA 时序报告
# 用法: ETHMAC_WORK=... ETHMAC_MODE=before|after openroad -no_init -exit sta_compare.tcl
set design_dir $::env(ETHMAC_WORK)
set mode       $::env(ETHMAC_MODE)
set synth_v    "${design_dir}/results/asap7/ethmac/base/1_2_yosys.v"
set full_sdc   "${design_dir}/results/asap7/ethmac/base/1_synth.sdc"
set no_grp_sdc "${design_dir}/ethmac_no_clock_groups.sdc"

set asap_tlef "/OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7_tech_1x_201209.lef"
set asap_lefs [glob /OpenROAD-flow-scripts/flow/platforms/asap7/lef/asap7sc7p5t_28_*_1x_*.lef]
set asap_libs [concat \
  [glob /OpenROAD-flow-scripts/flow/platforms/asap7/lib/NLDM/asap7sc7p5t_*_RVT_TT_nldm_*.lib.gz] \
  [glob /OpenROAD-flow-scripts/flow/platforms/asap7/lib/NLDM/asap7sc7p5t_SEQ_RVT_TT_nldm_*.lib]]

if {$mode eq "before"} {
  set fp_in [open $full_sdc r]
  set sdc_txt [read $fp_in]
  close $fp_in
  regsub -all {(?m)^set_clock_groups[^\n]*(?:\\\n[^\n]*)*} $sdc_txt "# REMOVED_SET_CLOCK_GROUPS" sdc_no_grp
  set fp_out [open $no_grp_sdc w]
  puts $fp_out $sdc_no_grp
  close $fp_out
  set sdc_to_read $no_grp_sdc
} else {
  set sdc_to_read $full_sdc
}

read_lef $asap_tlef
foreach l $asap_lefs { read_lef $l }
foreach lb $asap_libs { read_liberty $lb }
read_verilog $synth_v
link_design ethmac
read_sdc $sdc_to_read

puts "============================================================"
puts "CASE: $mode"
puts "============================================================"
report_worst_slack -max
report_tns
report_worst_slack -min

puts "--- Cross-Clock Register-to-Register Checks (wb_clk_i <-> mtx_clk_pad_i / mrx_clk_pad_i) ---"
foreach {src_clk dst_clk} {
  wb_clk_i      mtx_clk_pad_i
  mtx_clk_pad_i wb_clk_i
  wb_clk_i      mrx_clk_pad_i
  mrx_clk_pad_i wb_clk_i
  mtx_clk_pad_i mrx_clk_pad_i
} {
  puts ">> $src_clk -> $dst_clk :"
  report_checks -from [get_clocks $src_clk] -to [get_clocks $dst_clk] -path_delay max -format summary -digits 2
}

puts "--- Detailed Cross-Clock Path (wb_clk_i -> mrx_clk_pad_i or wb_clk_i -> mtx_clk_pad_i) ---"
report_checks -from [get_clocks wb_clk_i] -to [get_clocks mtx_clk_pad_i] -path_delay max -format full_clock_expanded -digits 2
report_checks -from [get_clocks mtx_clk_pad_i] -to [get_clocks wb_clk_i] -path_delay max -format full_clock_expanded -digits 2

puts "--- Intra-Clock Worst Path in wb_clk_i ---"
report_checks -from [get_clocks wb_clk_i] -to [get_clocks wb_clk_i] -path_delay max -format full_clock_expanded -digits 2

puts "--- Intra-Clock Worst Path in mtx_clk_pad_i ---"
report_checks -from [get_clocks mtx_clk_pad_i] -to [get_clocks mtx_clk_pad_i] -path_delay max -format summary -digits 2
exit
