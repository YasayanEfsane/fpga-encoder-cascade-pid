# Report material: figures, screenshots and the numbers behind them

This folder collects what the report needs: generated figures, a list of
screenshots to take in Vivado and the terminal, and for each one a caption, a
short summary and the technical data to quote. Everything comes from
simulation and from Vivado's out-of-context implementation. No hardware is
involved: the motor and encoder are the simulation model `tb/motor_model.vhd`.

1. [Regenerating everything](#1-regenerating-everything)
2. [Figures](#2-figures-docsreportfigures) (generated PNGs)
3. [Vivado screenshots](#3-vivado-screenshots) (project GUI)
4. [Simulation screenshots](#4-simulation-screenshots-vivado-simulator) (Vivado simulator)
5. [Terminal screenshots](#5-terminal-screenshots)
6. [Key numbers](#6-key-numbers) (one table, for the text and as the figures' table view)
7. [Notes for the text](#7-notes-for-the-text)

## 1. Regenerating everything

Run these from the repository root in PowerShell.

| What | Command | Time | Output |
|---|---|---|---|
| All testbenches (GHDL) | `.\sim\run_all.ps1` | about 2 min | PASS/FAIL table |
| Sensitivity runs (10 motor/gain cases, in parallel) | `.\sim\run_sensitivity.ps1` | about 3 min | `sim/sens/<case>.csv`, `<case>.txt` |
| Figures | `.\docs\report\make_figures.ps1` | under 1 min; first run or `-Rerun`: +2 min | `docs/report/figures/*.png`, `figures/en/`, `figures/tr/` |
| Vivado reports (batch) | `.\vivado\run_vivado.ps1` | about 2 min | `vivado/build/*.rpt` |
| Vivado project for the GUI | `.\vivado\create_project.ps1` | about 3 min | `C:\FPGA\vivado\proj\servo.xpr` |
| Word reports (Turkish, English) | `.\docs\report\build_report.ps1` | under 1 min | `docs/report/FPGA_Servo_Raporu_TR.docx`, `FPGA_Servo_Report_EN.docx` |
| AI usage document (Turkish) | `.\docs\report\build_report.ps1 -Only ai` | under 1 min | `docs/report/FPGA_Servo_YZ_Kullanim_Raporu.docx` |

`make_figures.ps1` writes three sets of the same figures: `figures/` in
English with each figure's own title and summary, and `figures/en/` and
`figures/tr/` without them (the Word reports caption the figures
themselves). The Turkish set uses Turkish labels and decimal commas.

The AI usage document records which Claude Code tools, plugins and skills
were used and what for. Its numbers and dates come from the Claude Code session
logs of 11–13 December 2026. Chapter 8 has one page per prompt with two empty
dashed boxes (`paste` blocks), where the student pastes screenshots of the
prompt and of the answer. Its content is in `report_ai.js`. It is built only
with `-Only ai`. Once the file exists, the script also needs `-Force`, because
a rebuild erases the pasted screenshots.

`build_report.ps1` builds both Word reports from `report_tr.js` and
`report_en.js` with `build_report.js` (Node.js and the `docx` package, which
it installs with `npm install` on the first run). Microsoft Word, run
invisibly, then fills in the table of contents and saves a PDF copy of each
report to `render/` for checking (`-NoWord` skips this step). The text,
tables and numbers live in the two `report_*.js` files; edit them and rebuild.
The six code listings of Chapter 4 are not copies. Each `lst` block names a
file in `rtl/` and a range of lines, and the build reads those lines when it
runs, so the report always shows the current code. If a change to the RTL
moves the lines, update the ranges in both `report_*.js` files.
Yellow-highlighted fields on the cover page (university, course, name,
student number, supervisor) are left for you to fill in.

The reports use these screenshots from `screenshots/`. A file that is not there
yet appears as a dashed placeholder box naming the file; save the screenshot
under that name and rebuild.

| File | Screenshot | How to take it |
|---|---|---|
| `s1_closed_loop_wave.png` | closed-loop run in the Vivado simulator | section S1 |
| `s3_pwm_encoder.png` | PWM and encoder edges around 500 ms (≈ 0.8 ms) | sim_1 view, zoom to that range |
| `s4_index_reset.png` | index reset at 672.2 ms | sim_1 view, zoom to 670–674 ms |
| `s5_encoder_wave.png` | encoder demo | section S5 |
| `s6_pwm_wave.png` | PWM demo | section S6 |
| `s7_control_cycle.png` | one control cycle at 45.001 ms | `source C:/FPGA/vivado/waves/control_cycle.tcl` with sim_1 open, then zoom on the "sample tick" marker |
| `s8_windup.png` | first 30 ms of the position step: loop signals, integrator, duty | `source C:/FPGA/vivado/waves/windup.tcl` with sim_1 open (it restarts and runs 30 ms), then Zoom Fit |
| `v1_project_summary.png` | Vivado Project Summary | section V1 |
| `v2_rtl_schematic.png` | RTL schematic, top level | section V2 |
| `v5_critical_path.png` | critical path schematic | section V5 |
| `v6_device_view.png` | device view | section V6 |
| `v6b_device_zoom.png` | device view, close-up of the used region | Device view, zoom in |
| `v7_rtl_pid_core.png` | RTL schematic of `ctrl/core` | elaborated design, Netlist › right-click › Schematic, open the box |
| `v8_rtl_cascade.png` | RTL schematic of `ctrl` | as above |
| `v9_rtl_estimator.png` | RTL schematic of `est` | as above |
| `v10_dsp_cascade.png` | the four DSP48E1 and their cascade | `show_schematic [get_cells -hierarchical -filter {REF_NAME == DSP48E1}]` |
| `v11_device_modules.png` | device view, one color per module | `highlight_objects -color <c> [get_cells -hier -filter {IS_PRIMITIVE && NAME =~ <inst>/*}]` per module |
| `v12_slice_detail.png` | one CLB tile at full zoom | Device view, zoom in |
| `v13_critical_route.png` | routing of the critical path | select Path 1, Device view, Routing Resources on |
| `v14_path_report.png` | Path 1 report, Data Path section | double-click Path 1 in the Timing window |
| `v15_logic_levels.png` | logic level distribution | `report_design_analysis -logic_level_distribution -name logic_levels` |
| `v16_power_summary.png` | power report summary page | `report_power -name power_1` |
| `v17_utilization_hier.png` | utilization report, Hierarchy page | `report_utilization -name util_1` |
| `v18_rtl_filter.png` | RTL schematic of `filt` (enc_input_filter) | elaborated design, Netlist › right-click › Schematic, open the box |
| `v19_rtl_decoder.png` | RTL schematic of `dec` (quad_decoder) | as above |
| `v20_rtl_pwm.png` | RTL schematic of `pwmg` (pwm_gen) | as above |
| `v21_srl_reset_shadow.png` | bit 0 of the estimator history: SRL16E, gate, reset shadow chain | implemented design: `show_schematic [get_cells {est/hist_reg[13][0]_srl14___est_hist_reg_r_12 est/hist_reg[14][0]_est_hist_reg_r_13 est/hist_reg_gate__30 est/hist_reg[15][0] est/hist_reg_r est/hist_reg_r_*}]` |

`make_figures.ps1` simulates `tb_servo_closed_loop` with its `LOG_FILE`
generic set, which writes one CSV row per control sample to
`sim/closed_loop.csv`. It then plots that log, together with
`vivado/build/utilization_hier.rpt`, using Python 3 with numpy and matplotlib.
The CSV is reused on later runs; `-Rerun` simulates again. If
`sim/run_sensitivity.ps1` has been run, it also draws `fig_sensitivity.png`
from the logs in `sim/sens/` with `make_sensitivity.py`.

`run_sensitivity.ps1` runs the closed-loop test once per case, in parallel,
through the testbench's `*_PCT` generics: `J_PCT`, `B_PCT`, `KM_PCT` (K_t and
K_e together), `R_PCT` and `VSUP_PCT` scale the motor model's parameters, and
`KPACC_PCT` and `KIACC_PCT` scale the acceleration loop's gains, each in
percent of the nominal value. Unlike `run_all.ps1` it keeps GHDL's default
assert level, so a failed check is recorded and the run goes on; each case's
notes are in `sim/sens/<case>.txt`. `-Only nominal, J50` runs some cases only.

`create_project.ps1` works through `C:\FPGA`, an ASCII-only junction to this
folder. It creates the junction if it is missing, because Vivado crashes on the
"ü" in "Masaüstü". It then builds the project, runs synthesis and
implementation, and prints the result. Close Vivado before running it. Add
`-NoRun` to create the project without running synthesis and implementation.

**Colors in every figure:** blue is what the FPGA measures or outputs, orange
is a reference input, aqua is the motor model's ground truth. Gray bands are
the testbench's pass windows; light gray backgrounds mark test phases.

## 2. Figures (`docs/report/figures`)

All figures are PNG at 200 dpi, about 7.2 in (18 cm) wide: full text width on
A4. The ones in `figures/` have their title and a one-line summary built in;
`figures/en/` and `figures/tr/` hold the same figures without them, for
documents that add their own captions.

### F1. Architecture: `fig_block_diagram.png`

**Caption.** Block diagram of `servo_top` and the simulated motor.

**Summary.** The encoder signals pass a 2-FF synchronizer and an 8-clock
glitch filter, then a ×4 quadrature decoder. At every 10 kHz sample tick, the
motion estimator publishes position, velocity and acceleration together. The
cascade controller turns them into a duty command, which `pwm_gen` outputs as
a 20 kHz center-aligned PWM plus a direction bit. Everything runs on one
100 MHz clock with a synchronous reset.

**Technical data.**
- Encoder: 1000 PPR decoded ×4 = 4000 counts/rev (0.09° per count), index pulse Z once per revolution.
- Velocity: position difference over 16 samples (1.6 ms window); acceleration: velocity difference through a 1/16 IIR low-pass.
- The three PIDs share one `pid_core` with a single 32×32 multiplier (4 DSP48E1). One pass through all three loops takes 33 clocks (0.33 µs) of the 10 000-clock sample period.
- Motor model: 12 V, R = 2 Ω, L = 1 mH, Kt = Ke = 0.05, J = 1·10⁻⁵ kg·m², b = 1·10⁻⁵ N·m·s/rad, integrated every 1 µs.

### F2. Control structure: `fig_cascade_diagram.png`

**Caption.** Cascaded position → velocity → acceleration control with feed-forward.

**Summary.** Each loop's output is the setpoint of the next, faster quantity:
position error → velocity setpoint → acceleration setpoint → duty. Velocity and
acceleration references enter as feed-forward, added inside each PID before
its output clamp. The derivative term acts on the measurement, so setpoint
steps cause no derivative kick. Modes `10` and `01` switch the outer loops off
and take the setpoint straight from the reference.

**Technical data.**
- Gains (Q16.16): Kp_pos 1.5, Kp_vel 5.0, Kp_acc 0.2, Ki_acc 0.01; all other gains are 0.
- Clamps: VEL_MAX = 40 counts/sample (100 rev/s), ACC_MAX = 1 count/sample² (25 000 rev/s²), DUTY_MAX = 95 %.
- Anti-windup: the integrator freezes while the output is beyond its clamp and the error pushes the same way.
- In these tests only the duty clamp binds. The largest acceleration setpoint is 30 000 LSB (11 400 rev/s², at the start of the position step), below ACC_MAX; the motor itself reaches at most about 3 200 rev/s² (estimated).

### F3. Whole run: `fig_closed_loop_overview.png`

**Caption.** Closed-loop simulation of the complete test sequence, 996.7 ms.

**Summary.** The four test phases run in one simulation: a one-revolution
position step, a velocity ramp, a velocity step and velocity tracking with
index resets. The bottom panel compares the decoded position with the motor
model's true shaft angle at every one of the 9 967 samples: the difference
stays within one count (the encoder resolution) for the entire run.

**Technical data.**
- Phases: `pos_step` 0–200.7 ms (mode 11), off 10 ms, `vel_ramp` 210.7–226.7 ms (mode 10), off 50 ms, `vel_track` 276.7–576.7 ms (mode 10), `z_track` 576.7–996.7 ms (mode 10, Z resets on).
- Peak velocity 32.3 rev/s at 19.4 ms; for the first 16.5 ms the duty stays between 91 % and the 95 % clamp.
- In mode 00 the duty is exactly 0. The model's ideal H-bridge then applies 0 V, which brakes the motor through its winding resistance (mechanical time constant J·R / (Kt·Ke + R·b) ≈ 7.9 ms), so the speed decays within about 20 ms.

### F4. Position step: `fig_pos_step.png`

**Caption.** Position step of one revolution (0 → 4000 counts) in mode 11.

**Summary.** The duty stays at or near its 95 % clamp while the motor
accelerates to 32 rev/s. As the applied voltage falls below the back-EMF, the
motor brakes, overshoots by 19 counts (0.47 %), and stays inside ±4 counts of
the target from 100.6 ms on. The decoded position (blue) and the true shaft angle (aqua) lie on
top of each other.

**Technical data.**
- Settling (|pos − 4000| ≤ 4 and staying there): 100.6 ms in the log, 100.7 ms as the testbench reports it (see [notes](#7-notes-for-the-text)); pass limit 1.0 s.
- Overshoot 19 counts = 0.47 % (limit 10 %), peak at 69.5 ms.
- Final shaft angle 4002.22 counts, decoded 4002 (within ±5 required).
- Rise time (10 % → 90 % of the step) 32.2 ms, from 8.2 ms to 40.4 ms.

### F5. Velocity ramp: `fig_vel_ramp.png`

**Caption.** Velocity ramp with acceleration feed-forward (a = 195 rev/s², 16 ms, mode 10).

**Summary.** `vel_ref` rises by 2 LSB per sample and `acc_ref = a` feeds
forward into the acceleration loop. After a 6 ms settling window the velocity
follows the ramp 6 to 36 LSB behind (mean 20 LSB = 0.20 rev/s). The
acceleration estimate scatters around the reference because the velocity
estimate moves in steps of one quantum (16 LSB). Its mean is 467 LSB against
512.

**Technical data.**
- a = 512 LSB = 1/128 count/sample² = 195.3 rev/s²; ramp 0 → 320 LSB = 3.1 rev/s in 160 samples.
- Checked window (samples 60–159): vel − vel_ref from −36 to −6 LSB (limits −44 / +16); mean acc 467 LSB = 178 rev/s² (limit |mean − a| ≤ 128 LSB); worst |acc − a| 330 LSB (limit 400).
- Without the feed-forward the same loop lags by about 128 LSB, which was confirmed by a test run with the feed-forward removed (that run failed this case).

### F6. Velocity step: `fig_vel_step.png`

**Caption.** Velocity step from rest to 512 LSB (5 rev/s) in mode 10.

**Summary.** The velocity comes within one quantum of the reference after
17 ms and first reaches it at 23 ms. It never overshoots by more than one
quantum (528 LSB). In steady state the acceleration loop's integrator holds the
duty at about 13 %, which balances the back-EMF at 5 rev/s. Inside the checked
window (200–300 ms) the error never exceeds 16 LSB = 0.16 rev/s, one velocity
quantum.

**Technical data.**
- 512 LSB (Q24.8) = 2 counts/sample = 20 000 counts/s = 5 rev/s.
- Worst error 16 LSB (3.1 %); limit ±26 LSB (5 %).
- One velocity quantum = 1 count per 16-sample window = 16 LSB = 0.156 rev/s: the estimate can only take values on this grid.
- Steady duty 13.2 % of 12 V = 1.58 V: the back-EMF Ke·ω = 0.05 × 31.4 rad/s = 1.571 V, plus 0.013 V across R for the current that overcomes the viscous friction.

### F7. Index reset: `fig_z_track.png`

**Caption.** Index (Z) resets while tracking 5 rev/s.

**Summary.** With `z_reset_en = 1`, every index pulse restarts the decoded
position at 0, so it repeats once per revolution in step with the shaft angle.
Velocity and acceleration are estimated from a second, free-running counter
that the index never touches, so they show no disturbance at the resets.
Before the first index pulse the position still holds the count accumulated
since power-up.

**Technical data.**
- Index resets at 672.2 ms and 872.2 ms (sim time), 200 ms apart = 1 rev at 5 rev/s.
- Velocity: worst error 16 LSB (limit 26); acceleration: worst |acc| 340 LSB (limit 1024); max |duty| 400 counts = 16 % (must stay below the clamp).
- Without the second counter (the bug this case guards against), a reset produced a velocity error of 192 000 LSB and pinned the duty at its clamp.

### F8. Resources: `fig_utilization.png`

**Caption.** FPGA resources by module after place and route (Artix-7 xc7a35t).

**Summary.** The whole servo uses under 9 % of the xc7a35t's LUTs and no
block RAM. Three quarters of the logic is the shared PID
core, mostly its 64-bit product rounding, saturation and sum adders. The
encoder front end and the PWM together take under 200 LUTs.

**Technical data** (from `vivado/build/utilization_hier.rpt`):

| Module | LUT | FF | DSP |
|---|---:|---:|---:|
| `pid_core` | 1331 | 780 | 4 |
| `motion_estimator` (32 LUTs as shift registers) | 209 | 322 | 0 |
| `quad_decoder` | 109 | 72 | 0 |
| `cascade_controller` (own logic) | 90 | 296 | 0 |
| `pwm_gen` | 52 | 27 | 0 |
| top level (input filter, sample tick) | 22 | 35 | 0 |
| **Total** | **1813** (8.7 %) | **1532** (3.7 %) | **4** (4.4 %) |

## 3. Vivado screenshots

**Setup.** Run `.\vivado\create_project.ps1` once (Vivado closed). Then in
Vivado choose **File › Open Project** and pick `C:\FPGA\vivado\proj\servo.xpr`.
Always open it through `C:\FPGA`, never through the "Masaüstü" path. For each
screenshot, maximize the window; the Windows Snipping Tool (Win+Shift+S)
captures a region.

### V1. Project Summary

**Where.** Opens by default; otherwise **Window › Project Summary**.
Show the Timing, Utilization and Power panels (post-implementation).

**Caption.** Vivado project summary after implementation.

**Summary.** Synthesis and implementation complete for the xc7a35tcpg236-1
with all timing constraints met at 100 MHz.

**Technical data.** WNS +0.584 ns, TNS 0, WHS +0.026 ns, THS 0; LUT 8.7 %,
FF 3.7 %, DSP 4.4 %; total on-chip power 0.091 W. Vivado 2026.2 (free BASIC
license), out-of-context synthesis.

### V2. RTL schematic

**Where.** Flow Navigator › RTL ANALYSIS › Open Elaborated Design ›
**Schematic**. The top level shows the six instances: `filt`, `dec`,
`tck`, `est`, `ctrl` and `pwmg`. Double-click `ctrl` to open the
cascade controller with its `core` (`pid_core`).

**Caption.** Elaborated (RTL) schematic of `servo_top`.

**Summary.** The netlist mirrors the block diagram (F1): one instance per VHDL
entity, connected exactly as the architecture describes.

**Technical data.** Instance → entity: `filt` → `enc_input_filter`, `dec` →
`quad_decoder`, `tck` → `sample_tick`, `est` → `motion_estimator`, `ctrl` →
`cascade_controller` (`core` → `pid_core`), `pwmg` → `pwm_gen`. All sources
are VHDL-2008.

### V3. Utilization by hierarchy

**Where.** IMPLEMENTATION › Open Implemented Design › **Report Utilization**
(OK), then select **Hierarchy** in the report's left column.

**Caption.** Post-implementation utilization by module.

**Summary and technical data.** As F8; this is the same table, in Vivado's own
view.

### V4. Timing summary

**Where.** Implemented design › **Report Timing Summary** (OK). The
**Design Timing Summary** page.

**Caption.** Timing summary at 100 MHz after routing.

**Summary.** All 3 304 timing endpoints meet setup and hold at 100 MHz with
no failing endpoints; the message "All user specified timing constraints are
met" is shown.

**Technical data.** Setup: WNS +0.584 ns, TNS 0.000 ns (0 of 3 304 endpoints
failing). Hold: WHS +0.026 ns, THS 0.000 ns. Pulse width: WPWS +4.020 ns
(1 566 endpoints). Constraint: one clock, `create_clock -period 10.000`
(`vivado/timing.xdc`), with a modelled global clock buffer (`HD.CLK_SRC`) so
that clock delay and skew are included.

### V5. Critical path

**Where.** In the timing summary: **Intra-Clock Paths › clk › Setup**,
select path 1. Its properties show the delay breakdown; right-click ›
**Schematic** draws the path.

**Caption.** Worst setup path: the rounding of the integral product in
`pid_core`.

**Summary.** The slowest path takes the 64-bit product ki·e from the
multiplier's output register, rounds it to Q16.16 and saturates it to 32 bits
(register `ii_r`), all in one pipeline state. It still has 0.584 ns of margin
at 100 MHz. Splitting that state would raise the maximum clock rate but add a
clock of latency, which the design does not need at 100 MHz.

**Technical data.** `ctrl/core/prod_r_reg__0/CLK` → `ctrl/core/ii_r_reg[9]/D`;
data path 9.001 ns = logic 4.865 ns (54 %) + routing 4.136 ns (46 %);
18 logic levels (15 CARRY4, 2 LUT2, 1 LUT3); clock skew −0.114 ns;
clock uncertainty 0.035 ns. The maximum clock rate is about
1 / (10 − 0.584) ns ≈ 106 MHz.

### V6. Device view

**Where.** Implemented design › **Window › Device**. To color a module,
select it in the Netlist window, then right-click › **Highlight Leaf Cells**.
`ctrl/core` and `est` make good choices.

**Caption.** Placement of the design on the xc7a35t die.

**Summary.** The design occupies a small region of the device. The four
DSP48E1 slices of the shared multiplier sit in one DSP column, as two cascaded
pairs.

**Technical data.** xc7a35tcpg236-1: 8 150 slices (20 800 LUTs, 41 600 FFs),
90 DSP48E1, 50 BRAM36 (the Basys 3 board's chip). Used: 605 slices (7.4 %),
1 813 LUTs, 1 532 FFs, 272 CARRY4, 4 DSP48E1 at DSP48_X0Y8/Y9 and
DSP48_X0Y12/Y13. In each pair, the second DSP holds the product register in
its internal PREG.

### V7. Power estimate

**Where.** Implemented design › **Report Power** (OK) › **Summary**.

**Caption.** Estimated on-chip power at 100 MHz.

**Summary.** The estimate is 0.091 W in total, 75 % of it device static
power. The design's own dynamic power is 22 mW, mostly in the PID core.

**Technical data.** Total 0.091 W = dynamic 0.022 W (clocks 0.005, signals
0.007, logic 0.007, DSP 0.003) + static 0.068 W. Junction temperature 25.5 °C
at 25 °C ambient. Confidence: Medium. This is a vectorless estimate (no
simulation activity file), so treat it as an order of magnitude.

### V8. DRC and methodology checks

**Where.** Implemented design › **Report DRC** (OK) and
**Report Methodology** (OK).

**Caption.** Design-rule and methodology checks: warnings only, no errors.

**Summary.** No errors. The 13 DRC warnings are all advisories about DSP
pipelining. The methodology warnings come from building out of context: the
I/O ports are not pins, so they have no input/output delays.

**Technical data.**
- DRC: DPIP-1 ×7 (DSP input not registered), DPOP-1 ×2 and DPOP-2 ×4 (DSP output/multiplier stage not registered). Timing is met without these registers, and each would add a clock to every multiply, so they are left out on purpose.
- Methodology: TIMING-18 ×523 (no input/output delay: expected, since the design is implemented out of context without pins), SYNTH-10 ×4 (wide multiplier: the 32×32 product needs 4 DSP48E1, by design).

## 4. Simulation screenshots (Vivado simulator)

**How to run a simulation set.** In the Sources window, under
**Simulation Sources**, right-click the set › **Make Active**. Then choose
Flow Navigator › SIMULATION › **Run Simulation › Run Behavioral Simulation**.
The saved waveform view opens and the simulation runs to its end; press
**Zoom Fit** to see all of it. If a dialog asks whether to quit the simulation
when the testbench finishes, answer **No**, so the waveforms stay open. To zoom
into a time range, drag across the time ruler above the waveforms.

| Set | Top | Simulated time | Wall time |
|---|---|---|---|
| `sim_1` (active by default) | `tb_servo_closed_loop` | 996.7 ms | about 2.5–3 min |
| `sim_encoder` | `demo_encoder` | 9.2 µs | seconds |
| `sim_pwm` | `demo_pwm` | 0.4 ms | seconds |

### S1. Closed loop, whole run (`sim_1`)

**What to show.** Zoom Fit. The analog traces (position, velocity,
acceleration, duty and the true shaft angle) show the whole test sequence. The
Tcl console ends with `$finish called at time : 996701005 ns`, after the
testbench's notes and `tb_servo_closed_loop: all checks passed`.

**Caption.** Vivado simulator: the complete closed-loop test.

**Summary.** The same sequence as F3, seen in the simulator, with the
testbench's own verdict in the console.

**Technical data.** The console notes match GHDL's exactly: settled at
100 700 µs with 19 counts of overshoot; final dbg_pos 4002, true count 4002,
angle 4002.22 counts. `vel_ramp` errors −36/−6/−20 LSB (min/max/mean), worst
|acc − a| 330, mean acc 467. `vel_track` worst error 16. `z_track`: 2 index
resets, worst error 16, max |duty| 400, max |acc| 340. Minimum encoder edge
gap 7 µs.

### S2. Position step close-up (`sim_1`)

**What to show.** Drag over 0–200 ms on the time ruler.

**Caption.** Position step in the simulator.

**Summary and technical data.** As F4: duty at or just below the clamp
(2281–2375 counts, 91–95 %) for 16.5 ms, peak velocity 32.3 rev/s (Q24.8
value 3 312) at 19.4 ms, position peak 4019 at 69.5 ms.

### S3. PWM and encoder signals (`sim_1`)

**What to show.** A window of about 300 µs in `vel_track`, for example
500.0–500.3 ms. Six PWM periods of 50 µs show pulses of 5–8 µs (the duty
moves between 10.5 % and 16 %, 13 % on average). The encoder A/B edges
arrive every 50 µs (5 rev/s × 4000 counts/rev = 20 000 edges/s). Optionally,
a second window at 19.40–19.45 ms (peak speed) shows pulses of about 40 µs
(duty near 79 %) and an edge every 7.7 µs.

**Caption.** PWM output and quadrature encoder signals during velocity
tracking.

**Summary.** The 20 kHz PWM pulses are centered in each period, and DIR stays
at 1 (forward). The A and B signals are 90° out of phase, and B leads A for
forward rotation, so the count goes up.

**Technical data.** PWM period 5000 clocks = 50 µs; high time 2·|duty| clocks;
duty is latched at the period boundary.

### S4. Index reset (`sim_1`)

**What to show.** Around 672.2 ms (±2 ms): `enc_z` pulses, the position drops
to 0, and velocity and acceleration continue unchanged.

**Caption.** Index pulse restarting the position while velocity is unaffected.

**Summary and technical data.** As F7. At this first index pulse, the
position drops from the count accumulated since power-up to 0. From then on it
repeats 0 → 3999 every revolution.

### S5. Encoder front end (`sim_encoder`, `demo_encoder`)

**What to show.** Zoom Fit (9.2 µs). The `phase` row names each part. Edges
are 400 ns apart.

**Caption.** Encoder input filter and ×4 quadrature decoder.

**Summary.** Each valid edge changes the count by one, a 30 ns glitch is
rejected, the index pulse restarts only the Z-referenced count, and a skipped
quadrature state raises the error flag until it is cleared.

**Technical data** (values checked in simulation):

| Phase | What happens | pos | pos_raw | Error flags |
|---|---|---|---|---|
| FORWARD | 8 edges, B leads A | 0 → 8 | 0 → 8 | – |
| GLITCH | 30 ns spike on A (filter needs 80 ns) | 8 | 8 | – |
| REVERSE | 5 edges the other way | 8 → 3 | 8 → 3 | – |
| INDEX | Z pulse with `z_reset_en = 1`, then 3 edges | 0 → 3 | 4 → 7 | – |
| INVALID | A and B change together | 3 | 7 | `err_pulse` (1 clock), `err_sticky` set |
| CLEAR | `err_clr` | 3 | 7 | `err_sticky` cleared |

An edge reaches the count 110 ns (11 clocks) after the input changes:
2 synchronizer clocks, 8 filter clocks and one decode clock. An input that
changes between clock edges waits up to one more clock.

### S6. PWM generator (`sim_pwm`, `demo_pwm`)

**What to show.** Zoom Fit (0.4 ms). The `cnt` row is drawn as a triangle,
counting up to 2499 and back down each period.

**Caption.** Center-aligned PWM and direction output.

**Summary.** The duty command steps +50 % → +80 % → −20 % → 0, each change in
the middle of a period. Every change waits for the next period boundary, where
the PWM is low. A negative duty therefore flips DIR only while the output is
off.

**Technical data.** PWM_TOP = 2500, period 2 × 2500 clocks = 50 µs (20 kHz).
High time per period: 25 µs at 50 %, 40 µs at 80 %, 10 µs at −20 % (DIR = 0).
The first period after reset runs at 0 %. The pulse is limited to
PWM_TOP − 2, so even at full scale the output is low at the boundary.

## 5. Terminal screenshots

### T1. All testbenches pass (GHDL)

**Command.** `.\sim\run_all.ps1`

**Caption.** Regression run: all seven self-checking testbenches pass.

**Technical data.** GHDL 6.0.0, VHDL-2008. 7 of 7 PASS in 106 s; the
closed-loop test takes almost all of it (105 s for 1 s of simulated time at
100 MHz, 10⁸ clock cycles), the six unit testbenches under 1 s together. Unit testbenches: `tb_servo_pkg`, `tb_quad_decoder`,
`tb_motion_estimator`, `tb_pid_core`, `tb_cascade_controller`, `tb_pwm_gen`.

### T2. Vivado batch build

**Command.** `.\vivado\run_vivado.ps1`

**Caption.** Out-of-context synthesis and implementation in batch mode.

**Technical data.** Prints
`RESULT part=xc7a35tcpg236-1 WNS=0.584 WHS=0.026` and
`RESULT DSP48E1=4 (LUT/FF totals: utilization.rpt)`; about 2 minutes.
The reports go to `vivado/build/`: utilization (flat and hierarchical),
timing summary, five worst paths, power, DRC and methodology.

### T3. Figure generation

**Command.** `.\docs\report\make_figures.ps1`

**Caption.** Figures and metrics generated from the simulation log.

**Technical data.** Prints the samples read (9 967), the decoder's worst
error, and the settling time, overshoot and peak velocity. For the velocity
ramp it prints the error range and the mean acceleration, plus the worst
`vel_track` error and the number of index resets. These match the testbench.

## 6. Key numbers

| Quantity | Value | Source |
|---|---|---|
| Clock / control rate / PWM | 100 MHz / 10 kHz / 20 kHz | `servo_top` generics |
| Encoder resolution | 4000 counts/rev (0.09°) | 1000 PPR ×4 |
| Position step settling (±4 counts) | 100.6 ms (log), 100.7 ms (testbench) | F4, S1 |
| Position overshoot | 19 counts = 0.47 % | F4 |
| Final position error | 2 counts (4002.22 true angle) | S1 |
| Peak velocity during the step | 32.3 rev/s | F3 |
| Velocity ramp following error | −36 to −6 LSB, mean −20 LSB (0.20 rev/s) | F5 |
| Velocity ramp mean acceleration | 467 LSB = 178 rev/s² (reference 195) | F5 |
| Steady velocity error at 5 rev/s | ≤ 16 LSB = 0.16 rev/s (one quantum) | F6, F7 |
| Decoded vs true position | ≤ 1 count over the whole run | F3 |
| Minimum encoder edge spacing | 7 µs (filter needs 110 ns) | S1 |
| Controller computation per sample | 33 clocks = 0.33 µs | F1 |
| LUT / FF / DSP / BRAM | 1813 (8.7 %) / 1532 (3.7 %) / 4 (4.4 %) / 0 | F8, V3 |
| Setup / hold slack at 100 MHz | +0.584 ns / +0.026 ns | V4 |
| Critical path | 9.001 ns, 18 logic levels | V5 |
| Power (estimate) | 0.091 W total, 0.022 W dynamic | V7 |
| GHDL ↔ Vivado simulator | identical testbench results | S1, T1 |

Unit conversions used above: velocity 1 LSB (Q24.8 counts/sample)
= 10 000 / (256 · 4000) = 0.00977 rev/s; acceleration 1 LSB (Q16.16
counts/sample²) = 10 000² / (65 536 · 4000) = 0.381 rev/s²; duty
1 count = 0.04 % (full scale 2500).

## 7. Notes for the text

- **100.6 ms or 100.7 ms?** The log records each sample 1 µs after it is
  computed. The testbench reads the outputs exactly on the sample instant,
  where they still hold the previous sample's values, so it sees each sample
  one period (0.1 ms) later. Both describe the same response; quote 100.7 ms
  with the testbench, or 100.6 ms with the figure.
- **Two simulators agree.** The closed-loop test gives the same results in
  GHDL 6.0 and in the Vivado 2026.2 simulator, down to the last printed digit.
  This supports the claim that the results do not depend on one tool's
  interpretation of VHDL-2008.
- **Velocity quantization.** With a 16-sample window, velocity can only change
  in steps of 1 count / 16 samples = 16 LSB = 0.156 rev/s. The 16 LSB worst
  errors in F6 and F7 are this resolution limit, not a control error. A longer
  window would resolve finer steps but add delay to the loops.
- **Why out of context.** `servo_top` has 524 I/O bits (references,
  gains, debug buses), far more than the 106 user I/O pins of the
  xc7a35tcpg236 package. On a real board, a host
  interface (UART, SPI or a soft processor) would write the references and
  gains through a few pins. Implementing without pins checks internal timing
  and resources, which is what a virtual project can verify.
- **What is simulated and what is synthesized.** Everything in `rtl/` is
  synthesizable and was implemented. `tb/motor_model.vhd` uses `real`
  arithmetic and stands in for the motor, H-bridge and encoder. It exists only
  in simulation.
- **Limits.** The power figure is an estimate without switching activity. The
  gains were tuned for the nominal motor model only. Timing was checked only
  at 100 MHz on the xc7a35t.
