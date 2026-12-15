# One control cycle in the Vivado simulator: sample_tick -> motion_estimator
# valid -> the three pid_core passes of cascade_controller -> new duty.
#
# Use with the sim_1 simulation (tb_servo_closed_loop) open, in the Tcl console:
#   source C:/FPGA/vivado/waves/control_cycle.tcl
# It restarts the simulation, runs to 45.000 ms, opens a new waveform window
# with the controller's internal signals (recorded from there on) and runs
# 2 us more. The testbench releases reset at 1 us, so the sample ticks fall at
# 1 us + k * 100 us: the tick inside this window is at 45.001005 ms, during the
# position step while the duty is between its limits, and the new duty is out
# 37 clocks later (45.001375 ms). Markers sit on the tick and on the new duty:
# frame the window from about 45,000,980 ns to 45,001,420 ns so both show.
source [file join [file dirname [info script]] views.tcl]   ;# sig and the colours

restart
run 45000000 ns
# a window left from an earlier run would block the new one: close it unsaved
foreach w [get_wave_configs -quiet control_cycle] { close_wave_config -force $w }
create_wave_config control_cycle
set t /tb_servo_closed_loop/dut
add_wave_divider {Sample tick and motion_estimator}
sig $t/clk -name {clk (100 MHz)} -color $::C(truth)
sig $t/tick -name {tick (sample_tick, every 100 us)} -color $::C(label)
sig $t/est_valid -name {est valid (pos, vel, acc published)} -color $::C(pos)
sig $t/est/pos -name {pos [counts]} -radix dec -color $::C(pos)
sig $t/est/vel -name {vel [Q24.8]} -radix dec -color $::C(vel)
sig $t/est/acc -name {acc [Q16.16]} -radix dec -color $::C(acc)
add_wave_divider {cascade_controller}
sig $t/ctrl/state -name {cascade state} -color $::C(cmd)
sig $t/ctrl/sel -name {active loop (sel)} -color $::C(cmd)
sig $t/ctrl/pid_start -name {pid_core start} -color $::C(filt)
sig $t/ctrl/core/state -name {pid_core state} -color $::C(filt)
sig $t/ctrl/core/e_r -name {pid_core e = r - y} -radix dec -color $::C(filt)
sig $t/ctrl/pid_done -name {pid_core done} -color $::C(filt)
sig $t/ctrl/pid_u -name {pid_core u} -radix dec -color $::C(filt)
add_wave_divider {Loop outputs}
sig $t/ctrl/vel_sp_r -name {vel_sp [Q24.8] (position PID)} -radix dec -color $::C(vel)
sig $t/ctrl/acc_sp_r -name {acc_sp [Q16.16] (velocity PID)} -radix dec -color $::C(acc)
sig $t/duty -name {duty [PWM counts] (acceleration PID)} -radix dec -color $::C(duty)
run 2000 ns
add_wave_marker -name {sample tick} 45001005 ns
add_wave_marker -name {new duty} 45001375 ns
