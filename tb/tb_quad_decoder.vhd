library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.tb_util_pkg.all;

entity tb_quad_decoder is
end entity;

architecture sim of tb_quad_decoder is
  constant FILT_CYCLES : positive := 8;
  constant CLK_T       : time := 10 ns;

  signal clk, rst : std_logic := '0';
  signal a_raw, b_raw, z_raw : std_logic := '0';
  signal a_f, b_f, z_f       : std_logic;
  signal z_reset_en, err_clr : std_logic := '0';
  signal pos, pos_raw        : signed(31 downto 0);
  signal err_pulse, err_sticky : std_logic;

  -- second decoder, fed directly (no filter)
  signal a_d, b_d            : std_logic := '0';
  signal pos2, pos_raw2      : signed(31 downto 0);
  signal err_pulse2, err_sticky2 : std_logic;
  signal err_clr2            : std_logic := '0';
begin
  clk <= not clk after CLK_T / 2;

  u_filt : entity work.enc_input_filter
    generic map (FILT_CYCLES => FILT_CYCLES)
    port map (clk => clk, rst => rst, a_in => a_raw, b_in => b_raw, z_in => z_raw,
              a_out => a_f, b_out => b_f, z_out => z_f);

  u_dec : entity work.quad_decoder
    port map (clk => clk, rst => rst, a => a_f, b => b_f, z => z_f,
              z_reset_en => z_reset_en, err_clr => err_clr, pos => pos, pos_raw => pos_raw,
              err_pulse => err_pulse, err_sticky => err_sticky);

  u_dec2 : entity work.quad_decoder
    port map (clk => clk, rst => rst, a => a_d, b => b_d, z => '0',
              z_reset_en => '0', err_clr => err_clr2, pos => pos2, pos_raw => pos_raw2,
              err_pulse => err_pulse2, err_sticky => err_sticky2);

  -- decoder 1 never sees an invalid transition: err_pulse must stay low
  mon : process (clk)
  begin
    if rising_edge(clk) then
      assert err_pulse = '0' report "unexpected err_pulse on main decoder" severity error;
    end if;
  end process;

  stim : process
    variable phase : integer := 0;
    procedure settle is
    begin
      wait for (FILT_CYCLES + 6) * CLK_T;
    end procedure;
  begin
    -- reset with A=B=1 and Z=1 (z_reset_en='1'): no startup count/error/zero
    a_raw <= '1'; b_raw <= '1'; z_raw <= '1'; z_reset_en <= '1';
    phase := 2;
    rst <= '1';
    wait for 5 * CLK_T;
    rst <= '0';
    wait for 30 * CLK_T;
    assert pos = to_signed(0, 32) report "startup: pos /= 0" severity error;
    assert err_sticky = '0' report "startup: spurious sticky" severity error;
    z_raw <= '0';
    settle;
    assert pos = to_signed(0, 32) report "startup: z fall changed pos" severity error;

    -- fwd
    enc_step(a_raw, b_raw, phase, +1, 400, (FILT_CYCLES + 4) * CLK_T);
    settle;
    assert pos = to_signed(400, 32) report "fwd: pos /= 400" severity error;
    assert err_sticky = '0' report "fwd: unexpected error" severity error;

    -- rev
    enc_step(a_raw, b_raw, phase, -1, 1000, (FILT_CYCLES + 4) * CLK_T);
    settle;
    assert pos = to_signed(-600, 32) report "rev: pos /= -600" severity error;
    assert pos_raw = to_signed(-600, 32) report "rev: pos_raw /= -600" severity error;

    -- glitch: 30 ns pulse on A
    a_raw <= not a_raw;
    wait for 30 ns;
    a_raw <= not a_raw;
    settle;
    assert pos = to_signed(-600, 32) report "glitch: pos changed" severity error;
    assert err_sticky = '0' report "glitch: sticky set" severity error;

    -- invalid: both bits change on the same clock
    wait until rising_edge(clk);
    a_d <= '1'; b_d <= '1';
    wait until rising_edge(clk);
    wait for 1 ns;
    assert err_pulse2 = '1' report "invalid: err_pulse not asserted" severity error;
    wait until rising_edge(clk);
    wait for 1 ns;
    assert err_pulse2 = '0' report "invalid: err_pulse wider than one clock" severity error;
    wait for 4 * CLK_T;
    assert err_sticky2 = '1' report "invalid: sticky not set" severity error;
    assert pos2 = to_signed(0, 32) report "invalid: pos changed" severity error;
    err_clr2 <= '1';
    wait for 2 * CLK_T;
    err_clr2 <= '0';
    wait for 2 * CLK_T;
    assert err_sticky2 = '0' report "invalid: err_clr did not clear" severity error;

    -- zreset: disabled first, then enabled
    z_reset_en <= '0';
    z_raw <= '1';
    wait for 30 * CLK_T;
    z_raw <= '0';
    settle;
    assert pos = to_signed(-600, 32) report "zreset: moved while disabled" severity error;
    z_reset_en <= '1';
    z_raw <= '1';
    wait for 30 * CLK_T;
    z_raw <= '0';
    settle;
    assert pos = to_signed(0, 32) report "zreset: pos /= 0" severity error;
    assert pos_raw = to_signed(-600, 32) report "zreset: pos_raw changed by Z" severity error;

    -- max_rate
    enc_step(a_raw, b_raw, phase, +1, 1000, (FILT_CYCLES + 3) * CLK_T);
    settle;
    assert pos = to_signed(1000, 32) report "max_rate: pos /= 1000" severity error;
    assert pos_raw = to_signed(400, 32) report "max_rate: pos_raw /= 400" severity error;

    -- z_while_moving: Z pulses during motion, z_reset_en = '1'. pos restarts at
    -- each Z rising edge; pos_raw keeps counting through every one of them.
    enc_step(a_raw, b_raw, phase, +1, 10, (FILT_CYCLES + 4) * CLK_T);
    wait for 6 * CLK_T;
    z_raw <= '1';  -- Z rises between edges: pos -> 0
    enc_step(a_raw, b_raw, phase, +1, 1, (FILT_CYCLES + 4) * CLK_T);
    z_raw <= '0';
    enc_step(a_raw, b_raw, phase, +1, 25, (FILT_CYCLES + 4) * CLK_T);
    settle;
    assert pos = to_signed(26, 32)
      report "z_while_moving: pos = " & integer'image(to_integer(pos)) & ", expected 26" severity error;
    assert pos_raw = to_signed(436, 32)
      report "z_while_moving: pos_raw = " & integer'image(to_integer(pos_raw)) & ", expected 436" severity error;
    assert err_sticky = '0' report "max_rate: unexpected error" severity error;

    report "tb_quad_decoder done";
    std.env.finish;
  end process;
end architecture;
