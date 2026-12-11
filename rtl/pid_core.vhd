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
--   S_PREP  e = r - y, dy = y - yprev               (registered)
--   S_MUL_P prod <= kp * e                          (raw 64-bit product)
--   S_MUL_I prod <= ki * e;  P  = rnd(prod)
--   S_MUL_D prod <= kd * dy; I' = rnd(prod); pf = P + ff
--   S_RND_D Dm = rnd(prod);  i_try = clamp(i + I', u_max)
--   S_SUM1  base = pf - Dm                          (P + D + ff, shared)
--   S_SUM2  u_try = base + i_try, u_hold = base + i
--   S_SUM3  anti-windup select, clamp, done
-- rnd() is the Q16.16 round-half-up + saturate of mul_q16. done rises 8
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
                   S_SUM1, S_SUM2, S_SUM3, S_DONE);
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

  -- shared multiplier operands
  signal mul_a, mul_b : word_t;

  -- Q16.16 round half up + saturate of a raw 64-bit product (as mul_q16)
  function rnd(p : signed(63 downto 0)) return word_t is
  begin
    return sat32(shift_right(resize(p, 65) + to_signed(2**15, 65), 16));
  end function;
begin
  mul_a <= kp_r when state = S_MUL_P else
           ki_r when state = S_MUL_I else
           kd_r;
  mul_b <= dy_r when state = S_MUL_D else e_r;

  process (clk)
    variable lim    : word_t;  -- natural u_max always fits in 32 signed bits
    variable windup : boolean;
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
        u <= (others => '0'); i_out <= (others => '0'); yprev_out <= (others => '0');
      else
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
            state <= S_MUL_P;

          when S_MUL_P =>
            prod_r <= mul_a * mul_b;
            state <= S_MUL_I;

          when S_MUL_I =>
            prod_r <= mul_a * mul_b;
            p_r <= rnd(prod_r);
            state <= S_MUL_D;

          when S_MUL_D =>
            prod_r <= mul_a * mul_b;
            ii_r <= rnd(prod_r);
            pf_r <= sat_add(p_r, ff_r);
            state <= S_RND_D;

          when S_RND_D =>
            dm_r <= rnd(prod_r);  -- kd * dy; D = -dm
            itry_r <= clamp(sat_add(i_r, ii_r), umax_r);
            state <= S_SUM1;

          when S_SUM1 =>
            base_r <= sat_sub(pf_r, dm_r);  -- P + D + ff
            state <= S_SUM2;

          when S_SUM2 =>
            utry_r  <= sat_add(base_r, itry_r);
            uhold_r <= sat_add(base_r, i_r);
            state <= S_SUM3;

          when S_SUM3 =>
            lim := to_signed(umax_r, 32);
            -- anti-windup: u_try beyond the limit and pushing the same way as e
            windup := (utry_r > lim and e_r > 0) or (utry_r < -lim and e_r < 0);
            if windup then
              u     <= clamp(uhold_r, umax_r);
              i_out <= i_r;
            else
              u     <= clamp(utry_r, umax_r);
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
