library ieee;
use ieee.std_logic_1164.all;
use ieee.math_real.all;

-- Behavioural brushed DC motor + incremental encoder (simulation only).
-- Every DT the model integrates (forward Euler, current first)
--   V     = VSUP * (signed average of pwm over the step; dir='1' -> +)
--   di/dt = (V - R*i - KE*w) / L
--   dw/dt = (KT*i - B*w) / J
--   theta = integral of w
-- and emits one quadrature edge each time theta crosses a 2*pi/CPR boundary
-- (AB sequence 00 -> 01 -> 11 -> 10 for positive rotation, i.e. counting up
-- in quad_decoder), plus an index pulse enc_z = '1' during the one quadrature
-- state per revolution where true_cnt mod CPR = 0. The pwm average is exact: high time is measured from the
-- pwm/dir events, not sampled. More than one boundary in one step fails the
-- run. Edges fall on step boundaries, so edge spacing is a multiple of DT.
-- Ground truth for the testbench:
--   true_cnt  = floor(theta * CPR / 2pi), the count the encoder has emitted
--   theta_cnt = theta * CPR / 2pi (continuous shaft angle in counts)
--   min_gap   = smallest spacing seen so far between two encoder edges
--               (TIME'HIGH until the second edge)
entity motor_model is
  generic (
    CPR  : positive := 4000;
    VSUP : real     := 12.0;     -- V
    R    : real     := 2.0;      -- ohm
    L    : real     := 1.0e-3;   -- H
    KT   : real     := 0.05;     -- N*m/A
    KE   : real     := 0.05;     -- V*s/rad
    J    : real     := 1.0e-5;   -- kg*m^2
    B    : real     := 1.0e-5;   -- N*m*s/rad
    DT   : time     := 1 us
  );
  port (
    pwm, dir     : in  std_logic;
    enc_a, enc_b : out std_logic;
    enc_z        : out std_logic;
    true_cnt     : out integer;
    theta_cnt    : out real;
    min_gap      : out time
  );
end entity;

architecture sim of motor_model is
begin
  process
    constant DT_PS : integer := DT / 1 ps;
    constant DT_S  : real    := real(DT_PS) * 1.0e-12;
    constant CNT_PER_RAD : real := real(CPR) / MATH_2_PI;

    -- +1 / -1 while pwm is high (sign from dir), 0 while low
    function level(p, d : std_logic) return integer is
    begin
      if p /= '1' then return 0;
      elsif d = '1' then return 1;
      else return -1;
      end if;
    end function;

    variable i, w, theta : real := 0.0;
    variable v           : real;
    variable lvl         : integer := 0;
    variable on_time     : time;     -- signed high time within this step
    variable t_last, t_end : time;
    variable cnt, cnt_new : integer := 0;
    variable last_edge   : time := 0 ns;
    variable any_edge    : boolean := false;
    variable gap_min     : time := time'high;
  begin
    enc_a     <= '0';
    enc_b     <= '0';
    enc_z     <= '1';     -- true_cnt = 0 is an index state
    true_cnt  <= 0;
    theta_cnt <= 0.0;
    min_gap   <= time'high;
    loop
      -- signed pwm on-time over [now, now + DT)
      t_end   := now + DT;
      t_last  := now;
      on_time := 0 ns;
      lvl     := level(pwm, dir);
      while now < t_end loop
        wait on pwm, dir for t_end - now;
        on_time := on_time + lvl * (now - t_last);
        t_last  := now;
        lvl     := level(pwm, dir);
      end loop;
      v := VSUP * real(on_time / 1 ps) / real(DT_PS);

      i     := i + (v - R * i - KE * w) / L * DT_S;
      w     := w + (KT * i - B * w) / J * DT_S;
      theta := theta + w * DT_S;
      theta_cnt <= theta * CNT_PER_RAD;

      cnt_new := integer(floor(theta * CNT_PER_RAD));
      if cnt_new /= cnt then
        assert abs (cnt_new - cnt) = 1
          report "motor_model: " & integer'image(abs (cnt_new - cnt)) &
                 " encoder edges in one step (too fast for DT)" severity failure;
        if any_edge and now - last_edge < gap_min then
          gap_min := now - last_edge;
          min_gap <= gap_min;
        end if;
        any_edge  := true;
        last_edge := now;
        cnt := cnt_new;
        true_cnt <= cnt;
        case cnt mod 4 is
          when 0      => enc_a <= '0'; enc_b <= '0';
          when 1      => enc_a <= '0'; enc_b <= '1';
          when 2      => enc_a <= '1'; enc_b <= '1';
          when others => enc_a <= '1'; enc_b <= '0';
        end case;
        if cnt mod CPR = 0 then enc_z <= '1'; else enc_z <= '0'; end if;
      end if;
    end loop;
  end process;
end architecture;
