# Quadrature Encoder + Cascaded PID Servo (VHDL-2008)

Vendor-neutral, synthesizable VHDL-2008 that decodes a quadrature encoder,
estimates **position, velocity and acceleration** at a fixed sample rate, and
runs a **cascaded position → velocity → acceleration PID** that drives a
PWM + DIR H-bridge. Self-checking GHDL testbenches verify each unit, and one
testbench closes the loop against a real-valued DC motor model.

Reference scenario: 12 V brushed DC motor, 1000 PPR encoder decoded ×4
(4000 counts/rev), 100 MHz clock, 10 kHz control rate, 20 kHz PWM.

## Architecture

```
 A,B,Z ─► enc_input_filter ─► quad_decoder ─► position counter (int32)
                                                  │
                     sample_tick (FS_HZ) ────────►│
                                                  ▼
                                          motion_estimator ─► pos, vel, acc
                                                  │ valid
 pos_ref, vel_ref, acc_ref, gains, mode ─► cascade_controller (one shared pid_core)
                                                  │ duty
                                               pwm_gen ─► PWM, DIR
```

| File | Unit |
|------|------|
| `rtl/servo_pkg.vhd` | `word_t`, saturating add/sub, `clamp`, Q16.16 multiply |
| `rtl/enc_input_filter.vhd` | 2-FF synchronizer + `FILT_CYCLES` glitch filter on A, B, Z |
| `rtl/quad_decoder.vhd` | ×4 decoder, invalid-transition flag (pulse + sticky), Z reset |
| `rtl/sample_tick.vhd` | one-clock tick at `FS_HZ` |
| `rtl/motion_estimator.vhd` | velocity (16-sample window difference), low-passed acceleration |
| `rtl/pid_core.vhd` | sequential PID, one multiplier, derivative on measurement, anti-windup |
| `rtl/cascade_controller.vhd` | position → velocity → acceleration cascade with feed-forward |
| `rtl/pwm_gen.vhd` | center-aligned PWM + DIR, duty latched at the period boundary |
| `rtl/servo_top.vhd` | top level that wires all of the above |
| `tb/motor_model.vhd` | simulation-only DC motor + encoder (`real`) |
| `tb/tb_*.vhd` | self-checking testbenches |

## Units and fixed-point formats

All datapath words are `signed(31 downto 0)`. "sample" means one control period
(1 / `FS_HZ` = 100 µs by default).

| Quantity | Format | Unit | Example |
|----------|--------|------|---------|
| position (`pos_ref`, `dbg_pos`) | int32 | counts (4000 / rev) | 4000 = 1 rev |
| velocity (`vel_ref`, `dbg_vel`) | Q24.8 | counts / sample | 512 = 2 counts/sample = 5 rev/s |
| acceleration (`acc_ref`, `dbg_acc`) | Q16.16 | counts / sample² | 65536 = 1 count/sample² |
| duty (`dbg_duty`) | integer | PWM counts, full scale `PWM_TOP = CLK_HZ/(2·PWM_HZ)` | 2500 = 100 % at 100 MHz |
| gains (`kp_*`, `ki_*`, `kd_*`) | Q16.16 | output-unit per input-unit | 65536 = 1.0 |

A gain multiplies as `K·e = (K * e + 2^15) >> 16` (64-bit product, round half
up, saturate). Every add saturates; only the position counter wraps (and
position differences are taken modulo 2³²).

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

Encoder edges must be at least `FILT_CYCLES + 3` clocks apart to pass the
filter; at 100 MHz that is 110 ns. The reference motor's no-load speed gives
about 6.6 µs between edges, so there is a wide margin.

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

## Running the simulations

Requirements: [GHDL](https://github.com/ghdl/ghdl) (mcode or LLVM build) on
`PATH` or installed through WinGet, PowerShell, and optionally
[GTKWave](https://gtkwave.sourceforge.net/) for waveforms.

```powershell
.\sim\run_all.ps1                              # analyze everything, run every tb_*
.\sim\run_all.ps1 -Only tb_servo_closed_loop   # one testbench
.\sim\run_all.ps1 -Only tb_servo_closed_loop -Wave   # also dump sim\tb_servo_closed_loop.ghw
```

Each testbench prints `PASS <name>` or `FAIL <name>`; the script exits with 0
only when all of them pass. The library (`sim/work`) is rebuilt on every run.

Runtime on the development machine (GHDL mcode): the full suite takes about
46 s, almost all of it in `tb_servo_closed_loop` (0.55 s of simulated time at
100 MHz). With `-Wave` the closed-loop run takes about 80 s.

### Viewing waveforms

```powershell
gtkwave sim\tb_servo_closed_loop.ghw
```

Useful signals: `dbg_pos`, `dbg_vel`, `dbg_acc`, `dbg_duty` (set the data
format to signed decimal, or use *Analog → Step* for a plot), `pwm`, `dir`,
`enc_a`, `enc_b`, `enc_error`, and inside `dut/ctrl` the `vel_sp_r` /
`acc_sp_r` setpoints. The closed-loop waveform is large (about 1.2 GB) because
every clock is recorded; the unit testbench waveforms are small.

## Closed-loop test (`tb_servo_closed_loop`)

`servo_top` (all default generics, 100 MHz) drives `motor_model`:
`V = ±12 V · average(pwm)` over each 1 µs step, R = 2 Ω, L = 1 mH,
Kt = Ke = 0.05, J = 1e-5 kg·m², b = 1e-5 N·m·s/rad, CPR = 4000. The model
emits one quadrature edge per 2π/4000 of rotation, on 1 µs step boundaries,
so edges are always a whole number of microseconds apart. It fails the run if
two boundaries fall in one step. It also exposes ground truth for the
testbench: `true_cnt` (the edge count it has emitted), `theta_cnt` (the
continuous shaft angle in counts) and `min_gap` (the smallest edge spacing
seen).

| Case | Stimulus | Pass criterion | Result |
|------|----------|----------------|--------|
| `pos_step` | mode 11, `pos_ref` = 4000 from rest | enters \|pos − 4000\| ≤ 4 within 1.0 s and stays 100 ms; overshoot ≤ 10 % | settles at 100.7 ms, overshoot 19 counts (0.47 %) |
| `vel_track` | mode 00 for 50 ms, then mode 10, `vel_ref` = 512 | \|vel − 512\| ≤ 26 at every sample from 200 ms to 300 ms | worst error 16 (3.1 %), which is one velocity quantization step: 16 raw Q24.8 LSB = 1/16 count/sample |
| `no_error` | — | `enc_error` stays `'0'` | never set |
| ground truth | — | \|dbg_pos − true_cnt\| ≤ 1 at every `dbg_pos` update; after `pos_step` the true shaft angle is within ±5 counts of 4000; `min_gap` ≥ `FILT_CYCLES + 3` clocks | worst \|dbg_pos − true_cnt\| = 1 (sample tick between an edge and its decode); final angle 4001.66 counts; minimum edge gap 7 µs |

The ground-truth checks do not depend on the decoder. When an edge was
dropped on purpose (every 100th edge), the position and velocity checks still
passed, but the ground-truth checks failed.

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

Found gains (defaults for all generics, 100 MHz, `DUTY_MAX` = 2375):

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
