# Non-project Vivado flow for servo_top: synthesis + place + route, out of context.
# Out-of-context mode is used because servo_top exposes ~600 I/O bits (refs, gains,
# debug buses) - far more than any package pin count. It checks the design's internal
# timing and resource use without pin planning, which is what a virtual project needs.
#
# Usage: run vivado/run_vivado.ps1 from the repo root. It copies the sources to an
# ASCII-only temp folder first: Vivado 2026.2 crashes (0xC0000374) when the project
# path contains non-ASCII characters such as the "u-umlaut" in "Masaustu".
set part xc7a35tcpg236-1
if {$argc > 0} { set part [lindex $argv 0] }

set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root vivado build]
file mkdir $out

# servo_pkg first, then the rest.
read_vhdl -vhdl2008 [file join $root rtl servo_pkg.vhd]
foreach f [lsort [glob [file join $root rtl *.vhd]]] {
    if {[file tail $f] ne "servo_pkg.vhd"} { read_vhdl -vhdl2008 $f }
}
read_xdc -mode out_of_context [file join $root vivado timing.xdc]

synth_design -top servo_top -part $part -mode out_of_context
write_checkpoint -force [file join $out post_synth.dcp]
report_utilization    -file [file join $out utilization_synth.rpt]

opt_design
place_design
route_design
write_checkpoint -force [file join $out post_route.dcp]

report_utilization -file [file join $out utilization.rpt]
report_utilization -hierarchical -file [file join $out utilization_hier.rpt]
report_timing_summary -max_paths 10 -file [file join $out timing_summary.rpt]
report_timing -max_paths 5 -sort_by slack -file [file join $out timing_worst.rpt]
report_power       -file [file join $out power.rpt]
report_drc         -file [file join $out drc.rpt]
report_methodology -file [file join $out methodology.rpt]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
puts "RESULT part=$part WNS=$wns WHS=$whs"
puts "RESULT DSP48E1=[llength [get_cells -hier -filter {REF_NAME =~ DSP48*}]] (LUT/FF totals: utilization.rpt)"
