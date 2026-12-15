# Waveform views for the report screenshots, saved as .wcfg files that the
# project's simulation sets open automatically (see create_project.tcl).
# Run by make_wcfg.ps1 inside the Vivado simulator: WAVE_VIEW names the view
# (= the testbench top) and WAVE_OUT the .wcfg file to write.
#
# Analog traces use xsim's wave properties WaveformStyle / AnalogYRangeType /
# AnalogInterpolation (set with set_wave_prop; they are not Tcl properties).

# Trace colours: mid-tone hues that stay readable on both the light and the
# dark waveform background (Vivado's background follows the user's theme).
array set C {
  cmd   #C77700
  pos   #0090C8
  vel   #2E9A00
  acc   #D0307F
  duty  #E06000
  out   #B08800
  enc   #18A018
  filt  #3A86D0
  err   #DD2222
  truth #808080
  label #8E44AD
}

# sig path ?-name n? ?-radix r? ?-color c? ?-analog hold|linear? ?-height px? ?-into wcfg?
# -into names the wave configuration to add to (by default the current one). In
# the GUI the current configuration can be another open window, so scripts that
# create their own window pass it here.
proc sig {path args} {
  array set o {-name {} -radix {} -color {} -analog {} -height 110 -into {}}
  array set o $args
  set into {}
  if {$o(-into) ne {}} {
    current_wave_config $o(-into)
    set into [list -into $o(-into)]
  }
  if {$o(-radix) ne {}} { add_wave {*}$into -radix $o(-radix) $path } else { add_wave {*}$into $path }
  # "get_waves <path>" finds nothing (it matches display names such as
  # "pos[31:0]"), but "get_waves *" lists every wave by its path: take the
  # newest one with this path.
  set w {}
  foreach x [get_waves *] { if {$x eq $path} { set w $x } }
  if {$w eq {}} { error "views.tcl: no wave for $path" }
  if {$o(-name)  ne {}} { set_property DISPLAY_NAME $o(-name) $w }
  if {$o(-color) ne {}} {
    # In batch mode set_property COLOR applies the colour, then raises an empty error.
    catch {set_property COLOR $o(-color) $w}
    if {[get_property COLOR $w] ne $o(-color)} { error "views.tcl: colour not set on $path" }
  }
  if {$o(-analog) ne {}} {
    set_wave_prop WaveformStyle STYLE_ANALOG $w
    set_wave_prop AnalogYRangeType ANALOG_YRANGETYPE_AUTO $w
    if {$o(-analog) eq "hold"} {
      set_wave_prop AnalogInterpolation ANALOG_INTERPOLATION_HOLD $w
    } else {
      set_wave_prop AnalogInterpolation ANALOG_INTERPOLATION_LINEAR $w
    }
    set_property HEIGHT $o(-height) $w
  }
}

# Encoder front end: enc_input_filter -> quad_decoder (tb/demo_encoder.vhd).
proc view_demo_encoder {} {
  set t /demo_encoder
  add_wave_divider {Demo phase}
  sig $t/phase -name phase -color $::C(label)
  add_wave_divider {Raw encoder inputs (asynchronous)}
  sig $t/enc_a -name enc_a -color $::C(enc)
  sig $t/enc_b -name enc_b -color $::C(enc)
  sig $t/enc_z -name {enc_z (index)} -color $::C(enc)
  add_wave_divider {After the 2-FF synchronizer and 8-clock glitch filter}
  sig $t/a_f -name a_f -color $::C(filt)
  sig $t/b_f -name b_f -color $::C(filt)
  sig $t/z_f -name z_f -color $::C(filt)
  add_wave_divider {x4 quadrature decoder outputs}
  sig $t/pos -name {pos (Z-referenced)} -radix dec -color $::C(pos)
  sig $t/pos_raw -name {pos_raw (free-running)} -radix dec -color $::C(pos)
  sig $t/err_pulse -name err_pulse -color $::C(err)
  sig $t/err_sticky -name err_sticky -color $::C(err)
  add_wave_divider {Control inputs}
  sig $t/z_reset_en -name z_reset_en -color $::C(cmd)
  sig $t/err_clr -name err_clr -color $::C(cmd)
  sig $t/rst -name rst -color $::C(cmd)
}

# Center-aligned PWM + DIR (tb/demo_pwm.vhd).
proc view_demo_pwm {} {
  set t /demo_pwm
  add_wave_divider {Demo phase}
  sig $t/phase -name phase -color $::C(label)
  add_wave_divider {Duty command (PWM counts, full scale +-2500)}
  sig $t/duty -name duty -radix dec -color $::C(cmd)
  add_wave_divider {pwm_gen internals}
  sig $t/dut/cnt -name {cnt (counts 0..2499 up, then down)} -analog linear -height 140 -color $::C(pos)
  sig $t/dut/down -name {down (counting down)} -color $::C(filt)
  sig $t/dut/mag -name {mag (|duty| latched at cnt = 0)} -color $::C(cmd)
  add_wave_divider {Outputs to the H-bridge}
  sig $t/pwm -name pwm -color $::C(out)
  sig $t/dir -name {dir (1 = forward)} -color $::C(duty)
}

# Closed loop: servo_top driving the DC motor model (tb/tb_servo_closed_loop.vhd).
proc view_tb_servo_closed_loop {} {
  set t /tb_servo_closed_loop
  add_wave_divider {Commands}
  sig $t/mode -name {mode (11 pos, 10 vel, 00 off)} -radix bin -color $::C(cmd)
  sig $t/pos_ref -name {pos_ref [counts]} -radix dec -color $::C(cmd)
  sig $t/vel_ref -name {vel_ref [Q24.8 counts/sample]} -radix dec -color $::C(cmd)
  sig $t/acc_ref -name {acc_ref [Q16.16 counts/sample^2]} -radix dec -color $::C(cmd)
  sig $t/z_reset_en -name z_reset_en -color $::C(cmd)
  add_wave_divider {Measured in the FPGA (motion_estimator, 10 kHz)}
  sig $t/dbg_pos -name {position [counts]} -radix dec -analog hold -height 130 -color $::C(pos)
  sig $t/dbg_vel -name {velocity [Q24.8 counts/sample]} -radix dec -analog hold -color $::C(vel)
  sig $t/dbg_acc -name {acceleration [Q16.16]} -radix dec -analog hold -color $::C(acc)
  add_wave_divider {Controller output}
  sig $t/dbg_duty -name {duty [PWM counts]} -radix dec -analog hold -color $::C(duty)
  sig $t/pwm -name pwm -color $::C(out)
  sig $t/dir -name dir -color $::C(out)
  add_wave_divider {Encoder signals from the motor model}
  sig $t/enc_a -name enc_a -color $::C(enc)
  sig $t/enc_b -name enc_b -color $::C(enc)
  sig $t/enc_z -name enc_z -color $::C(enc)
  sig $t/enc_error -name enc_error -color $::C(err)
  add_wave_divider {Motor model ground truth}
  sig $t/theta_cnt -name {true shaft angle [counts]} -analog linear -color $::C(truth)
}

# Batch use (make_wcfg.ps1) only; sourced elsewhere (control_cycle.tcl), this
# file just defines the procs and colours above.
if {[info exists ::env(WAVE_VIEW)]} {
  set view $::env(WAVE_VIEW)
  create_wave_config $view
  view_$view
  save_wave_config $::env(WAVE_OUT)
  quit
}
