# 100 MHz system clock (CLK_HZ default).
create_clock -name clk -period 10.000 [get_ports clk]

# Out-of-context clock source: lets Vivado model a global clock buffer for clk
# (clock delay/skew) instead of warning that HD.CLK_SRC is missing.
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]

# Configuration bank voltage (Basys 3 / Arty A7 use 3.3 V); clears DRC CFGBVS-1.
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
