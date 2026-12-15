library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Sequential, pipelined PID core: one shared 32x32 multiplier, used for P, I
-- and D in consecutive states. Holds no loop state between updates; the caller
-- passes i_in / yprev_in and collects i_out / yprev_out (inputs sampled on
-- start).
--
-- Pipeline (one state per clock; each state holds the multiplier, or one
-- adder level followed by saturation/compare logic, between registers):
--   S_IDLE  sample inputs on start
--   S_PREP  e = r - y, dy = y - yprev; +/-u_max     (registered)
--   S_MUL_P prod <= kp * e                          (raw 64-bit product)
--   S_MUL_I prod <= ki * e;  P  = rnd(prod)
--   S_MUL_D prod <= kd * dy; I' = rnd(prod); pf = P + ff
--   S_RND_D Dm = rnd(prod);  i_try = clamp(i + I', +/-u_max)
--   S_SUM1  base = pf - Dm                          (P + D + ff, shared)
--   S_SUM2  u_try = base + i_try, u_hold = base + i
--   S_SUM3  windup flag; clamp u_try and u_hold     (in parallel)
--   S_SUM4  select by the windup flag, done
-- rnd() is the Q16.16 round-half-up + saturate of mul_q16. done rises 9
-- clocks after the start clock.
--
-- wrap: when '1', e = r - y and dy = y - yprev are modular 32-bit differences
-- (for position, whose counter wraps); when '0' they saturate. Every other
-- add saturates in both cases.
--
-- Gains must be non-negative: anti-windup freezes the integrator when u is
-- beyond u_max and e pushes the same way, which assumes ki >= 0 (and kp >= 0).
--
-- Handshake: a start arriving while busy or in S_DONE is ignored. Issue the
-- next start no earlier than one clock after done.
entity pid_core is
  port (
    clk, rst, start : in  std_logic;
    wrap            : in  std_logic;
    r, y, ff        : in  signed(31 downto 0);
    kp, ki, kd      : in  signed(31 downto 0);
    u_max           : in  natural;
    i_in, yprev_in  : in  signed(31 downto 0);
    u, i_out, yprev_out : out signed(31 downto 0);
    done            : out std_logic
  );
end entity;

architecture rtl of pid_core is
  type state_t is (S_IDLE, S_PREP, S_MUL_P, S_MUL_I, S_MUL_D, S_RND_D,
                   S_SUM1, S_SUM2, S_SUM3, S_SUM4, S_DONE);
  signal state : state_t := S_IDLE;

  -- sampled inputs
  signal r_r, y_r, ff_r, kp_r, ki_r, kd_r, i_r, yp_r : word_t := (others => '0');
  signal umax_r : natural := 0;
  signal wrap_r : std_logic := '0';

  -- pipeline registers
  signal e_r, dy_r      : word_t := (others => '0');
  signal prod_r         : signed(63 downto 0) := (others => '0');
  signal p_r, ii_r, dm_r, pf_r, itry_r, base_r : word_t := (others => '0');
  signal utry_r, uhold_r : word_t := (others => '0');
  signal hi_r, lo_r      : word_t := (others => '0');  -- +u_max, -u_max
  signal uc_try_r, uc_hold_r : word_t := (others => '0');
  signal windup_r        : boolean := false;

  -- the shared multiplier: operands (selected by state) and product
  signal mul_a, mul_b : word_t;
  signal mul_p        : signed(63 downto 0);

  -- Q16.16 round half up + saturate of a raw 64-bit product (as mul_q16)
  function rnd(p : signed(63 downto 0)) return word_t is
  begin
    return sat32(shift_right(resize(p, 65) + to_signed(2**15, 65), 16));
  end function;

  -- clamp against precomputed registered limits (lo <= hi)
  function clamp_lim(x, hi, lo : word_t) return word_t is
  begin
    if x > hi then return hi;
    elsif x < lo then return lo;
    else return x;
    end if;
  end function;
begin
  mul_a <= kp_r when state = S_MUL_P else
           ki_r when state = S_MUL_I else
           kd_r;
  mul_b <= dy_r when state = S_MUL_D else e_r;
  -- The one shared 32x32 multiplier. As a concurrent assignment it is only
  -- re-evaluated when an operand changes, which keeps simulation fast.
  mul_p <= mul_a * mul_b;

  process (clk)
  begin
    if rising_edge(clk) then
      done <= '0';
      if rst = '1' then
        state <= S_IDLE;
        r_r <= (others => '0'); y_r <= (others => '0'); ff_r <= (others => '0');
        kp_r <= (others => '0'); ki_r <= (others => '0'); kd_r <= (others => '0');
        i_r <= (others => '0'); yp_r <= (others => '0');
        umax_r <= 0; wrap_r <= '0';
        e_r <= (others => '0'); dy_r <= (others => '0');
        prod_r <= (others => '0');
        p_r <= (others => '0'); ii_r <= (others => '0'); dm_r <= (others => '0');
        pf_r <= (others => '0'); itry_r <= (others => '0'); base_r <= (others => '0');
        utry_r <= (others => '0'); uhold_r <= (others => '0');
        hi_r <= (others => '0'); lo_r <= (others => '0');
        uc_try_r <= (others => '0'); uc_hold_r <= (others => '0');
        windup_r <= false;
        u <= (others => '0'); i_out <= (others => '0'); yprev_out <= (others => '0');
      else
        -- Every product is read exactly one clock after it is registered, so
        -- prod_r can load on every clock (no enable; it maps onto the DSP PREG).
        prod_r <= mul_p;

        case state is
          when S_IDLE =>
            if start = '1' then
              r_r <= r; y_r <= y; ff_r <= ff;
              kp_r <= kp; ki_r <= ki; kd_r <= kd;
              umax_r <= u_max; i_r <= i_in; yp_r <= yprev_in;
              wrap_r <= wrap;
              state <= S_PREP;
            end if;

          when S_PREP =>
            if wrap_r = '1' then
              e_r  <= r_r - y_r;    -- modular
              dy_r <= y_r - yp_r;
            else
              e_r  <= sat_sub(r_r, y_r);
              dy_r <= sat_sub(y_r, yp_r);
            end if;
            -- natural u_max always fits in 32 signed bits; -u_max cannot overflow
            hi_r <= to_signed(umax_r, 32);
            lo_r <= -to_signed(umax_r, 32);
            state <= S_MUL_P;

          when S_MUL_P =>                     -- prod <= kp * e
            state <= S_MUL_I;

          when S_MUL_I =>                     -- prod <= ki * e
            p_r <= rnd(prod_r);
            state <= S_MUL_D;

          when S_MUL_D =>                     -- prod <= kd * dy
            ii_r <= rnd(prod_r);
            pf_r <= sat_add(p_r, ff_r);
            state <= S_RND_D;

          when S_RND_D =>
            dm_r <= rnd(prod_r);  -- kd * dy; D = -dm
            itry_r <= clamp_lim(sat_add(i_r, ii_r), hi_r, lo_r);
            state <= S_SUM1;

          when S_SUM1 =>
            base_r <= sat_sub(pf_r, dm_r);  -- P + D + ff
            state <= S_SUM2;

          when S_SUM2 =>
            utry_r  <= sat_add(base_r, itry_r);
            uhold_r <= sat_add(base_r, i_r);
            state <= S_SUM3;

          when S_SUM3 =>
            -- anti-windup: u_try beyond the limit and pushing the same way as e
            windup_r  <= (utry_r > hi_r and e_r > 0) or (utry_r < lo_r and e_r < 0);
            uc_try_r  <= clamp_lim(utry_r, hi_r, lo_r);
            uc_hold_r <= clamp_lim(uhold_r, hi_r, lo_r);
            state <= S_SUM4;

          when S_SUM4 =>
            if windup_r then
              u     <= uc_hold_r;
              i_out <= i_r;
            else
              u     <= uc_try_r;
              i_out <= itry_r;
            end if;
            yprev_out <= y_r;
            done <= '1';
            state <= S_DONE;

          when S_DONE =>
            state <= S_IDLE;
        end case;
      end if;
    end if;
  end process;
end architecture;
