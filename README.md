# Gauntlet for SpecNext

A Gauntlet arcade core for the ZX Spectrum Next. One source tree builds it for all three boards.

| Board | FPGA | Toolchain | Bitstream |
|---|---|---|---|
| KS1 (Issue 2) | `xc6slx16` | Xilinx ISE 14.7 | `core.bit` |
| KS2 (Issue 4) | `xc7a15tcsg324-1` | Vivado 2022.2 | `core2.bit` |
| KS3 (Issue 5) | `xc7a35tcsg324-2` | Vivado 2022.2 | `core3.bit` |

The core is Atari's Gauntlet board of 1985: the main CPU, a 6502 for the sound, the scrolling playfield, the motion objects, the slapstic protection chip, and all three sound chips. The YM2151 plays the music, the POKEY makes the effects, and the TMS5220 speaks.

**[The core's page](https://www.stalepixels.com/fpga/gauntlet/)** has the controls and how to set it up. On a Next with [SPUN](https://spun.nextbestnetwork.com/catalogue/d5rm7r):

```
.spun get d5rm7r
```

There is no game in the core. You make a game file from your own ROMs, with the [NCR Maker](https://www.stalepixels.com/fpga/ncrmaker/) in your browser, and the core loads it when it starts. The core is for one game: Gauntlet, revision 14, MAME's `gauntlet` set.

The core runs on the shell of the StalePixels FPGA Framework, which gives it VGA, HDMI with sound, the pads, the keyboards and the menu.

## Picture

The game's picture is 336 pixels wide and 240 high, on a landscape monitor as on the cabinet, at 59.8 Hz. On HDMI it fills a 720 x 480 picture, with each line shown twice. VGA follows the Next's `scandoubler` setting: 31 kHz with it on, 15 kHz with it off.

## Install

1. Make the folder `/machines/gauntlet/` on the Next's SD card.
2. Copy the contents of `core/build/out/` into it: `core.bit`, `core2.bit` and `core3.bit`, `core.cfg`, `shell.cfg` and `NOTICES.TXT`.
3. Make the game file and copy it into the same folder.
4. Start the core from the Next's core menu. It loads `GAUNTLET.NCR`, which the line `game=` in `core.cfg` names. Edit that line to start with another file.
5. To load a game file by hand, press DRIVE for the menu, and choose Games.

The file has 472 KB, and the shell loads it in about a second. The screen then stays black for about 7 more seconds, while the game writes its settings into an empty EEPROM.

If the menu shows `CRC error`, run `.defrag` on the file.

A KS1 needs SRAM chips of 20 ns or faster.

## Make the game file

Use the [NCR Maker](https://www.stalepixels.com/fpga/ncrmaker/): choose Gauntlet, open your ROM files or a zip of them, and save `GAUNTLET.NCR`. It runs in your browser, uploads nothing, and checks each ROM. The [file format](https://www.stalepixels.com/fpga/ncr/) is documented too.

The framework's own tool makes the same file. `games/gauntlet.ini` is the template. It lists the ROM files with their sizes and CRC-32s.

1. Copy it into a folder with your ROM files.
2. From the top of the repository, run the tool on it:

```
python3 framework/tools/shelltool.py ncr <folder>/gauntlet.ini GAUNTLET.NCR
```

The tool does not check the CRC-32s.

`136037-104.6p` has 8 KB in the template, with CRC-32 `9e2a5b59`. Newer MAME sets have it with 16 KB, CRC-32 `6c276a1d`, and nothing but zeros in the second half. The first 8 KB of that file are the file that the template names.

The core needs none of the three PROMs, `74s472-136037-101.7u`, `74s472-136037-102.5l` and `74s287-136037-103.4r`: it works out what is in them.

## Players and characters

The cabinet has four places, one for each character: Warrior, Valkyrie, Wizard and Elf. Each has a joystick, two buttons and a coin slot of its own. The Next has two pads, so two people can play, and each picks a character in the menu:

1. Press DRIVE and choose DIP switches.
2. Set Left player and Right player. They start as Warrior and Valkyrie.
3. Choose Save to keep them for the next time, or Exit for now.

A player can change to another character in the middle of a game. The health of the one that they leave stays in the game, and keeps running out. When both have the same character, both control it.

## Controls

| | Left player | Right player |
|---|---|---|
| Move | left pad, or the arrow keys | right pad, or `R` `F` `D` `G` for up, down, left and right |
| Fire | B, or Space | B, or `A` |
| Magic, and start | C or Start, or CAPS SHIFT or `1` | C or Start, or `S` or `2` |
| Insert a coin | A, or `5` | A, or `6` |

As on the cabinet, one button is both start and magic. A coin goes into the slot of the player's own character, and gives it health, also in the middle of a game. Hold fire to shoot without moving.

A joystick with one button moves and fires. Use the keyboard for the rest. Both keyboards work, the Next's own and PS/2, and on PS/2 both Shift keys are CAPS SHIFT.

- DRIVE opens and closes the menu, with Games, DIP switches, Reset core and Exit to Next.
- A short press of RESET restarts the game. Hold RESET for a second and release it to go back to the Next.

## DIP switches

| Switch | Choices |
|---|---|
| Left player | Warrior, Valkyrie, Wizard, Elf |
| Right player | the same |
| Service | On shows the board's test menu, with the game's settings. A change restarts the game |

The board has no DIP switches. It keeps its settings, such as the health for a coin and the difficulty, in an EEPROM, and you change them in the test menu.

With Service on, the board first tests its memory. The screen is white for about 9 seconds and then black, until the menu comes. The Warrior's buttons work the menu, so one player has to be the Warrior: magic goes to the next page.

## What is not saved

The core does not write the EEPROM to the SD card. Each time that the core starts, the game makes a new one with Atari's settings and high scores. A reset keeps it. So these last until you leave the core or turn the Next off:

- the high scores
- the settings from the test menu
- the counts of coins and games

## Differences from the board

- The picture rate is 59.79 Hz, and the board's 59.92 Hz. Everything is 0.23% slower, the music too. Every board's PLL makes this rate exactly.
- The main CPU is a 68000, and the board's a 68010. The game's program uses nothing that a 68000 does not have. The CPU has the bus of the real one, clock for clock, but not the exact time of each instruction.
- The speech chip does what the game asks of it, and has no other commands.
- The sound has no model of the board's analogue filters. The speech is smoothed between its samples in their place.

## Build

Get the source with its framework:

```
git clone --recurse-submodules https://github.com/StalePixels/Gauntlet-for-SpecNext.git
```

Run these from the top of the repository, the ones for a board with its vendor tool's environment loaded:

```
python3 framework/tools/shelltool.py prepare core
python3 tools/notices.py
xtclsh framework/shell/boards/issue2/build.tcl core
vivado -mode batch -source framework/shell/boards/issue4/build.tcl -tclargs core
vivado -mode batch -source framework/shell/boards/issue5/build.tcl -tclargs core
```

`core/build/out/` then has everything for the SD card but the game file. A build that misses timing ends with an error.

The tools give warnings for these and they stay:

- inputs of `core_top` that the shell gives every core and this one does not read: `keyb_col`, `nmi_press`, `settings`, the upper joystick bits, `sram_ready` and `sram_done`
- in `third_party/` and the four files of `rtl/` that come from the Gauntlet project: signals and registers that this game does not use, a latch in `VIDEO.vhd` that is always open, and, in ISE, one line for each bit of the slapstic's constants
- in the J68: its debug outputs, which are not connected
- in Vivado, `REQP-1840`: the YM2151's reset is asynchronous, and it reaches the address of two of its tables. They are read only, so nothing in them can change
- in the shell's HDMI line buffer: the counters for a picture that it repeats or stretches

The framework's README has the shell's own.

### Simulation

`sim/run.py` runs `core_top` with a game file and writes frames as PNG and the sound as WAV. It needs GHDL and Verilator. The OSS CAD Suite has both.

```
sim/run.py GAUNTLET.NCR out 900 500:a=1 510:a=0 560:start=1 570:start=0 shot:480 shot:800
```

That puts in a coin at frame 500, starts a game at frame 560 and writes two frames. `sim/tb.cpp` lists the options.

## Source

| Folder | Contents |
|---|---|
| `core/` | `core.ini`, the build description with the clocks and the source list |
| `rtl/` | The core. `core_top.vhd` is its top, and `gauntlet_board.vhd` the arcade board |
| `games/` | The template for the game file |
| `sim/` | The simulation |
| `third_party/` | The parts of others, unchanged, each with its licence |
| `spun/` | The script that makes the package for SPUN, the Next's package manager, and its README |
| `tools/` | The scripts that add this core's notices to `NOTICES.TXT` and that write the 68000's memory files |
| `framework/` | Submodule with the shell, never edited here |

`gauntlet_memory.vhd` has the ROMs and the CPUs' RAM in the SRAM. Each of the board's pixels has three accesses, always for the same users, so the picture never waits. `gauntlet_loader.vhd` says how the game file is laid out. It starts the game only when the whole file came in order, so the core stays black after a file that is broken or for another core.

`main_board.vhd`, `sound_board.vhd`, `gauntlet_board.vhd` and `playfield_scroll.vhd` come from the project of `third_party/gauntlet`, with the changes that their headers list. `board_parts.vhd` has the board's PROMs as arithmetic.

## Licence

GPL-3.0-or-later, because the board and the YM2151 are. See `LICENSE`. The shell in `framework/` is MPL-2.0.

| Part | From | Licence |
|---|---|---|
| The Gauntlet board | <https://github.com/MiSTer-devel/Arcade-Gauntlet_MiSTer> at `2f17ec497cc9eaea92aac60b03edaa8c1e20a0fd`, by d18c7db | GPL-3.0-or-later |
| The YM2151, JT51 | <https://github.com/jotego/jt51> at `286ef792c0d2845d3498b454391f7ec9f3c9ebea`, by Jose Tejada Gomez | GPL-3.0-or-later |
| The 68000, J68 | <https://github.com/fredrequin/j68_cpu> at `538badf8def66dc900947be665d0eac6f9ff833e`, by Frederic Requin | ISC |
| The 6502, T65 | the Gauntlet project, by Daniel Wallner, MikeJ, Wolfgang Scherr and Morten Leikvoll | BSD-style, in its files |
| The POKEY | the Gauntlet project, by MikeJ | BSD-style, in its file |

The hardware facts and the speech chip's rules and tables come from MAME's `gauntlet` driver and its `tms5220` device. No code from them is here.
