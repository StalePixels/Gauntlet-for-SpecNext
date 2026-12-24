// Gauntlet for SpecNext
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Runs core_top with a game file loaded through its download port, as the
// shell does it, with a model of the shell's SRAM port, and writes frames and
// the sound. run.py builds and calls it:
//
//   tb <game.ncr> <out folder> <frames> [option ...]
//
//   frame:control=0|1   press or release a control at the start of a frame:
//                       up down left right fire magic a start (left pad),
//                       up2 down2 and so on (right pad),
//                       or key<scan code in hex>, such as key2e
//   shot:frame          write that frame as <frame>.ppm, 336 x 240
//   shots:first-last/n  write every nth frame of those
//   dips:hex            the DIP switch bytes, in place of the file's
//   dips:hex@frame      send them at that frame
//   cut:bytes           stop the load after so many bytes of ROM data and send
//                       no DIP switches, as the shell does with a bad file
//   index:n             load the ROM data with another ioctl_index
//
// Frames count from the end of the load. The sound goes to sound.raw, signed
// 16-bit stereo at 14285714 / 258 Hz, low byte first. The program prints, for
// each frame it writes, the number of lit pixels, and at the end the largest
// and the smallest sample and the raster it measured.

#include "Vcore_top.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <vector>

// SRAM_READ_CLOCKS and SRAM_WRITE_CLOCKS of shell_sram_pkg
static const int READ_CLOCKS = 2, WRITE_CLOCKS = 3;

static Vcore_top *top;
static FILE *sound;
static uint8_t image[240][336][3];
static int px, py, frame = -1000000, lit;
static int hs_old, vs_old, hb_old = 1, vb_old = 1;
static long clocks, line_clocks, frame_clocks, last_line, last_frame;
static int lines, visible_lines, visible_pixels, frame_lines;
static int sample_max = -32768, sample_min = 32767;
static bool new_frame;

static std::vector<uint16_t> sram(1 << 20, 0xdead);
static int busy, left_clocks, writing;
static uint32_t at;

// one rising edge of the SRAM clock, from the outputs before it
static void sram_edge(int &done, int &dout, int &ready)
{
    done = 0;
    dout = -1;
    bool last = busy && left_clocks == 1;
    if (last) {
        done = 1;
        if (!writing) dout = sram[at];
    }
    if (last || !busy) {
        busy = top->sram_req;
        if (busy) {
            writing = top->sram_we;
            at = top->sram_addr & 0xfffff;
            left_clocks = writing ? WRITE_CLOCKS : READ_CLOCKS;
            if (writing) {
                uint16_t mask = (top->sram_be & 1 ? 0xff : 0) | (top->sram_be & 2 ? 0xff00 : 0);
                sram[at] = (sram[at] & ~mask) | (top->sram_din & mask);
            }
        }
    } else
        left_clocks--;
    ready = !busy || left_clocks == 1;
}

static void look()
{
    // the shell takes the outputs at the rising edge of clk(0), from before it
    if (top->ce_pix) {
        if (top->HSync && !hs_old) {
            line_clocks = clocks - last_line;
            last_line = clocks;
            lines++;
        }
        if (top->VSync && !vs_old) {
            frame_clocks = clocks - last_frame;
            last_frame = clocks;
            frame_lines = lines;
            lines = 0;
        }
        if (!top->HBlank && !top->VBlank) {
            if (hb_old)
                px = 0;
            if (px < 336 && py < 240) {
                uint8_t *p = image[py][px];
                p[0] = top->R, p[1] = top->G, p[2] = top->B;
                lit += (p[0] | p[1] | p[2]) != 0;
            }
            px++;
            visible_pixels = px;
        }
        if (top->HBlank && !hb_old && !top->VBlank)
            py++;
        if (top->VBlank && !vb_old) {
            visible_lines = py;
            py = 0;
            new_frame = true;
        }
        vb_old = top->VBlank;
        hb_old = top->HBlank, hs_old = top->HSync, vs_old = top->VSync;
    }
    if (clocks % 258 == 0 && frame >= 0) {
        int16_t s[2] = {(int16_t)top->AUDIO_L, (int16_t)top->AUDIO_R};
        uint8_t b[4] = {(uint8_t)s[0], (uint8_t)(s[0] >> 8), (uint8_t)s[1], (uint8_t)(s[1] >> 8)};
        fwrite(b, 1, 4, sound);
        for (int16_t v : s) {
            if (v > sample_max) sample_max = v;
            if (v < sample_min) sample_min = v;
        }
    }
}

// One period of clk(0), 14.29 MHz: three of clk(1) and half of clk(2)
static void clock_once()
{
    static int half;
    for (int i = 0; i < 3; i++) {
        int done, dout, ready;
        if (i == 0) look();
        sram_edge(done, dout, ready);
        int clk = i < 2 ? 3 : 2;
        if (i == 0) half = !half;
        clk |= half ? 4 : 0;
        top->clk = clk;
        top->eval();
        top->sram_done = done;
        top->sram_ready = ready;
        if (dout >= 0) top->sram_dout = dout;
        // clk(0) falls in the middle of the second period of clk(1)
        top->clk = (i == 0 ? 1 : 0) | (half ? 4 : 0);
        top->eval();
    }
    clocks++;
}

static void send(int index, uint32_t addr, const uint8_t *data, uint32_t n)
{
    top->ioctl_index = index;
    top->ioctl_download = 1;
    for (int i = 0; i < 8; i++) clock_once();
    for (uint32_t i = 0; i < n; i++) {
        top->ioctl_addr = addr + i;
        top->ioctl_dout = data[i];
        top->ioctl_wr = 1;
        clock_once();
        top->ioctl_wr = 0;
        for (int k = 0; k < 3; k++) clock_once();
    }
    top->ioctl_download = 0;
    for (int i = 0; i < 8; i++) clock_once();
}

static uint32_t le32(const uint8_t *p)
{
    return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24;
}

static std::vector<uint8_t> hex(const std::string &s)
{
    std::vector<uint8_t> v;
    for (size_t i = 0; i + 1 < s.size(); i += 2)
        v.push_back(strtoul(s.substr(i, 2).c_str(), nullptr, 16));
    return v;
}

static void press(const std::string &name, int down)
{
    static const std::map<std::string, int> bits = {
        {"right", 0}, {"left", 1}, {"down", 2}, {"up", 3},
        {"fire", 4}, {"magic", 5}, {"a", 6}, {"start", 7}};
    if (name.compare(0, 3, "key") == 0) {
        int code = strtol(name.c_str() + 3, nullptr, 16);
        top->ps2_key = ((~top->ps2_key) & 0x400) | down << 9 | code;
        return;
    }
    bool second = name.back() == '2';
    auto it = bits.find(second ? name.substr(0, name.size() - 1) : name);
    if (it == bits.end()) {
        fprintf(stderr, "unknown control %s\n", name.c_str());
        exit(2);
    }
    uint32_t mask = 1u << it->second;
    if (second)
        top->joystick_1 = down ? top->joystick_1 | mask : top->joystick_1 & ~mask;
    else
        top->joystick_0 = down ? top->joystick_0 | mask : top->joystick_0 & ~mask;
}

int main(int argc, char **argv)
{
    if (argc < 4) return 2;
    std::string out = argv[2];
    int frames = atoi(argv[3]);
    std::multimap<int, std::pair<std::string, int>> events;
    std::set<int> shots;
    std::map<int, std::vector<uint8_t>> dip_at;
    std::vector<uint8_t> dips;
    long cut = -1;
    int index = -1;
    for (int i = 4; i < argc; i++) {
        std::string a = argv[i];
        size_t colon = a.find(':');
        std::string head = a.substr(0, colon), rest = a.substr(colon + 1);
        if (head == "shot") {
            shots.insert(atoi(rest.c_str()));
        } else if (head == "shots") {
            int first = 0, last = 0, step = 1;
            sscanf(rest.c_str(), "%d-%d/%d", &first, &last, &step);
            for (int f = first; f <= last; f += step) shots.insert(f);
        } else if (head == "dips") {
            size_t at_sign = rest.find('@');
            if (at_sign == std::string::npos) dips = hex(rest);
            else dip_at[atoi(rest.c_str() + at_sign + 1)] = hex(rest.substr(0, at_sign));
        } else if (head == "cut") {
            cut = atol(rest.c_str());
        } else if (head == "index") {
            index = atoi(rest.c_str());
        } else {
            size_t eq = rest.find('=');
            events.insert({atoi(head.c_str()), {rest.substr(0, eq), atoi(rest.c_str() + eq + 1)}});
        }
    }

    std::vector<uint8_t> file;
    if (FILE *f = fopen(argv[1], "rb")) {
        for (int c; (c = fgetc(f)) != EOF;) file.push_back(c);
        fclose(f);
    }
    if (file.size() < 512 || memcmp(file.data(), "SPNC\1", 5)) {
        fprintf(stderr, "%s is not a game file\n", argv[1]);
        return 2;
    }

    top = new Vcore_top;
    sound = fopen((out + "/sound.raw").c_str(), "wb");
    top->reset = 1;
    top->keyb_col = 0x7f;
    top->settings = 0x1f;
    for (int i = 0; i < 100; i++) clock_once();

    const uint8_t *load = &file[8 + file[5]], *rec = load + 12 * file[6];
    for (int d = 0; d < file[7]; d++, rec += 1 + rec[0])
        if (rec[1] == 0 && dips.empty()) dips.assign(rec + 3, rec + 3 + rec[2]);
    const uint8_t *data = &file[512];
    long done = 0;
    for (int r = 0; r < file[6]; r++, load += 12) {
        uint32_t n = le32(load + 8);
        if (cut >= 0 && done + (long)n > cut) n = cut > done ? cut - done : 0;
        if (n) send(index < 0 ? load[0] : index, le32(load + 4), data, n);
        data += le32(load + 8);
        done += n;
    }
    if (cut < 0) send(254, 0, dips.data(), dips.size());
    for (int i = 0; i < 100; i++) clock_once();
    top->reset = 0;

    frame = 0;
    new_frame = false;
    while (frame < frames) {
        auto range = events.equal_range(frame);
        for (auto e = range.first; e != range.second; ++e) {
            press(e->second.first, e->second.second);
            clock_once();
            clock_once();
        }
        if (dip_at.count(frame)) send(254, 0, dip_at[frame].data(), dip_at[frame].size());
        lit = 0;
        while (!new_frame) clock_once();
        new_frame = false;
        if (shots.count(frame)) {
            char name[32];
            snprintf(name, sizeof name, "/%05d.ppm", frame);
            FILE *f = fopen((out + name).c_str(), "wb");
            fprintf(f, "P6\n336 240\n255\n");
            fwrite(image, 1, sizeof image, f);
            fclose(f);
            printf("frame %d: %d lit pixels\n", frame, lit);
            fflush(stdout);
        }
        frame++;
    }
    fclose(sound);
    printf("sound: %d to %d\n", sample_min, sample_max);
    printf("raster: %ld clocks a line, %ld a frame, %d lines, %d x %d visible\n", line_clocks,
           frame_clocks, frame_lines, visible_pixels, visible_lines);
    delete top;
    return 0;
}
