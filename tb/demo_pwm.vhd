library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Waveform demo, not a self-checking test (the unit test is tb_pwm_gen).
-- pwm_gen at 100 MHz / 20 kHz: PWM_TOP = 2500, one period = 5000 clocks = 50 us.
-- The duty steps +50 % -> +80 % -> -20 % -> 0, each change in the middle of a
-- period. The running period finishes unchanged and the new value takes effect
-- at the next boundary (cnt = 0), where pwm is low, so DIR only changes while
-- the output is off. In Vivado it opens with vivado/waves/demo_pwm.wcfg
-- (simulation set sim_pwm); the internal counter is plotted as a triangle.
entity demo_pwm is
end entity;

architecture sim of demo_pwm is
  constant CLK_T  : time := 10 ns;
  constant PERIOD : time := 50 us;

  type phase_t is (RESET, DUTY_P50, DUTY_P80, DUTY_N20, DUTY_OFF);
  signal phase : phase_t := RESET;

  signal running  : boolean := true;
  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal duty     : signed(31 downto 0) := (others => '0');
  signal pwm, dir : std_logic;
begin
  clk <= not clk after CLK_T / 2 when running;

  dut : entity work.pwm_gen
    generic map (CLK_HZ => 100_000_000, PWM_HZ => 20_000)
    port map (clk => clk, rst => rst, duty => duty, pwm => pwm, dir => dir);

  stim : process
  begin
    wait for 100 ns;
    wait until rising_edge(clk);
    rst <= '0';

    phase <= DUTY_P50;
    duty  <= to_signed(1250, 32);       -- +50 %
    wait for 2 * PERIOD + PERIOD / 2;   -- change mid-period

    phase <= DUTY_P80;
    duty  <= to_signed(2000, 32);       -- +80 %
    wait for 2 * PERIOD;

    phase <= DUTY_N20;
    duty  <= to_signed(-500, 32);       -- -20 %: DIR flips at the next boundary
    wait for 2 * PERIOD;

    phase <= DUTY_OFF;
    duty  <= to_signed(0, 32);
    wait for PERIOD + PERIOD / 2;
    running <= false;                   -- clock stops: "run all" ends here
    wait;
  end process;
end architecture;
