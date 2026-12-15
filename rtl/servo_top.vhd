library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Servo top level:
--   enc_input_filter -> quad_decoder -> motion_estimator (on sample_tick)
--   -> cascade_controller (start = estimator valid) -> pwm_gen.
-- Units: pos counts (int32), vel Q24.8 counts/sample, acc Q16.16
-- counts/sample^2, duty in PWM counts (full scale CLK_HZ/(2*PWM_HZ)),
-- gains Q16.16. enc_error is the decoder's sticky flag (cleared by err_clr).
-- dbg_pos (and the position loop) use the Z-referenced count; velocity and
-- acceleration are estimated from the decoder's free-running count, so Z
-- resets (z_reset_en = '1') never disturb them.
-- DUTY_MAX must not exceed PWM_TOP - 2, the largest pulse pwm_gen makes
-- (PWM_TOP = CLK_HZ/(2*PWM_HZ); checked at elaboration); set it to about 95 %
-- of PWM_TOP whenever the clocks change.
entity servo_top is
  generic (
    CLK_HZ        : positive := 100_000_000;
    FS_HZ         : positive := 10_000;
    PWM_HZ        : positive := 20_000;
    FILT_CYCLES   : positive := 8;
    VEL_AVG_LOG2  : natural  := 4;
    ACC_LPF_SHIFT : natural  := 4;
    VEL_MAX       : natural  := 40 * 256;
    ACC_MAX       : natural  := 65536;
    DUTY_MAX      : natural  := 2375
  );
  port (
    clk, rst                  : in  std_logic;
    enc_a, enc_b, enc_z       : in  std_logic;
    z_reset_en, err_clr       : in  std_logic;
    mode                      : in  std_logic_vector(1 downto 0);
    pos_ref, vel_ref, acc_ref : in  signed(31 downto 0);
    kp_pos, ki_pos, kd_pos    : in  signed(31 downto 0);
    kp_vel, ki_vel, kd_vel    : in  signed(31 downto 0);
    kp_acc, ki_acc, kd_acc    : in  signed(31 downto 0);
    pwm, dir, enc_error       : out std_logic;
    dbg_pos, dbg_vel, dbg_acc, dbg_duty : out signed(31 downto 0)
  );
end entity;

architecture rtl of servo_top is
  signal a_f, b_f, z_f      : std_logic;
  signal cnt, cnt_raw       : signed(31 downto 0);
  signal tick, est_valid    : std_logic;
  signal pos, vel, acc      : signed(31 downto 0);
  signal duty               : signed(31 downto 0);
begin
  assert DUTY_MAX <= CLK_HZ / (2 * PWM_HZ) - 2
    report "servo_top: DUTY_MAX = " & integer'image(DUTY_MAX) &
           " exceeds PWM_TOP - 2 = " & integer'image(CLK_HZ / (2 * PWM_HZ) - 2) &
           " (the largest pwm_gen pulse); set DUTY_MAX to about 95 % of PWM_TOP"
    severity failure;

  filt : entity work.enc_input_filter
    generic map (FILT_CYCLES => FILT_CYCLES)
    port map (clk => clk, rst => rst, a_in => enc_a, b_in => enc_b, z_in => enc_z,
              a_out => a_f, b_out => b_f, z_out => z_f);

  dec : entity work.quad_decoder
    port map (clk => clk, rst => rst, a => a_f, b => b_f, z => z_f,
              z_reset_en => z_reset_en, err_clr => err_clr,
              pos => cnt, pos_raw => cnt_raw, err_pulse => open, err_sticky => enc_error);

  tck : entity work.sample_tick
    generic map (CLK_HZ => CLK_HZ, FS_HZ => FS_HZ)
    port map (clk => clk, rst => rst, tick => tick);

  est : entity work.motion_estimator
    generic map (VEL_AVG_LOG2 => VEL_AVG_LOG2, ACC_LPF_SHIFT => ACC_LPF_SHIFT)
    port map (clk => clk, rst => rst, tick => tick, pos_in => cnt, pos_raw_in => cnt_raw,
              pos => pos, vel => vel, acc => acc, valid => est_valid);

  ctrl : entity work.cascade_controller
    generic map (VEL_MAX => VEL_MAX, ACC_MAX => ACC_MAX, DUTY_MAX => DUTY_MAX)
    port map (clk => clk, rst => rst, start => est_valid, mode => mode,
              pos_ref => pos_ref, vel_ref => vel_ref, acc_ref => acc_ref,
              pos => pos, vel => vel, acc => acc,
              kp_pos => kp_pos, ki_pos => ki_pos, kd_pos => kd_pos,
              kp_vel => kp_vel, ki_vel => ki_vel, kd_vel => kd_vel,
              kp_acc => kp_acc, ki_acc => ki_acc, kd_acc => kd_acc,
              duty => duty, vel_sp => open, acc_sp => open, ctrl_valid => open);

  pwmg : entity work.pwm_gen
    generic map (CLK_HZ => CLK_HZ, PWM_HZ => PWM_HZ)
    port map (clk => clk, rst => rst, duty => duty, pwm => pwm, dir => dir);

  dbg_pos  <= pos;
  dbg_vel  <= vel;
  dbg_acc  <= acc;
  dbg_duty <= duty;
end architecture;
