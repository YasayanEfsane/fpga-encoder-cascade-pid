library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.servo_pkg.all;

-- Cascaded position -> velocity -> acceleration controller on ONE shared
-- pid_core. Each loop keeps its own (integrator, previous measurement) bank.
-- mode: 11 pos+vel+acc, 10 vel+acc, 01 acc only, 00 off (duty = 0).
-- Mode is sampled once at start; other inputs are read as each loop runs, so
-- changing them mid-sequence only skews the sample between loops.
-- Loops that become active after a mode change have their bank cleared
-- (integrator = 0, yprev = current measurement). Start while busy is ignored.
-- The position loop runs pid_core with wrap = '1' (modular error and
-- derivative, so a reference/position pair straddling +-2^31 still gives the
-- short-way error); the velocity and acceleration loops saturate.
-- Latency: each loop takes 11 clocks (S_GO, pid_core's 9, S_WAIT seeing done),
-- so ctrl_valid rises 33 clocks after the start clock in mode 11 (22 in
-- mode 10, 11 in mode 01), well inside the 10 000-clock sample period.
entity cascade_controller is
  generic (
    VEL_MAX  : natural := 40 * 256;
    ACC_MAX  : natural := 65536;
    DUTY_MAX : natural := 2375
  );
  port (
    clk, rst, start : in  std_logic;
    mode            : in  std_logic_vector(1 downto 0);
    pos_ref, vel_ref, acc_ref : in signed(31 downto 0);
    pos, vel, acc             : in signed(31 downto 0);
    kp_pos, ki_pos, kd_pos    : in signed(31 downto 0);
    kp_vel, ki_vel, kd_vel    : in signed(31 downto 0);
    kp_acc, ki_acc, kd_acc    : in signed(31 downto 0);
    duty            : out signed(31 downto 0);
    vel_sp, acc_sp  : out signed(31 downto 0);
    ctrl_valid      : out std_logic
  );
end entity;

architecture rtl of cascade_controller is
  type state_t is (S_IDLE, S_GO, S_WAIT);
  type loop_t  is (L_POS, L_VEL, L_ACC);
  signal state : state_t := S_IDLE;
  signal sel   : loop_t  := L_POS;

  signal prev_mode : std_logic_vector(1 downto 0) := "00";

  -- state banks: [0] pos, [1] vel, [2] acc
  type bank_t is array (0 to 2) of word_t;
  signal i_bank, yp_bank : bank_t := (others => (others => '0'));

  signal vel_sp_r, acc_sp_r : word_t := (others => '0');

  -- pid_core hookup
  signal pid_start, pid_done, pid_wrap : std_logic;
  signal c_r, c_y, c_ff, c_kp, c_ki, c_kd, c_i, c_yp : word_t;
  signal c_umax : natural;
  signal pid_u, pid_i, pid_yp : word_t;

  -- active loops for a mode, as (acc, vel, pos)
  function active(m : std_logic_vector(1 downto 0)) return std_logic_vector is
    variable a : std_logic_vector(2 downto 0) := "000";
  begin
    if m /= "00" then a(2) := '1'; end if;
    if m(1) = '1' then a(1) := '1'; end if;
    if m = "11" then a(0) := '1'; end if;
    return a;
  end function;

  function loop_idx(l : loop_t) return natural is
  begin
    case l is
      when L_POS => return 0;
      when L_VEL => return 1;
      when L_ACC => return 2;
    end case;
  end function;
begin
  vel_sp <= vel_sp_r;
  acc_sp <= acc_sp_r;

  core : entity work.pid_core
    port map (clk => clk, rst => rst, start => pid_start, wrap => pid_wrap,
              r => c_r, y => c_y, ff => c_ff, kp => c_kp, ki => c_ki, kd => c_kd,
              u_max => c_umax, i_in => c_i, yprev_in => c_yp,
              u => pid_u, i_out => pid_i, yprev_out => pid_yp, done => pid_done);

  pid_start <= '1' when state = S_GO else '0';

  -- per-loop operand selection
  pid_wrap <= '1' when sel = L_POS else '0';
  with sel select c_r <= pos_ref when L_POS, vel_sp_r when L_VEL, acc_sp_r when L_ACC;
  with sel select c_y <= pos when L_POS, vel when L_VEL, acc when L_ACC;
  with sel select c_ff <= vel_ref when L_POS, acc_ref when L_VEL,
                          to_signed(0, 32) when L_ACC;
  with sel select c_kp <= kp_pos when L_POS, kp_vel when L_VEL, kp_acc when L_ACC;
  with sel select c_ki <= ki_pos when L_POS, ki_vel when L_VEL, ki_acc when L_ACC;
  with sel select c_kd <= kd_pos when L_POS, kd_vel when L_VEL, kd_acc when L_ACC;
  with sel select c_umax <= VEL_MAX when L_POS, ACC_MAX when L_VEL, DUTY_MAX when L_ACC;
  c_i  <= i_bank(loop_idx(sel));
  c_yp <= yp_bank(loop_idx(sel));

  process (clk)
    variable act_now, act_prev : std_logic_vector(2 downto 0);
    variable m : std_logic_vector(1 downto 0);
  begin
    if rising_edge(clk) then
      ctrl_valid <= '0';
      if rst = '1' then
        state <= S_IDLE; sel <= L_POS;
        prev_mode <= "00";
        i_bank <= (others => (others => '0'));
        yp_bank <= (others => (others => '0'));
        vel_sp_r <= (others => '0'); acc_sp_r <= (others => '0');
        duty <= (others => '0');
      else
        case state is
          when S_IDLE =>
            if start = '1' then
              m := mode;
              prev_mode <= m;
              -- loops active in each mode
              act_now  := active(m);
              act_prev := active(prev_mode);

              -- clear the banks of newly active loops
              if act_now(0) = '1' and act_prev(0) = '0' then
                i_bank(0) <= (others => '0'); yp_bank(0) <= pos;
              end if;
              if act_now(1) = '1' and act_prev(1) = '0' then
                i_bank(1) <= (others => '0'); yp_bank(1) <= vel;
              end if;
              if act_now(2) = '1' and act_prev(2) = '0' then
                i_bank(2) <= (others => '0'); yp_bank(2) <= acc;
              end if;

              case m is
                when "11" =>
                  sel <= L_POS; state <= S_GO;
                when "10" =>
                  vel_sp_r <= clamp(vel_ref, VEL_MAX);
                  sel <= L_VEL; state <= S_GO;
                when "01" =>
                  vel_sp_r <= clamp(vel_ref, VEL_MAX);
                  acc_sp_r <= clamp(acc_ref, ACC_MAX);
                  sel <= L_ACC; state <= S_GO;
                when others =>  -- off
                  vel_sp_r <= (others => '0'); acc_sp_r <= (others => '0');
                  -- no bank clear needed: mode 00 activates no loop, so any
                  -- later active loop is newly active and clears itself
                  duty <= (others => '0');
                  ctrl_valid <= '1';
              end case;
            end if;

          when S_GO =>
            state <= S_WAIT;  -- pid_start is high during this clock

          when S_WAIT =>
            if pid_done = '1' then
              i_bank(loop_idx(sel))  <= pid_i;
              yp_bank(loop_idx(sel)) <= pid_yp;
              case sel is
                when L_POS =>
                  vel_sp_r <= pid_u; sel <= L_VEL; state <= S_GO;
                when L_VEL =>
                  acc_sp_r <= pid_u; sel <= L_ACC; state <= S_GO;
                when L_ACC =>
                  duty <= pid_u; ctrl_valid <= '1'; state <= S_IDLE;
              end case;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
