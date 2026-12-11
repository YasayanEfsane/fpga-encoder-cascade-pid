library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Velocity (Q24.8 counts/sample) and acceleration (Q16.16 counts/sample^2)
-- from position samples. Velocity is the position change over N = 2^VEL_AVG_LOG2
-- samples divided by N; acceleration is a low-passed velocity difference.
-- Velocity and acceleration are differenced from pos_raw_in (the decoder's
-- free-running count, never reset by Z); the pos output latches pos_in (the
-- Z-referenced count). A Z reset therefore moves pos but not vel/acc.
--
-- Three registered stages, started by tick:
--   1 (tick)  d = pos_raw_in - pos_raw_in[k-N] (modular), vel_new = sat(d * 256 / N)
--   2         a_q16 = sat((vel_new - vel) << 8)
--   3         acc = sat(acc + (a_q16 - acc) >> ACC_LPF_SHIFT);
--             pos, vel, acc published together and valid pulses
-- valid therefore rises 3 clocks after tick, and pos/vel/acc change only on
-- the clock valid is high. Ticks must be at least 3 clocks apart.
entity motion_estimator is
  generic (
    VEL_AVG_LOG2  : natural := 4;
    ACC_LPF_SHIFT : natural := 4
  );
  port (
    clk, rst, tick : in  std_logic;
    pos_in         : in  signed(31 downto 0);   -- Z-referenced, published as pos
    pos_raw_in     : in  signed(31 downto 0);   -- free-running, for vel/acc
    pos, vel, acc  : out signed(31 downto 0);
    valid          : out std_logic
  );
end entity;

architecture rtl of motion_estimator is
  constant N : positive := 2 ** VEL_AVG_LOG2;
  type hist_t is array (0 to N - 1) of word_t;
  signal hist    : hist_t := (others => (others => '0'));
  signal pos_r, vel_r, acc_r : word_t := (others => '0');
  signal valid_r : std_logic := '0';

  -- pipeline
  signal s1, s2         : std_logic := '0';   -- stage enables
  signal pos_1, pos_2   : word_t := (others => '0');
  signal vel_1, vel_2   : word_t := (others => '0');
  signal aq_2           : word_t := (others => '0');
begin
  pos   <= pos_r;
  vel   <= vel_r;
  acc   <= acc_r;
  valid <= valid_r;

  process (clk)
    variable d       : word_t;
    variable acc_new : signed(33 downto 0);
  begin
    if rising_edge(clk) then
      if rst = '1' then
        hist  <= (others => (others => '0'));
        pos_r <= (others => '0');
        vel_r <= (others => '0');
        acc_r <= (others => '0');
        valid_r <= '0';
        s1 <= '0'; s2 <= '0';
        pos_1 <= (others => '0'); pos_2 <= (others => '0');
        vel_1 <= (others => '0'); vel_2 <= (others => '0');
        aq_2  <= (others => '0');
      else
        s1 <= tick;
        s2 <= s1;
        valid_r <= s2;

        -- stage 1
        if tick = '1' then
          d := pos_raw_in - hist(N - 1);  -- modular: position wraps, differences stay valid
          vel_1 <= sat32(shift_right(shift_left(resize(d, 40), 8), VEL_AVG_LOG2));
          pos_1 <= pos_in;
          hist  <= pos_raw_in & hist(0 to N - 2);
        end if;

        -- stage 2 (vel_r is still the previously published velocity)
        if s1 = '1' then
          aq_2  <= sat32(shift_left(resize(vel_1, 41) - resize(vel_r, 41), 8));
          vel_2 <= vel_1;
          pos_2 <= pos_1;
        end if;

        -- stage 3: publish
        if s2 = '1' then
          acc_new := resize(acc_r, 34)
                     + shift_right(resize(aq_2, 34) - resize(acc_r, 34), ACC_LPF_SHIFT);
          acc_r <= sat32(acc_new);
          vel_r <= vel_2;
          pos_r <= pos_2;
        end if;
      end if;
    end if;
  end process;
end architecture;
