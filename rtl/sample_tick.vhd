library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One-clock tick every CLK_HZ/FS_HZ clocks.
entity sample_tick is
  generic (
    CLK_HZ : positive := 100_000_000;
    FS_HZ  : positive := 10_000
  );
  port (
    clk, rst : in  std_logic;
    tick     : out std_logic
  );
end entity;

architecture rtl of sample_tick is
  constant PERIOD : positive := CLK_HZ / FS_HZ;
  signal cnt : natural range 0 to PERIOD - 1 := 0;
begin
  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        cnt  <= 0;
        tick <= '0';
      elsif cnt = PERIOD - 1 then
        cnt  <= 0;
        tick <= '1';
      else
        cnt  <= cnt + 1;
        tick <= '0';
      end if;
    end if;
  end process;
end architecture;
