library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- 2-FF synchronizer followed by a per-signal debounce counter: the output
-- takes a new level only after FILT_CYCLES consecutive clocks at that level.
entity enc_input_filter is
  generic (FILT_CYCLES : positive := 8);
  port (
    clk, rst           : in  std_logic;
    a_in, b_in, z_in   : in  std_logic;
    a_out, b_out, z_out : out std_logic
  );
end entity;

architecture rtl of enc_input_filter is
  signal sync1, sync2 : std_logic_vector(2 downto 0) := (others => '0');
  signal outv         : std_logic_vector(2 downto 0) := (others => '0');
  type cnt_arr is array (0 to 2) of natural range 0 to FILT_CYCLES;
  signal cnt          : cnt_arr := (others => 0);
  -- After reset the outputs are seeded from the synchronized inputs (not '0'),
  -- so an encoder resting at any AB/Z level produces no startup edge.
  -- Dependency: the seeding takes 3 clocks; quad_decoder's init window
  -- (INIT_CLKS = 8) must outlast it, so lengthen both together.
  signal init_cnt     : natural range 0 to 3 := 0;
begin
  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        sync1 <= (others => '0');
        sync2 <= (others => '0');
        outv  <= (others => '0');
        cnt   <= (others => 0);
        init_cnt <= 0;
      else
        sync1 <= z_in & b_in & a_in;
        sync2 <= sync1;
        if init_cnt < 3 then
          init_cnt <= init_cnt + 1;
          if init_cnt = 2 then
            outv <= sync2;
          end if;
        else
        for i in 0 to 2 loop
          if sync2(i) /= outv(i) then
            if cnt(i) = FILT_CYCLES - 1 then
              outv(i) <= sync2(i);
              cnt(i)  <= 0;
            else
              cnt(i) <= cnt(i) + 1;
            end if;
          else
            cnt(i) <= 0;
          end if;
        end loop;
        end if;
      end if;
    end if;
  end process;

  a_out <= outv(0);
  b_out <= outv(1);
  z_out <= outv(2);
end architecture;
