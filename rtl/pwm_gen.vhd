library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Center-aligned PWM + DIR from a signed duty (counts, +-PWM_TOP full scale).
-- The counter visits 0..TOP-1 up, then TOP-1..0 down (each value twice), so
-- the period is exactly 2*TOP clocks. pwm is high while cnt >= TOP - mag,
-- giving 2*mag high clocks per period, centred on the top of the count.
-- mag = |duty| limited to MAG_MAX = TOP - 2, and the sign, are latched on the
-- last clock of a period (cnt = 0, counting down), so a new duty takes effect
-- at the next period boundary; the first period after reset runs at duty 0.
-- Because the pulse is centred on TOP and mag <= TOP - 2, pwm is already low
-- for a clock when DIR changes and stays low for at least two more, so DIR
-- never changes while the bridge is driven. The largest pulse is therefore
-- 2*(TOP-2) clocks (99.92 % at TOP = 2500); servo_top limits duty to DUTY_MAX.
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

  -- Largest |duty|: TOP - 2 keeps pwm low around the latch. Checked here, while
  -- the constant is elaborated, so a too-small PWM_TOP gets this message rather
  -- than a range error.
  function mag_limit(top : positive) return natural is
  begin
    assert top > 2
      report "pwm_gen: CLK_HZ/(2*PWM_HZ) must be greater than 2" severity failure;
    if top > 2 then return top - 2; else return 0; end if;
  end function;
  constant MAG_MAX : natural := mag_limit(PWM_TOP);

  -- Bits needed to hold 0..n as a signed value (n plus a sign bit).
  function signed_bits(n : natural) return positive is
    variable b : positive := 1;
  begin
    while 2 ** b <= n loop
      b := b + 1;
    end loop;
    return b + 1;
  end function;
  constant MAG_W : positive := signed_bits(PWM_TOP);

  signal cnt  : natural range 0 to PWM_TOP - 1 := 0;
  signal down : std_logic := '0';
  signal mag  : natural range 0 to MAG_MAX := 0;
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
          d := clamp(duty, MAG_MAX);  -- |d| <= MAG_MAX, even for WORD_MIN
          mag  <= to_integer(resize(abs d, MAG_W));  -- |d| <= MAG_MAX fits in MAG_W
          if d >= 0 then dir <= '1'; else dir <= '0'; end if;
        else
          cnt <= cnt - 1;
        end if;
      end if;
    end if;
  end process;
end architecture;
