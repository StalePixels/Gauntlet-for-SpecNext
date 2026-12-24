-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The core, as the shell sees it: the loader, the SRAM, the controls and the
-- board.
--
-- The board works on both edges of a 7.16 MHz pixel clock, clk(2), and on a
-- second clock of twice that. The second one rises a quarter of a pixel after
-- each edge of the first: a write to the video RAM starts there and ends at the
-- next edge. That is clk(0) upside down. The rest of the core has clk(0) as it
-- is, and clk(1), six times the pixel clock, is for the SRAM. One PLL makes all
-- three, in step with each other.
--
-- Until a whole game is there the board stays in reset, and the picture is
-- black. The board's picture timing has no reset, so the menu shows and HDMI
-- keeps its signal while a game loads.
--
-- keyb_col, nmi_press, settings, the upper joystick bits, sram_ready and
-- sram_done are the shell's to give and not read here, so the tools warn
-- about them.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.core_build_pkg.all;

entity core_top is
   port (
      clk            : in  std_logic_vector(CORE_CLOCKS - 1 downto 0);
      reset          : in  std_logic;

      ce_pix         : out std_logic;
      R              : out std_logic_vector(7 downto 0);
      G              : out std_logic_vector(7 downto 0);
      B              : out std_logic_vector(7 downto 0);
      HSync          : out std_logic;
      VSync          : out std_logic;
      HBlank         : out std_logic;
      VBlank         : out std_logic;

      AUDIO_L        : out std_logic_vector(15 downto 0);
      AUDIO_R        : out std_logic_vector(15 downto 0);
      AUDIO_S        : out std_logic;

      joystick_0     : in  std_logic_vector(31 downto 0);
      joystick_1     : in  std_logic_vector(31 downto 0);
      ps2_key        : in  std_logic_vector(10 downto 0);
      keyb_row       : out std_logic_vector(7 downto 0);
      keyb_col       : in  std_logic_vector(6 downto 0);
      nmi_press      : in  std_logic;
      settings       : in  std_logic_vector(4 downto 0);

      ioctl_download : in  std_logic;
      ioctl_index    : in  std_logic_vector(7 downto 0);
      ioctl_addr     : in  std_logic_vector(26 downto 0);
      ioctl_dout     : in  std_logic_vector(7 downto 0);
      ioctl_wr       : in  std_logic;
      ioctl_wait     : out std_logic;

      sram_ready     : in  std_logic;
      sram_req       : out std_logic;
      sram_we        : out std_logic;
      sram_addr      : out std_logic_vector(20 downto 0);
      sram_be        : out std_logic_vector(1 downto 0);
      sram_din       : out std_logic_vector(15 downto 0);
      sram_done      : in  std_logic;
      sram_dout      : in  std_logic_vector(15 downto 0)
   );
end entity;

architecture rtl of core_top is

   constant SLAPSTIC_TYPE : natural := 104;
   constant DIP_SERVICE   : natural := 4;

   signal write       : std_logic;
   signal write_addr  : std_logic_vector(17 downto 0);
   signal write_high  : std_logic;
   signal write_data  : std_logic_vector(7 downto 0);
   signal dip         : std_logic_vector(4 downto 0);
   signal ready       : std_logic;
   signal restart     : std_logic;

   signal warrior     : std_logic_vector(7 downto 0);
   signal valkyrie    : std_logic_vector(7 downto 0);
   signal wizard      : std_logic_vector(7 downto 0);
   signal elf         : std_logic_vector(7 downto 0);
   signal coin        : std_logic_vector(3 downto 0);
   signal system      : std_logic_vector(4 downto 0);

   signal gfx_addr    : std_logic_vector(17 downto 0);
   signal gfx_data    : std_logic_vector(31 downto 0);
   signal char_addr   : std_logic_vector(13 downto 0);
   signal char_data   : std_logic_vector(7 downto 0);
   signal main_addr   : std_logic_vector(18 downto 0);
   signal main_data   : std_logic_vector(15 downto 0);
   signal sound_en    : std_logic;
   signal sound_addr  : std_logic_vector(15 downto 0);
   signal sound_data  : std_logic_vector(7 downto 0);
   signal size_addr   : std_logic_vector(7 downto 0);
   signal size_data   : std_logic_vector(3 downto 0);

   signal clk_quarter : std_logic;
   signal phase       : std_logic_vector(1 downto 0);
   signal ram_cs      : std_logic;
   signal ram_we      : std_logic;
   signal ram_addr    : std_logic_vector(12 downto 1);
   signal ram_lanes   : std_logic_vector(1 downto 0);
   signal ram_data    : std_logic_vector(15 downto 0);
   signal sound_we    : std_logic;
   signal sound_byte  : std_logic_vector(7 downto 0);

   signal board_reset : std_logic := '1';
   signal pixel       : std_logic := '0';
   signal pixel_d     : std_logic := '0';

   signal bright      : std_logic_vector(3 downto 0);
   signal red         : std_logic_vector(3 downto 0);
   signal green       : std_logic_vector(3 downto 0);
   signal blue        : std_logic_vector(3 downto 0);
   signal hsync_n     : std_logic;
   signal vsync_n     : std_logic;
   signal hblank_n    : std_logic;
   signal vblank_n    : std_logic;
   signal sound_l     : std_logic_vector(15 downto 0);
   signal sound_r     : std_logic_vector(15 downto 0);

   -- a colour is 4 bits of its own and 4 of brightness, and shows as their
   -- product: 17 x colour x 17 x brightness / 256, as in MAME
   function mix(colour, level : std_logic_vector(3 downto 0)) return std_logic_vector is
      variable both : unsigned(7 downto 0);
      variable part : unsigned(13 downto 0);
   begin
      both := unsigned(colour) * unsigned(level);
      part := ('0' & both & "00000") + both;
      return std_logic_vector(both + part(13 downto 8));
   end function;

begin

   loader : entity work.gauntlet_loader
   port map (
      i_clk          => clk(0),
      ioctl_download => ioctl_download,
      ioctl_index    => ioctl_index,
      ioctl_addr     => ioctl_addr,
      ioctl_dout     => ioctl_dout,
      ioctl_wr       => ioctl_wr,
      o_write        => write,
      o_addr         => write_addr,
      o_high         => write_high,
      o_data         => write_data,
      o_dip          => dip,
      o_ready        => ready,
      o_restart      => restart
   );

   memory : entity work.gauntlet_memory
   port map (
      i_clk        => clk(1),
      i_pixel      => pixel,
      i_write      => write,
      i_write_addr => write_addr,
      i_write_high => write_high,
      i_write_data => write_data,
      i_gfx_addr   => gfx_addr,
      o_gfx_data   => gfx_data,
      i_char_addr  => char_addr,
      o_char_data  => char_data,
      i_main_addr  => main_addr,
      o_main_data  => main_data,
      i_sound_en   => sound_en,
      i_sound_addr => sound_addr,
      o_sound_data => sound_data,
      i_phase      => phase,
      i_ram_cs     => ram_cs,
      i_ram_we     => ram_we,
      i_ram_addr   => ram_addr,
      i_ram_lanes  => ram_lanes,
      i_ram_data   => ram_data,
      i_sound_we   => sound_we,
      i_sound_byte => sound_byte,
      o_req        => sram_req,
      o_we         => sram_we,
      o_addr       => sram_addr,
      o_be         => sram_be,
      o_din        => sram_din,
      i_dout       => sram_dout
   );

   controls : entity work.gauntlet_controls
   port map (
      i_clk      => clk(0),
      joystick_0 => joystick_0(7 downto 0),
      joystick_1 => joystick_1(7 downto 0),
      ps2_key    => ps2_key,
      i_dip      => dip(3 downto 0),
      o_warrior  => warrior,
      o_valkyrie => valkyrie,
      o_wizard   => wizard,
      o_elf      => elf,
      o_coin     => coin
   );

   process (clk(2))
   begin
      if rising_edge(clk(2)) then
         board_reset <= reset or restart or not ready;
         pixel       <= not pixel;
      end if;
   end process;

   clk_quarter <= not clk(0);
   system <= (not dip(DIP_SERVICE)) & coin;

   board : entity work.gauntlet_board
   port map (
      I_CLK_14M   => clk_quarter,
      I_CLK_7M    => clk(2),
      I_CLK_CPU   => clk(1),
      I_RESET     => board_reset,
      I_P1        => warrior,
      I_P2        => valkyrie,
      I_P3        => wizard,
      I_P4        => elf,
      I_SYS       => system,
      I_SLAP_TYPE => SLAPSTIC_TYPE,
      O_LEDS      => open,
      O_AUDIO_L   => sound_l,
      O_AUDIO_R   => sound_r,
      O_VIDEO_I   => bright,
      O_VIDEO_R   => red,
      O_VIDEO_G   => green,
      O_VIDEO_B   => blue,
      O_HSYNC     => hsync_n,
      O_VSYNC     => vsync_n,
      O_CSYNC     => open,
      O_HBLANK    => hblank_n,
      O_VBLANK    => vblank_n,
      O_PHASE     => phase,
      O_RAM_CS    => ram_cs,
      O_RAM_WE    => ram_we,
      O_RAM_ADDR  => ram_addr,
      O_RAM_LANES => ram_lanes,
      O_RAM_DATA  => ram_data,
      O_SOUND_WE  => sound_we,
      O_SOUND_DATA => sound_byte,
      O_GP_EN     => open,
      O_GP_ADDR   => gfx_addr,
      I_GP_DATA   => gfx_data,
      O_CP_ADDR   => char_addr,
      I_CP_DATA   => char_data,
      O_MP_EN     => open,
      O_MP_ADDR   => main_addr,
      I_MP_DATA   => main_data,
      O_4R_ADDR   => size_addr,
      I_4R_DATA   => size_data,
      O_AP_EN     => sound_en,
      O_AP_ADDR   => sound_addr,
      I_AP_DATA   => sound_data
   );

   sizes : entity work.PROM_4R_G1
   port map (
      CLK  => clk(0),
      ADDR => size_addr,
      DATA => size_data
   );

   -- The board changes its colours in the middle of a pixel and its blanking
   -- at the start, so both belong together at the end.
   process (clk(0))
   begin
      if rising_edge(clk(0)) then
         pixel_d <= pixel;
         ce_pix  <= '0';
         if pixel = pixel_d then
            ce_pix <= '1';
            HSync  <= not hsync_n;
            VSync  <= not vsync_n;
            HBlank <= not hblank_n;
            VBlank <= not vblank_n;
            R      <= mix(red, bright);
            G      <= mix(green, bright);
            B      <= mix(blue, bright);
            if ready = '0' then
               R <= (others => '0');
               G <= (others => '0');
               B <= (others => '0');
            end if;
            AUDIO_L <= sound_l;
            AUDIO_R <= sound_r;
         end if;
      end if;
   end process;

   AUDIO_S    <= '1';
   keyb_row   <= (others => '1');
   ioctl_wait <= '0';

end architecture;
