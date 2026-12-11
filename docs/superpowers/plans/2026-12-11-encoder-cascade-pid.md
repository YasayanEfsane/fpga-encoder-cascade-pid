# Quadrature Encoder + Cascaded PID Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build synthesizable VHDL-2008 that decodes a quadrature encoder, estimates
position, velocity and acceleration, and runs a cascaded position → velocity →
acceleration PID that drives a PWM + DIR output. Verify it with self-checking GHDL
testbenches, including a closed loop against a simulated DC motor.

**Architecture:** A one-clock-domain pipeline:
`enc_input_filter` → `quad_decoder` → `motion_estimator` (on a 10 kHz `sample_tick`)
→ `cascade_controller` → `pwm_gen`. The controller time-multiplexes a single
sequential `pid_core` (one multiplier) over three per-loop state banks. Fixed-point
helpers live in `servo_pkg`.

**Tech Stack:** VHDL-2008, `ieee.numeric_std`, GHDL (simulation), GTKWave (waveforms),
PowerShell run script, git.

**Spec:** `docs/superpowers/specs/2026-12-11-encoder-cascade-pid-design.md`

## Global Constraints

- VHDL-2008, `ieee.std_logic_1164` + `ieee.numeric_std` only. No vendor IP and no
  `real` in `rtl/`. `real` is allowed in `tb/` only.
- One clock `clk`, synchronous active-high reset `rst`. All registers are reset.
- Defaults: `CLK_HZ` = 100_000_000, `FS_HZ` = 10_000, `PWM_HZ` = 20_000,
  `FILT_CYCLES` = 8, `VEL_AVG_LOG2` = 4, `ACC_LPF_SHIFT` = 4.
- Every datapath word is `signed(31 downto 0)`. Formats: position int32 (counts),
  velocity Q24.8 (counts/sample), acceleration Q16.16 (counts/sample²), gains Q16.16,
  duty in PWM counts.
- Arithmetic saturates and never wraps. The **only** exception is the position
  counter, which wraps modulo 2³²; differences of position are taken modulo 2³².
- Multiply: 64-bit product, round half up, arithmetic shift right 16, saturate to 32 bits.
- Library: all units are compiled into `work`. Package name `servo_pkg`.
- **Spec clarification:** PWM is center-aligned, so the duty range is
  `0 .. PWM_TOP` with `PWM_TOP = CLK_HZ / (2*PWM_HZ)` = 2500, not 5000.
  `DUTY_MAX` default = 2375 (95 %).
- **Spec clarification:** each loop's integrator limit equals that loop's output
  limit (VEL_MAX, ACC_MAX, DUTY_MAX). Anti-windup is conditional integration:
  if the new output would saturate in the direction of `e`, the old integrator is kept.

## Review Focus

1. **Position counter wrap at ±2³¹:** velocity must stay correct while the counter
   wraps. → test in Task 2 (`wrap` case).
2. **Gain or error overflow:** large gains × large error must saturate to ±limit,
   never flip sign. → test in Tasks 0 and 3 (`overflow` case).
3. **Mode switch while moving:** switching to a new mode must not output a stale
   integrator value. → test in Task 4 (`mode_switch` case).
4. **Encoder at maximum edge rate:** edges spaced exactly `FILT_CYCLES + 3` clocks
   apart must all count. → test in Task 1 (`max_rate` case).
5. **Duty beyond PWM_TOP or negative extreme:** clamps to 100 % high, and DIR follows
   the sign. → test in Task 5 (`clamp` case).

## File Structure

```
rtl/servo_pkg.vhd            fixed-point helpers (sat, clamp, mul_q16)
rtl/enc_input_filter.vhd     sync + glitch filter for A, B, Z
rtl/quad_decoder.vhd         x4 decode, int32 position, error flags, Z reset
rtl/sample_tick.vhd          FS_HZ tick
rtl/motion_estimator.vhd     pos/vel/acc estimation
rtl/pid_core.vhd             one sequential PID update, state passed in/out
rtl/cascade_controller.vhd   3 loops on one pid_core, modes, cascade
rtl/pwm_gen.vhd              center-aligned PWM + DIR
rtl/servo_top.vhd            top level
tb/tb_util_pkg.vhd           testbench helpers (encoder edge procedure)
tb/tb_*.vhd                  one per unit (names below)
tb/motor_model.vhd           real-valued DC motor + encoder generator
sim/run_all.ps1              compile and run all testbenches with GHDL
README.md                    build/run instructions + tuning guide
```

---

### Task 0: Tooling, repo, and `servo_pkg`

**Files:**
- Create: `.gitignore`, `sim/run_all.ps1`, `rtl/servo_pkg.vhd`, `tb/tb_servo_pkg.vhd`

**Interfaces:**
- Produces (`servo_pkg`):
  - `subtype word_t is signed(31 downto 0);`
  - `function sat32(x : signed) return word_t;` saturates any width to 32 bits
  - `function sat_add(a, b : word_t) return word_t;`
  - `function sat_sub(a, b : word_t) return word_t;`
  - `function clamp(x : word_t; lim : natural) return word_t;` limits to ±lim
  - `function mul_q16(a, b : word_t) return word_t;` → sat32((a*b + 2**15) >> 16)
  - `constant WORD_MAX : word_t; constant WORD_MIN : word_t;`
- Produces (`sim/run_all.ps1`): `.\sim\run_all.ps1 [-Only tb_name] [-Wave]`.
  It analyzes `rtl/*.vhd` then `tb/*.vhd` (package files first) with
  `ghdl -a --std=08 --workdir=sim/work`, elaborates and runs each `tb_*` entity
  with `--assert-level=error`, prints `PASS <tb>` or `FAIL <tb>`, and exits non-zero
  on any failure. `-Wave` writes `sim/<tb>.ghw`.

- [ ] **Step 1:** `git init`. Add a `.gitignore` covering `sim/work/`, `*.ghw`, `*.cf`, `*.o`.
- [ ] **Step 2:** Install GHDL. **Ask the user first.** Suggested commands:
  `winget install ghdl.ghdl` (or the MSYS2 package `mingw-w64-ucrt-x86_64-ghdl`),
  and `winget install gtkwave` or the MSYS2 equivalent.
  Verify: `ghdl --version` prints a version.
- [ ] **Step 3:** Write `sim/run_all.ps1` per the Interfaces block.
- [ ] **Step 4:** Write the failing test `tb/tb_servo_pkg.vhd` with these assertions:
  - `sat_add(WORD_MAX, to_signed(1,32)) = WORD_MAX`, `sat_sub(WORD_MIN, to_signed(1,32)) = WORD_MIN`
  - `mul_q16(to_signed(3*65536,32), to_signed(2*65536,32)) = 6*65536`
  - `mul_q16(to_signed(1,32), to_signed(32768,32)) = 1` (round half up of 0.5)
  - `mul_q16(to_signed(-1,32), to_signed(32768,32)) = 0` (−0.5 rounds up to 0)
  - `mul_q16(WORD_MAX, WORD_MAX) = WORD_MAX`, `mul_q16(WORD_MIN, WORD_MAX) = WORD_MIN` (overflow)
  - `clamp(to_signed(5000,32), 2375) = 2375`, `clamp(to_signed(-5000,32), 2375) = -2375`
- [ ] **Step 5:** Run `.\sim\run_all.ps1 -Only tb_servo_pkg`. Expected: analysis
  FAIL (`servo_pkg` not found).
- [ ] **Step 6:** Implement `rtl/servo_pkg.vhd` per the Interfaces block.
- [ ] **Step 7:** Run again. Expected: `PASS tb_servo_pkg`.
- [ ] **Step 8:** Commit `feat: add fixed-point package and GHDL runner`.

### Task 1: Encoder input filter and quadrature decoder

**Files:**
- Create: `rtl/enc_input_filter.vhd`, `rtl/quad_decoder.vhd`, `tb/tb_util_pkg.vhd`, `tb/tb_quad_decoder.vhd`

**Interfaces:**
- Produces:
  - `entity enc_input_filter generic (FILT_CYCLES : positive := 8); port (clk, rst, a_in, b_in, z_in : in std_logic; a_out, b_out, z_out : out std_logic);`
    Uses a 2-FF synchronizer, then a per-signal counter. The output takes the new
    level after `FILT_CYCLES` consecutive stable clocks. Reset outputs are '0'.
  - `entity quad_decoder port (clk, rst, a, b, z, z_reset_en, err_clr : in std_logic; pos : out signed(31 downto 0); err_pulse, err_sticky : out std_logic);`
    Uses the {prev_ab, ab} transition table. A→B leading is +1 (00→01→11→10 is
    counting up). A double-bit change pulses `err_pulse`, sets `err_sticky`, and
    leaves `pos` unchanged. `err_clr` clears the sticky flag. The counter wraps
    modulo 2³². When `z_reset_en='1'`, `pos` goes to 0 on a rising edge of `z`.
  - `tb_util_pkg`: `procedure enc_step(signal a, b : out std_logic; dir : integer; n : natural; gap : time)`.
    It emits `n` quadrature edges (dir = +1 or −1) spaced `gap` apart, keeping state
    in a shared variable.

- [ ] **Step 1:** Write the failing test `tb/tb_quad_decoder.vhd`. It instantiates the
  filter feeding the decoder at a 10 ns clock. Cases, each asserted:
  - `fwd`: 400 forward edges → `pos = 400`
  - `rev`: then 1000 reverse edges → `pos = -600`
  - `glitch`: a 30 ns pulse on A (< 80 ns) → `pos` unchanged and `err_sticky = '0'`
  - `invalid`: force A and B to toggle on the same clock (drive the decoder inputs
    directly in a second decoder instance) → `err_sticky = '1'`, `pos` unchanged,
    and `err_clr` clears it
  - `zreset`: with `z_reset_en='1'`, a Z pulse → `pos = 0`; with `z_reset_en='0'`
    → `pos` unchanged
  - `max_rate`: 1000 forward edges with `gap = (FILT_CYCLES+3)*10 ns` → +1000
- [ ] **Step 2:** Run `.\sim\run_all.ps1 -Only tb_quad_decoder`. Expected: FAIL (entities missing).
- [ ] **Step 3:** Implement `enc_input_filter` and `quad_decoder` per the Interfaces block.
- [ ] **Step 4:** Run. Expected: `PASS tb_quad_decoder`.
- [ ] **Step 5:** Commit `feat: add encoder input filter and x4 quadrature decoder`.

### Task 2: Sample tick and motion estimator

**Files:**
- Create: `rtl/sample_tick.vhd`, `rtl/motion_estimator.vhd`, `tb/tb_motion_estimator.vhd`

**Interfaces:**
- Consumes: `servo_pkg` (`word_t`, `sat32`, `sat_sub`).
- Produces:
  - `entity sample_tick generic (CLK_HZ : positive := 100_000_000; FS_HZ : positive := 10_000); port (clk, rst : in std_logic; tick : out std_logic);`
    Gives a one-clock pulse every `CLK_HZ/FS_HZ` clocks.
  - `entity motion_estimator generic (VEL_AVG_LOG2 : natural := 4; ACC_LPF_SHIFT : natural := 4); port (clk, rst, tick : in std_logic; pos_in : in signed(31 downto 0); pos, vel, acc : out signed(31 downto 0); valid : out std_logic);`
    On a tick:
    - `pos ← pos_in`
    - `d = pos_in − hist[N−1]` (**modular** subtraction, wraps), using a history
      shift register of depth N = 2^VEL_AVG_LOG2
    - `vel ← sat32(shift_left(resize(d,40),8) >> VEL_AVG_LOG2)` (Q24.8)
    - `a_raw = sat_sub(vel_new, vel_old)` converted to Q16.16 (`<< 8`, saturating)
    - `acc ← acc + ((a_raw − acc) >> ACC_LPF_SHIFT)`
    - `valid` pulses one clock after the tick, with the outputs updated
    Reset clears the history, `vel` and `acc`.

- [ ] **Step 1:** Write the failing test `tb/tb_motion_estimator.vhd`. Drive `pos_in`
  directly (no decoder) and use a fast tick (one per 20 clocks, via a generic on
  `sample_tick` or a local tick process). Cases:
  - `const_vel`: `pos_in` += 3 per tick for 100 ticks → `vel = 3*256` exactly,
    `|acc| <= 1` after 64 ticks
  - `const_acc`: increment grows by 1 each tick for 200 ticks → `vel` increases by
    256 per tick after warm-up, and `acc` converges to 65536 ± 2%
  - `wrap`: start `pos_in` at `2**31 − 20`, += 3 per tick for 40 ticks (crosses the
    wrap) → `vel = 768` on every tick after the warm-up
  - `reset`: assert `rst` mid-run → `vel = 0`, `acc = 0`
  - `tick_period`: with the default generics, two `tick` pulses are exactly 10 000 clocks apart
- [ ] **Step 2:** Run `-Only tb_motion_estimator`. Expected: FAIL.
- [ ] **Step 3:** Implement `sample_tick` and `motion_estimator` per the Interfaces block.
- [ ] **Step 4:** Run. Expected: `PASS tb_motion_estimator`.
- [ ] **Step 5:** Commit `feat: add sample tick and motion estimator`.

### Task 3: Sequential PID core

**Files:**
- Create: `rtl/pid_core.vhd`, `tb/tb_pid_core.vhd`

**Interfaces:**
- Consumes: `servo_pkg` (`mul_q16`, `sat_add`, `sat_sub`, `clamp`).
- Produces:
  - `entity pid_core port (clk, rst, start : in std_logic; r, y, ff, kp, ki, kd : in signed(31 downto 0); u_max : in natural; i_in, yprev_in : in signed(31 downto 0); u, i_out, yprev_out : out signed(31 downto 0); done : out std_logic);`
  - One multiplier instance, used three times in a sequence: P = mul_q16(kp,e),
    ki·e, then D = −mul_q16(kd, y − yprev_in).
    - `e = sat_sub(r, y)`
    - `i_try = clamp(sat_add(i_in, mul_q16(ki,e)), u_max)`
    - `u_try = sat_add(sat_add(sat_add(P, i_try), D), ff)`
    - If `|u_try| > u_max` and `sign(u_try) = sign(e)`, then `i_out ← i_in`
      (recompute `u` with `i_in`), else `i_out ← i_try`.
    - `u ← clamp(u_final, u_max)`, `yprev_out ← y`
  - `done` pulses one clock when the outputs are valid. Latency ≤ 10 clocks after `start`.
  - Inputs are sampled on `start`.

- [ ] **Step 1:** Write the failing test `tb/tb_pid_core.vhd`. Gains in Q16.16. Cases:
  - `p_only`: kp = 2.0, r = 100, y = 40, state 0 → `u = 120`, `i_out = 0`
  - `i_only`: ki = 0.5, e = 10, `i_in = 7` → `i_out = 12`, `u = 12`
  - `d_only`: kd = 1.0, y = 50, `yprev_in = 30`, r = 50 → `u = -20`
  - `ff`: all gains 0, ff = 33 → `u = 33`
  - `sat`: kp = 10.0, e = 1000, `u_max = 2375` → `u = 2375`
  - `anti_windup`: ki = 1.0, e = 500, `i_in = 2000`, kp = 1.0, `u_max = 2375` →
    `i_out = 2000` (kept) and `u = 2375`
  - `unwind`: same with e = −500 → `i_out = 1500`
  - `overflow`: kp = WORD_MAX, e = WORD_MAX/2 → `u = u_max` (positive, not wrapped)
  - `latency`: `done` arrives ≤ 10 clocks after `start`
- [ ] **Step 2:** Run `-Only tb_pid_core`. Expected: FAIL.
- [ ] **Step 3:** Implement `pid_core` as a small FSM (IDLE → MUL_P → MUL_I → MUL_D → SUM → DONE).
- [ ] **Step 4:** Run. Expected: `PASS tb_pid_core`.
- [ ] **Step 5:** Commit `feat: add sequential PID core with anti-windup`.

### Task 4: Cascade controller

**Files:**
- Create: `rtl/cascade_controller.vhd`, `tb/tb_cascade_controller.vhd`

**Interfaces:**
- Consumes: `pid_core` (Task 3), `servo_pkg`.
- Produces:
  - `entity cascade_controller generic (VEL_MAX : natural := 40*256; ACC_MAX : natural := 65536; DUTY_MAX : natural := 2375); port (clk, rst, start : in std_logic; mode : in std_logic_vector(1 downto 0); pos_ref, vel_ref, acc_ref, pos, vel, acc : in signed(31 downto 0); kp_pos, ki_pos, kd_pos, kp_vel, ki_vel, kd_vel, kp_acc, ki_acc, kd_acc : in signed(31 downto 0); duty : out signed(31 downto 0); vel_sp, acc_sp : out signed(31 downto 0); ctrl_valid : out std_logic);`
  - Holds three state banks (i, yprev) and one `pid_core` instance.
  - On `start`, it runs the loops in sequence:
    - `11` position: pos loop (r = pos_ref, y = pos, ff = vel_ref, u_max = VEL_MAX) → `vel_sp`
    - vel loop (r = vel_sp, y = vel, ff = acc_ref, u_max = ACC_MAX) → `acc_sp`
    - acc loop (r = acc_sp, y = acc, ff = 0, u_max = DUTY_MAX) → `duty`
  - Mode `10` skips the pos loop with `vel_sp = clamp(vel_ref, VEL_MAX)`. Mode `01`
    also skips the vel loop with `acc_sp = clamp(acc_ref, ACC_MAX)`.
  - Mode `00`: duty = 0 and all banks cleared.
  - When `mode` differs from the previous start's mode, the banks of loops that are
    newly active are cleared before running, and their `yprev` is set to the current `y`.
  - `ctrl_valid` pulses when `duty` updates.

- [ ] **Step 1:** Write the failing test `tb/tb_cascade_controller.vhd`. Cases (P-only
  gains unless stated, one start per case):
  - `off`: mode 00 with nonzero refs → `duty = 0`, `ctrl_valid` pulses
  - `acc_mode`: mode 01, kp_acc = 0.01 (655), acc_ref = 65536·10, acc = 0 →
    `acc_sp = 65536` (clamped) and `duty = mul_q16(655, 65536)` = 655
  - `vel_mode`: mode 10, kp_vel = 1.0, vel_ref = 512, vel = 0, acc_ref = 0 →
    `vel_sp = 512`, `acc_sp = 512`
  - `pos_mode`: mode 11, kp_pos = 1.0, pos_ref = 100, pos = 0, vel_ref = 20 →
    `vel_sp = 120`. Then check `acc_sp` and `duty` follow the earlier formulas.
  - `ff_limit`: mode 11 with pos_ref − pos large → `vel_sp = VEL_MAX`
  - `mode_switch`: run 20 starts in mode 10 with ki_vel > 0 and a constant error
    (the integrator grows), switch to mode 11 for one start, then back to mode 10
    → the vel integrator after the switch equals ki_vel·e of a single step
    (cleared), not the accumulated value
  - `latency`: `ctrl_valid` ≤ 40 clocks after `start`
- [ ] **Step 2:** Run `-Only tb_cascade_controller`. Expected: FAIL.
- [ ] **Step 3:** Implement `cascade_controller` per the Interfaces block.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat: add cascaded position/velocity/acceleration controller`.

### Task 5: PWM generator

**Files:**
- Create: `rtl/pwm_gen.vhd`, `tb/tb_pwm_gen.vhd`

**Interfaces:**
- Produces:
  - `entity pwm_gen generic (CLK_HZ : positive := 100_000_000; PWM_HZ : positive := 20_000); port (clk, rst : in std_logic; duty : in signed(31 downto 0); pwm, dir : out std_logic);`
  - `PWM_TOP = CLK_HZ/(2*PWM_HZ)`. A counter counts up 0..TOP and down to 0.
  - `|duty|` (clamped to TOP) and the sign are latched when the counter = 0.
  - `pwm = '1'` when `cnt < duty_mag`. `dir = '1'` for duty ≥ 0.
  - High time per period = 2·duty_mag clocks.

- [ ] **Step 1:** Write the failing test `tb/tb_pwm_gen.vhd`. Measure high clocks over
  one full period (`2*TOP` clocks). Cases:
  - `zero`: duty 0 → 0 high clocks
  - `half`: duty 1250 → 2500 high clocks, `dir='1'`
  - `neg`: duty −500 → 1000 high clocks, `dir='0'`
  - `clamp`: duty 99999 → 5000 high clocks; duty −99999 → 5000 high clocks with `dir='0'`
  - `sync`: a duty change mid-period doesn't change the high count of the current period
  - `period`: the period is exactly 5000 clocks (20 kHz)
- [ ] **Step 2:** Run `-Only tb_pwm_gen`. Expected: FAIL.
- [ ] **Step 3:** Implement `pwm_gen`.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat: add center-aligned PWM generator`.

### Task 6: Top level, motor model, closed-loop test, README

**Files:**
- Create: `rtl/servo_top.vhd`, `tb/motor_model.vhd`, `tb/tb_servo_closed_loop.vhd`, `README.md`

**Interfaces:**
- Consumes: all of the above.
- Produces:
  - `entity servo_top` with the generics `CLK_HZ, FS_HZ, PWM_HZ, FILT_CYCLES, VEL_AVG_LOG2, ACC_LPF_SHIFT, VEL_MAX, ACC_MAX, DUTY_MAX` (defaults above). Ports:
    `clk, rst, enc_a, enc_b, enc_z, z_reset_en, err_clr : in std_logic; mode : in std_logic_vector(1 downto 0); pos_ref, vel_ref, acc_ref : in signed(31 downto 0); kp_pos … kd_acc : in signed(31 downto 0); pwm, dir, enc_error : out std_logic; dbg_pos, dbg_vel, dbg_acc, dbg_duty : out signed(31 downto 0);`
    Wiring: filter → decoder → estimator (tick from `sample_tick`) → controller
    (`start` = estimator `valid`) → pwm_gen. `enc_error` = sticky flag.
  - `entity motor_model generic (CPR : positive := 4000; ...)` with ports
    `pwm, dir : in std_logic; enc_a, enc_b : out std_logic`. It uses `real`
    integration at 1 µs steps:
    - `V = ±12 · (average pwm over the step)`
    - `di/dt = (V − R·i − Ke·ω)/L`, `dω/dt = (Kt·i − b·ω)/J`
    - Defaults: R = 2 Ω, L = 1 mH, Kt = Ke = 0.05, J = 1e-5, b = 1e-5
    - It emits a quadrature edge each time θ crosses a 2π/CPR boundary
      (direction-correct).

- [ ] **Step 1:** Write the failing test `tb/tb_servo_closed_loop.vhd` (servo_top +
  motor_model, 100 MHz clock). Cases:
  - `pos_step`: mode 11, pos_ref = 4000 (1 rev) from rest → within 1.0 s sim time,
    `|dbg_pos − 4000| <= 4` and it stays there for 100 ms; overshoot ≤ 10 %
  - `vel_track`: mode 10, vel_ref = 2·256 (2 counts/sample = 5 rev/s) → after
    200 ms, `|dbg_vel − 512| <= 26` (5 %)
  - `no_error`: `enc_error = '0'` throughout
  - Waveform with `-Wave`
- [ ] **Step 2:** Run `-Only tb_servo_closed_loop`. Expected: FAIL (entities missing).
- [ ] **Step 3:** Implement `servo_top` and `motor_model`.
- [ ] **Step 4:** Tune the gains in the testbench (inner loop first: acc, then vel,
  then pos) until the cases pass. Record the final gains as constants in the
  testbench.
- [ ] **Step 5:** Run `.\sim\run_all.ps1` (all testbenches). Expected: every line
  `PASS`, exit code 0.
- [ ] **Step 6:** Write `README.md`: project summary, the units/Q-format table,
  how to run, how to view waveforms, mode table, a tuning procedure (inner →
  outer) with the found gains, and how to convert to physical units
  (vel·FS, acc·FS²).
- [ ] **Step 7:** Commit `feat: add servo top, motor model and closed-loop test`.
