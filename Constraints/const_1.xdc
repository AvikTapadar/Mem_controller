create_clock -period 10.000 -name clk [get_ports clk]
set_clock_uncertainty 0.150 [get_clocks clk]
set_false_path -from [get_ports rst_n]
