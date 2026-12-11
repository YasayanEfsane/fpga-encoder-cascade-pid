library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

entity tb_pid_core is
end entity;

architecture sim of tb_pid_core is
  constant CLK_T : time := 10 ns;
  constant ONE   : integer := 65536;  -- 1.0 in Q16.16

  signal clk, rst, start, done : std_logic := '0';
  signal wrap                  : std_logic := '0';
  signal r, y, ff, kp, ki, kd  : signed(31 downto 0) := (others => '0');
  signal i_in, yprev_in        : signed(31 downto 0) := (others => '0');
  signal u_max                 : natural := 1_000_000;
  signal u, i_out, yprev_out   : signed(31 downto 0);
begin
  clk <= not clk after CLK_T / 2;

  dut : entity work.pid_core
    port map (clk => clk, rst => rst, start => start, wrap => wrap,
              r => r, y => y, ff => ff, kp => kp, ki => ki, kd => kd,
              u_max => u_max, i_in => i_in, yprev_in => yprev_in,
              u => u, i_out => i_out, yprev_out => yprev_out, done => done);

  stim : process
    variable clocks : natural;
    variable seen   : boolean;
    variable pulses : natural;

    -- all inputs back to zero, u_max large
    procedure clear is
    begin
      r <= (others => '0'); y <= (others => '0'); ff <= (others => '0');
      kp <= (others => '0'); ki <= (others => '0'); kd <= (others => '0');
      i_in <= (others => '0'); yprev_in <= (others => '0');
      u_max <= 1_000_000; wrap <= '0';
      wait until rising_edge(clk);
    end procedure;

    -- pulse start for one clock, wait for done, report latency in clocks
    procedure run(variable lat : out natural; variable seen : out boolean) is
      variable n : natural := 0;
    begin
      start <= '1';
      wait until rising_edge(clk);
      start <= '0';
      while done /= '1' and n < 50 loop
        wait until rising_edge(clk);
        n := n + 1;
      end loop;
      seen := (done = '1');  -- sampled just after the edge: done is one clock wide
      lat := n;
      wait for 1 ns;
    end procedure;

    procedure check(name : string; exp_u, exp_i, exp_yp : integer) is
    begin
      run(clocks, seen);
      assert seen report name & ": done never asserted" severity error;
      assert clocks <= 16 report name & ": latency > 16 clocks" severity error;
      assert u = to_signed(exp_u, 32)
        report name & ": u = " & integer'image(to_integer(u)) & ", expected " & integer'image(exp_u) severity error;
      assert i_out = to_signed(exp_i, 32)
        report name & ": i_out = " & integer'image(to_integer(i_out)) & ", expected " & integer'image(exp_i) severity error;
      assert yprev_out = to_signed(exp_yp, 32)
        report name & ": yprev_out = " & integer'image(to_integer(yprev_out)) & ", expected " & integer'image(exp_yp) severity error;
    end procedure;
  begin
    rst <= '1';
    wait until rising_edge(clk);
    wait until rising_edge(clk);
    rst <= '0';
    wait until rising_edge(clk);

    -- p_only: kp = 2.0, e = 60 -> 120
    clear; kp <= to_signed(2 * ONE, 32); r <= to_signed(100, 32); y <= to_signed(40, 32);
    wait until rising_edge(clk);
    check("p_only", 120, 0, 40);

    -- i_only: ki = 0.5, e = 10, i_in = 7 -> i_out = 12, u = 12
    clear; ki <= to_signed(ONE / 2, 32); r <= to_signed(10, 32); i_in <= to_signed(7, 32);
    wait until rising_edge(clk);
    check("i_only", 12, 12, 0);

    -- d_only: kd = 1.0, y = 50, yprev = 30, r = 50 -> u = -20
    clear; kd <= to_signed(ONE, 32); y <= to_signed(50, 32); yprev_in <= to_signed(30, 32);
    r <= to_signed(50, 32);
    wait until rising_edge(clk);
    check("d_only", -20, 0, 50);

    -- ff: gains 0, ff = 33 -> u = 33
    clear; ff <= to_signed(33, 32);
    wait until rising_edge(clk);
    check("ff", 33, 0, 0);

    -- sat: kp = 10.0, e = 1000, u_max = 2375 -> u = 2375, integrator untouched
    clear; kp <= to_signed(10 * ONE, 32); r <= to_signed(1000, 32); u_max <= 2375;
    wait until rising_edge(clk);
    check("sat", 2375, 0, 0);

    -- anti_windup: ki = kp = 1.0, e = 500, i_in = 2000 -> i_out kept, u = 2375
    clear; kp <= to_signed(ONE, 32); ki <= to_signed(ONE, 32); r <= to_signed(500, 32);
    i_in <= to_signed(2000, 32); u_max <= 2375;
    wait until rising_edge(clk);
    check("anti_windup", 2375, 2000, 0);

    -- unwind: same with e = -500 -> i_out = 1500, u = -500 + 1500 = 1000
    r <= to_signed(-500, 32);
    wait until rising_edge(clk);
    check("unwind", 1000, 1500, 0);

    -- overflow: kp = WORD_MAX, e = WORD_MAX/2 -> u = +u_max (no wrap)
    clear; kp <= WORD_MAX; r <= WORD_MAX / 2;
    wait until rising_edge(clk);
    check("overflow", 1_000_000, 0, 0);

    -- neg_overflow: kp = WORD_MAX, e = -(WORD_MAX/2) -> u = -u_max
    r <= -(WORD_MAX / 2);
    wait until rising_edge(clk);
    check("neg_overflow", -1_000_000, 0, 0);

    -- d_sat: y - yprev saturates to +WORD_MAX, D = -WORD_MAX, u = -u_max
    clear; kd <= WORD_MAX; y <= WORD_MAX; yprev_in <= WORD_MIN; r <= WORD_MAX;
    wait until rising_edge(clk);
    check("d_sat", -1_000_000, 0, 2147483647);

    -- d_negsat: prod = WORD_MIN, so D = -prod must saturate to WORD_MAX (a wrapping negate gives WORD_MIN)
    clear; kd <= WORD_MAX; y <= WORD_MIN; yprev_in <= WORD_MAX;
    wait until rising_edge(clk);
    check("d_negsat", 1_000_000, 0, -2147483647 - 1);

    -- wrap_e: wrap = '1', r = WORD_MIN + 5, y = WORD_MAX - 4 -> e = +10 (modular), u = 10
    clear; kp <= to_signed(ONE, 32); r <= WORD_MIN + 5; y <= WORD_MAX - 4; wrap <= '1';
    wait until rising_edge(clk);
    check("wrap_e", 10, 0, 2147483647 - 4);

    -- wrap_d: wrap = '1', y = WORD_MIN + 2, yprev = WORD_MAX - 1 -> y - yprev = +4, D = -4
    clear; kd <= to_signed(ONE, 32); r <= WORD_MIN + 2; y <= WORD_MIN + 2;
    yprev_in <= WORD_MAX - 1; wrap <= '1';
    wait until rising_edge(clk);
    check("wrap_d", -4, 0, -2147483647 + 1);

    -- nowrap: same operands as wrap_e with wrap = '0' -> e saturates to WORD_MIN, u = -u_max
    clear; kp <= to_signed(ONE, 32); r <= WORD_MIN + 5; y <= WORD_MAX - 4; wrap <= '0';
    wait until rising_edge(clk);
    check("nowrap", -1_000_000, 0, 2147483647 - 4);

    -- sample_on_start: every input changes on the clock after start; result must be unchanged
    -- e = 60: P = 120, I = 30 -> i_out = 37, D = -(40 - 30) = -10, ff = 5 -> u = 152
    clear; kp <= to_signed(2 * ONE, 32); ki <= to_signed(ONE / 2, 32); kd <= to_signed(ONE, 32);
    r <= to_signed(100, 32); y <= to_signed(40, 32); yprev_in <= to_signed(30, 32);
    ff <= to_signed(5, 32); i_in <= to_signed(7, 32);
    wait until rising_edge(clk);
    start <= '1';
    wait until rising_edge(clk);
    start <= '0';
    kp <= to_signed(-3 * ONE, 32); ki <= to_signed(9 * ONE, 32); kd <= to_signed(7 * ONE, 32);
    r <= to_signed(-900, 32); y <= to_signed(800, 32); yprev_in <= to_signed(-50, 32);
    ff <= to_signed(-77, 32); i_in <= to_signed(1234, 32); u_max <= 10;
    pulses := 0;
    for k in 1 to 20 loop
      wait until rising_edge(clk);
      if done = '1' then pulses := pulses + 1; end if;
    end loop;
    assert pulses = 1 report "sample_on_start: done pulse count /= 1" severity error;
    assert u = to_signed(152, 32) report "sample_on_start: u = " & integer'image(to_integer(u)) severity error;
    assert i_out = to_signed(37, 32) report "sample_on_start: i_out wrong" severity error;
    assert yprev_out = to_signed(40, 32) report "sample_on_start: yprev_out wrong" severity error;

    -- busy_start: a second start while busy is ignored (single done, same result)
    clear; kp <= to_signed(2 * ONE, 32); ki <= to_signed(ONE / 2, 32); kd <= to_signed(ONE, 32);
    r <= to_signed(100, 32); y <= to_signed(40, 32); yprev_in <= to_signed(30, 32);
    ff <= to_signed(5, 32); i_in <= to_signed(7, 32);
    wait until rising_edge(clk);
    start <= '1';
    wait until rising_edge(clk);
    start <= '0';
    wait until rising_edge(clk);
    r <= to_signed(-900, 32); y <= to_signed(800, 32);  -- would change the result if resampled
    start <= '1';  -- busy
    wait until rising_edge(clk);
    start <= '0';
    pulses := 0;
    for k in 1 to 30 loop
      wait until rising_edge(clk);
      if done = '1' then pulses := pulses + 1; end if;
    end loop;
    assert pulses = 1 report "busy_start: done pulse count /= 1" severity error;
    assert u = to_signed(152, 32) report "busy_start: u = " & integer'image(to_integer(u)) severity error;
    assert i_out = to_signed(37, 32) report "busy_start: i_out wrong" severity error;
    assert yprev_out = to_signed(40, 32) report "busy_start: yprev_out wrong" severity error;

    -- latency: done within 16 clocks and a one-clock pulse
    clear; kp <= to_signed(ONE, 32); r <= to_signed(5, 32);
    wait until rising_edge(clk);
    run(clocks, seen);
    assert seen report "latency: done never asserted" severity error;
    assert clocks <= 16 report "latency: done later than 16 clocks" severity error;
    assert done = '0' report "latency: done is not a single-clock pulse" severity error;
    report "latency: done after " & integer'image(clocks) & " clocks" severity note;

    report "tb_pid_core done";
    std.env.finish;
  end process;
end architecture;
