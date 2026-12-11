library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One-clock tick every CLK_HZ/FS_HZ clocks. CLK_HZ must be >= FS_HZ
-- (failure otherwise); a CLK_HZ that is not a multiple of FS_HZ gives a
-- warning, since the real rate is then CLK_HZ / floor(CLK_HZ/FS_HZ).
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
  constant PERIOD : positive := maximum(1, CLK_HZ / FS_HZ);
  signal cnt : natural range 0 to PERIOD - 1 := 0;
begin
  assert CLK_HZ >= FS_HZ
    report "sample_tick: CLK_HZ (" & integer'image(CLK_HZ) & ") < FS_HZ (" &
           integer'image(FS_HZ) & ")"
    severity failure;
  assert CLK_HZ mod FS_HZ = 0
    report "sample_tick: CLK_HZ (" & integer'image(CLK_HZ) & ") is not a multiple of FS_HZ (" &
           integer'image(FS_HZ) & "); the tick rate is CLK_HZ / " & integer'image(PERIOD)
    severity warning;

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
