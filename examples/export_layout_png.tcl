# 在 OpenROAD GUI 离屏模式下从 6_final.odb 导出高清 PNG 版图
# 环境变量: ODB_FILE, OUT_PNG, VIEW_MODE (all|routing|placement)
set odb_file $::env(ODB_FILE)
set out_png  $::env(OUT_PNG)
set view_mode "routing"
if {[info exists ::env(VIEW_MODE)]} {
  set view_mode $::env(VIEW_MODE)
}

read_db $odb_file

set height [[[ord::get_db_block] getBBox] getDY]
set height [ord::dbu_to_microns $height]
set resolution [expr $height / 1400.0]

gui::clear_highlights -1
gui::clear_selections
gui::fit

gui::set_display_controls "*" visible false
gui::set_display_controls "Layers/*" visible true
gui::set_display_controls "Nets/*" visible true
gui::set_display_controls "Instances/*" visible true
gui::set_display_controls "Shape Types/*" visible true
gui::set_display_controls "Misc/Instances/*" visible false
gui::set_display_controls "Misc/Instances/Pins" visible true
gui::set_display_controls "Misc/Instances/Blockages" visible true
gui::set_display_controls "Misc/Scale bar" visible true
gui::set_display_controls "Misc/Detailed view" visible true

if {$view_mode eq "routing"} {
  gui::set_display_controls "Nets/Power" visible false
  gui::set_display_controls "Nets/Ground" visible false
} elseif {$view_mode eq "placement"} {
  gui::set_display_controls "Shape Types/Routing/*" visible false
  gui::set_display_controls "Instances/Physical/Fill cell" visible false
}

save_image -resolution $resolution $out_png
puts "Saved layout image to $out_png"
exit
