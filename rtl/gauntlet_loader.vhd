-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The game file, from the shell's download port, into the SRAM.
--
-- A game file has its ROMs in one block, ioctl_index 0, in this order:
--   0x00000 to 0x3FFFF  graphics: 1a, 1b, 1l, 1mn, 2a, 2b, 2l, 2mn
--   0x40000 to 0x5FFFF  68000 program: 9a, 9b, 7a, 7b
--   0x60000 to 0x67FFF  68000 program behind the slapstic: 10a, 10b
--   0x68000 to 0x73FFF  6502 program: 16s, 16r
--   0x74000 to 0x75FFF  characters: 6p, its first 8 KB. The rest is empty.
-- games/ has the template. The shell then sends the DIP switches, one byte
-- with ioctl_index 254 (gauntlet_controls).
--
-- The SRAM has 16-bit words, and this puts each byte in its place there. A
-- word address and its bytes, low then high:
--   0x00000 to 0x1FFFF  graphics, two words for a row of 8 pixels: planes 0
--                       and 1 (1a and 1l), then planes 2 and 3 (2a and 2l).
--                       The second half is the same with 1b, 1mn, 2b and 2mn.
--   0x20000 to 0x2FFFF  68000 program, with the first file of a pair high
--   0x30000 to 0x33FFF  the part of it behind the slapstic
--   0x34000 to 0x3BFFF  the 6502's 64 KB, where the first 8 KB, which are no
--                       ROM for the 6502, have the characters. gauntlet_memory
--                       has the 6502's RAM there too, from word 0x35000 on
--   0x3C000 to 0x3CFFF  nothing from the file: the 68000's RAM
--
-- o_ready says that a whole game is there: every byte once and in order, no
-- more and no fewer, and then the DIP switches. The shell sends those only
-- when the file is good, so a load that stops half way, or is for another
-- core, leaves o_ready at 0, also after a reset of the core.
--
-- The program looks at the service switch when it starts, so o_restart asks
-- for a reset when that one changes.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gauntlet_loader is
   port (
      i_clk          : in  std_logic;

      ioctl_download : in  std_logic;
      ioctl_index    : in  std_logic_vector(7 downto 0);
      ioctl_addr     : in  std_logic_vector(26 downto 0);
      ioctl_dout     : in  std_logic_vector(7 downto 0);
      ioctl_wr       : in  std_logic;

      -- to gauntlet_memory: o_write changes for each byte
      o_write        : out std_logic;
      o_addr         : out std_logic_vector(17 downto 0) := (others => '0');
      o_high         : out std_logic := '0';
      o_data         : out std_logic_vector(7 downto 0) := (others => '0');

      o_dip          : out std_logic_vector(4 downto 0);
      o_ready        : out std_logic;
      o_restart      : out std_logic
   );
end entity;

architecture rtl of gauntlet_loader is

   constant LAST        : natural := 16#75FFF#;
   constant INDEX_ROM   : std_logic_vector(7 downto 0) := x"00";
   constant INDEX_DIP   : std_logic_vector(7 downto 0) := x"FE";
   constant DIP_SERVICE : natural := 4;

   signal addr     : unsigned(26 downto 0);
   signal expected : unsigned(18 downto 0) := (others => '0');
   signal write    : std_logic := '0';
   signal whole    : std_logic := '0';
   signal ready    : std_logic := '0';
   signal restart  : std_logic := '0';
   signal dip      : std_logic_vector(4 downto 0) := "00100";

begin

   addr      <= unsigned(ioctl_addr);
   o_write   <= write;
   o_dip     <= dip;
   o_ready   <= ready;
   o_restart <= restart;

   process (i_clk)
      variable a : std_logic_vector(18 downto 0);
   begin
      if rising_edge(i_clk) then
         if ioctl_download = '0' then
            restart <= '0';
         end if;

         if ioctl_wr = '1' and ioctl_index = INDEX_ROM then
            ready <= '0';
            whole <= '0';
            if addr <= LAST and (addr = 0 or (addr = expected and expected /= 0)) then
               expected <= addr(18 downto 0) + 1;
               if addr = LAST then
                  whole <= '1';
               end if;
               write  <= not write;
               o_data <= ioctl_dout;
               a      := ioctl_addr(18 downto 0);
               if a(18) = '0' then
                  o_addr <= '0' & a(15 downto 0) & a(17);
                  o_high <= a(16);
               elsif a(17) = '0' then
                  o_addr <= "10" & a(16) & a(14 downto 0);
                  o_high <= not a(15);
               elsif a(16 downto 15) = "00" then
                  o_addr <= "1100" & a(13 downto 0);
                  o_high <= not a(14);
               else
                  if a(15) = '1' then
                     o_addr <= "1110" & a(14 downto 1);           -- 16s, 0x8000 of the 64 KB
                  else
                     o_addr <= "1101" & (not a(14)) & a(13 downto 1);   -- 16r, 0x4000, or 6p, 0
                  end if;
                  o_high <= a(0);
               end if;
            else
               -- not this core's file: nothing counts until address 0 again
               expected <= (others => '0');
            end if;
         end if;

         if ioctl_wr = '1' and ioctl_index = INDEX_DIP and addr = 0 then
            dip   <= ioctl_dout(4 downto 0);
            ready <= whole;
            if ioctl_dout(DIP_SERVICE) /= dip(DIP_SERVICE) then
               restart <= '1';
            end if;
         end if;
      end if;
   end process;

end architecture;
