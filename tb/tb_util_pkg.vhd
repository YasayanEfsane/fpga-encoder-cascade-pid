library ieee;
use ieee.std_logic_1164.all;

package tb_util_pkg is
  -- Emits n quadrature edges (dir = +1 or -1), one every gap. The encoder
  -- phase (0..3 -> AB = 00,01,11,10) is kept in the caller's variable.
  procedure enc_step(signal a, b : out std_logic;
                     variable phase : inout integer;
                     dir : integer; n : natural; gap : time);
end package;

package body tb_util_pkg is
  procedure enc_step(signal a, b : out std_logic;
                     variable phase : inout integer;
                     dir : integer; n : natural; gap : time) is
  begin
    for i in 1 to n loop
      wait for gap;
      phase := (phase + dir + 4) mod 4;
      case phase is
        when 0      => a <= '0'; b <= '0';
        when 1      => a <= '0'; b <= '1';
        when 2      => a <= '1'; b <= '1';
        when others => a <= '1'; b <= '0';
      end case;
    end loop;
  end procedure;
end package body;
