library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Sequential PID core: one shared Q16.16 multiplier, used for P, I and D in
-- consecutive states. Holds no loop state between updates; the caller passes
-- i_in / yprev_in and collects i_out / yprev_out (inputs sampled on start).
-- Handshake: a start arriving while busy or in S_DONE is ignored. Issue the
-- next start no earlier than one clock after done.
entity pid_core is
  port (
    clk, rst, start : in  std_logic;
    r, y, ff        : in  signed(31 downto 0);
    kp, ki, kd      : in  signed(31 downto 0);
    u_max           : in  natural;
    i_in, yprev_in  : in  signed(31 downto 0);
    u, i_out, yprev_out : out signed(31 downto 0);
    done            : out std_logic
  );
end entity;

architecture rtl of pid_core is
  type state_t is (S_IDLE, S_MUL_P, S_MUL_I, S_MUL_D, S_SUM, S_DONE);
  signal state : state_t := S_IDLE;

  -- sampled inputs
  signal r_r, y_r, ff_r, kp_r, ki_r, kd_r, i_r, yp_r : word_t := (others => '0');
  signal umax_r : natural := 0;

  -- products
  signal p_r, ii_r, d_r : word_t := (others => '0');

  -- shared multiplier
  signal mul_a, mul_b, prod : word_t := (others => '0');
  signal e : word_t := (others => '0');
begin
  e <= sat_sub(r_r, y_r);

  mul_a <= kp_r when state = S_MUL_P else
           ki_r when state = S_MUL_I else
           kd_r;
  mul_b <= sat_sub(y_r, yp_r) when state = S_MUL_D else e;
  prod  <= mul_q16(mul_a, mul_b);

  process (clk)
    variable i_try, u_try, u_fin : word_t;
    variable windup : boolean;
    variable lim    : word_t;  -- natural u_max always fits in 32 signed bits
  begin
    if rising_edge(clk) then
      done <= '0';
      if rst = '1' then
        state <= S_IDLE;
        r_r <= (others => '0'); y_r <= (others => '0'); ff_r <= (others => '0');
        kp_r <= (others => '0'); ki_r <= (others => '0'); kd_r <= (others => '0');
        i_r <= (others => '0'); yp_r <= (others => '0');
        umax_r <= 0;
        p_r <= (others => '0'); ii_r <= (others => '0'); d_r <= (others => '0');
        u <= (others => '0'); i_out <= (others => '0'); yprev_out <= (others => '0');
      else
        case state is
          when S_IDLE =>
            if start = '1' then
              r_r <= r; y_r <= y; ff_r <= ff;
              kp_r <= kp; ki_r <= ki; kd_r <= kd;
              umax_r <= u_max; i_r <= i_in; yp_r <= yprev_in;
              state <= S_MUL_P;
            end if;

          when S_MUL_P =>
            p_r <= prod;
            state <= S_MUL_I;

          when S_MUL_I =>
            ii_r <= prod;
            state <= S_MUL_D;

          when S_MUL_D =>
            d_r <= sat_sub(to_signed(0, 32), prod);  -- D = -(kd * (y - yprev)), saturating negate
            state <= S_SUM;

          when S_SUM =>
            lim := to_signed(umax_r, 32);
            i_try := clamp(sat_add(i_r, ii_r), umax_r);
            u_try := sat_add(sat_add(sat_add(p_r, i_try), d_r), ff_r);
            -- anti-windup: u_try beyond the limit and pushing the same way as e
            windup := (u_try > lim and e > 0) or (u_try < -lim and e < 0);
            if windup then
              u_fin := sat_add(sat_add(sat_add(p_r, i_r), d_r), ff_r);
              i_out <= i_r;
            else
              u_fin := u_try;
              i_out <= i_try;
            end if;
            u <= clamp(u_fin, umax_r);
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
