library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Velocity (Q24.8 counts/sample) and acceleration (Q16.16 counts/sample^2)
-- from position samples. Velocity is the position change over N = 2^VEL_AVG_LOG2
-- samples divided by N; acceleration is a low-passed velocity difference.
entity motion_estimator is
  generic (
    VEL_AVG_LOG2  : natural := 4;
    ACC_LPF_SHIFT : natural := 4
  );
  port (
    clk, rst, tick : in  std_logic;
    pos_in         : in  signed(31 downto 0);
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
begin
  pos   <= pos_r;
  vel   <= vel_r;
  acc   <= acc_r;
  valid <= valid_r;

  process (clk)
    variable d       : word_t;
    variable vel_new : word_t;
    variable a_raw   : word_t;
    variable a_q16   : word_t;
    variable acc_new : signed(33 downto 0);
  begin
    if rising_edge(clk) then
      valid_r <= tick;
      if rst = '1' then
        hist  <= (others => (others => '0'));
        pos_r <= (others => '0');
        vel_r <= (others => '0');
        acc_r <= (others => '0');
        valid_r <= '0';
      elsif tick = '1' then
        d := pos_in - hist(N - 1);  -- modular: position wraps, differences stay valid
        vel_new := sat32(shift_right(shift_left(resize(d, 40), 8), VEL_AVG_LOG2));
        a_raw   := sat_sub(vel_new, vel_r);
        a_q16   := sat32(shift_left(resize(a_raw, 40), 8));
        acc_new := resize(acc_r, 34)
                   + shift_right(resize(a_q16, 34) - resize(acc_r, 34), ACC_LPF_SHIFT);
        hist  <= pos_in & hist(0 to N - 2);
        pos_r <= pos_in;
        vel_r <= vel_new;
        acc_r <= sat32(acc_new);
      end if;
    end if;
  end process;
end architecture;
