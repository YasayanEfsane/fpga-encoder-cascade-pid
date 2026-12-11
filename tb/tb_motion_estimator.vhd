library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_motion_estimator is
end entity;

architecture sim of tb_motion_estimator is
  constant CLK_T : time := 10 ns;

  signal clk, rst : std_logic := '0';
  signal tick     : std_logic;
  signal pos_in   : signed(31 downto 0) := (others => '0');
  signal pos, vel, acc : signed(31 downto 0);
  signal valid    : std_logic;

  -- default-generics tick generator, for the period check
  signal tick_def : std_logic;
  signal rst_none : std_logic := '0';  -- never asserted: keeps the period check independent of do_reset
  signal ticks_seen : natural := 0;
  signal spacing_ok : boolean := false;
begin
  clk <= not clk after CLK_T / 2;

  -- fast tick: one every 20 clocks
  u_tick : entity work.sample_tick
    generic map (CLK_HZ => 20, FS_HZ => 1)
    port map (clk => clk, rst => rst, tick => tick);

  u_tick_def : entity work.sample_tick
    port map (clk => clk, rst => rst_none, tick => tick_def);

  dut : entity work.motion_estimator
    port map (clk => clk, rst => rst, tick => tick, pos_in => pos_in,
              pos => pos, vel => vel, acc => acc, valid => valid);

  -- tick_period: successive default ticks are exactly 10 000 clocks apart
  period_mon : process
    variable t0 : time;
  begin
    wait until rising_edge(tick_def);
    ticks_seen <= 1;
    t0 := now;
    wait until rising_edge(tick_def);
    ticks_seen <= 2;
    spacing_ok <= (now - t0 = 10_000 * CLK_T);
    wait;
  end process;

  stim : process
    variable p       : signed(31 downto 0);
    variable inc     : signed(31 downto 0);
    variable vel_prev : signed(31 downto 0);

    -- present the next pos_in sample, wait for the estimator to publish it
    procedure step(next_pos : signed(31 downto 0)) is
    begin
      pos_in <= next_pos;
      wait until rising_edge(valid);
      wait for 1 ns;
    end procedure;

    procedure do_reset is
    begin
      wait until rising_edge(clk);
      rst <= '1';
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      rst <= '0';
      pos_in <= (others => '0');
      wait for 1 ns;
    end procedure;
  begin
    do_reset;

    -- const_vel (the velocity step from rest leaves an acc transient that decays
    -- by 15/16 per tick, so |acc| <= 1 is only reached after ~190 ticks)
    p := (others => '0');
    for k in 1 to 300 loop
      p := p + 3;
      step(p);
      assert pos = p report "const_vel: pos /= pos_in" severity error;
      if k > 16 then
        assert vel = to_signed(3 * 256, 32) report "const_vel: vel /= 768 at tick " & integer'image(k) severity error;
      end if;
      if k > 250 then
        assert abs(acc) <= 1 report "const_vel: |acc| > 1 at tick " & integer'image(k) severity error;
      end if;
    end loop;

    -- reset mid-run
    do_reset;
    assert pos = 0 report "reset: pos /= 0" severity error;
    assert vel = 0 report "reset: vel /= 0" severity error;
    assert acc = 0 report "reset: acc /= 0" severity error;

    -- const_acc
    p := (others => '0');
    inc := (others => '0');
    vel_prev := (others => '0');
    for k in 1 to 200 loop
      inc := inc + 1;
      p := p + inc;
      step(p);
      if k > 20 then
        assert vel - vel_prev = to_signed(256, 32)
          report "const_acc: vel step /= 256 at tick " & integer'image(k) severity error;
      end if;
      vel_prev := vel;
    end loop;
    assert abs(to_integer(acc) - 65536) <= 1310
      report "const_acc: acc not within 2% of 65536, got " & integer'image(to_integer(acc)) severity error;

    -- wrap: pos_in crosses 2**31
    do_reset;
    p := to_signed(2**30 - 20, 32) + to_signed(2**30, 32);
    for k in 1 to 40 loop
      p := p + 3;
      step(p);
      if k > 16 then
        assert vel = to_signed(768, 32) report "wrap: vel /= 768 at tick " & integer'image(k) severity error;
      end if;
    end loop;
    assert p < 0 report "wrap: test did not cross the wrap" severity error;

    -- reset mid-run again, after motion
    do_reset;
    assert pos = 0 report "reset2: pos /= 0" severity error;
    assert vel = 0 report "reset2: vel /= 0" severity error;
    assert acc = 0 report "reset2: acc /= 0" severity error;

    -- tick_period: two default ticks arrive at 10 000 and 20 000 clocks from start
    wait for 30_000 * CLK_T;
    assert ticks_seen = 2 report "tick_period: fewer than two ticks seen" severity error;
    assert spacing_ok report "tick_period: spacing /= 10000 clocks" severity error;

    report "tb_motion_estimator done";
    std.env.finish;
  end process;
end architecture;
