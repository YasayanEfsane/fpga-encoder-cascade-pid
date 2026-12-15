library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;

-- Closed-loop test: servo_top drives motor_model (a real-valued DC motor with
-- a 4000 counts/rev encoder) and reads its encoder back.
--   pos_step : mode 11, pos_ref = 4000 from rest. The position must enter
--              |pos - 4000| <= 4 within 1.0 s and stay there for 100 ms;
--              overshoot <= 10 %.
--   vel_track: mode 10, vel_ref = 512 (2 counts/sample = 5 rev/s). From
--              200 ms to 300 ms after the step, |vel - 512| <= 26 (5 %) at
--              every sample.
--   vel_ramp : mode 10 from rest, vel_ref = a*t with acc_ref = a = 512 (Q16.16)
--              for 160 samples (0 -> 320 = 3.1 rev/s). After a 60-sample
--              settling window: -44 <= vel - vel_ref <= 16 at every sample,
--              |mean acc - a| <= 128 and |acc - a| <= 400 at every sample.
--   z_track  : continues vel_track with z_reset_en = '1' and the motor's index
--              pulse (once per revolution) for 420 ms (>= 2 index pulses at
--              5 rev/s). |vel - 512| <= 26 at every sample, |duty| < DUTY_MAX
--              and |acc| <= Z_ACC_MAX (no estimator or saturation spike), and
--              dbg_pos really restarts at the index (>= 2 wraps seen).
--   no_error : enc_error stays '0' (it is sticky, so sampling catches any hit).
--   truth    : independent of the decoder. At every dbg_pos update,
--              |dbg_pos - true_cnt| <= 1 (true_cnt = the motor's emitted edge
--              count); after pos_step the true shaft angle is within
--              +-(4 + 1) counts of 4000; edges never closer than FILT+3 clocks.
--              Once Z resets are enabled dbg_pos is index-referenced, so the
--              comparison becomes modulo CPR.
-- LOG_FILE: when not empty, one CSV row per control sample is written there
-- (time, references, estimator outputs, duty, true shaft angle). The report
-- figures are plotted from it (docs/report/make_figures.ps1).
-- *_PCT: motor model parameters in percent of their nominal values (100 =
-- nominal), for the parameter-sensitivity runs (sim/run_sensitivity.ps1).
-- KM_PCT scales KT and KE together. KPACC_PCT and KIACC_PCT scale the
-- acceleration loop's Kp_acc and Ki_acc, to retune a changed motor; the
-- other gains never change.
entity tb_servo_closed_loop is
  generic (
    LOG_FILE  : string   := "";
    J_PCT     : positive := 100;   -- rotor + load inertia J
    B_PCT     : positive := 100;   -- viscous friction B
    KM_PCT    : positive := 100;   -- motor constant KT = KE
    R_PCT     : positive := 100;   -- winding resistance R
    VSUP_PCT  : positive := 100;   -- supply voltage VSUP
    KPACC_PCT : positive := 100;   -- acceleration-loop Kp_acc
    KIACC_PCT : positive := 100    -- acceleration-loop Ki_acc
  );
end entity;

architecture sim of tb_servo_closed_loop is
  constant CLK_HZ   : positive := 100_000_000;
  constant CLK_T    : time     := 1 sec / CLK_HZ;
  constant FS_HZ    : positive := 10_000;
  constant PWM_HZ   : positive := 20_000;
  constant FILT     : positive := 8;
  constant PWM_TOP  : positive := CLK_HZ / (2 * PWM_HZ);
  constant DUTY_MAX : natural  := PWM_TOP * 95 / 100;
  constant SAMPLE_T : time     := 1 sec / FS_HZ;

  -- Gains (Q16.16, written as real factors). Tuned inner loop first.
  constant KP_ACC : real := 0.2;
  constant KI_ACC : real := 0.01;
  constant KD_ACC : real := 0.0;
  constant KP_VEL : real := 5.0;
  constant KI_VEL : real := 0.0;
  constant KD_VEL : real := 0.0;
  constant KP_POS : real := 1.5;
  constant KI_POS : real := 0.0;
  constant KD_POS : real := 0.0;

  function q16(x : real) return signed is
  begin
    return to_signed(integer(round(x * 65536.0)), 32);
  end function;

  -- A nominal value (a motor_model default or a gain) scaled by one of the
  -- *_PCT generics. At 100 the result is the nominal value exactly, so the
  -- default run is unchanged.
  function pct(nominal : real; p : positive) return real is
  begin
    return nominal * real(p) / 100.0;
  end function;

  constant POS_TARGET : integer := 4000;
  constant POS_TOL    : integer := 4;
  constant VEL_TARGET : integer := 2 * 256;
  constant VEL_TOL    : integer := 26;
  constant CPR        : positive := 4000;
  -- vel_ramp (see README "Closed-loop test" for the derivation of the bands)
  constant RAMP_ACC    : integer := 512;   -- Q16.16: 1/128 count/sample^2 (195 rev/s^2)
  constant RAMP_N      : integer := 160;   -- samples: vel_ref ramps 0 -> 320 (3.1 rev/s)
  constant RAMP_SETTLE : integer := 60;    -- 6 ms: window fill (16) + 3 IIR tau (48)
  -- With P-only velocity control the acceleration integrator must ramp the
  -- duty against the rising back-EMF (KE * a = 1.28 duty counts/sample), which
  -- needs an acc error of 1.28 / Ki_acc = 128 and so a velocity following
  -- error of 128 / Kp_vel = 26 Q24.8. Lag band: 26 + one velocity quantum (16)
  -- + one vel_ref step (2). Lead band: one quantum.
  constant RAMP_LAG_TOL  : integer := 44;
  constant RAMP_LEAD_TOL : integer := 16;
  -- Mean acc over the 100-sample window: +-2 velocity quanta at the window
  -- ends (2 * 4096 / 100 = 82) plus the ~10 % deficit while the following
  -- error is still building (~50) -> 128 (25 %). Per sample: the periodic
  -- quantum ripple (~+-125 for one 4096 step every 8 samples through the
  -- 1/16 IIR) plus one stray quantum step (256) -> 400.
  constant RAMP_ACC_MEAN_TOL : integer := 128;
  constant RAMP_ACC_TOL      : integer := 400;
  -- z_track acceleration bound. One velocity quantum step (1/16 count/sample,
  -- a_raw = 4096 in Q16.16) moves the IIR output by 4096 >> 4 = 256; steady
  -- tracking at 512 shows one to two such steps stacked (340 measured). 1024
  -- allows four stacked steps. A Z reset leaking into the estimator jumps the
  -- window difference by ~4000 counts and |acc| by ~10^6.
  constant Z_ACC_MAX  : integer := 1024;

  signal clk, rst     : std_logic := '0';
  signal enc_a, enc_b, enc_z : std_logic;
  signal z_reset_en   : std_logic := '0';
  signal z_ref        : boolean := false;  -- dbg_pos is index-referenced from now on
  signal pwm, dir, enc_error : std_logic;
  signal mode         : std_logic_vector(1 downto 0) := "00";
  signal pos_ref, vel_ref, acc_ref : signed(31 downto 0) := (others => '0');
  signal dbg_pos, dbg_vel, dbg_acc, dbg_duty : signed(31 downto 0);

  -- motor ground truth, and the decoded-vs-true monitor's results
  signal true_cnt    : integer;
  signal theta_cnt   : real;
  signal min_gap     : time;
  signal truth_worst : natural := 0;   -- max |dbg_pos - true_cnt| seen so far
  signal truth_n     : natural := 0;   -- number of comparisons made
begin
  clk <= not clk after CLK_T / 2;

  dut : entity work.servo_top
    generic map (CLK_HZ => CLK_HZ, FS_HZ => FS_HZ, PWM_HZ => PWM_HZ,
                 FILT_CYCLES => FILT, DUTY_MAX => DUTY_MAX)
    port map (
      clk => clk, rst => rst,
      enc_a => enc_a, enc_b => enc_b, enc_z => enc_z,
      z_reset_en => z_reset_en, err_clr => '0',
      mode => mode, pos_ref => pos_ref, vel_ref => vel_ref, acc_ref => acc_ref,
      kp_pos => q16(KP_POS), ki_pos => q16(KI_POS), kd_pos => q16(KD_POS),
      kp_vel => q16(KP_VEL), ki_vel => q16(KI_VEL), kd_vel => q16(KD_VEL),
      kp_acc => q16(pct(KP_ACC, KPACC_PCT)), ki_acc => q16(pct(KI_ACC, KIACC_PCT)), kd_acc => q16(KD_ACC),
      pwm => pwm, dir => dir, enc_error => enc_error,
      dbg_pos => dbg_pos, dbg_vel => dbg_vel, dbg_acc => dbg_acc,
      dbg_duty => dbg_duty);

  motor : entity work.motor_model
    generic map (CPR  => CPR,
                 VSUP => pct(12.0, VSUP_PCT), R => pct(2.0, R_PCT),
                 KT   => pct(0.05, KM_PCT), KE => pct(0.05, KM_PCT),
                 J    => pct(1.0e-5, J_PCT), B => pct(1.0e-5, B_PCT))
    port map (pwm => pwm, dir => dir, enc_a => enc_a, enc_b => enc_b, enc_z => enc_z,
              true_cnt => true_cnt, theta_cnt => theta_cnt, min_gap => min_gap);

  -- Decoded position vs. the motor's true edge count, compared every time
  -- dbg_pos updates (at a sample tick). The decode path lags the encoder by
  -- about 13 clocks, far less than the shortest edge spacing (~6.6 us), so a
  -- correct decoder is never more than 1 count behind.
  truth : process
    variable d : natural;
  begin
    wait until rst = '0';
    loop
      wait on dbg_pos;
      if z_ref then
        d := (to_integer(dbg_pos) - true_cnt) mod CPR;
        if CPR - d < d then d := CPR - d; end if;
      else
        d := abs (to_integer(dbg_pos) - true_cnt);
      end if;
      if d > truth_worst then truth_worst <= d; end if;
      truth_n <= truth_n + 1;
    end loop;
  end process;

  -- Optional CSV log for the report figures: one row per control sample,
  -- written 1 us after the sample tick (the cascade finishes well within that).
  -- theta_cnt is taken 0.5 us before the tick instead: the motor model moves
  -- in 1 us steps and an edge takes about 13 clocks to reach the count, so that
  -- is the angle the count latched at the tick describes.
  logger : if LOG_FILE'length > 0 generate
    process
      file f      : text;
      variable l  : line;
      variable t0 : time;
      variable th : real;
    begin
      file_open(f, LOG_FILE, write_mode);
      write(l, string'("t_us,mode,z_reset_en,pos_ref,vel_ref,acc_ref,pos,vel,acc,duty,theta_cnt"));
      writeline(f, l);
      wait until rst = '0';
      t0 := now;
      th := theta_cnt;
      wait for 1 us;
      loop
        write(l, (now - t0) / 1 us);
        write(l, ',' & integer'image(to_integer(unsigned(mode))));
        write(l, ',' & std_logic'image(z_reset_en)(2));
        write(l, ',' & integer'image(to_integer(pos_ref)) & ',' &
                 integer'image(to_integer(vel_ref)) & ',' & integer'image(to_integer(acc_ref)));
        write(l, ',' & integer'image(to_integer(dbg_pos)) & ',' &
                 integer'image(to_integer(dbg_vel)) & ',' & integer'image(to_integer(dbg_acc)) &
                 ',' & integer'image(to_integer(dbg_duty)) & ',');
        write(l, th, right, 0, 3);
        writeline(f, l);
        flush(f);   -- the file is never closed: std.env.finish ends the run
        wait for SAMPLE_T - 1500 ns;
        th := theta_cnt;
        wait for 1500 ns;
      end loop;
    end process;
  end generate;

  stim : process
    variable fails : natural := 0;

    procedure check(name : string; ok : boolean; msg : string) is
    begin
      if not ok then
        report name & ": " & msg severity error;
        fails := fails + 1;
      end if;
    end procedure;

    variable enc_seen : boolean := false;

    -- enc_error is sticky, so the first sample that sees it is reported once.
    procedure check_enc(name : string) is
    begin
      if enc_error /= '0' and not enc_seen then
        enc_seen := true;
        check(name, false, "enc_error seen at " & time'image(now));
      end if;
    end procedure;

    variable t0, band_start : time;
    variable in_band, held  : boolean;
    variable p, max_pos     : integer;
    variable v, worst       : integer;
    variable n_before       : natural;
    variable worst_duty, worst_acc, wraps, p_prev : integer;
    variable a, acc_sum : integer;
    variable emin, emax, esum : integer;  -- vel - vel_ref over the ramp window
  begin
    rst <= '1';
    wait for 1 us;
    wait until rising_edge(clk);
    rst <= '0';

    ---------------------------------------------------------------- pos_step
    pos_ref <= to_signed(POS_TARGET, 32);
    mode    <= "11";
    t0      := now;
    in_band := false;
    held    := false;
    max_pos := 0;
    loop
      wait for SAMPLE_T;
      check_enc("no_error");
      p := to_integer(dbg_pos);
      if p > max_pos then max_pos := p; end if;
      if abs (p - POS_TARGET) <= POS_TOL then
        if not in_band then
          in_band    := true;
          band_start := now;
        end if;
        if now - band_start >= 100 ms then
          held := true;
          exit;
        end if;
      else
        in_band := false;
      end if;
      exit when now - t0 >= 1100 ms;
    end loop;
    if held then
      report "pos_step: settled (entered band for good) after " &
             integer'image((band_start - t0) / 1 us) & " us, overshoot " &
             integer'image(max_pos - POS_TARGET) & " counts (" &
             integer'image((max_pos - POS_TARGET) * 10000 / POS_TARGET) &
             " hundredths of a percent)" severity note;
    end if;
    check("pos_step", held and band_start - t0 <= 1000 ms,
          "did not settle within +-" & integer'image(POS_TOL) &
          " for 100 ms by 1.0 s (last pos " & integer'image(p) & ")");
    check("pos_step", (max_pos - POS_TARGET) * 10 <= POS_TARGET,
          "overshoot " & integer'image(max_pos - POS_TARGET) & " counts > 10 %");

    -- ground truth: the shaft really is where the decoder says
    p := to_integer(dbg_pos);
    report "pos_step: dbg_pos " & integer'image(p) & ", true_cnt " &
           integer'image(true_cnt) & ", theta " &
           integer'image(integer(round(theta_cnt * 100.0))) &
           " hundredths of a count; worst |dbg_pos - true_cnt| so far " &
           integer'image(truth_worst) & " over " & integer'image(truth_n) &
           " updates" severity note;
    check("pos_truth", abs (p - true_cnt) <= 1,
          "dbg_pos " & integer'image(p) & " vs true_cnt " & integer'image(true_cnt));
    check("pos_truth", abs (theta_cnt - real(POS_TARGET)) <= real(POS_TOL + 1),
          "true shaft angle " & real'image(theta_cnt) & " counts is outside +-" &
          integer'image(POS_TOL + 1) & " of the target");
    check("pos_truth", truth_worst <= 1,
          "decoded position drifted from true_cnt by " & integer'image(truth_worst));
    n_before := truth_n;

    ---------------------------------------------------------------- vel_ramp
    mode <= "00";                       -- off: clears the loops (motor at rest)
    wait for 10 ms;
    check_enc("no_error");
    acc_ref <= to_signed(RAMP_ACC, 32);
    vel_ref <= to_signed(0, 32);
    mode    <= "10";
    worst_acc := 0; acc_sum := 0; emin := integer'high; emax := integer'low; esum := 0;
    for n in 1 to RAMP_N loop
      wait for SAMPLE_T;
      check_enc("no_error");
      -- vel_ref = n * RAMP_ACC / 256 (Q16.16 counts/sample^2 -> Q24.8 counts/sample)
      vel_ref <= to_signed(n * RAMP_ACC / 256, 32);
      if n > RAMP_SETTLE then
        v := to_integer(dbg_vel) - (n - 1) * RAMP_ACC / 256;
        if v > emax then emax := v; end if;
        if v < emin then emin := v; end if;
        esum := esum + v;
        a := to_integer(dbg_acc);
        acc_sum := acc_sum + a;
        if abs (a - RAMP_ACC) > worst_acc then worst_acc := abs (a - RAMP_ACC); end if;
      end if;
    end loop;
    acc_ref <= to_signed(0, 32);
    report "vel_ramp: vel - vel_ref min/max/mean = " & integer'image(emin) & "/" &
           integer'image(emax) & "/" & integer'image(esum / (RAMP_N - RAMP_SETTLE)) &
           ", worst |acc - " & integer'image(RAMP_ACC) & "| = " & integer'image(worst_acc) &
           ", mean acc = " & integer'image(acc_sum / (RAMP_N - RAMP_SETTLE)) severity note;
    check("vel_ramp", emin >= -RAMP_LAG_TOL and emax <= RAMP_LEAD_TOL,
          "vel - vel_ref left [" & integer'image(-RAMP_LAG_TOL) & ", " &
          integer'image(RAMP_LEAD_TOL) & "]: min " & integer'image(emin) &
          ", max " & integer'image(emax));
    check("vel_ramp", abs (acc_sum / (RAMP_N - RAMP_SETTLE) - RAMP_ACC) <= RAMP_ACC_MEAN_TOL,
          "mean acc " & integer'image(acc_sum / (RAMP_N - RAMP_SETTLE)) & " not within +-" &
          integer'image(RAMP_ACC_MEAN_TOL) & " of " & integer'image(RAMP_ACC));
    check("vel_ramp", worst_acc <= RAMP_ACC_TOL,
          "|acc - acc_ref| reached " & integer'image(worst_acc) & " > " & integer'image(RAMP_ACC_TOL));

    --------------------------------------------------------------- vel_track
    mode <= "00";                       -- off: clears the loops (motor is at rest)
    wait for 50 ms;
    check_enc("no_error");
    vel_ref <= to_signed(VEL_TARGET, 32);
    mode    <= "10";
    wait for 200 ms;
    worst := 0;
    for i in 1 to 1000 loop             -- 200 ms .. 300 ms, every sample
      wait for SAMPLE_T;
      check_enc("no_error");
      v := to_integer(dbg_vel);
      if abs (v - VEL_TARGET) > worst then worst := abs (v - VEL_TARGET); end if;
    end loop;
    report "vel_track: worst |vel - 512| over 200..300 ms = " &
           integer'image(worst) severity note;
    check("vel_track", worst <= VEL_TOL,
          "worst error " & integer'image(worst) & " > " & integer'image(VEL_TOL));
    report "vel_track: worst |dbg_pos - true_cnt| = " & integer'image(truth_worst) &
           " over " & integer'image(truth_n - n_before) & " updates" severity note;
    check("vel_truth", truth_worst <= 1,
          "decoded position drifted from true_cnt by " & integer'image(truth_worst));
    check("vel_truth", truth_n - n_before >= 1000,
          "only " & integer'image(truth_n - n_before) & " position updates compared");

    ----------------------------------------------------------------- z_track
    -- Still mode 10 at vel_ref = 512 (steady after vel_track). Enable Z resets.
    z_ref      <= true;
    z_reset_en <= '1';
    n_before   := truth_n;
    worst := 0; worst_duty := 0; worst_acc := 0; wraps := 0;
    p_prev := to_integer(dbg_pos);
    for i in 1 to 4200 loop             -- 420 ms, every sample
      wait for SAMPLE_T;
      check_enc("no_error");
      v := to_integer(dbg_vel);
      if abs (v - VEL_TARGET) > worst then worst := abs (v - VEL_TARGET); end if;
      if abs (to_integer(dbg_duty)) > worst_duty then worst_duty := abs (to_integer(dbg_duty)); end if;
      if abs (to_integer(dbg_acc)) > worst_acc then worst_acc := abs (to_integer(dbg_acc)); end if;
      p := to_integer(dbg_pos);
      if p < p_prev - CPR / 2 then wraps := wraps + 1; end if;
      p_prev := p;
    end loop;
    report "z_track: " & integer'image(wraps) & " index resets; worst |vel - 512| = " &
           integer'image(worst) & ", max |duty| = " & integer'image(worst_duty) &
           ", max |acc| = " & integer'image(worst_acc) & "; worst |dbg_pos - true_cnt| mod CPR = " &
           integer'image(truth_worst) severity note;
    check("z_track", wraps >= 2, "only " & integer'image(wraps) & " index resets seen");
    check("z_track", worst <= VEL_TOL,
          "worst velocity error " & integer'image(worst) & " > " & integer'image(VEL_TOL));
    check("z_track", worst_duty < DUTY_MAX,
          "duty reached " & integer'image(worst_duty) & " (DUTY_MAX " & integer'image(DUTY_MAX) & ")");
    check("z_track", worst_acc <= Z_ACC_MAX,
          "|acc| reached " & integer'image(worst_acc) & " > " & integer'image(Z_ACC_MAX));
    check("z_truth", truth_worst <= 1,
          "decoded position drifted from true_cnt (mod CPR) by " & integer'image(truth_worst));
    check("z_truth", truth_n - n_before >= 4000,
          "only " & integer'image(truth_n - n_before) & " position updates compared");

    -- encoder edge spacing vs. what enc_input_filter accepts
    report "motor_model: minimum edge gap " & integer'image(min_gap / 1 ns) &
           " ns (filter needs " & integer'image((FILT + 3) * CLK_T / 1 ns) &
           " ns)" severity note;
    check("edge_gap", min_gap >= (FILT + 3) * CLK_T, "edges closer than the filter accepts");

    check_enc("no_error");
    if fails = 0 then
      report "tb_servo_closed_loop: all checks passed" severity note;
    else
      report "tb_servo_closed_loop: " & integer'image(fails) &
             " check(s) failed" severity failure;
    end if;
    std.env.finish;
  end process;
end architecture;
