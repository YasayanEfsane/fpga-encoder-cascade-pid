# Creates the Vivado project vivado/proj/servo.xpr, which references the sources in
# rtl/, tb/ and vivado/waves/ in place (no copies). Vivado 2026.2 crashes on
# non-ASCII paths such as "Masaustu" with a u-umlaut, so run it through an ASCII
# junction to the repository, C:\FPGA (vivado/create_project.ps1 does all of this):
#
#   cmd /c mklink /J C:\FPGA "<repository folder>"      (once)
#   cd C:\FPGA
#   vivado -mode batch -nojournal -source vivado/create_project.tcl [-tclargs run]
#
# With "run" it also launches synthesis and implementation. Then open
# C:\FPGA\vivado\proj\servo.xpr with File > Open Project. (The simulator resolves
# the junction and runs in the real folder; that works, because the scripts it
# writes name the sources by relative, ASCII-only paths.)
set part xc7a35tcpg236-1
set root [file normalize [file join [file dirname [info script]] ..]]
foreach c [split $root ""] {
    if {[scan $c %c] > 127} { error "Non-ASCII project path '$root': run through the C:\\FPGA junction (see header)." }
}
set proj_dir [file join $root vivado proj]

create_project servo $proj_dir -part $part -force
set_property target_language VHDL [current_project]

# Design sources (VHDL-2008), referenced in place.
add_files -norecurse [lsort [glob [file join $root rtl *.vhd]]]
set_property file_type {VHDL 2008} [get_files -of [get_filesets sources_1]]
set_property top servo_top [get_filesets sources_1]

# Constraints: clock only; out of context because servo_top has ~600 I/O bits.
add_files -fileset constrs_1 -norecurse [file join $root vivado timing.xdc]
set_property USED_IN {synthesis implementation out_of_context} [get_files timing.xdc]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-mode out_of_context} -objects [get_runs synth_1]

# Simulation sets for the Vivado simulator (the motor model needs `real`; tb only).
# Each one opens a saved waveform view, vivado/waves/<top>.wcfg (regenerate them
# with vivado/waves/make_wcfg.ps1), and runs to the end:
#   sim_1        tb_servo_closed_loop  self-checking closed-loop test, 1 s simulated
#                                      (a few minutes); active by default
#   sim_encoder  demo_encoder          encoder filter + x4 decoder, 9 us
#   sim_pwm      demo_pwm              center-aligned PWM + DIR, 0.4 ms
# sim_1 also holds the unit testbenches: change its top to run one of them.
set waves [file join $root vivado waves]
add_files -fileset sim_1 -norecurse [lsort [concat [glob [file join $root tb tb_*.vhd]] \
                                                   [glob [file join $root tb motor_model.vhd]]]]
add_files -fileset sim_1 -norecurse [file join $waves tb_servo_closed_loop.wcfg]
set_property top tb_servo_closed_loop [get_filesets sim_1]
foreach {set top} {sim_encoder demo_encoder sim_pwm demo_pwm} {
    create_fileset -simset $set
    add_files -fileset $set -norecurse [file join $root tb $top.vhd] [file join $waves $top.wcfg]
    set_property top $top [get_filesets $set]
}
foreach set {sim_1 sim_encoder sim_pwm} {
    set top [get_property top [get_filesets $set]]
    set_property file_type {VHDL 2008} [get_files -of [get_filesets $set] -filter {FILE_TYPE == VHDL}]
    set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets $set]
    set_property -name {xsim.view} -value [file join $waves $top.wcfg] -objects [get_filesets $set]
}
current_fileset -simset [get_filesets sim_1]

if {$argc > 0 && [lindex $argv 0] eq "run"} {
    launch_runs impl_1 -jobs 2
    wait_on_run impl_1
    open_run impl_1
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
    puts "RESULT synth=[get_property STATUS [get_runs synth_1]] impl=[get_property STATUS [get_runs impl_1]] WNS=$wns DSP48E1=[llength [get_cells -hier -filter {REF_NAME =~ DSP48*}]]"
}
close_project
