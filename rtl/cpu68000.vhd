-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- A 68000 for the board's bus: the J68 (rtl/j68.v), on a clock six times the
-- board's, and the bus cycles of a real one. A cycle takes four clocks of the
-- board, more when the board makes it wait, and the CPU works between them.
--
-- The board has a 68010. Its program uses none of the instructions that a
-- 68000 does not have, and nothing in it looks at what an interrupt puts on
-- the stack.
--
-- Interrupts are autovectored inside the CPU, so there are no acknowledge
-- cycles on the bus.

library ieee;
use ieee.std_logic_1164.all;

entity cpu68000 is
   port (
      i_clk     : in  std_logic;                       -- the board's clock
      i_clk_cpu : in  std_logic;                       -- six times that, in step
      i_reset_n : in  std_logic;
      i_ipl_n   : in  std_logic_vector(2 downto 1);    -- the lowest one is always 1

      o_addr    : out std_logic_vector(23 downto 0);
      i_data    : in  std_logic_vector(15 downto 0);
      o_data    : out std_logic_vector(15 downto 0) := (others => '0');
      o_lanes   : out std_logic_vector(1 downto 0);    -- high byte, low byte
      o_as_n    : out std_logic;
      o_uds_n   : out std_logic;
      o_lds_n   : out std_logic;
      o_rw      : out std_logic;
      i_dtack_n : in  std_logic
   );
end entity;

architecture rtl of cpu68000 is

   component cpu_j68 is
      port (
         rst          : in  std_logic;
         clk          : in  std_logic;
         clk_ena      : in  std_logic;
         rd_ena       : out std_logic;
         wr_ena       : out std_logic;
         data_ack     : in  std_logic;
         byte_ena     : out std_logic_vector(1 downto 0);
         address      : out std_logic_vector(31 downto 0);
         rd_data      : in  std_logic_vector(15 downto 0);
         wr_data      : out std_logic_vector(15 downto 0);
         fc           : out std_logic_vector(2 downto 0);
         ipl_n        : in  std_logic_vector(2 downto 0);
         dbg_reg_addr : out std_logic_vector(3 downto 0);
         dbg_reg_wren : out std_logic_vector(3 downto 0);
         dbg_reg_data : out std_logic_vector(15 downto 0);
         dbg_sr_reg   : out std_logic_vector(15 downto 0);
         dbg_pc_reg   : out std_logic_vector(31 downto 0);
         dbg_usp_reg  : out std_logic_vector(31 downto 0);
         dbg_ssp_reg  : out std_logic_vector(31 downto 0);
         dbg_vbr_reg  : out std_logic_vector(31 downto 0);
         dbg_cycles   : out std_logic_vector(31 downto 0);
         dbg_ifetch   : out std_logic;
         dbg_irq_lvl  : out std_logic_vector(2 downto 0)
      );
   end component;

   -- on i_clk_cpu
   signal reset    : std_logic := '1';
   signal read     : std_logic;
   signal write    : std_logic;
   signal lanes    : std_logic_vector(1 downto 0);
   signal address  : std_logic_vector(31 downto 0);
   signal wr_data  : std_logic_vector(15 downto 0);
   signal ack      : std_logic := '0';
   signal done_d   : std_logic := '0';
   signal ipl_n    : std_logic_vector(2 downto 0);
   signal levels_n : std_logic_vector(2 downto 1) := (others => '1');

   -- on i_clk. A cycle has the four clocks of a real one: START, STROBE, ANSWER
   -- until the board answers, and FINISH. The address and the data stay until
   -- the next one starts: the slapstic takes the address, and the RAM in the
   -- SRAM both, after the end of the cycle.
   type cycle_t is (START, STROBE, ANSWER, FINISH);
   signal cycle    : cycle_t := START;
   signal addr     : std_logic_vector(23 downto 0) := (others => '0');
   signal held     : std_logic_vector(1 downto 0) := (others => '0');
   signal write_d  : std_logic := '0';
   signal as_n     : std_logic := '1';
   signal strobe_n : std_logic := '1';
   signal done     : std_logic := '0';                 -- changes at the end of a cycle
   signal data     : std_logic_vector(15 downto 0) := (others => '0');

begin

   cpu : cpu_j68
   port map (
      rst          => reset,
      clk          => i_clk_cpu,
      clk_ena      => '1',
      rd_ena       => read,
      wr_ena       => write,
      data_ack     => ack,
      byte_ena     => lanes,
      address      => address,
      rd_data      => data,
      wr_data      => wr_data,
      fc           => open,
      ipl_n        => ipl_n,
      dbg_reg_addr => open,
      dbg_reg_wren => open,
      dbg_reg_data => open,
      dbg_sr_reg   => open,
      dbg_pc_reg   => open,
      dbg_usp_reg  => open,
      dbg_ssp_reg  => open,
      dbg_vbr_reg  => open,
      dbg_cycles   => open,
      dbg_ifetch   => open,
      dbg_irq_lvl  => open
   );

   process (i_clk_cpu)
   begin
      if rising_edge(i_clk_cpu) then
         reset  <= not i_reset_n;
         levels_n <= i_ipl_n;
         done_d <= done;
         ack    <= done xor done_d;
      end if;
   end process;

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         case cycle is
            when START =>
               if read = '1' or write = '1' then
                  addr     <= address(23 downto 0);
                  o_data   <= wr_data;
                  held     <= lanes;
                  write_d  <= write;
                  as_n     <= '0';
                  strobe_n <= write;
                  cycle    <= STROBE;
               end if;
            when STROBE =>
               strobe_n <= '0';
               cycle    <= ANSWER;
            when ANSWER =>
               data <= i_data;
               if i_dtack_n = '0' then
                  as_n     <= '1';
                  strobe_n <= '1';
                  done     <= not done;
                  cycle    <= FINISH;
               end if;
            when FINISH =>
               cycle <= START;
         end case;
         if i_reset_n = '0' then
            as_n     <= '1';
            strobe_n <= '1';
            cycle    <= START;
         end if;
      end if;
   end process;

   ipl_n   <= levels_n & '1';
   o_addr  <= addr;
   o_as_n  <= as_n;
   o_rw    <= not write_d or as_n;
   o_lanes <= held;
   o_uds_n <= strobe_n or not held(1);
   o_lds_n <= strobe_n or not held(0);

end architecture;
