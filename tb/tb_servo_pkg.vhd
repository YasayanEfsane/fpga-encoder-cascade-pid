library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

entity tb_servo_pkg is
end entity;

architecture sim of tb_servo_pkg is
begin
  process
  begin
    assert sat_add(WORD_MAX, to_signed(1, 32)) = WORD_MAX report "sat_add overflow" severity error;
    assert sat_sub(WORD_MIN, to_signed(1, 32)) = WORD_MIN report "sat_sub underflow" severity error;
    assert mul_q16(to_signed(3 * 65536, 32), to_signed(2 * 65536, 32)) = to_signed(6 * 65536, 32)
      report "mul_q16 3*2" severity error;
    assert mul_q16(to_signed(1, 32), to_signed(32768, 32)) = to_signed(1, 32)
      report "mul_q16 +0.5 rounds up" severity error;
    assert mul_q16(to_signed(-1, 32), to_signed(32768, 32)) = to_signed(0, 32)
      report "mul_q16 -0.5 rounds to 0" severity error;
    assert mul_q16(WORD_MAX, WORD_MAX) = WORD_MAX report "mul_q16 pos overflow" severity error;
    assert mul_q16(WORD_MIN, WORD_MAX) = WORD_MIN report "mul_q16 neg overflow" severity error;
    assert clamp(to_signed(5000, 32), 2375) = to_signed(2375, 32) report "clamp hi" severity error;
    assert clamp(to_signed(-5000, 32), 2375) = to_signed(-2375, 32) report "clamp lo" severity error;
    wait;
  end process;
end architecture;
