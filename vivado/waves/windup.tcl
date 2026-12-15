# Anti-windup at the start of the position step, in the Vivado simulator.
#
# Use with the sim_1 simulation (tb_servo_closed_loop) open, in the Tcl console:
#   source C:/FPGA/vivado/waves/windup.tcl
# It restarts the simulation, opens a new waveform window with the cascade's
# loop signals (analog traces) and runs the first 30 ms of the position step
# (mode 11, pos_ref = 4000 from rest). What it shows:
#   0 .. 6.6 ms   the acceleration loop asks for far more than DUTY_MAX: the
#                 duty is pinned at 2375 and the loop's integrator, i_bank(2),
#                 is frozen at 0 (pid_core's windup condition)
#   from 6.7 ms   on every sample whose output falls below the limit the
#                 integrator runs again; it peaks at 2117 at 18.9 ms
#   20.2 ms       vel_sp falls below the measured velocity, acc_sp turns
#                 negative and the motor starts to brake (peak 3312 = 32.3 rev/s)
# Markers sit at 6.7 ms and 20.2 ms; Zoom Fit shows the whole 30 ms.
#
# Every add names the new window (-into): in the GUI the current wave
# configuration can stay on another open window, such as the one sim_1 opens.
# The window is opened 100 ns after the restart, as control_cycle.tcl does: in
# the GUI a window opened at time 0, straight after the restart, stays empty.
# Recording starts there, long before reset is released at 1 us.
source [file join [file dirname [info script]] views.tcl]   ;# sig and the colours

restart
run 100 ns
# a window left from an earlier run would block the new one: close it unsaved
foreach w [get_wave_configs -quiet windup] { close_wave_config -force $w }
create_wave_config windup
set wc [get_wave_configs windup]
current_wave_config $wc
set t /tb_servo_closed_loop/dut
add_wave_divider -into $wc {Position loop (pos_ref = 4000)}
sig $t/est/pos -into $wc -name {position [counts]} -radix dec -analog hold -height 90 -color $::C(pos)
add_wave_divider -into $wc {Velocity loop}
sig $t/ctrl/vel_sp_r -into $wc -name {vel_sp [Q24.8] (position PID output)} -radix dec -analog hold -height 90 -color $::C(cmd)
sig $t/est/vel -into $wc -name {velocity [Q24.8] (measured)} -radix dec -analog hold -height 90 -color $::C(vel)
add_wave_divider -into $wc {Acceleration loop}
sig $t/ctrl/acc_sp_r -into $wc -name {acc_sp [Q16.16] (velocity PID output)} -radix dec -analog hold -height 90 -color $::C(cmd)
sig $t/est/acc -into $wc -name {acceleration [Q16.16] (measured)} -radix dec -analog hold -height 90 -color $::C(acc)
sig {/tb_servo_closed_loop/dut/ctrl/i_bank[2]} -into $wc -name {integrator I (acceleration loop)} -radix dec -analog hold -height 90 -color $::C(label)
sig $t/duty -into $wc -name {duty [PWM counts] (limit 2375)} -radix dec -analog hold -height 90 -color $::C(duty)
run 29999900 ns   ;# to 30 ms
current_wave_config $wc
add_wave_marker -into $wc -name {integrator starts} 6701005 ns
add_wave_marker -into $wc -name {acc_sp < 0: braking} 20201005 ns
puts "windup.tcl: [llength [get_waves *]] rows in window 'windup', now at [current_time]; press Zoom Fit in that window"
