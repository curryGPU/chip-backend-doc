current_design VX_core_top

set clk_name   clk
set clk_port   clk
if {[info exists ::env(CORE_CLK_PERIOD)] && $::env(CORE_CLK_PERIOD) ne ""} {
  set clk_period $::env(CORE_CLK_PERIOD)
} else {
  set clk_period 5.0
}
set clk_io_pct 0.1

create_clock -name $clk_name -period $clk_period [get_ports $clk_port]
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr $clk_period * $clk_io_pct] -clock $clk_name $non_clock_inputs
set_output_delay [expr $clk_period * $clk_io_pct] -clock $clk_name [all_outputs]
set_false_path -from [get_ports reset]
