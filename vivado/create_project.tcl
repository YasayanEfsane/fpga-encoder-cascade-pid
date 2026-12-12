# Creates the Vivado project vivado/proj/servo.xpr, which references the sources in
# rtl/ and tb/ in place (no copies). Run it through the ASCII junction C:\FPGA, because
# Vivado 2026.2 crashes on non-ASCII paths such as "Masaustu" with a u-umlaut:
#
#   cd C:\FPGA
#   vivado -mode batch -nojournal -source vivado/create_project.tcl [-tclargs run]
#
# With "run" it also launches synthesis and implementation. Then open
# C:\FPGA\vivado\proj\servo.xpr with File > Open Project.
set part xc7a35tcpg236-1
set root [file normalize [file join [file dirname [info script]] ..]]
foreach c [split $root ""] {
    if {[scan $c %c] > 127} { error "Non-ASCII project path '$root': run from C:\\FPGA (see header)." }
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

# Testbenches for the Vivado simulator (the motor model needs `real`; tb only).
add_files -fileset sim_1 -norecurse [lsort [glob [file join $root tb *.vhd]]]
set_property file_type {VHDL 2008} [get_files -of [get_filesets sim_1] -filter {FILE_TYPE == VHDL}]
set_property top tb_servo_closed_loop [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]

if {$argc > 0 && [lindex $argv 0] eq "run"} {
    launch_runs impl_1 -jobs 2
    wait_on_run impl_1
    open_run impl_1
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
    puts "RESULT synth=[get_property STATUS [get_runs synth_1]] impl=[get_property STATUS [get_runs impl_1]] WNS=$wns DSP48E1=[llength [get_cells -hier -filter {REF_NAME =~ DSP48*}]]"
}
close_project
