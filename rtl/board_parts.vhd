-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Small parts of the board for the files in third_party/gauntlet, which look
-- for them by these names. They take the place of that project's tables, so
-- that no PROM contents are here.
--
-- PROM_5E     the vertical timing
-- PROM_5L     which tile of a motion object comes first
-- PROM_4R_G1  how many tiles of a motion object are on the playfield
-- EEP_14A_G1  the EEPROM

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- For each line, by its number. Address bit 7 is 1 from the last lines of the
-- blanking on, so that a line number has one meaning before the counter
-- starts again and another after it.
--   bit 0  0 on the line after which the counter starts again
--   bit 1  vertical sync, low, for four lines
--   bit 2  address bit 7 for the next line
--   bit 3  the next line is blank
entity PROM_5E is
   port (
      CLK  : in  std_logic;
      ADDR : in  std_logic_vector(7 downto 0);
      DATA : out std_logic_vector(3 downto 0) := (others => '1')
   );
end entity;

architecture rtl of PROM_5E is
begin
   process (CLK)
      variable line : natural range 0 to 255;
   begin
      if rising_edge(CLK) then
         line := to_integer(unsigned(ADDR));
         DATA <= "0011";
         if line >= 16#84# and line /= 255 then
            DATA(0) <= '0';
         end if;
         if line >= 16#73# and line <= 16#76# then
            DATA(1) <= '0';
         end if;
         if line >= 16#7F# and line /= 255 then
            DATA(2) <= '1';
         end if;
         if line >= 16#6F# and line /= 255 then
            DATA(3) <= '1';
         end if;
      end if;
   end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- A motion object is a block of up to 8 x 8 tiles with their numbers in rows.
-- This gives the distance from its first tile to the tile to draw first on a
-- line: the row times the width, and to the end of the row when the object is
-- mirrored.
--   bits 0 to 2  row
--   bits 3 to 5  width in tiles, less 1
--   bit 6        mirrored
entity PROM_5L is
   port (
      CLK  : in  std_logic;
      ADDR : in  std_logic_vector(6 downto 0);
      DATA : out std_logic_vector(7 downto 0) := (others => '0')
   );
end entity;

architecture rtl of PROM_5L is
begin
   process (CLK)
      variable row, wide : unsigned(2 downto 0);
      variable tile      : unsigned(7 downto 0);
   begin
      if rising_edge(CLK) then
         row  := unsigned(ADDR(2 downto 0));
         wide := unsigned(ADDR(5 downto 3));
         tile := ("00" & (row * wide)) + row;
         if ADDR(6) = '1' then
            tile := tile + wide;
         end if;
         DATA <= std_logic_vector(tile);
      end if;
   end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The playfield is 256 pixels wide, and the scores are to the right of it.
-- Motion objects stop at its edge.
--   address bits 0 to 2  width in tiles, less 1
--   address bits 3 to 7  horizontal position in steps of 16 pixels
--   data bit 0           part of the object is on the playfield
--   data bits 1 to 3     tiles to draw, less 1
entity PROM_4R_G1 is
   port (
      CLK  : in  std_logic;
      ADDR : in  std_logic_vector(7 downto 0);
      DATA : out std_logic_vector(3 downto 0) := (others => '0')
   );
end entity;

architecture rtl of PROM_4R_G1 is
begin
   process (CLK)
      variable wide  : unsigned(2 downto 0);
      variable place : unsigned(3 downto 0);
      variable room  : unsigned(2 downto 0);   -- tiles from here to the edge, less 1
   begin
      if rising_edge(CLK) then
         wide  := unsigned(ADDR(2 downto 0));
         place := unsigned(ADDR(6 downto 3));
         DATA  <= (others => '0');
         if ADDR(7) = '0' then
            room := "111";
            if place(3 downto 2) = "11" then
               room := (not place(1 downto 0)) & '1';
            end if;
            if wide > room then
               wide := room;
            end if;
            DATA <= std_logic_vector(wide) & '1';
         elsif place(3 downto 2) = "11" then
            -- to the left of the playfield: wide objects reach into it
            if wide >= (not place(1 downto 0)) & '0' then
               DATA <= std_logic_vector(wide) & '1';
            end if;
         end if;
      end if;
   end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- An empty EEPROM. The program finds no settings in it and writes its own. It is
-- in LUTs, because the KS1 has no block RAM to spare.
entity EEP_14A_G1 is
   port (
      CLK : in  std_logic;
      WEn : in  std_logic;
      CEn : in  std_logic;
      OEn : in  std_logic;
      AD  : in  std_logic_vector(8 downto 0);
      DI  : in  std_logic_vector(7 downto 0);
      DO  : out std_logic_vector(7 downto 0)
   );
end entity;

architecture rtl of EEP_14A_G1 is
   type ram_t is array (0 to 511) of std_logic_vector(7 downto 0);
   signal ram : ram_t := (others => x"FF");
   attribute ram_style : string;
   attribute ram_style of ram : signal is "distributed";
begin
   process (CLK)
   begin
      if rising_edge(CLK) then
         if CEn = '0' then
            if OEn = '1' and WEn = '0' then
               ram(to_integer(unsigned(AD))) <= DI;
            end if;
            DO <= ram(to_integer(unsigned(AD)));
         end if;
      end if;
   end process;
end architecture;
