library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Waveform demo, not a self-checking test (the unit test is tb_quad_decoder).
-- Drives the encoder front end, enc_input_filter -> quad_decoder, with a short
-- hand-made A/B/Z sequence for report screenshots. In Vivado it opens with
-- vivado/waves/demo_encoder.wcfg (simulation set sim_encoder). The phase
-- signal names what is happening:
--   FORWARD  8 edges 00 -> 01 -> 11 -> 10 (B leads A): pos counts up by one per edge
--   GLITCH   a 30 ns spike on A, shorter than the 8-clock (80 ns) filter: ignored
--   REVERSE  5 edges the other way: pos counts down
--   INDEX    Z pulse with z_reset_en = '1': pos restarts at 0, pos_raw keeps counting
--   INVALID  A and B change together (a skipped state): err_pulse and err_sticky
--   CLEAR    err_clr clears err_sticky
entity demo_encoder is
end entity;

architecture sim of demo_encoder is
  constant CLK_T  : time := 10 ns;
  constant EDGE_T : time := 400 ns;   -- time between encoder edges

  type phase_t is (RESET, FORWARD, GLITCH, REVERSE, INDEX, INVALID, CLEAR, IDLE);
  signal phase : phase_t := RESET;

  signal running             : boolean := true;
  signal clk                 : std_logic := '0';
  signal rst                 : std_logic := '1';
  signal enc_a, enc_b, enc_z : std_logic := '0';
  signal z_reset_en, err_clr : std_logic := '0';
  signal a_f, b_f, z_f       : std_logic;
  signal pos, pos_raw        : signed(31 downto 0);
  signal err_pulse, err_sticky : std_logic;
begin
  clk <= not clk after CLK_T / 2 when running;

  filt : entity work.enc_input_filter
    generic map (FILT_CYCLES => 8)
    port map (clk => clk, rst => rst, a_in => enc_a, b_in => enc_b, z_in => enc_z,
              a_out => a_f, b_out => b_f, z_out => z_f);

  dec : entity work.quad_decoder
    port map (clk => clk, rst => rst, a => a_f, b => b_f, z => z_f,
              z_reset_en => z_reset_en, err_clr => err_clr,
              pos => pos, pos_raw => pos_raw,
              err_pulse => err_pulse, err_sticky => err_sticky);

  stim : process
    variable k : integer := 0;   -- quadrature state index; (A, B) = 00, 01, 11, 10

    procedure put(n : integer) is
    begin
      case n mod 4 is
        when 0      => enc_a <= '0'; enc_b <= '0';
        when 1      => enc_a <= '0'; enc_b <= '1';
        when 2      => enc_a <= '1'; enc_b <= '1';
        when others => enc_a <= '1'; enc_b <= '0';
      end case;
    end procedure;
  begin
    wait for 200 ns;
    wait until rising_edge(clk);
    rst <= '0';
    wait for 400 ns;                    -- filter seeding and decoder start-up window

    phase <= FORWARD;
    for i in 1 to 8 loop
      k := k + 1; put(k);
      wait for EDGE_T;
    end loop;

    phase <= GLITCH;                    -- A is low here (state 0)
    wait for 150 ns;
    enc_a <= '1';
    wait for 30 ns;
    enc_a <= '0';
    wait for EDGE_T;

    phase <= REVERSE;
    for i in 1 to 5 loop
      k := k - 1; put(k);
      wait for EDGE_T;
    end loop;

    phase <= INDEX;                     -- Z is high during one quadrature state
    z_reset_en <= '1';
    k := k + 1; put(k); enc_z <= '1';
    wait for EDGE_T;
    for i in 1 to 3 loop
      k := k + 1; put(k); enc_z <= '0';
      wait for EDGE_T;
    end loop;
    z_reset_en <= '0';

    phase <= INVALID;                   -- skip a state: A and B change together
    k := k + 2; put(k);
    wait for EDGE_T;

    phase <= CLEAR;
    err_clr <= '1';
    wait for 100 ns;
    err_clr <= '0';
    wait for EDGE_T;

    phase <= IDLE;
    wait for 300 ns;
    running <= false;                   -- clock stops: "run all" ends here
    wait;
  end process;
end architecture;
