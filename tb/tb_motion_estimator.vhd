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
  signal pos_raw_in : signed(31 downto 0) := (others => '0');
  signal pos, vel, acc : signed(31 downto 0);
  signal valid    : std_logic;

  -- default-generics tick generator, for the period check
  signal tick_def : std_logic;
  signal rst_none : std_logic := '0';  -- never asserted: keeps the period check independent of do_reset
  signal ticks_seen : natural := 0;
  signal spacing_ok : boolean := false;

  -- valid timing monitor results
  signal lat_worst  : natural := 0;    -- max clocks from tick rise to valid rise
  signal lat_n      : natural := 0;    -- number of tick -> valid pairs measured
  signal sync_bad   : natural := 0;    -- clocks where pos/vel/acc changed without valid
begin
  clk <= not clk after CLK_T / 2;

  -- fast tick: one every 20 clocks
  u_tick : entity work.sample_tick
    generic map (CLK_HZ => 20, FS_HZ => 1)
    port map (clk => clk, rst => rst, tick => tick);

  u_tick_def : entity work.sample_tick
    port map (clk => clk, rst => rst_none, tick => tick_def);

  dut : entity work.motion_estimator
    port map (clk => clk, rst => rst, tick => tick, pos_in => pos_in, pos_raw_in => pos_raw_in,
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

  -- valid_timing: valid rises at most 4 clocks after tick, and pos/vel/acc
  -- only ever change on a clock where valid is high (published together).
  vmon : process (clk)
    variable counting : boolean := false;
    variable n        : natural := 0;
    variable pp, vp, ap : signed(31 downto 0) := (others => '0');
  begin
    if rising_edge(clk) then
      if rst = '1' then
        counting := false;
      else
        if counting then
          n := n + 1;
          if valid = '1' then
            counting := false;
            if n > lat_worst then lat_worst <= n; end if;
            lat_n <= lat_n + 1;
          end if;
        end if;
        if tick = '1' then
          counting := true;
          n := 0;
        end if;
      end if;
      if (pos /= pp or vel /= vp or acc /= ap) and valid /= '1' and rst = '0' then
        sync_bad <= sync_bad + 1;
      end if;
      pp := pos; vp := vel; ap := acc;
    end if;
  end process;

  stim : process
    variable p       : signed(31 downto 0);
    variable inc     : signed(31 downto 0);
    variable vel_prev : signed(31 downto 0);

    -- present the next sample (pos_in = pos_raw_in, as with no Z reset), wait
    -- for the estimator to publish it
    procedure step(next_pos : signed(31 downto 0)) is
    begin
      pos_in <= next_pos;
      pos_raw_in <= next_pos;
      wait until rising_edge(valid);
      wait for 1 ns;
    end procedure;

    -- present different Z-referenced and raw samples
    procedure step2(next_pos, next_raw : signed(31 downto 0)) is
    begin
      pos_in <= next_pos;
      pos_raw_in <= next_raw;
      wait until rising_edge(valid);
      wait for 1 ns;
    end procedure;
    variable q        : signed(31 downto 0);
    variable acc_prev : signed(31 downto 0);

    procedure do_reset is
    begin
      wait until rising_edge(clk);
      rst <= '1';
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      rst <= '0';
      pos_in <= (others => '0');
      pos_raw_in <= (others => '0');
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

    -- z_step: pos_raw_in keeps a constant slope of 3 while pos_in jumps to 0 (a Z
    -- reset) and then follows at the same slope. pos follows pos_in; vel stays
    -- exactly 768 and acc does not move.
    do_reset;
    p := (others => '0');
    for k in 1 to 300 loop          -- settle: vel = 768, acc decayed
      p := p + 3;
      step(p);
    end loop;
    acc_prev := acc;
    q := to_signed(1234, 32);       -- pos_in before the jump: unrelated to p
    for k in 1 to 40 loop
      p := p + 3;
      if k = 10 then q := (others => '0'); else q := q + 3; end if;
      step2(q, p);
      assert pos = q report "z_step: pos /= pos_in at tick " & integer'image(k) severity error;
      assert vel = to_signed(768, 32)
        report "z_step: vel = " & integer'image(to_integer(vel)) & " at tick " & integer'image(k) severity error;
      assert acc = acc_prev
        report "z_step: acc moved to " & integer'image(to_integer(acc)) & " at tick " & integer'image(k) severity error;
    end loop;

    -- reset mid-run again, after motion
    do_reset;
    assert pos = 0 report "reset2: pos /= 0" severity error;
    assert vel = 0 report "reset2: vel /= 0" severity error;
    assert acc = 0 report "reset2: acc /= 0" severity error;

    -- tick_period: two default ticks arrive at 10 000 and 20 000 clocks from start
    wait for 30_000 * CLK_T;
    assert ticks_seen = 2 report "tick_period: fewer than two ticks seen" severity error;
    assert spacing_ok report "tick_period: spacing /= 10000 clocks" severity error;

    -- valid_timing results (gathered over every step above)
    report "valid_timing: worst tick -> valid " & integer'image(lat_worst) &
           " clocks over " & integer'image(lat_n) & " samples" severity note;
    assert lat_n > 500 report "valid_timing: too few samples measured" severity error;
    assert lat_worst <= 4 report "valid_timing: valid later than 4 clocks after tick" severity error;
    assert sync_bad = 0
      report "valid_timing: pos/vel/acc changed without valid on " &
             integer'image(sync_bad) & " clocks" severity error;

    report "tb_motion_estimator done";
    std.env.finish;
  end process;
end architecture;
