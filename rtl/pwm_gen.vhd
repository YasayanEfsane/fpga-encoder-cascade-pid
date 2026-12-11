library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Center-aligned PWM + DIR from a signed duty (counts, +-PWM_TOP full scale).
-- The counter visits 0..TOP-1 up, then TOP-1..0 down (each value twice), so
-- the period is exactly 2*TOP clocks. pwm is high while cnt >= TOP - |duty|,
-- giving 2*|duty| high clocks per period, centred on the top of the count.
-- |duty| (clamped to TOP) and the sign are latched on the last clock of a
-- period (cnt = 0, counting down), so a new duty takes effect at the next
-- period boundary; the first period after reset runs at duty 0. Because the
-- pulse is centred on TOP, pwm is low at the latch for every |duty| < TOP, so
-- DIR never changes while the bridge is driven. (|duty| = TOP keeps pwm high
-- for the whole period; servo_top limits duty to DUTY_MAX < TOP.)
entity pwm_gen is
  generic (
    CLK_HZ : positive := 100_000_000;
    PWM_HZ : positive := 20_000
  );
  port (
    clk, rst : in  std_logic;
    duty     : in  signed(31 downto 0);
    pwm      : out std_logic;
    dir      : out std_logic
  );
end entity;

architecture rtl of pwm_gen is
  constant PWM_TOP : positive := CLK_HZ / (2 * PWM_HZ);

  signal cnt  : natural range 0 to PWM_TOP - 1 := 0;
  signal down : std_logic := '0';
  signal mag  : natural range 0 to PWM_TOP := 0;
begin
  process (clk)
    variable d : word_t;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        cnt  <= 0;
        down <= '0';
        mag  <= 0;
        pwm  <= '0';
        dir  <= '1';
      else
        -- registered output
        if cnt >= PWM_TOP - mag then
          pwm <= '1';
        else
          pwm <= '0';
        end if;
        if down = '0' then
          if cnt = PWM_TOP - 1 then
            down <= '1';
          else
            cnt <= cnt + 1;
          end if;
        elsif cnt = 0 then
          down <= '0';
          d := clamp(duty, PWM_TOP);  -- |d| <= PWM_TOP, even for WORD_MIN
          mag  <= to_integer(abs d);
          if d >= 0 then dir <= '1'; else dir <= '0'; end if;
        else
          cnt <= cnt - 1;
        end if;
      end if;
    end if;
  end process;
end architecture;
