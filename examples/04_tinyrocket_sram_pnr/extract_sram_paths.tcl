# 从 tinyRocket 的 6_final.odb + 6_final.spef 提取 SRAM 宏单元统计与真实 SRAM 接口关键路径
set ng45_lib  "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"
set sram_1024 "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/fakeram45_1024x32.lib"
set sram_64   "/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/fakeram45_64x32.lib"

set odb_file  $::env(ODB_FILE)
set sdc_file  $::env(SDC_FILE)
set spef_file $::env(SPEF_FILE)

read_liberty $ng45_lib
read_liberty $sram_1024
read_liberty $sram_64
read_db $odb_file
read_sdc $sdc_file
source /OpenROAD-flow-scripts/flow/platforms/nangate45/setRC.tcl
read_spef $spef_file
set_propagated_clock [all_clocks]

puts "=== tinyRocket SRAM Macro Instances & Area ==="
set block [ord::get_db_block]
set die [$block getDieArea]
set dbu [$block getDbUnitsPerMicron]
set die_w [expr {([$die xMax] - [$die xMin]) / double($dbu)}]
set die_h [expr {([$die yMax] - [$die yMin]) / double($dbu)}]
set die_area [expr {$die_w * $die_h}]
puts [format "Die size: %.2f um x %.2f um (%.2f um^2)" $die_w $die_h $die_area]

set macro_area 0.0
set macro_cnt 0
set sram_inst_names {}
foreach inst [$block getInsts] {
  set master [$inst getMaster]
  if {[$master isBlock]} {
    incr macro_cnt
    lappend sram_inst_names [$inst getName]
    set box [$inst getBBox]
    set mw [expr {[$box getDX] / double($dbu)}]
    set mh [expr {[$box getDY] / double($dbu)}]
    set ma [expr {$mw * $mh}]
    set macro_area [expr {$macro_area + $ma}]
    set mx [expr {[$box xMin] / double($dbu)}]
    set my [expr {[$box yMin] / double($dbu)}]
    puts [format "  Macro %-48s master=%-20s size=%.2fx%.2f um origin=(%.2f, %.2f) orient=%s" \
      [$inst getName] [$master getName] $mw $mh $mx $my [$inst getOrient]]
  }
}
puts [format "Total macros: %d, total macro area: %.2f um^2 (%.1f%% of die)" \
  $macro_cnt $macro_area [expr {100.0 * $macro_area / $die_area}]]

puts ""
puts "--- Overall Worst Setup Path (max) ---"
report_checks -path_delay max -format full_clock_expanded -fields {slew cap input_pins} -digits 3

puts ""
puts "--- Top 10 Setup Paths Summary ---"
report_checks -path_delay max -group_path_count 10 -format summary -digits 3

puts ""
puts "--- SRAM Interface Setup Path (through SRAM macro) ---"
set first_macro [lindex $sram_inst_names 0]
if {$first_macro ne ""} {
  set mpins {}
  foreach mname $sram_inst_names {
    set c [get_cells -quiet $mname]
    if {$c ne ""} {
      foreach p [get_pins -quiet -of_objects $c] {
        lappend mpins $p
      }
    }
  }
  if {[llength $mpins] > 0} {
    report_checks -through $mpins -path_delay max -format full_clock_expanded -fields {slew cap input_pins} -digits 3
  }
}

puts ""
puts "--- Overall Worst Hold Path (min) ---"
report_checks -path_delay min -format full_clock_expanded -digits 3
exit
