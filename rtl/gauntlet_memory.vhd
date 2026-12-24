-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The board's ROMs and the RAM of both CPUs, in the SRAM.
--
-- The SRAM clock has six periods for each pixel. A read takes two and a write
-- three, so each pixel has three reads. They are always the same ones:
--
--   clock 0, 1  graphics, planes 0 and 1 in one pixel, planes 2 and 3 in the
--               next
--   clock 2, 3  the 6502's program or its RAM, when it reads them, or else a
--               character
--   clock 4, 5  the 68000's program or its RAM
--
-- So no user ever waits for another, and none can take time from the
-- picture. What each has at most until it needs its word:
--
--   graphics    an address stays for four pixels, and both its words are due
--               at the end of the last
--   characters  the same, half a pixel earlier
--   6502        the word is due at the end of the pixel in which its address
--               comes, in one pixel of four. That is why its place is in the
--               middle of the pixel, and why it goes before a character.
--   68000       a bus cycle has its address for two pixels before it takes the
--               word
--
-- The addresses come from registers on the pixel clock. The first read that
-- needs one starts two SRAM clocks after it changed, the 68000's four and the
-- graphics' six. The builds see one, which is enough. The graphics can have a
-- new address between their two reads: the first pixel then has a mixed row,
-- and a later one has the right one before it is due.
--
-- Writes take the place of reads that can miss a pixel. The four
-- pixels of a group of graphics are counted from the clock in which the
-- picture takes them, and the graphics' address is a new one in the first.
--
--   6502        at the start of the third pixel. The graphics' read of that
--               pixel and the character's are left out: the second and the
--               fourth have the two graphics words, and the fourth the character.
--   68000       from clock 2 of the first pixel. The character's read and the
--               68000's own are left out. A bus cycle takes four pixels or more,
--               and one of them is this one, so a write is always done before
--               the next cycle.
--
-- While a game file loads the board is in reset. A pixel with a byte to
-- write, from gauntlet_loader, has no reads.

library ieee;
use ieee.std_logic_1164.all;

entity gauntlet_memory is
   port (
      i_clk        : in  std_logic;                      -- the SRAM clock
      i_pixel      : in  std_logic;                      -- changes with each pixel

      i_write      : in  std_logic;                      -- changes for each byte
      i_write_addr : in  std_logic_vector(17 downto 0);
      i_write_high : in  std_logic;
      i_write_data : in  std_logic_vector(7 downto 0);

      i_gfx_addr   : in  std_logic_vector(17 downto 0);
      o_gfx_data   : out std_logic_vector(31 downto 0) := (others => '0');
      i_char_addr  : in  std_logic_vector(13 downto 0);
      o_char_data  : out std_logic_vector(7 downto 0) := (others => '0');
      i_main_addr  : in  std_logic_vector(18 downto 0);
      o_main_data  : out std_logic_vector(15 downto 0);
      i_sound_en   : in  std_logic;
      i_sound_addr : in  std_logic_vector(15 downto 0);
      o_sound_data : out std_logic_vector(7 downto 0) := (others => '0');

      -- the RAM of the 68000, 4K words, with its reads on o_main_data,
      -- and of the 6502, 4 KB at 2000 to 2FFF of i_sound_addr
      i_phase      : in  std_logic_vector(1 downto 0);   -- counts the pixels
      i_ram_cs     : in  std_logic;
      i_ram_we     : in  std_logic;
      i_ram_addr   : in  std_logic_vector(12 downto 1);
      i_ram_lanes  : in  std_logic_vector(1 downto 0);
      i_ram_data   : in  std_logic_vector(15 downto 0);
      i_sound_we   : in  std_logic;
      i_sound_byte : in  std_logic_vector(7 downto 0);

      o_req        : out std_logic;
      o_we         : out std_logic;
      o_addr       : out std_logic_vector(20 downto 0);
      o_be         : out std_logic_vector(1 downto 0);
      o_din        : out std_logic_vector(15 downto 0);
      i_dout       : in  std_logic_vector(15 downto 0)
   );
end entity;

architecture rtl of gauntlet_memory is

   signal pixel_d   : std_logic := '0';
   signal step      : integer range 0 to 5 := 0;   -- the clock in the pixel
   signal upper     : std_logic := '0';             -- planes 2 and 3 in this pixel
   signal write_d   : std_logic := '0';
   signal pending   : std_logic := '0';
   signal writing   : std_logic := '0';             -- in this pixel

   signal ram_we_d  : std_logic := '0';
   signal ram_wait  : std_logic := '0';             -- a write of the 68000 waits
   signal ram_now   : std_logic;                    -- and is in clock 2
   signal ram_busy  : std_logic := '0';             -- in this pixel
   signal sound_now : std_logic;                    -- a write of the 6502 is in clock 0
   signal sound_busy : std_logic := '0';            -- in this pixel

   signal addr      : std_logic_vector(17 downto 0);
   signal sound_word : std_logic_vector(17 downto 0);
   signal gfx_none  : std_logic := '0';
   signal gfx_word  : std_logic_vector(15 downto 0);
   signal byte_odd  : std_logic := '0';
   signal byte_none : std_logic := '0';
   signal for_sound : std_logic := '0';
   signal byte      : std_logic_vector(7 downto 0);
   signal main_word : std_logic_vector(15 downto 0) := (others => '0');

begin

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         pixel_d <= i_pixel;
         if i_pixel /= pixel_d then
            step <= 2;
         elsif step = 5 then
            step <= 0;
         else
            step <= step + 1;
         end if;

         write_d <= i_write;
         if i_write /= write_d then
            pending <= '1';
         elsif step = 0 then
            pending <= '0';
         end if;
         if step = 0 then
            writing <= pending;
         end if;

         ram_we_d <= i_ram_we;
         if i_ram_we = '1' and ram_we_d = '0' then
            ram_wait <= '1';
         elsif ram_now = '1' then
            ram_wait <= '0';
         end if;
         if step = 2 then
            ram_busy <= ram_now;
         end if;
         if step = 0 then
            sound_busy <= sound_now;
         end if;

         case step is
            when 0 =>
               -- sockets with no ROM read as all ones
               gfx_none <= i_gfx_addr(17) or i_gfx_addr(16);
            when 1 =>
               main_word <= i_dout;
            when 2 =>
               for_sound <= i_sound_en;
               if i_sound_en = '1' then
                  byte_odd  <= i_sound_addr(0);
                  byte_none <= '0';
               else
                  byte_odd  <= i_char_addr(0);
                  byte_none <= i_char_addr(13);
               end if;
            when 3 =>
               if sound_busy = '0' then
                  if upper = '0' then
                     o_gfx_data(15 downto 0) <= gfx_word;
                  else
                     o_gfx_data(31 downto 16) <= gfx_word;
                  end if;
                  upper <= not upper;
               end if;
            when 5 =>
               if ram_busy = '1' or sound_busy = '1' then
                  null;
               elsif for_sound = '1' then
                  o_sound_data <= byte;
               elsif byte_none = '1' then
                  o_char_data <= (others => '0');
               else
                  o_char_data <= byte;
               end if;
            when others =>
               null;
         end case;
      end if;
   end process;

   -- i_phase is of the pixel before in clock 0, and of this one after that
   sound_now <= '1' when step = 0 and i_phase = "10" and i_sound_we = '1' else '0';
   ram_now   <= '1' when step = 2 and i_phase = "01" and ram_wait = '1' else '0';

   gfx_word <= i_dout when gfx_none = '0' else (others => '1');
   -- the 6502's 64 KB, from word 0x34000 on
   sound_word <= "11" & i_sound_addr(15) & (not i_sound_addr(15)) & i_sound_addr(14 downto 1);
   byte     <= i_dout(15 downto 8) when byte_odd = '1' else i_dout(7 downto 0);

   process (step, pending, upper, i_write_addr, i_gfx_addr, i_char_addr, i_main_addr, i_sound_en, sound_word,
            i_ram_cs, i_ram_addr, sound_now, ram_now)
   begin
      case step is
         when 0 | 1 =>
            if pending = '1' then
               addr <= i_write_addr;
            elsif sound_now = '1' then
               addr <= sound_word;
            else
               addr <= '0' & i_gfx_addr(15 downto 0) & upper;
            end if;
         when 2 | 3 =>
            if ram_now = '1' then
               addr <= "111100" & i_ram_addr;
            elsif i_sound_en = '1' then
               addr <= sound_word;
            else
               addr <= "110100" & i_char_addr(12 downto 1);
            end if;
         when others =>
            if i_ram_cs = '1' then
               addr <= "111100" & i_ram_addr;
            elsif i_main_addr(16) = '1' then
               addr <= "1100" & i_main_addr(13 downto 0);
            else
               addr <= "10" & i_main_addr(17) & i_main_addr(14 downto 0);
            end if;
      end case;
   end process;

   -- the 68000 reads zeros where no ROM is: it has ROMs at 0x00000, 0x40000
   -- and, 32 KB of it, at 0x30000
   o_main_data <= main_word when i_ram_cs = '1' else
                  main_word when i_main_addr(18) = '0' and i_main_addr(16 downto 15) = "00" else
                  main_word when i_main_addr(18 downto 14) = "00110" else
                  (others => '0');

   o_req  <= '1' when step = 0 or
                      (step = 2 and writing = '0' and sound_busy = '0') or
                      (step = 4 and writing = '0' and ram_busy = '0') else '0';
   o_we   <= '1' when (step = 0 and pending = '1') or sound_now = '1' or ram_now = '1' else '0';
   o_addr <= "000" & addr;

   process (step, pending, i_write_high, i_write_data, i_sound_addr, i_sound_byte, i_ram_lanes, i_ram_data)
   begin
      if step = 2 then
         o_be  <= i_ram_lanes;
         o_din <= i_ram_data;
      elsif pending = '1' then
         o_be  <= i_write_high & (not i_write_high);
         o_din <= i_write_data & i_write_data;
      else
         o_be  <= i_sound_addr(0) & (not i_sound_addr(0));
         o_din <= i_sound_byte & i_sound_byte;
      end if;
   end process;

end architecture;
