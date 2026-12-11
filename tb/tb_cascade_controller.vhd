library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

entity tb_cascade_controller is
end entity;

architecture sim of tb_cascade_controller is
  constant CLK_T    : time    := 10 ns;
  constant ONE      : integer := 65536;  -- 1.0 in Q16.16
  constant VEL_MAX  : natural := 40 * 256;
  constant ACC_MAX  : natural := 65536;
  constant DUTY_MAX : natural := 2375;

  signal clk, rst, start, ctrl_valid : std_logic := '0';
  signal mode : std_logic_vector(1 downto 0) := "00";
  signal pos_ref, vel_ref, acc_ref, pos, vel, acc : signed(31 downto 0) := (others => '0');
  signal kp_pos, ki_pos, kd_pos : signed(31 downto 0) := (others => '0');
  signal kp_vel, ki_vel, kd_vel : signed(31 downto 0) := (others => '0');
  signal kp_acc, ki_acc, kd_acc : signed(31 downto 0) := (others => '0');
  signal duty, vel_sp, acc_sp   : signed(31 downto 0);
begin
  clk <= not clk after CLK_T / 2;

  dut : entity work.cascade_controller
    generic map (VEL_MAX => VEL_MAX, ACC_MAX => ACC_MAX, DUTY_MAX => DUTY_MAX)
    port map (clk => clk, rst => rst, start => start, mode => mode,
              pos_ref => pos_ref, vel_ref => vel_ref, acc_ref => acc_ref,
              pos => pos, vel => vel, acc => acc,
              kp_pos => kp_pos, ki_pos => ki_pos, kd_pos => kd_pos,
              kp_vel => kp_vel, ki_vel => ki_vel, kd_vel => kd_vel,
              kp_acc => kp_acc, ki_acc => ki_acc, kd_acc => kd_acc,
              duty => duty, vel_sp => vel_sp, acc_sp => acc_sp,
              ctrl_valid => ctrl_valid);

  stim : process
    variable clocks : natural;
    variable seen   : boolean;

    -- all refs, measurements and gains back to zero
    procedure clear is
    begin
      pos_ref <= (others => '0'); vel_ref <= (others => '0'); acc_ref <= (others => '0');
      pos <= (others => '0'); vel <= (others => '0'); acc <= (others => '0');
      kp_pos <= (others => '0'); ki_pos <= (others => '0'); kd_pos <= (others => '0');
      kp_vel <= (others => '0'); ki_vel <= (others => '0'); kd_vel <= (others => '0');
      kp_acc <= (others => '0'); ki_acc <= (others => '0'); kd_acc <= (others => '0');
      wait until rising_edge(clk);
    end procedure;

    -- one start; count clocks to ctrl_valid (a one-clock pulse)
    procedure run(m : std_logic_vector(1 downto 0)) is
      variable n : natural := 0;
    begin
      mode <= m;
      wait until rising_edge(clk);
      start <= '1';
      wait until rising_edge(clk);
      start <= '0';
      while ctrl_valid /= '1' and n < 100 loop
        wait until rising_edge(clk);
        n := n + 1;
      end loop;
      seen := (ctrl_valid = '1');
      clocks := n;
      wait for 1 ns;
      assert seen report "ctrl_valid never asserted" severity error;
      assert clocks <= 64
        report "latency " & integer'image(clocks) & " clocks > 64" severity error;
      wait until rising_edge(clk);
      assert ctrl_valid = '0' report "ctrl_valid wider than one clock" severity error;
      wait until rising_edge(clk);
    end procedure;

    procedure expect(name : string; sig : signed(31 downto 0); exp : integer) is
    begin
      assert sig = to_signed(exp, 32)
        report name & " = " & integer'image(to_integer(sig)) & ", expected " & integer'image(exp)
        severity error;
    end procedure;
  begin
    rst <= '1';
    wait until rising_edge(clk);
    wait until rising_edge(clk);
    rst <= '0';
    wait until rising_edge(clk);

    -- off: mode 00 with nonzero refs -> duty 0, valid still pulses
    clear;
    pos_ref <= to_signed(100, 32); vel_ref <= to_signed(500, 32); acc_ref <= to_signed(1000, 32);
    kp_pos <= to_signed(ONE, 32); kp_vel <= to_signed(ONE, 32); kp_acc <= to_signed(ONE, 32);
    run("00");
    expect("off duty", duty, 0);

    -- acc_mode: kp_acc = 655, acc_ref = 10.0 (clamped to ACC_MAX) -> duty = mul_q16(655, 65536)
    clear;
    kp_acc <= to_signed(655, 32); acc_ref <= to_signed(65536 * 10, 32);
    run("01");
    expect("acc_mode acc_sp", acc_sp, 65536);
    expect("acc_mode duty", duty, to_integer(mul_q16(to_signed(655, 32), to_signed(65536, 32))));
    expect("acc_mode duty (655)", duty, 655);

    -- vel_mode: kp_vel = 1.0, vel_ref = 512 -> vel_sp = acc_sp = 512
    clear;
    kp_vel <= to_signed(ONE, 32); vel_ref <= to_signed(512, 32);
    run("10");
    expect("vel_mode vel_sp", vel_sp, 512);
    expect("vel_mode acc_sp", acc_sp, 512);
    expect("vel_mode duty", duty, 0);          -- kp_acc = 0

    -- pos_mode: kp_pos = 1.0, pos_ref = 100, vel_ref = 20 -> vel_sp = 120; then follow the chain
    clear;
    kp_pos <= to_signed(ONE, 32); pos_ref <= to_signed(100, 32); vel_ref <= to_signed(20, 32);
    kp_vel <= to_signed(ONE, 32); kp_acc <= to_signed(ONE, 32);
    run("11");
    report "pos_mode: ctrl_valid after " & integer'image(clocks) & " clocks" severity note;
    expect("pos_mode vel_sp", vel_sp, 120);
    expect("pos_mode acc_sp", acc_sp, 120);
    expect("pos_mode duty", duty, 120);

    -- pos_wrap: pos_ref and pos straddle +-2**31. The position loop uses a modular
    -- error: pos_ref = WORD_MIN + 5, pos = WORD_MAX - 4 -> e = +10 -> vel_sp = 10.
    clear;
    kp_pos <= to_signed(ONE, 32); pos_ref <= WORD_MIN + 5; pos <= WORD_MAX - 4;
    kp_vel <= to_signed(ONE, 32); kp_acc <= to_signed(ONE, 32);
    run("11");
    expect("pos_wrap vel_sp", vel_sp, 10);
    expect("pos_wrap acc_sp", acc_sp, 10);
    expect("pos_wrap duty", duty, 10);
    -- and the other way: pos_ref = WORD_MAX - 4, pos = WORD_MIN + 5 -> e = -10
    pos_ref <= WORD_MAX - 4; pos <= WORD_MIN + 5;
    run("11");
    expect("pos_wrap neg vel_sp", vel_sp, -10);

    -- vel_nowrap: the velocity loop still saturates. vel_sp = VEL_MAX, vel = WORD_MIN:
    -- e saturates to +WORD_MAX (a wrapping error would be negative) -> acc_sp = +ACC_MAX.
    clear;
    kp_vel <= to_signed(ONE, 32); vel_ref <= to_signed(VEL_MAX, 32); vel <= WORD_MIN;
    run("10");
    expect("vel_nowrap acc_sp", acc_sp, ACC_MAX);

    -- ff_limit: large position error -> vel_sp = VEL_MAX
    clear;
    kp_pos <= to_signed(ONE, 32); pos_ref <= to_signed(1_000_000, 32);
    run("11");
    expect("ff_limit vel_sp", vel_sp, VEL_MAX);

    -- duty saturates at DUTY_MAX
    clear;
    kp_acc <= to_signed(ONE, 32); acc_ref <= to_signed(60000, 32);
    run("01");
    expect("duty clamp", duty, DUTY_MAX);

    -- mode_switch. With kp_vel = kd_vel = 0, ff = acc_ref = 0, kp_acc = 1.0 and kd_acc = 0 the
    -- acc_sp output equals the velocity-loop integrator; ki_vel*e = 1.0 * 10 = 10 per start.
    clear;
    ki_vel <= to_signed(ONE, 32); vel_ref <= to_signed(10, 32); kp_acc <= to_signed(ONE, 32);
    for k in 1 to 20 loop
      run("10");
    end loop;
    expect("mode_switch accumulated", acc_sp, 200);
    -- 10 -> 11: the vel loop stays active, so its integrator is NOT cleared
    -- (pos loop is newly active but has zero gains, so vel_sp = ff = vel_ref).
    run("11");
    expect("mode_switch 10->11 kept", acc_sp, 210);
    -- 11 -> 01: vel loop inactive; acc_sp = clamp(acc_ref) = 0
    run("01");
    expect("mode_switch mode 01 acc_sp", acc_sp, 0);
    -- 01 -> 10: vel loop newly active -> bank cleared -> single step only
    run("10");
    expect("mode_switch cleared", acc_sp, 10);
    run("10");
    expect("mode_switch regrows", acc_sp, 20);
    -- after mode 00 the vel loop is newly active again: integrator restarts from one step
    run("00");
    expect("off duty after switch", duty, 0);
    run("10");
    expect("mode_switch after off", acc_sp, 10);

    -- derivative seeding: kd_vel /= 0, constant nonzero vel, switch 01 -> 10.
    -- yprev is seeded with the current vel, so the first start has D = 0.
    clear;
    kd_vel <= to_signed(ONE, 32); kp_acc <= to_signed(ONE, 32);
    vel <= to_signed(300, 32);
    run("01");
    run("10");
    expect("no derivative kick", acc_sp, 0);

    report "tb_cascade_controller done";
    std.env.finish;
  end process;
end architecture;
