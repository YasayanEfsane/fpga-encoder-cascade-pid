library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package servo_pkg is
  subtype word_t is signed(31 downto 0);

  constant WORD_MAX : word_t := (31 => '0', others => '1');
  constant WORD_MIN : word_t := (31 => '1', others => '0');

  -- Saturate a signed value of any width to 32 bits.
  function sat32(x : signed) return word_t;
  function sat_add(a, b : word_t) return word_t;
  function sat_sub(a, b : word_t) return word_t;
  -- Limit x to [-lim, +lim].
  function clamp(x : word_t; lim : natural) return word_t;
  -- Q16.16 multiply: sat32((a*b + 2**15) >> 16), round half up.
  function mul_q16(a, b : word_t) return word_t;
end package;

package body servo_pkg is

  function sat32(x : signed) return word_t is
    constant xn : signed(x'length - 1 downto 0) := x;
  begin
    if xn'length <= 32 then
      return resize(xn, 32);
    end if;
    if xn > resize(WORD_MAX, xn'length) then
      return WORD_MAX;
    elsif xn < resize(WORD_MIN, xn'length) then
      return WORD_MIN;
    end if;
    return xn(31 downto 0);
  end function;

  function sat_add(a, b : word_t) return word_t is
  begin
    return sat32(resize(a, 33) + resize(b, 33));
  end function;

  function sat_sub(a, b : word_t) return word_t is
  begin
    return sat32(resize(a, 33) - resize(b, 33));
  end function;

  function clamp(x : word_t; lim : natural) return word_t is
    constant hi : word_t := sat32(to_signed(lim, 33));
    constant lo : word_t := sat32(-to_signed(lim, 33));
  begin
    if x > hi then
      return hi;
    elsif x < lo then
      return lo;
    end if;
    return x;
  end function;

  function mul_q16(a, b : word_t) return word_t is
    variable p : signed(63 downto 0);
    variable r : signed(64 downto 0);
  begin
    p := a * b;
    r := resize(p, 65) + to_signed(2**15, 65);
    return sat32(shift_right(r, 16));
  end function;

end package body;
