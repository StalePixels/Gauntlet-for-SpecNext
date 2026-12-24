-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The cabinet's four players, from the two pads, the keyboard and the DIP
-- switches.
--
-- Each character of the game has a place at the cabinet, with a joystick, two
-- buttons and a coin slot of its own: Warrior, Valkyrie, Wizard and Elf. The
-- DIP switches give each of the two players here one of them. Both can have
-- the same one: then both control it.
--
-- Everything reads 0 for what is pressed.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gauntlet_controls is
   port (
      i_clk      : in  std_logic;

      -- the shell's pads, with the arrow keys and Space in joystick_0, and
      -- its key events
      joystick_0 : in  std_logic_vector(7 downto 0);
      joystick_1 : in  std_logic_vector(7 downto 0);
      ps2_key    : in  std_logic_vector(10 downto 0);

      -- bits 0 and 1 the left player's character, bits 2 and 3 the right
      -- player's, 0 to 3 in the order above
      i_dip      : in  std_logic_vector(3 downto 0);

      -- up, down, left, right, two spare ones, fire, magic and start
      o_warrior  : out std_logic_vector(7 downto 0);
      o_valkyrie : out std_logic_vector(7 downto 0);
      o_wizard   : out std_logic_vector(7 downto 0);
      o_elf      : out std_logic_vector(7 downto 0);
      -- bit 3 the Warrior's slot, down to bit 0 the Elf's
      o_coin     : out std_logic_vector(3 downto 0)
   );
end entity;

architecture rtl of gauntlet_controls is

   -- bits of joystick_0 and joystick_1
   constant FIRE_B : natural := 4;
   constant FIRE_C : natural := 5;
   constant PAD_A  : natural := 6;
   constant START  : natural := 7;

   -- a player: coin, up, down, left, right, fire, magic and start
   subtype player_t is std_logic_vector(6 downto 0);
   type players_t is array (0 to 3) of player_t;

   signal event_d : std_logic := '0';
   signal keys_0  : std_logic_vector(3 downto 0) := (others => '0');   -- magic, 1, 5
   signal keys_1  : std_logic_vector(7 downto 0) := (others => '0');
   signal left    : player_t := (others => '0');
   signal right   : player_t := (others => '0');
   signal players : players_t := (others => (others => '1'));

begin

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         event_d <= ps2_key(10);
         if ps2_key(10) /= event_d then
            case ps2_key(8 downto 0) is
               when '0' & x"16" => keys_0(0) <= ps2_key(9);   -- 1: start and magic
               when '0' & x"12" => keys_0(1) <= ps2_key(9);   -- CAPS SHIFT, left Shift: the same
               when '0' & x"59" => keys_0(2) <= ps2_key(9);   -- right Shift: the same
               when '0' & x"2E" => keys_0(3) <= ps2_key(9);   -- 5: coin
               when '0' & x"2D" => keys_1(7) <= ps2_key(9);   -- R: up
               when '0' & x"2B" => keys_1(6) <= ps2_key(9);   -- F: down
               when '0' & x"23" => keys_1(5) <= ps2_key(9);   -- D: left
               when '0' & x"34" => keys_1(4) <= ps2_key(9);   -- G: right
               when '0' & x"1C" => keys_1(3) <= ps2_key(9);   -- A: fire
               when '0' & x"1B" => keys_1(2) <= ps2_key(9);   -- S: start and magic
               when '0' & x"1E" => keys_1(1) <= ps2_key(9);   -- 2: the same
               when '0' & x"36" => keys_1(0) <= ps2_key(9);   -- 6: coin
               when others      => null;
            end case;
         end if;
      end if;
   end process;

   process (i_clk)
      variable p : player_t;
   begin
      if rising_edge(i_clk) then
         left  <= (joystick_0(PAD_A) or keys_0(3)) & joystick_0(3 downto 0) & joystick_0(FIRE_B) &
                  (joystick_0(FIRE_C) or joystick_0(START) or keys_0(2) or keys_0(1) or keys_0(0));
         right <= (joystick_1(PAD_A) or keys_1(0)) & (joystick_1(3 downto 0) or keys_1(7 downto 4)) &
                  (joystick_1(FIRE_B) or keys_1(3)) &
                  (joystick_1(FIRE_C) or joystick_1(START) or keys_1(2) or keys_1(1));

         for i in players'range loop
            p := (others => '0');
            if unsigned(i_dip(1 downto 0)) = i then
               p := p or left;
            end if;
            if unsigned(i_dip(3 downto 2)) = i then
               p := p or right;
            end if;
            players(i) <= not p;
         end loop;
      end if;
   end process;

   o_warrior  <= players(0)(5 downto 2) & "11" & players(0)(1 downto 0);
   o_valkyrie <= players(1)(5 downto 2) & "11" & players(1)(1 downto 0);
   o_wizard   <= players(2)(5 downto 2) & "11" & players(2)(1 downto 0);
   o_elf      <= players(3)(5 downto 2) & "11" & players(3)(1 downto 0);
   o_coin     <= players(0)(6) & players(1)(6) & players(2)(6) & players(3)(6);

end architecture;
