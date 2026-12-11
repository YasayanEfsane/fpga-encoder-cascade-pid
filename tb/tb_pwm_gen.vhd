library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

entity tb_pwm_gen is
end entity;

architecture sim of tb_pwm_gen is
  constant CLK_T  : time := 10 ns;
  constant TOP    : natural := 2500;      -- 100 MHz / (2 * 20 kHz)
  constant PERIOD : natural := 2 * TOP;   -- 5000 clocks

  signal clk, rst : std_logic := '0';
  signal duty     : signed(31 downto 0) := (others => '0');
  signal pwm, dir : std_logic;
begin
  clk <= not clk after CLK_T / 2;

  dut : entity work.pwm_gen
    generic map (CLK_HZ => 100_000_000, PWM_HZ => 20_000)
    port map (clk => clk, rst => rst, duty => duty, pwm => pwm, dir => dir);

  stim : process
    variable high  : natural;
    variable fails : natural := 0;

    -- Count pwm-high clocks over one period (sampled on each rising edge).
    -- Back-to-back calls stay period-aligned because reset starts a period.
    -- pwm is registered, so it lags the counter by one clock; the window is
    -- shifted by the same one clock after reset.
    procedure count_period(variable n : out natural) is
    begin
      n := 0;
      for i in 1 to PERIOD loop
        wait until rising_edge(clk);
        if pwm = '1' then n := n + 1; end if;
      end loop;
    end procedure;

    function b2i(x : std_logic) return integer is
    begin
      if x = '1' then return 1; else return 0; end if;
    end function;

    procedure expect(name : string; got, exp : integer) is
    begin
      if got /= exp then
        report name & ": expected " & integer'image(exp) &
               " got " & integer'image(got) severity error;
        fails := fails + 1;
      end if;
    end procedure;

    -- Apply a new duty, let one period pass (it is latched at the period
    -- boundary), then measure the next full period.
    procedure run_case(name : string; d : signed(31 downto 0);
                       exp_high : natural; exp_dir : std_logic) is
    begin
      duty <= d;
      count_period(high);          -- settling period
      count_period(high);
      expect(name & " high", high, exp_high);
      expect(name & " dir", b2i(dir), b2i(exp_dir));
    end procedure;

    variable last          : std_logic;
    variable first, edges  : natural;
  begin
    -- reset: pwm must be low
    rst <= '1';
    wait until rising_edge(clk);
    wait until rising_edge(clk);
    wait for 1 ns;
    expect("reset pwm", b2i(pwm), 0);
    rst <= '0';
    wait until rising_edge(clk);   -- pwm is registered: windows now align with the counter

    run_case("zero",  to_signed(0, 32),     0,    '1');
    run_case("half",  to_signed(1250, 32),  2500, '1');
    run_case("neg",   to_signed(-500, 32),  1000, '0');
    run_case("full",  to_signed(TOP, 32),   PERIOD, '1');
    run_case("clamp+", to_signed(99999, 32), PERIOD, '1');
    run_case("clamp-", to_signed(-99999, 32), PERIOD, '0');
    run_case("wordmax", WORD_MAX, PERIOD, '1');
    run_case("wordmin", WORD_MIN, PERIOD, '0');
    run_case("one", to_signed(1, 32), 2, '1');

    -- sync: change duty mid-period; this period's high count is unchanged.
    duty <= to_signed(1000, 32);
    count_period(high);            -- latch boundary
    high := 0;
    for i in 1 to PERIOD loop
      wait until rising_edge(clk);
      if pwm = '1' then high := high + 1; end if;
      if i = 1234 then duty <= to_signed(-250, 32); end if;  -- mid-period change
      if i = 4000 then
        wait for 1 ns;
        expect("sync dir kept", b2i(dir), 1);
      end if;
    end loop;
    expect("sync same period", high, 2000);
    count_period(high);
    expect("sync next period", high, 500);
    expect("sync next dir", b2i(dir), 0);

    -- period: rising edges of pwm are exactly 5000 clocks apart
    duty <= to_signed(500, 32);
    count_period(high);
    count_period(high);
    last := pwm; first := 0; edges := 0;
    for i in 1 to 3 * PERIOD loop
      wait until rising_edge(clk);
      if last = '0' and pwm = '1' then
        if first /= 0 then
          expect("period", i - first, PERIOD);
          edges := edges + 1;
        end if;
        first := i;
      end if;
      last := pwm;
    end loop;
    expect("period edge count", edges, 2);

    -- dir_safe: across a +100 -> -100 duty change, dir may only change while
    -- pwm is low (in the sample where it changes and in the one before), so
    -- the H-bridge never reverses while driving.
    duty <= to_signed(100, 32);
    count_period(high);
    count_period(high);
    duty <= to_signed(-100, 32);
    edges := 0;
    last := pwm;
    first := b2i(dir);
    for i in 1 to 3 * PERIOD loop
      wait until rising_edge(clk);
      wait for 1 ns;
      if b2i(dir) /= first then
        edges := edges + 1;
        if pwm /= '0' or last /= '0' then
          report "dir_safe: dir changed while pwm was high at clock " &
                 integer'image(i) severity error;
          fails := fails + 1;
        end if;
      end if;
      first := b2i(dir);
      last  := pwm;
    end loop;
    expect("dir_safe dir changes", edges, 1);
    expect("dir_safe final dir", b2i(dir), 0);

    if fails = 0 then
      report "tb_pwm_gen: all checks passed" severity note;
    else
      report "tb_pwm_gen: " & integer'image(fails) & " check(s) failed" severity failure;
    end if;
    std.env.finish;
  end process;
end architecture;
