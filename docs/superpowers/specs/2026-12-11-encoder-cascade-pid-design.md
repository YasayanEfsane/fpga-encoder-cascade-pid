# Quadrature Encoder + Cascaded PID Controller (VHDL) — Design

Date: 2026-12-11
Status: Draft, awaiting approval

## 1. Intent

The assignment: take quadrature encoder inputs, compute **position, velocity and
acceleration**, and perform **PID control of position, velocity and acceleration**
against reference values, all in VHDL.

The assignment does not say what is being controlled, so we chose a scenario:

- A 12 V brushed DC motor driven by an H-bridge with **PWM + DIR** inputs.
- A 1000 PPR incremental encoder on the motor shaft (A, B, optional Z), decoded
  ×4, which gives **4000 counts/rev**.
- A 100 MHz FPGA clock (fits Basys 3 / Arty A7), but the code stays vendor-neutral.

Success means: synthesizable, vendor-neutral VHDL-2008 that closes all three loops
at the same time, plus self-checking testbenches. One of them runs the controller
in closed loop against a simulated motor and shows that position, velocity and
acceleration track their references.

## 2. Goals / Non-goals / Anti-goals

**Goals**
- Robust ×4 quadrature decoding with input synchronization and glitch filtering.
- Position, filtered velocity and filtered acceleration estimates at a fixed sample rate.
- A cascaded position → velocity → acceleration PID with feed-forward of the
  velocity and acceleration references.
- A mode input to run the full cascade, the inner loops only, or disabled.
- Runtime-adjustable gains, anti-windup, and output saturation.
- Signed PWM output (duty + direction).
- Simulation testbenches with pass/fail assertions.

**Non-goals**
- Board-specific pin constraints (an example XDC may be added later).
- A bus or register interface (UART/AXI). Gains and references are plain ports.
- Trajectory generation (S-curves), auto-tuning, or current control.

**Anti-goals** (would count as failure even if it "works")
- Floating point or vendor IP in the synthesizable code.
- Loops that are only verified open-loop. Closed-loop behaviour must be shown in simulation.
- Integrator windup or overflow wrap-around (the sign flips and the motor runs away).

## 3. Constraints

- VHDL-2008, `ieee.numeric_std` only, synchronous design, one clock domain,
  synchronous active-high reset.
- Simulator: **GHDL** (free) + GTKWave for waveforms. Neither is installed yet.
- Clock `CLK_HZ` = 100 MHz (generic). Control sample rate `FS_HZ` = 10 kHz (generic).
- PWM frequency 20 kHz (generic). At 100 MHz, center-aligned, the duty range is 0..2500 (`PWM_TOP = CLK_HZ/(2·PWM_HZ)`).

## 4. Approaches considered

1. **Cascaded loops (chosen).** The position PID outputs a velocity setpoint, the
   velocity PID outputs an acceleration setpoint, and the acceleration PID outputs
   PWM duty. The external velocity and acceleration references are added as
   feed-forward. All three quantities are controlled at once, and this matches
   industrial servo structure. Tuning is harder: inner loops must be tuned first.
2. **Mode-selected single loop.** Only one PID is active at a time. Simpler, but the
   three quantities are never controlled together, which is a weak match for the
   assignment.
3. **Single PID on a weighted error sum.** Rejected: poor saturation behaviour and
   hard to tune.

The user approved approach 1. A mode input keeps the option of running inner loops alone.

## 5. Architecture

```
 A,B,Z ─► enc_input_filter ─► quad_decoder ─► position (int32)
                                                  │
                     sample_tick (10 kHz) ───────►│
                                                  ▼
                                          motion_estimator ─► pos, vel, acc
                                                  │
 pos_ref, vel_ref, acc_ref, gains, mode ─► cascade_controller (1 shared multiplier,
                                                  │             sequential FSM)
                                                  ▼
                                               duty (signed)
                                                  │
                                              pwm_gen ─► PWM, DIR
```

### 5.1 `enc_input_filter`
- A two-flip-flop synchronizer per input.
- A digital glitch filter: the output changes only after the input has been stable
  for `FILT_CYCLES` clocks (generic, default 8 = 80 ns).

### 5.2 `quad_decoder`
- ×4 decoding using a state-transition table on the previous and current {A,B}.
- A signed 32-bit position counter.
- An invalid transition (both bits change at once) increments nothing and pulses
  `enc_error`. A sticky error flag is exposed.
- Optional Z index: if `z_reset_en` = '1', the position resets to 0 on the rising edge of Z.

### 5.3 `sample_tick`
- Divides `CLK_HZ` down to a one-clock pulse at `FS_HZ`.

### 5.4 `motion_estimator` (runs on every tick)
- **Position** `p[k]`: latched counter value (int32, counts).
- **Velocity**: `v_raw = p[k] − p[k−N]` with `N = 2^VEL_AVG_LOG2` (default 16).
  This is a moving-window difference, which equals averaging N single-sample deltas.
  Output is in Q24.8, counts/sample: `v = (v_raw << 8) >> VEL_AVG_LOG2`.
- **Acceleration**: `a_raw = v[k] − v[k−1]`, then a first-order IIR low-pass filter
  `a += (a_raw − a) >> ACC_LPF_SHIFT` (default shift 4). Output is in Q16.16,
  counts/sample².
- Physical conversion is documented and done only in the testbench:
  vel [counts/s] = v · FS, acc [counts/s²] = a · FS².

### 5.5 `pid_core` (behaviour; implemented as steps of the shared FSM)
Per loop, for setpoint `r`, measurement `y`:

- `e = r − y`
- `I = clamp(I + Ki·e, ±I_MAX)` (anti-windup by clamping, plus freezing the integrator
  while the output is saturated in the direction of the error)
- `D = −Kd·(y − y_prev)` (derivative on measurement, so step references cause no kick)
- `u = clamp(Kp·e + I + D + ff, ±U_MAX)`

Each loop works on raw 32-bit words. The error `e` is in the measurement's format
(position int32, velocity Q24.8, acceleration Q16.16), and the output `u` is in the
format of the next loop's setpoint (velocity Q24.8 → acceleration Q16.16 → duty in
PWM counts). The gains absorb the unit change: `K·e` means `(K * e) >> 16`.
Gains are signed 32-bit Q16.16 ports. Products use a 64-bit intermediate and are then
rounded and saturated back to 32 bits. All adds saturate and never wrap.

### 5.6 `cascade_controller`
- One 32×32 multiplier is time-shared by a sequential FSM. The budget is about
  10 000 clocks per sample; the FSM needs fewer than 50.
- Order on each tick: position loop → velocity loop → acceleration loop.
- Cascade:
  - `vel_sp = clamp(PID_pos(pos_ref, pos) + vel_ref, ±VEL_MAX)`
  - `acc_sp = clamp(PID_vel(vel_sp, vel) + acc_ref, ±ACC_MAX)`
  - `duty   = clamp(PID_acc(acc_sp, acc), ±DUTY_MAX)`
- `mode` (2 bits):
  - `00` disabled: duty = 0, integrators and derivative history cleared.
  - `01` acceleration only: `acc_sp = acc_ref`.
  - `10` velocity: `vel_sp = vel_ref`, velocity and acceleration loops active.
  - `11` position: full cascade.
- On a mode change, the integrators of loops that become active are cleared
  (bumpless enough for this scope).
- `ctrl_valid` pulses when a new duty value is ready.

### 5.7 `pwm_gen`
- Center-aligned up/down counter at `PWM_HZ`.
- Duty magnitude goes to `pwm`, sign goes to `dir`.
- Duty is updated only at a period boundary, which avoids glitches.
- `DUTY_MAX` defaults to 95 % of the period.

### 5.8 Top level `servo_top`
- Generics: `CLK_HZ`, `FS_HZ`, `PWM_HZ`, `FILT_CYCLES`, `VEL_AVG_LOG2`,
  `ACC_LPF_SHIFT`, and the limits.
- Inputs: `clk`, `rst`, `enc_a`, `enc_b`, `enc_z`, `z_reset_en`, `mode[1:0]`,
  `pos_ref` (int32), `vel_ref` (Q24.8), `acc_ref` (Q16.16), and nine gains (Q16.16).
- Outputs: `pwm`, `dir`, `enc_error`, plus debug outputs `pos`, `vel`, `acc`, `duty`.

## 6. Verification (GHDL)

Each testbench is self-checking with `assert … severity failure`, and a script runs
all of them.

1. `tb_quad_decoder`: forward and reverse sequences, glitches shorter than the filter
   window, an invalid transition sets the error flag, and the Z reset works.
2. `tb_motion_estimator`: a constant-speed encoder gives the expected velocity and
   acceleration ≈ 0; a constant acceleration gives the expected acceleration
   within tolerance.
3. `tb_pid_core`: P, I and D responses against hand-computed values, saturation,
   and anti-windup behaviour.
4. `tb_pwm_gen`: duty-to-high-time accuracy and the direction sign.
5. `tb_servo_closed_loop`: a VHDL `real` DC-motor model (J, b, Kt, R) that generates
   encoder edges. The test checks that a position step settles within tolerance and
   that velocity mode tracks a ramp. The waveform is dumped for GTKWave.

## 7. Project layout

```
rtl/        enc_input_filter.vhd, quad_decoder.vhd, sample_tick.vhd,
            motion_estimator.vhd, cascade_controller.vhd, pwm_gen.vhd,
            servo_pkg.vhd (fixed-point helpers), servo_top.vhd
tb/         one tb_*.vhd per item in §6, plus motor_model.vhd
sim/        run_all.ps1 (GHDL analyze/elaborate/run)
docs/       this spec, plus a later README with the tuning guide
```

## 8. Calls made by the designer (please check)

- The scenario (DC motor, 1000 PPR, 100 MHz, 10 kHz loop, 20 kHz PWM).
- Native units (counts, counts/sample, counts/sample²) instead of physical units inside the RTL.
- Derivative on measurement, and clamping anti-windup.
- One shared multiplier with a sequential FSM, instead of three parallel PIDs.
- Gains and references as top-level ports, with no register interface.
- GHDL as the simulator.

## 9. Left to the builder

- Exact Q-format rounding (round half up) and the saturation helper implementation.
- Default gain values for the closed-loop testbench, found by tuning the motor model.
- Internal FSM state encoding.
