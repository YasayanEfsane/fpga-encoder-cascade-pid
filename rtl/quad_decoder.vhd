library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- x4 quadrature decoder. With ab = a & b, the sequence 00 -> 01 -> 11 -> 10
-- (B rises first, i.e. B leads A) counts up; the reverse counts down. In the
-- servo, positive duty (dir = '1') must make this count increase: if the
-- position runs away on the first enable, swap A/B (or the motor leads).
-- A double-bit change is an invalid transition: pos holds, err_pulse fires
-- for one clock and err_sticky latches until err_clr.
-- Two counters: pos is Z-referenced (cleared on a Z rising edge while
-- z_reset_en = '1'; the Z clear wins over a same-clock count), pos_raw is
-- free-running and never affected by Z. Velocity/acceleration must be
-- differenced from pos_raw, so Z resets cannot disturb them.
entity quad_decoder is
  port (
    clk, rst, a, b, z, z_reset_en, err_clr : in  std_logic;
    pos        : out signed(31 downto 0);
    pos_raw    : out signed(31 downto 0);
    err_pulse  : out std_logic;
    err_sticky : out std_logic
  );
end entity;

architecture rtl of quad_decoder is
  signal prev_ab  : std_logic_vector(1 downto 0) := "00";
  signal z_prev   : std_logic := '0';
  signal pos_r    : signed(31 downto 0) := (others => '0');
  signal raw_r    : signed(31 downto 0) := (others => '0');
  signal pulse_r  : std_logic := '0';
  signal sticky_r : std_logic := '0';
  -- Init window after reset: prev_ab/z_prev are loaded from the inputs
  -- without counting or flagging. Dependency: it must outlast
  -- enc_input_filter's output seeding (its outputs settle 3 clocks after
  -- reset); 8 clocks leaves a 5-clock margin. Keep the two in step.
  constant INIT_CLKS : natural := 8;
  signal init_cnt : natural range 0 to INIT_CLKS := 0;
begin
  process (clk)
    variable ab : std_logic_vector(1 downto 0);
  begin
    if rising_edge(clk) then
      if rst = '1' then
        prev_ab  <= "00";
        z_prev   <= '0';
        pos_r    <= (others => '0');
        raw_r    <= (others => '0');
        pulse_r  <= '0';
        sticky_r <= '0';
        init_cnt <= 0;
      elsif init_cnt < INIT_CLKS then
        prev_ab  <= a & b;
        z_prev   <= z;
        init_cnt <= init_cnt + 1;
      else
        ab      := a & b;
        prev_ab <= ab;
        z_prev  <= z;
        pulse_r <= '0';
        if err_clr = '1' then
          sticky_r <= '0';
        end if;

        case prev_ab & ab is
          when "0001" | "0111" | "1110" | "1000" =>
            pos_r <= pos_r + 1;
            raw_r <= raw_r + 1;
          when "0100" | "1101" | "1011" | "0010" =>
            pos_r <= pos_r - 1;
            raw_r <= raw_r - 1;
          when "0011" | "1100" | "0110" | "1001" =>
            pulse_r  <= '1';
            sticky_r <= '1';
          when others => null;  -- no change
        end case;

        if z_reset_en = '1' and z = '1' and z_prev = '0' then
          pos_r <= (others => '0');
        end if;
      end if;
    end if;
  end process;

  pos        <= pos_r;
  pos_raw    <= raw_r;
  err_pulse  <= pulse_r;
  err_sticky <= sticky_r;
end architecture;
