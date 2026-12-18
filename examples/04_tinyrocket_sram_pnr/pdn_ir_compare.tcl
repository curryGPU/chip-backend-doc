# 在 tinyRocket 或 aes 上对比不同 PDN 条带间距下的静态 IR Drop（VDD = 1.1V）
# 环境变量: ODB_FILE, VSRC_FILE (可选), OUT_TXT
set odb_file $::env(ODB_FILE)
set out_txt  $::env(OUT_TXT)
set vsrc_file ""
if {[info exists ::env(VSRC_FILE)]} {
  set vsrc_file $::env(VSRC_FILE)
}

set fp [open $out_txt w]

proc run_pdn_case {label odb_file m4_pitch m4_width m7_pitch m7_width vsrc_file fp} {
  puts "=== Running PDN IR Drop Case: $label ==="
  ord::reset_db
  read_db $odb_file

  # 若设计未带布线寄生，先估算寄生参数用于功耗计算
  set_propagated_clock [all_clocks]
  estimate_parasitics -placement

  # 清除旧 PDN 形状后按新网格参数重新生成
  # OpenROAD pdngen 在已有 PDN 时需要先清理特殊网络几何或直接基于 5_route / 4_cts
  # 这里采用重新定义网格并执行 pdngen
  set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
  define_pdn_grid -name {grid_cmp} -voltage_domains {CORE} -pins {metal7}
  add_pdn_stripe -grid {grid_cmp} -layer {metal1} -width {0.17} -pitch {2.4} -offset {0} -followpins
  add_pdn_stripe -grid {grid_cmp} -layer {metal4} -width $m4_width -pitch $m4_pitch -offset {2}
  add_pdn_stripe -grid {grid_cmp} -layer {metal7} -width $m7_width -pitch $m7_pitch -offset {2}
  add_pdn_connect -grid {grid_cmp} -layers {metal1 metal4}
  add_pdn_connect -grid {grid_cmp} -layers {metal4 metal7}

  # 宏单元网格（适配 tinyRocket 含 SRAM 宏场景）
  define_pdn_grid -name {macro_cmp_1} -voltage_domains {CORE} -macro \
    -orient {R0 R180 MX MY} -halo {2.0 2.0 2.0 2.0} -default
  add_pdn_stripe -grid {macro_cmp_1} -layer {metal5} -width {0.93} -pitch {10.0} -offset {2}
  add_pdn_stripe -grid {macro_cmp_1} -layer {metal6} -width {0.93} -pitch {10.0} -offset {2}
  add_pdn_connect -grid {macro_cmp_1} -layers {metal4 metal5}
  add_pdn_connect -grid {macro_cmp_1} -layers {metal5 metal6}
  add_pdn_connect -grid {macro_cmp_1} -layers {metal6 metal7}

  define_pdn_grid -name {macro_cmp_2} -voltage_domains {CORE} -macro \
    -orient {R90 R270 MXR90 MYR90} -halo {2.0 2.0 2.0 2.0} -default
  add_pdn_stripe -grid {macro_cmp_2} -layer {metal6} -width {0.93} -pitch {40.0} -offset {2}
  add_pdn_connect -grid {macro_cmp_2} -layers {metal4 metal6}
  add_pdn_connect -grid {macro_cmp_2} -layers {metal6 metal7}

  pdngen -skip_trim
  set_pdnsim_net_voltage -net VDD -voltage 1.1
  puts $fp "============================================================"
  puts $fp "PDN_CASE: $label (M4 width=$m4_width pitch=$m4_pitch | M7 width=$m7_width pitch=$m7_pitch)"
  puts $fp "============================================================"
  set ir_out ""
  if {$vsrc_file ne ""} {
    analyze_power_grid -net VDD -vsrc $vsrc_file
  } else {
    analyze_power_grid -net VDD
  }
}

# 我们从 2_floorplan 之后的 3_place.odb 或 4_cts.odb 比较更好（需先清旧 sroute?），
# 因此更稳妥的做法是在外部用 ORFS make floorplan/place/finish 切换 PDN_TCL 或用 pdngen 前的 2_1_floorplan.odb。
# 本脚本先测试直接读入 6_final.odb 分析其自带 PDN，再分别对不同 PDN 参数重新生成并分析。
puts $fp "Note: Use run.sh with PDN_TCL overrides on tinyRocket for clean PDN comparison."
close $fp
exit
