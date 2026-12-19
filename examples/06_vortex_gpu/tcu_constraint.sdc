current_design VX_tcu_fedp_tfr

set clk_name   clk
set clk_port   clk
set clk_period 2.0
set clk_io_pct 0.1

create_clock -name $clk_name -period $clk_period [get_ports $clk_port]
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr $clk_period * $clk_io_pct] -clock $clk_name $non_clock_inputs
set_output_delay [expr $clk_period * $clk_io_pct] -clock $clk_name [all_outputs]
set_false_path -from [get_ports reset]
