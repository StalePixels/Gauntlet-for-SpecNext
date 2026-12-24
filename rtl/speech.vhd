-- Gauntlet for SpecNext
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The TMS5220 speech chip, as much of it as the game uses: Speak External,
-- Reset, and the ready output. It has the ports of the TMS5220 in
-- the project of third_party/gauntlet. What the board leaves open stays
-- at 0.
--
-- The chip gives one sample every 80 clocks of I_ENA. That one makes the ten
-- stages of its filter one after the other with a single multiplier, and so
-- does this, on the faster I_OSC. The tables are those of the chip, as MAME's
-- tms5110r.hxx and TMS5220.vhd have them, and so are the rules for frames.
--
-- A frame is 200 samples: 8 steps, each of 12 parameters with two samples
-- (A and B) and one sample more. The B sample moves its parameter towards the
-- frame's value. The last sample of the first step reads the next frame from
-- the 16-byte queue.
--
-- The output goes from each sample to the next in eight steps. That takes most
-- of the hiss of the 8 kHz steps away, as the board's filter does.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity TMS5220 is
   port (
      I_OSC    : in  std_logic;
      I_ENA    : in  std_logic;
      I_WSn    : in  std_logic;
      I_RSn    : in  std_logic;
      I_DATA   : in  std_logic;
      I_TEST   : in  std_logic;
      I_DBUS   : in  std_logic_vector(7 downto 0);

      O_DBUS   : out std_logic_vector(7 downto 0);
      O_RDYn   : out std_logic;
      O_INTn   : out std_logic;
      O_M0     : out std_logic;
      O_M1     : out std_logic;
      O_ADD8   : out std_logic;
      O_ADD4   : out std_logic;
      O_ADD2   : out std_logic;
      O_ADD1   : out std_logic;
      O_ROMCLK : out std_logic;
      O_T11    : out std_logic;
      O_IO     : out std_logic;
      O_PRMOUT : out std_logic;
      O_SPKR   : out signed(13 downto 0)
   );
end entity;

architecture rtl of TMS5220 is

   -- the parameters' tables in one: a parameter's part starts at BASE
   type table_t is array (0 to 255) of integer range -512 to 511;
   constant TABLE : table_t := (
      -- 0x00 K6
      -256, -212, -168, -123,  -79,  -35,   10,   54,   98,  143,  187,  232,  276,  320,  365,  409,
      -- 0x10 K7
      -308, -260, -212, -164, -117,  -69,  -21,   27,   75,  122,  170,  218,  266,  314,  361,  409,
      -- 0x20 K8, 0x28 K9
      -256, -161,  -66,   29,  124,  219,  314,  409, -256, -176,  -96,  -15,   65,  146,  226,  307,
      -- 0x30 K10
      -205, -132,  -59,   14,   87,  160,  234,  307,    0,    0,    0,    0,    0,    0,    0,    0,
      -- 0x40 pitch
         0,   15,   16,   17,   18,   19,   20,   21,   22,   23,   24,   25,   26,   27,   28,   29,
        30,   31,   32,   33,   34,   35,   36,   37,   38,   39,   40,   41,   42,   44,   46,   48,
        50,   52,   53,   56,   58,   60,   62,   65,   68,   70,   72,   76,   78,   80,   84,   86,
        91,   94,   98,  101,  105,  109,  114,  118,  122,  127,  132,  137,  142,  148,  153,  159,
      -- 0x80 K1
      -501, -498, -497, -495, -493, -491, -488, -482, -478, -474, -469, -464, -459, -452, -445, -437,
      -412, -380, -339, -288, -227, -158,  -81,   -1,   80,  157,  226,  287,  337,  379,  411,  436,
      -- 0xA0 K2
      -328, -303, -274, -244, -211, -175, -138,  -99,  -59,  -18,   24,   64,  105,  143,  180,  215,
       248,  278,  306,  331,  354,  374,  392,  408,  422,  435,  445,  455,  463,  470,  476,  506,
      -- 0xC0 energy
         0,    1,    2,    3,    4,    6,    8,   11,   16,   23,   33,   47,   63,   85,  114,    0,
      -- 0xD0 K3
      -441, -387, -333, -279, -225, -171, -117,  -63,   -9,   45,   98,  152,  206,  260,  314,  368,
      -- 0xE0 K4
      -328, -273, -217, -161, -106,  -50,    5,   61,  116,  172,  228,  283,  339,  394,  450,  506,
      -- 0xF0 K5
      -328, -282, -235, -189, -142,  -96,  -50,   -3,   43,   90,  136,  182,  229,  275,  322,  368);

   -- by parameter: 0 energy, 1 pitch, 2 to 11 K1 to K10
   type base_t is array (0 to 15) of std_logic_vector(7 downto 0);
   constant BASE : base_t := (x"C0", x"40", x"80", x"A0", x"D0", x"E0", x"F0", x"00",
                              x"10", x"20", x"28", x"30", x"00", x"00", x"00", x"00");
   type size_t is array (0 to 15) of integer range 0 to 7;
   constant SIZE : size_t := (4, 6, 5, 5, 4, 4, 4, 4, 4, 3, 3, 3, 0, 0, 0, 0);

   type chirp_t is array (0 to 31) of integer range 0 to 127;
   constant CHIRP : chirp_t := (
      0, 3, 15, 40, 76, 108, 113, 80, 37, 38, 76, 68, 26, 50, 59, 19,
      55, 26, 37, 31, 29, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);

   -- how far a step goes: the rest of the way, or 1/2, 1/4 or 1/8 of it
   type shift_t is array (0 to 7) of integer range 0 to 3;
   constant SHIFTS : shift_t := (0, 3, 3, 3, 2, 2, 1, 1);

   type state_t is (IDLE, BITS, FIELD, FRAME, MOVE, SHIFT, STORE, EXCITE, SCALE,
                    DOWN, DOWN_ADD, UP, UP_ADD, OUTPUT);
   signal state     : state_t := IDLE;

   -- the queue, in single bits
   type fifo_t is array (0 to 15) of std_logic_vector(7 downto 0);
   signal fifo      : fifo_t := (others => (others => '0'));
   signal fifo_in   : unsigned(3 downto 0) := (others => '0');
   signal fifo_out  : unsigned(6 downto 0) := (others => '0');   -- byte, bit
   signal fifo_used : unsigned(4 downto 0) := (others => '0');   -- bytes
   signal fifo_byte : std_logic_vector(7 downto 0);
   signal fifo_bit  : std_logic;

   -- the frame's values as numbers into the table, and the present values
   type index_t is array (0 to 15) of std_logic_vector(5 downto 0);
   signal index     : index_t := (others => (others => '0'));
   type value_t is array (0 to 15) of signed(9 downto 0);
   signal value     : value_t := (others => (others => '0'));
   -- the filter's memory
   type delay_t is array (0 to 15) of signed(14 downto 0);
   signal delay     : delay_t := (others => (others => '0'));

   attribute ram_style : string;
   attribute ram_style of fifo  : signal is "distributed";
   attribute ram_style of index : signal is "distributed";
   attribute ram_style of value : signal is "distributed";
   attribute ram_style of delay : signal is "distributed";

   signal ws_d      : std_logic := '1';
   signal clear     : std_logic;                        -- the chip's reset
   signal external  : std_logic := '0';                 -- DDIS: bytes go to the queue
   signal enabled   : std_logic := '0';                 -- SPEN
   signal talk      : std_logic := '0';                 -- TALK
   signal talking   : std_logic := '0';                 -- TALKD
   signal wipe      : unsigned(4 downto 0) := "10000";  -- 0 to 15: clears the memories

   signal divide    : unsigned(6 downto 0) := (others => '0');  -- 80 clocks a sample
   signal tick      : std_logic := '0';
   signal step      : unsigned(2 downto 0) := (others => '0');  -- IP
   signal param     : unsigned(3 downto 0) := (others => '0');  -- PC
   signal part_b    : std_logic := '0';

   signal old_quiet : std_logic := '1';                 -- OLDE
   signal old_noise : std_logic := '1';                 -- OLDP
   signal new_quiet : std_logic := '1';
   signal new_noise : std_logic := '1';
   signal hold      : std_logic := '1';                 -- no steps in this frame
   signal zero      : std_logic := '1';                 -- energy and pitch stay 0
   signal zero_k    : std_logic := '1';                 -- so do K5 to K10
   signal repeated  : std_logic := '0';
   signal period    : unsigned(7 downto 0) := (others => '0');
   signal place     : unsigned(8 downto 0) := (others => '0');  -- in the pitch period
   signal restart   : std_logic := '0';
   signal noise     : std_logic_vector(12 downto 0) := (others => '1');
   signal kick      : signed(7 downto 0) := (others => '0');
   signal energy    : signed(9 downto 0) := (others => '0');

   signal which     : unsigned(3 downto 0) := (others => '0');  -- a parameter
   signal stage     : unsigned(3 downto 0) := (others => '0');  -- of the filter
   signal count     : unsigned(2 downto 0) := (others => '0');
   signal got       : std_logic_vector(5 downto 0) := (others => '0');
   signal move_by   : signed(10 downto 0) := (others => '0');
   signal u         : signed(14 downto 0) := (others => '0');
   signal factor    : signed(14 downto 0) := (others => '0');
   signal weight    : signed(9 downto 0) := (others => '0');
   signal product   : signed(14 downto 0) := (others => '0');   -- without its 9 lowest bits
   signal fresh     : signed(7 downto 0) := (others => '0');   -- the one that comes next
   signal sample    : signed(7 downto 0) := (others => '0');
   signal change    : signed(8 downto 0) := (others => '0');   -- from the last one
   signal smooth    : signed(10 downto 0) := (others => '0');   -- on the way, times 8
   signal part      : unsigned(3 downto 0) := (others => '0');  -- of an eighth

   signal next_one  : signed(7 downto 0);
   signal goal      : signed(9 downto 0);
   signal goal_at   : std_logic_vector(7 downto 0);
   signal value_at  : unsigned(3 downto 0);
   signal value_q   : signed(9 downto 0);
   signal value_we  : std_logic;
   signal value_d   : signed(9 downto 0);
   signal index_we  : std_logic;
   signal index_at  : unsigned(3 downto 0);
   signal index_d   : std_logic_vector(5 downto 0);
   signal index_q   : std_logic_vector(5 downto 0);
   signal delay_we  : std_logic;
   signal delay_at  : unsigned(3 downto 0);
   signal delay_d   : signed(14 downto 0);
   signal delay_q   : signed(14 downto 0);
   signal fifo_we   : std_logic;
   signal sum       : signed(14 downto 0);

begin

   O_DBUS   <= (others => '0');
   O_INTn   <= '1';
   O_M0     <= '0';
   O_M1     <= '0';
   O_ADD8   <= '0';
   O_ADD4   <= '0';
   O_ADD2   <= '0';
   O_ADD1   <= '0';
   O_ROMCLK <= '0';
   O_T11    <= '0';
   O_IO     <= '0';
   O_PRMOUT <= '0';
   O_RDYn   <= external and fifo_used(4);
   O_SPKR   <= smooth & "000";

   clear <= not I_WSn and not I_RSn;

   -- the memories
   process (I_OSC)
   begin
      if rising_edge(I_OSC) then
         if fifo_we = '1' then
            fifo(to_integer(fifo_in)) <= I_DBUS;
         end if;
      end if;
   end process;
   process (I_OSC)
   begin
      if rising_edge(I_OSC) then
         if index_we = '1' then
            index(to_integer(index_at)) <= index_d;
         end if;
      end if;
   end process;
   process (I_OSC)
   begin
      if rising_edge(I_OSC) then
         if value_we = '1' then
            value(to_integer(value_at)) <= value_d;
         end if;
      end if;
   end process;
   process (I_OSC)
   begin
      if rising_edge(I_OSC) then
         if delay_we = '1' then
            delay(to_integer(delay_at)) <= delay_d;
         end if;
      end if;
   end process;
   fifo_byte <= fifo(to_integer(fifo_out(6 downto 3)));
   fifo_bit  <= fifo_byte(to_integer(fifo_out(2 downto 0)));
   index_q   <= index(to_integer(index_at));
   value_q   <= value(to_integer(value_at));
   delay_q   <= delay(to_integer(delay_at));

   fifo_we   <= '1' when external = '1' and ws_d = '1' and I_WSn = '0' and I_RSn = '1' and
                         fifo_used(4) = '0' else '0';

   -- wipe gives the frame that the chip has before its first: nothing for the
   -- energy, the pitch and K1 to K4, and the highest numbers for the rest
   index_we  <= '1' when wipe(4) = '0' or state = FIELD else '0';
   index_at  <= wipe(3 downto 0) when wipe(4) = '0' else which;
   index_d   <= got when wipe(4) = '1' else
                "000000" when wipe(3 downto 0) < 6 else
                "001111" when wipe(3 downto 0) < 9 else
                "000111";

   -- parameter K(n) is at n + 1, and stage n - 1 of the filter needs it
   value_we  <= '1' when wipe(4) = '0' or state = STORE else '0';
   value_at  <= wipe(3 downto 0) when wipe(4) = '0' else
                which when state = MOVE or state = STORE else
                stage + 2;
   value_d   <= (others => '0') when wipe(4) = '0' or (zero = '1' and which < 6) or
                                     (zero_k = '1' and which >= 6) else
                value_q + move_by(9 downto 0);

   goal_at   <= BASE(to_integer(which)) or ("00" & index_q);
   goal      <= to_signed(TABLE(to_integer(unsigned(goal_at))), 10);

   delay_we  <= '1' when wipe(4) = '0' or state = UP_ADD or state = OUTPUT else '0';
   delay_at  <= wipe(3 downto 0) when wipe(4) = '0' else
                stage + 1 when state = UP_ADD else
                stage;
   delay_d   <= (others => '0') when wipe(4) = '0' else
                u when state = OUTPUT else
                sum;

   next_one  <= (others => '0') when talking = '0' else
                x"7F" when u > 2047 else
                x"80" when u < -2048 else
                u(11 downto 4);

   -- both of the filter's sums, on 15 bits as in the chip
   sum       <= u - product when state = DOWN_ADD else factor + product;

   process (I_OSC)
      variable used : unsigned(4 downto 0);
   begin
      if rising_edge(I_OSC) then
         used := fifo_used;
         ws_d <= I_WSn;

         -- one shift of the noise in each of the 20 parts of a sample
         tick <= '0';
         if I_ENA = '1' then
            if divide(1 downto 0) = 3 and talking = '1' then
               noise <= noise(11 downto 0) & (noise(12) xor noise(3) xor noise(2) xor noise(0));
            end if;
            part <= part + 1;
            if part = 9 then
               part   <= (others => '0');
               smooth <= smooth + change;
            end if;
            if divide = 79 then
               divide <= (others => '0');
               tick   <= '1';
            else
               divide <= divide + 1;
            end if;
         end if;

         -- at the same time in each sample, for eight whole steps
         if tick = '1' then
            sample <= fresh;
            change <= resize(fresh, 9) - resize(sample, 9);
         end if;

         if wipe(4) = '0' then
            wipe <= wipe + 1;
         end if;

         product <= resize(shift_right(weight * factor, 9), 15);

         case state is
            when IDLE =>
               stage <= to_unsigned(9, 4);
               which <= param;
               count <= (others => '0');
               got   <= (others => '0');
               if tick = '1' then
                  if talking = '0' then
                     u     <= (others => '0');
                     state <= OUTPUT;
                  elsif step = 0 and param = 12 then
                     which    <= (others => '0');
                     zero     <= '0';
                     zero_k   <= '0';
                     repeated <= '0';
                     state    <= BITS;
                  elsif part_b = '1' then
                     state <= MOVE;
                  else
                     state <= EXCITE;
                  end if;
               end if;

            -- the next frame: a number of bits for each parameter, and between
            -- the energy and the pitch one bit that says that the Ks stay
            when BITS =>
               if external = '1' and used /= 0 then
                  if fifo_out(2 downto 0) = 7 then
                     used := used - 1;
                  end if;
                  fifo_out <= fifo_out + 1;
                  got      <= got(4 downto 0) & fifo_bit;
               else
                  got      <= got(4 downto 0) & '0';
               end if;
               count <= count + 1;
               if which = 1 and count = 0 then
                  repeated <= fifo_bit;
                  got      <= (others => '0');
               end if;
               if (which = 1 and count = 6) or (which /= 1 and count = SIZE(to_integer(which)) - 1) then
                  state <= FIELD;
               end if;

            when FIELD =>
               count <= (others => '0');
               got   <= (others => '0');
               which <= which + 1;
               state <= BITS;
               if which = 0 then
                  new_quiet <= '0';
                  if got(3 downto 0) = "0000" then
                     new_quiet <= '1';
                     state     <= FRAME;
                  elsif got(3 downto 0) = "1111" then
                     talk    <= '0';
                     enabled <= '0';
                     state   <= FRAME;
                  end if;
               elsif which = 1 then
                  new_noise <= '0';
                  if got = "000000" then
                     new_noise <= '1';
                     zero_k    <= '1';
                  end if;
                  if repeated = '1' then
                     state <= FRAME;
                  end if;
               elsif (which = 5 and new_noise = '1') or which = 11 then
                  state <= FRAME;
               end if;

            when FRAME =>
               hold <= (old_noise xor new_noise) or (old_quiet and not new_quiet) or
                       (old_noise and new_quiet);
               state <= EXCITE;

            when MOVE =>
               move_by <= resize(goal, 11) - resize(value_q, 11);
               if hold = '1' and step /= 0 then
                  move_by <= (others => '0');
               end if;
               count <= to_unsigned(SHIFTS(to_integer(step)), 3);
               state <= SHIFT;

            when SHIFT =>
               if count = 0 then
                  state <= STORE;
               else
                  move_by <= move_by(10) & move_by(10 downto 1);
                  count   <= count - 1;
               end if;

            when STORE =>
               if which = 0 then
                  energy <= value_d;
               end if;
               if which = 1 then
                  period <= unsigned(value_d(7 downto 0));
               end if;
               state <= EXCITE;

            when EXCITE =>
               if old_noise = '1' then
                  kick <= to_signed(64, 8);
                  if noise(0) = '1' then
                     kick <= to_signed(-64, 8);
                  end if;
               elsif place > 31 then
                  kick <= (others => '0');
               else
                  kick <= to_signed(CHIRP(to_integer(place(4 downto 0))), 8);
               end if;
               state <= SCALE;
               -- one clock for the product to come, in SCALE and in each stage
               count <= (others => '0');

            when SCALE =>
               weight <= energy;
               factor <= kick(7) & kick & "000000";
               count  <= count + 1;
               if count = 2 then
                  u     <= product;
                  count <= (others => '0');
                  state <= DOWN;
               end if;

            -- down one stage: u(n) = u(n+1) - k(n) x(n)
            when DOWN =>
               weight <= value_q;
               factor <= delay_q;
               count  <= count + 1;
               if count = 1 then
                  count <= (others => '0');
                  state <= DOWN_ADD;
               end if;

            when DOWN_ADD =>
               u <= sum;
               state <= UP;
               if stage = 9 then
                  stage <= stage - 1;
                  state <= DOWN;
               end if;

            -- and x(n+1) = x(n) + k(n) u(n)
            when UP =>
               factor <= u;
               count  <= count + 1;
               if count = 2 then
                  factor <= delay_q;
                  count  <= (others => '0');
                  state  <= UP_ADD;
               end if;

            when UP_ADD =>
               stage <= stage - 1;
               state <= DOWN;
               if stage = 0 then
                  stage <= stage;
                  state <= OUTPUT;
               end if;

            -- x(0) = u(0), and the chip's converter: 8 bits, of a sample that
            -- is cut at 12
            when OUTPUT =>
               fresh  <= next_one;

               part_b <= not part_b;
               if param = 12 then
                  part_b <= '0';
                  param  <= (others => '0');
                  step   <= step + 1;
                  if step = 7 then
                     restart   <= hold;
                     old_quiet <= new_quiet;
                     old_noise <= new_noise;
                     talking   <= talk;
                     if talking = '1' and talk = '0' then
                        external <= '0';
                     end if;
                     talk      <= talk or enabled;
                  end if;
                  if step = 0 then
                     restart <= '0';
                  end if;
               elsif part_b = '1' then
                  param <= param + 1;
               end if;
               place <= place + 1;
               if place + 1 >= period or restart = '1' then
                  place <= (others => '0');
               end if;
               state <= IDLE;
         end case;

         -- a byte from the game: for the queue, or a command
         if fifo_we = '1' then
            fifo_in <= fifo_in + 1;
            used    := used + 1;
            -- speech starts when the queue is more than half full
            if used = 9 and enabled = '0' and talk = '0' then
               enabled   <= '1';
               zero      <= '1';
               zero_k    <= '1';
               old_quiet <= '1';
               old_noise <= '1';
               new_quiet <= '1';
               new_noise <= '1';
               wipe      <= (others => '0');
            end if;
         elsif external = '1' and used = 0 then
            talk    <= '0';
            enabled <= '0';
         end if;
         if external = '0' and ws_d = '1' and I_WSn = '0' and I_RSn = '1' and
            I_DBUS(6 downto 4) = "110" then
            external <= '1';
            used     := (others => '0');
            fifo_in  <= (others => '0');
            fifo_out <= (others => '0');
         end if;

         if clear = '1' or (I_WSn = '0' and ws_d = '1' and external = '0' and I_DBUS(6 downto 4) = "111") then
            external  <= '0';
            enabled   <= '0';
            talk      <= '0';
            talking   <= '0';
            used      := (others => '0');
            fifo_in   <= (others => '0');
            fifo_out  <= (others => '0');
            zero      <= '1';
            zero_k    <= '1';
            old_quiet <= '1';
            old_noise <= '1';
            new_quiet <= '1';
            new_noise <= '1';
            hold      <= '1';
            wipe      <= (others => '0');
         end if;
         fifo_used <= used;
      end if;
   end process;

end architecture;
