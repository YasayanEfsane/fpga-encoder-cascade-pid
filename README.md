# Quadrature Encoder + Cascaded PID Servo (VHDL-2008)

Vendor-neutral VHDL-2008, written to be synthesizable, that decodes a quadrature encoder,
estimates **position, velocity and acceleration** at a fixed sample rate, and
runs a **cascaded position → velocity → acceleration PID** that drives a
PWM + DIR H-bridge. Self-checking GHDL testbenches verify each unit, and one
testbench closes the loop against a real-valued DC motor model.

Reference scenario: 12 V brushed DC motor, 1000 PPR encoder decoded ×4
(4000 counts/rev), 100 MHz clock, 10 kHz control rate, 20 kHz PWM.

> **Synthesized and implemented** with Vivado 2026.2 (free BASIC license) for an
> Artix-7 `xc7a35tcpg236-1` (Basys 3 chip), out of context, at 100 MHz: timing is
> met with +0.584 ns setup slack. See [Vivado synthesis and timing](#vivado-synthesis-and-timing).
>
> **Report material** (figures, a screenshot guide with captions and the numbers to
> quote): [docs/report/README.md](docs/report/README.md).

## Architecture

```
 A,B,Z ─► enc_input_filter ─► quad_decoder ─► pos (Z-referenced), pos_raw (free-running)
                                                  │
                     sample_tick (FS_HZ) ────────►│
                                                  ▼
                                          motion_estimator ─► pos (from pos), vel, acc (from pos_raw)
                                                  │ valid
 pos_ref, vel_ref, acc_ref, gains, mode ─► cascade_controller (one shared pid_core)
                                                  │ duty
                                               pwm_gen ─► PWM, DIR
```

| File | Unit |
|------|------|
| `rtl/servo_pkg.vhd` | `word_t`, saturating add/sub, `clamp`, Q16.16 multiply |
| `rtl/enc_input_filter.vhd` | 2-FF synchronizer + `FILT_CYCLES` glitch filter on A, B, Z |
| `rtl/quad_decoder.vhd` | ×4 decoder, invalid-transition flag (pulse + sticky); Z-referenced `pos` and free-running `pos_raw` |
| `rtl/sample_tick.vhd` | one-clock tick at `FS_HZ` |
| `rtl/motion_estimator.vhd` | velocity (16-sample window difference), low-passed acceleration; 3-stage pipeline |
| `rtl/pid_core.vhd` | pipelined sequential PID, one multiplier, derivative on measurement, anti-windup, optional modular error |
| `rtl/cascade_controller.vhd` | position → velocity → acceleration cascade with feed-forward |
| `rtl/pwm_gen.vhd` | center-aligned PWM + DIR, pulse centred on the counter top, duty latched at the period boundary |
| `rtl/servo_top.vhd` | top level that wires all of the above; checks `DUTY_MAX ≤ PWM_TOP − 2` |
| `tb/motor_model.vhd` | simulation-only DC motor + encoder with index pulse (`real`) |
| `tb/tb_*.vhd` | self-checking testbenches |
| `tb/demo_encoder.vhd`, `tb/demo_pwm.vhd` | short waveform demos for screenshots (not self-checking) |

## Units and fixed-point formats

All datapath words are `signed(31 downto 0)`. "sample" means one control period
(1 / `FS_HZ` = 100 µs by default).

| Quantity | Format | Unit | Example |
|----------|--------|------|---------|
| position (`pos_ref`, `dbg_pos`) | int32 | counts (4000 / rev) | 4000 = 1 rev |
| velocity (`vel_ref`, `dbg_vel`) | Q24.8 | counts / sample | 512 = 2 counts/sample = 5 rev/s |
| acceleration (`acc_ref`, `dbg_acc`) | Q16.16 | counts / sample² | 65536 = 1 count/sample² |
| duty (`dbg_duty`) | integer | PWM counts, full scale `PWM_TOP = CLK_HZ/(2·PWM_HZ)` | 2500 = 100 % at 100 MHz (`pwm_gen` limits the pulse to 2498) |
| gains (`kp_*`, `ki_*`, `kd_*`) | Q16.16 | output-unit per input-unit | 65536 = 1.0 |

A gain multiplies as `K·e = (K * e + 2^15) >> 16` (64-bit product, round half
up, saturate). Every add and subtract saturates, except in exactly these
places, which use modular (wrapping) 32-bit arithmetic:

- the decoder's two position counters (`pos`, `pos_raw`), which wrap at ±2³¹;
- the estimator's window difference `pos_raw[k] − pos_raw[k−N]`;
- the position loop's error `pos_ref − pos` and its derivative difference
  `pos − pos_prev`. `pid_core` has a `wrap` input for this; the cascade drives
  it `'1'` for the position loop only, so the velocity and acceleration loops
  saturate. A `pos_ref`/`pos` pair that straddles ±2³¹ therefore still gives
  the short-way error (for example `pos_ref = −2³¹ + 5`, `pos = 2³¹ − 5` gives
  `e = +10`).

Gains must be **non-negative**. The anti-windup rule (freeze the integrator
while the output is beyond its limit and the error pushes the same way)
assumes `ki ≥ 0` and `kp ≥ 0`.

### Converting to physical units

With `FS = FS_HZ` and `CPR = 4000`:

- velocity: `counts/s = (vel / 256) · FS`, `rev/s = counts/s / CPR`
- acceleration: `counts/s² = (acc / 65536) · FS²`, `rad/s² = counts/s² · 2π / CPR`
- duty: `V_motor ≈ VSUP · duty / PWM_TOP`

Example: `vel = 512` → 2 counts/sample · 10 000 = 20 000 counts/s = 5 rev/s.
`acc = 3277` → 0.05 counts/sample² · 10⁸ = 5·10⁶ counts/s² ≈ 7854 rad/s².

## Top-level generics (`servo_top`)

| Generic | Default | Meaning |
|---------|---------|---------|
| `CLK_HZ` | 100_000_000 | clock frequency |
| `FS_HZ` | 10_000 | control / estimation sample rate |
| `PWM_HZ` | 20_000 | PWM frequency (`PWM_TOP = CLK_HZ/(2·PWM_HZ)`) |
| `FILT_CYCLES` | 8 | encoder glitch filter length (clocks) |
| `VEL_AVG_LOG2` | 4 | velocity window `N = 2^VEL_AVG_LOG2` samples |
| `ACC_LPF_SHIFT` | 4 | acceleration IIR: `a += (a_raw − a) >> ACC_LPF_SHIFT` |
| `VEL_MAX` | 40·256 | velocity setpoint / position-loop limit (Q24.8) |
| `ACC_MAX` | 65536 | acceleration setpoint / velocity-loop limit (Q16.16) |
| `DUTY_MAX` | 2375 | duty limit (95 % of `PWM_TOP` at 100 MHz) |

**`DUTY_MAX` does not follow the clocks.** It must satisfy
`DUTY_MAX ≤ PWM_TOP − 2` (`PWM_TOP = CLK_HZ/(2·PWM_HZ)`), the largest pulse
`pwm_gen` produces; `servo_top` fails elaboration (assertion, severity
failure) otherwise. Whenever `CLK_HZ` or `PWM_HZ` change, set `DUTY_MAX` to
about 95 % of the new `PWM_TOP` (for example 1187 for `PWM_HZ` = 40 kHz at
100 MHz).

`sample_tick` requires `CLK_HZ ≥ FS_HZ` (failure otherwise) and warns when
`CLK_HZ` is not a multiple of `FS_HZ` (the real rate is then
`CLK_HZ / floor(CLK_HZ/FS_HZ)`).

Encoder edges must be at least `FILT_CYCLES + 3` clocks apart to pass the
filter; at 100 MHz that is 110 ns. The reference motor's no-load speed gives
about 6.6 µs between edges, so there is a wide margin. After reset the
filter seeds its outputs from the inputs (3 clocks) and the decoder ignores
its inputs for 8 clocks, so an encoder resting at any level causes no
startup count; the decoder window must stay longer than the filter seeding.

## Top-level ports (`servo_top`)

| Port | Dir | Type | Meaning |
|------|-----|------|---------|
| `clk`, `rst` | in | std_logic | one clock; synchronous active-high reset (every register is reset) |
| `enc_a`, `enc_b`, `enc_z` | in | std_logic | raw encoder inputs (synchronized and filtered inside) |
| `z_reset_en` | in | std_logic | `'1'`: a Z rising edge clears the position (`dbg_pos`, position loop); vel/acc are unaffected |
| `err_clr` | in | std_logic | clears the sticky `enc_error` |
| `mode` | in | std_logic_vector(1 downto 0) | see Modes |
| `pos_ref`, `vel_ref`, `acc_ref` | in | signed(31:0) | int32 counts, Q24.8, Q16.16 |
| `kp_*`, `ki_*`, `kd_*` (pos, vel, acc) | in | signed(31:0) | Q16.16 gains, non-negative |
| `pwm`, `dir` | out | std_logic | H-bridge drive; `dir = '1'` for positive duty |
| `enc_error` | out | std_logic | sticky invalid-transition flag |
| `dbg_pos`, `dbg_vel`, `dbg_acc`, `dbg_duty` | out | signed(31:0) | estimator outputs (updated together at `valid`) and the current duty |

Internally `quad_decoder` exposes `pos` and `pos_raw`, `motion_estimator`
takes `pos_in` and `pos_raw_in`, and `pid_core` has the `wrap` input.

## Encoder polarity, Z index and PWM/DIR

- **Count direction.** With `ab = A & B`, the sequence 00 → 01 → 11 → 10
  (B rises first, i.e. B leads A) counts up. **Positive duty (`dir = '1'`)
  must make the count increase.** If the position runs away on the first
  enable, the feedback sign is inverted: swap A and B (or the motor leads).
- **Z index.** `quad_decoder` keeps two counters. `pos` is Z-referenced: a Z
  rising edge clears it while `z_reset_en = '1'` (the clear wins over a count
  in the same clock). `pos_raw` runs free and is never affected by Z.
  `dbg_pos` and the position loop use `pos`; velocity and acceleration are
  differenced from `pos_raw`, so Z resets never disturb them. With
  `z_reset_en = '1'` in mode `11`, the position reference is in
  index-relative counts.
- **PWM/DIR.** `pwm_gen` is center-aligned with the pulse centred on the
  counter top (`pwm = '1'` while `cnt ≥ PWM_TOP − |duty|`). The period is
  exactly `2·PWM_TOP` clocks and the high time exactly `2·|duty|` clocks.
  `|duty|` and DIR are latched on the last clock of a period. `pwm_gen` limits
  `|duty|` to `PWM_TOP − 2` (a 99.92 % pulse at most), so the PWM is already
  low for one clock when DIR changes and stays low for at least two more: DIR
  never changes while the bridge is driven, even at full-scale duty.

## Latency

| Path | Latency | Test bound |
|------|---------|------------|
| `sample_tick` → estimator `valid` (pos, vel, acc updated together) | 3 clocks | ≤ 4 clocks (`tb_motion_estimator`) |
| `pid_core` start → `done` | 9 clocks after the start clock (the testbench counts 10) | ≤ 16 clocks (`tb_pid_core`) |
| `cascade_controller` start → `ctrl_valid`, mode 11 | 33 clocks after the start clock: 3 loops × 11 (the testbench counts 34) | ≤ 64 clocks (`tb_cascade_controller`) |
| `duty` → PWM | applied at the next PWM period boundary (≤ 50 µs) | `tb_pwm_gen` |

All of this is a few tens of clocks against a 10 000-clock sample period, so
it does not affect the loop dynamics.

## Modes

| `mode` | Active loops | Setpoints |
|--------|--------------|-----------|
| `00` | none | duty = 0; all loop state is cleared when a loop becomes active again |
| `01` | acceleration | `acc_sp = acc_ref` |
| `10` | velocity + acceleration | `vel_sp = vel_ref`, `acc_sp = PID_vel + acc_ref` |
| `11` | position + velocity + acceleration | `vel_sp = PID_pos + vel_ref`, `acc_sp = PID_vel + acc_ref` |

`duty = PID_acc(acc_sp, acc)` in every active mode. Each loop's output and
integrator are limited to that loop's limit (`VEL_MAX`, `ACC_MAX`, `DUTY_MAX`).
The derivative acts on the measurement, so reference steps cause no kick.
The position loop's error and derivative are modular (see above).

## Running the simulations

Requirements: [GHDL](https://github.com/ghdl/ghdl) (mcode or LLVM build) on
`PATH` or installed through WinGet, PowerShell, and optionally
[GTKWave](https://gtkwave.sourceforge.net/) for waveforms.

```powershell
.\sim\run_all.ps1                              # analyze everything, run every tb_*
.\sim\run_all.ps1 -Only tb_servo_closed_loop   # one testbench
.\sim\run_all.ps1 -Only tb_servo_closed_loop -Wave   # also dump sim\tb_servo_closed_loop.ghw
.\sim\run_all.ps1 -Only tb_servo_closed_loop -Generic LOG_FILE=sim/closed_loop.csv   # set generics
```

Each testbench prints `PASS <name>` or `FAIL <name>`; the script exits with 0
only when all of them pass. The library (`sim/work`) is rebuilt on every run.
`-Generic NAME=VALUE` (repeatable, comma-separated) overrides top-level
generics of the testbench named by `-Only`, which it requires; paths are
relative to the repository root.

Runtime on the development machine (GHDL mcode): the full suite takes about
110 s, almost all of it in `tb_servo_closed_loop` (1.0 s of simulated
time at 100 MHz). `-Wave` roughly doubles the closed-loop run time (it was
about 80 s for the earlier 0.55 s run).

`tb_servo_closed_loop` has a `LOG_FILE` generic. When it is set, the testbench
writes one CSV row per control sample: time, mode, references, `dbg_*` outputs
and the true shaft angle. `docs/report/make_figures.ps1` simulates with it and
plots the log into the report figures.

Its `*_PCT` generics (percent of the nominal value, default 100) change the
motor model and the acceleration loop's gains for sensitivity runs: `J_PCT`,
`B_PCT`, `KM_PCT` (K_t and K_e together), `R_PCT`, `VSUP_PCT`, `KPACC_PCT` and
`KIACC_PCT`. `.\sim\run_sensitivity.ps1` runs ten such cases in parallel (about
3 minutes) and writes their logs and notes to `sim/sens/`;
`docs/report/make_sensitivity.py` plots them.

### Viewing waveforms

```powershell
gtkwave sim\tb_servo_closed_loop.ghw
```

Useful signals: `dbg_pos`, `dbg_vel`, `dbg_acc`, `dbg_duty` (set the data
format to signed decimal, or use *Analog → Step* for a plot), `pwm`, `dir`,
`enc_a`, `enc_b`, `enc_error`, and inside `dut/ctrl` the `vel_sp_r` /
`acc_sp_r` setpoints. The closed-loop waveform is large (it was about 1.2 GB
for the earlier 0.55 s run and grows with simulated time, so expect about
2 GB now) because every clock is recorded; the unit testbench waveforms are
small.

## Vivado synthesis and timing

No board is needed: the design is synthesized, placed and routed **out of context**
(no pin assignment), because `servo_top` exposes 524 I/O bits (references,
gains, debug buses), far more than the 106 user I/O pins of the xc7a35t's CPG236
package. Only the clock is constrained
(`vivado/timing.xdc`, 10 ns).

```powershell
.\vivado\run_vivado.ps1                        # default part xc7a35tcpg236-1
.\vivado\run_vivado.ps1 -Part xc7a100tcsg324-1  # any other installed part
```

The wrapper copies `rtl/` and `vivado/` to `%TEMP%\servo_vivado` before running
`vivado/build.tcl`, because Vivado 2026.2 crashes (Windows error 0xC0000374) when
the project path contains non-ASCII characters such as the "ü" in "Masaüstü". Reports
are copied back to `vivado/build/` (git-ignored): utilization (flat and hierarchical),
timing summary, the five worst paths, power, DRC and methodology.

### Opening the design in the Vivado GUI

`vivado/create_project.ps1` builds a normal Vivado project, `vivado/proj/servo.xpr`
(git-ignored), that references `rtl/`, `tb/`, `vivado/timing.xdc` and the waveform
views in place, with no copies, then runs synthesis and implementation. Close Vivado
first; the script takes a few minutes:

```powershell
.\vivado\create_project.ps1            # add -NoRun to skip synthesis and implementation
```

Vivado cannot work in the "Masaüstü" path, so the script runs it through
`C:\FPGA`, an ASCII-only junction to this folder, and creates the junction if it is
missing. It runs `vivado/create_project.tcl`, which can also be run by hand from
`C:\FPGA` (see its header).

In Vivado use **File › Open Project** and pick `C:\FPGA\vivado\proj\servo.xpr`. Always
open it through `C:\FPGA`, never through the "Masaüstü" path. Synthesis runs out of
context. The project has three simulation sets for the Vivado simulator. Each one
opens a saved waveform view (`vivado/waves/*.wcfg`) and runs to the end:

| Set | Top | Shows |
|---|---|---|
| `sim_1` (active) | `tb_servo_closed_loop` | the self-checking closed-loop test, 1 s simulated (about 3 min) |
| `sim_encoder` | `demo_encoder` | encoder filter and ×4 decoder: counting, glitch, index, invalid transition |
| `sim_pwm` | `demo_pwm` | center-aligned PWM + DIR across duty changes and a reversal |

To run one, right-click it under **Simulation Sources** › **Make Active**, then
**Run Simulation › Run Behavioral Simulation**. The views are generated from
`vivado/waves/views.tcl`; `vivado/waves/make_wcfg.ps1` regenerates them after a change.
The closed-loop test passes in the Vivado simulator with exactly the same results as
in GHDL.

Results on `xc7a35tcpg236-1`, speed grade -1, after routing:

| Resource / metric | Used | Available | % |
|---|---:|---:|---:|
| Slice LUTs | 1813 | 20800 | 8.7 |
| Slice registers | 1532 | 41600 | 3.7 |
| DSP48E1 | 4 | 90 | 4.4 |
| Block RAM | 0 | 50 | 0 |
| Setup slack (WNS) | +0.584 ns | | timing met |
| Hold slack (WHS) | +0.026 ns | | timing met |
| On-chip power (estimate) | 0.091 W | | 0.022 W dynamic |

- **One multiplier:** the 4 DSP48E1 blocks form the single shared 32×32 multiplier in
  `pid_core`. Vivado folds the product register into the DSPs' internal `PREG`, which
  is why the log reports bits of `prod_r` as removed.
- **Clock model:** `vivado/timing.xdc` sets `HD.CLK_SRC` so the out-of-context run
  models a real global clock buffer (insertion delay and skew). Without it Vivado
  assumes an ideal clock and reports optimistic slack; the first run showed +0.150 ns
  that way, which became -0.812 ns once the clock was modelled.
- **Critical path:** `pid_core`, from the DSP product register to `ii_r` (the Q16.16
  round and saturate of the integral product), 18 logic levels (15 CARRY4), 9.001 ns.
  The former worst path, the final output clamp, was split into two pipeline states
  (`S_SUM3`, `S_SUM4`), adding one clock to `pid_core`.
- **Remaining warnings** are expected for an out-of-context build: missing
  `HD.PARTPIN_LOCS` on I/O ports (no pins are placed), DRC 23-814 (connectivity DRCs
  skipped) and Synth 8-3332 on `prod_r` (product bits 0-14 never affect the rounded
  result, and the rest are absorbed into the DSPs' internal registers).
- **DRC and methodology reports** show warnings only. DRC: 13 DSP pipelining
  advisories (DPIP-1, DPOP-1, DPOP-2). Timing is met without those extra registers,
  and each would add a clock to every multiply. Methodology: TIMING-18 (no
  input/output delays, as the ports are not pins out of context) and SYNTH-10 (the
  32×32 multiplier needs 4 DSP48E1, by design).
- The design is also not proven at other clock rates or on other parts; rerun the
  script with `-Part` to check.

## Unit testbenches

| Testbench | Covers |
|-----------|--------|
| `tb_servo_pkg` | saturating add/sub, `clamp`, Q16.16 multiply rounding and saturation |
| `tb_quad_decoder` | forward/reverse counting, glitch rejection, invalid transition (pulse + sticky + clear), Z reset enable, startup at any AB/Z level, `pos_raw` unaffected by Z (also with Z pulses during motion), maximum edge rate |
| `tb_motion_estimator` | constant velocity and acceleration, wrap across ±2³¹, reset, tick period; `z_step` (`pos_in` jumps while `pos_raw_in` keeps its slope: vel and acc unchanged, pos follows `pos_in`); `valid_timing` (valid ≤ 4 clocks after tick, outputs change only with valid) |
| `tb_pid_core` | P, I, D, feed-forward, saturation, anti-windup and unwind, product/derivative overflow, input sampling, busy start, latency ≤ 16; `wrap_e` / `wrap_d` (modular error and derivative with `wrap = '1'`) and `nowrap` |
| `tb_cascade_controller` | every mode, feed-forward limits, duty clamp, bank clearing on mode changes, derivative seeding, latency ≤ 64; `pos_wrap` (position mode across ±2³¹) and `vel_nowrap` (velocity loop still saturates) |
| `tb_pwm_gen` | high time = 2·\|duty\|, DIR sign, clamping to `PWM_TOP − 2`, duty latched at the period boundary, exact 5000-clock period; `dir_safe` (across +100 → −100, ±2499 and full-scale reversals, DIR changes only while PWM is low) |

## Closed-loop test (`tb_servo_closed_loop`)

`servo_top` (all default generics, 100 MHz) drives `motor_model`:
`V = ±12 V · average(pwm)` over each 1 µs step, R = 2 Ω, L = 1 mH,
Kt = Ke = 0.05, J = 1e-5 kg·m², b = 1e-5 N·m·s/rad, CPR = 4000. The model
emits one quadrature edge per 2π/4000 of rotation, on 1 µs step boundaries,
so edges are always a whole number of microseconds apart, and an index pulse
`enc_z` during the one quadrature state per revolution where the count is a
multiple of 4000. It fails the run if
two boundaries fall in one step. It also exposes ground truth for the
testbench: `true_cnt` (the edge count it has emitted), `theta_cnt` (the
continuous shaft angle in counts) and `min_gap` (the smallest edge spacing
seen).

The cases run in this order in one simulation (about 1.0 s simulated):

| Case | Stimulus | Pass criterion | Result |
|------|----------|----------------|--------|
| `pos_step` | mode 11, `pos_ref` = 4000 from rest | enters \|pos − 4000\| ≤ 4 within 1.0 s and stays 100 ms; overshoot ≤ 10 % | settles at 100.7 ms, overshoot 19 counts (0.47 %) |
| `vel_ramp` | mode 00 for 10 ms, then mode 10 with `vel_ref` = a·t and `acc_ref` = a = 512 (1/128 count/sample², 195 rev/s²) for 160 samples, 0 → 320 (3.1 rev/s) | after a 60-sample settling window: −44 ≤ vel − vel_ref ≤ +16 at every sample; \|mean acc − a\| ≤ 128; \|acc − a\| ≤ 400 at every sample | vel − vel_ref from −36 to −6 (mean −20); mean acc 467; worst \|acc − a\| 330 |
| `vel_track` | mode 00 for 50 ms, then mode 10, `vel_ref` = 512 | \|vel − 512\| ≤ 26 at every sample from 200 ms to 300 ms | worst error 16 (3.1 %), which is one velocity quantization step: 16 raw Q24.8 LSB = 1/16 count/sample |
| `z_track` | continues `vel_track` with `z_reset_en` = `'1'` for 420 ms (≥ 2 index pulses at 5 rev/s) | \|vel − 512\| ≤ 26 at every sample; \|duty\| < `DUTY_MAX`; \|acc\| ≤ 1024; `dbg_pos` restarts at the index at least twice | 2 index resets; worst velocity error 16; max \|duty\| 400; max \|acc\| 340 |
| `no_error` | — | `enc_error` stays `'0'` | never set |
| ground truth | — | \|dbg_pos − true_cnt\| ≤ 1 at every `dbg_pos` update (modulo 4000 once Z resets are enabled); after `pos_step` the true shaft angle is within ±5 counts of 4000; `min_gap` ≥ `FILT_CYCLES + 3` clocks | worst \|dbg_pos − true_cnt\| = 1 (sample tick between an edge and its decode); final angle 4002.22 counts; minimum edge gap 7 µs |

How the new bands were chosen:

- **`vel_ramp`, velocity.** The velocity loop is P-only, so during a ramp the
  acceleration integrator has to keep raising the duty against the rising
  back-EMF: Ke·a ≈ 61 V/s, which is 1.28 duty counts per sample. That needs a
  steady acceleration error of 1.28 / Ki_acc = 128 Q16.16, which in turn needs
  a velocity following error of 128 / Kp_vel ≈ 26 Q24.8. The lag band is
  26 + one velocity quantum (16) + one `vel_ref` step (2) = 44. The lead band
  is one quantum. The error is still building towards 26 inside the window
  (−6 early, −36 worst). Without the `acc_ref` feed-forward the same
  derivation predicts (512 + 128) / 5 = 128. A test run with the feed-forward
  removed lagged by exactly 128 and failed the case.
- **`vel_ramp`, acceleration.** The estimator's velocity changes in quanta of
  1/16 count/sample (4096 in Q16.16). At a = 512 that is one quantum step
  about every 8 samples, which the 1/16 IIR turns into a ripple of about ±125.
  One stray quantum adds 256, so the per-sample band is 400. The mean over the
  100-sample window can be off by two quanta at the window ends
  (2 · 4096 / 100 ≈ 82). The following error is also still growing, which
  costs about 10 % (≈ 50). The mean band is therefore 128 (25 %). Acceleration
  ≈ 0, or a doubled feed-forward, both fail.
- **`z_track`.** It uses the same velocity band as `vel_track`. One quantum
  step moves the filtered acceleration by 256; steady tracking shows one to
  two steps stacked (340 measured), so the bound is 1024. A Z reset leaking
  into the estimator (the bug this case guards against) gave a velocity error
  of 192 000, |acc| ≈ 3·10⁶, and the duty pinned at `DUTY_MAX`.

The ground-truth checks do not depend on the decoder. In a fault-injection
run made before the final fixes, one edge in every 100 was dropped on
purpose. The `pos_step` settling and overshoot checks still passed, because
the loop regulates whatever count it is given, but the ground-truth checks
failed.

## Tuning procedure (inner → outer)

Tune with the outer loops disabled, then close one loop at a time. All gains
are entered as real factors in the testbench (`q16(x)` converts them).

1. **Acceleration loop** (mode `01`, step `acc_ref`). The duty → acceleration
   plant is a differentiator below the mechanical corner (τm = J·R/(Kt·Ke+R·b)
   ≈ 7.9 ms): with P only, back-EMF drives acceleration back to zero, so the loop
   needs integral action to hold a duty. Start with `kp_acc` so that the
   high-frequency loop gain (≈ 5 acc-LSB per duty count at 100 MHz) is well
   below 1, then raise `ki_acc` until the acceleration tracks the reference
   without large ripple. The acceleration estimate has roughly 2.5 ms of delay
   (16-sample window plus IIR), which limits how far `ki_acc` can go. In the
   author's tuning runs, 0.02 tracked the reference more closely in isolation.
   With all loops closed, though, it oscillated for some inertia variations, so
   0.01 was kept.
2. **Velocity loop** (mode `10`, step `vel_ref`). Raise `kp_vel` until the
   velocity reaches the reference quickly and stays within one or two velocity
   quantization steps (16 raw Q24.8 LSB each). No `ki_vel` is needed: the acceleration integrator already removes the
   steady-state velocity error, and an extra integrator made the response
   overshoot and ring.
3. **Position loop** (mode `11`, step `pos_ref`). Raise `kp_pos` until the step
   is fast with small overshoot. No `ki_pos` is needed (the motor has no
   friction or load torque, and the integrators of the inner loops hold the
   final duty at zero); a position integrator also winds up during long moves
   because the position loop output only saturates at `VEL_MAX`, which is above
   the motor's top speed.

Found gains (defaults for all generics, 100 MHz, `DUTY_MAX` = 2375). They
were tuned before the datapath was pipelined. The extra latency is tens of
clocks per 10 000-clock sample. It left the `pos_step` and `vel_track`
results unchanged (settling 100.7 ms, overshoot 19 counts, worst velocity
error 16); only the final shaft angle moved, from 4001.66 to 4002.22 counts.
No retune was needed:

| Loop | Kp | Ki | Kd |
|------|----|----|----|
| position | 1.5 (98304) | 0 | 0 |
| velocity | 5.0 (327680) | 0 | 0 |
| acceleration | 0.2 (13107) | 0.01 (655) | 0 |

In the author's tuning runs (a simplified off-line model that is not part of
this repository), these gains also met the criteria with the rotor inertia
changed by −20 % and +30 %, and with 3× viscous friction. Only the nominal
motor is verified here. Duty-dependent gains scale with
`PWM_TOP`: if `CLK_HZ` or `PWM_HZ` change, scale `kp_acc` and `ki_acc` by
`PWM_TOP / 2500`.
