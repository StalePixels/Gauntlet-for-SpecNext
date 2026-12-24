#!/usr/bin/env python3
# Gauntlet for SpecNext
# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs the core in simulation with a game file.

usage: run.py <game.ncr> <out folder> <frames> [option ...]

tb.cpp lists the options. The frames asked for with shot:<frame> become PNG
files in the out folder: <frame>.png, 720 x 480 as HDMI shows it, and
<frame>-core.png with the core's own 336 x 240 pixels. The sound is sound.wav. It needs GHDL with its synthesis, and Verilator, on the PATH: the
OSS CAD Suite has both. GHDL turns the core into Verilog, and Verilator makes
a program of it. sim/build/ keeps that until a source file changes.
Several runs at once work when the program is there already: do a run of 0
frames first.
"""

import hashlib
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import wave
import zlib

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent
CORE = REPO / "core"
BUILD = HERE / "build"
VHDL = ["--std=93c", "-fexplicit", "-fsynopsys"]


def build():
    subprocess.run([sys.executable, REPO / "framework/tools/shelltool.py", "prepare", CORE],
                   check=True, stdout=subprocess.DEVNULL)
    data = [CORE / line for line in (CORE / "build/gen/data.txt").read_text().splitlines()]
    files = [CORE / "build/gen/core_build_pkg.vhd"]
    files += [(CORE / line).resolve()
              for line in (CORE / "build/gen/sources.txt").read_text().splitlines()]
    program = BUILD / "tb"
    stamp = BUILD / "sources.sha256"
    now = hashlib.sha256(b"".join(f.read_bytes() for f in [*files, *data, HERE / "tb.cpp", HERE / "run.py"])).hexdigest()
    if program.is_file() and stamp.is_file() and stamp.read_text() == now:
        return program
    if BUILD.is_dir():
        shutil.rmtree(BUILD)
    BUILD.mkdir()
    vhdl = [f for f in files if f.suffix == ".vhd"]
    verilog_files = [f for f in files if f.suffix == ".v"]
    subprocess.run(["ghdl", "-a", *VHDL, *vhdl], cwd=BUILD, check=True)
    verilog = subprocess.run(["ghdl", "synth", *VHDL, "--latches", "--out=verilog", "core_top"],
                             cwd=BUILD, check=True, stdout=subprocess.PIPE).stdout
    # GHDL writes a latch as "always @(enable) q <= d", which takes d only when
    # the enable changes
    verilog = re.sub(rb"always @\((\w+)\)\n(\s+\w+) <= ", rb"always @*\n if (\1)\2 = ", verilog)
    (BUILD / "core_top.v").write_bytes(verilog)
    subprocess.run(["verilator", "--cc", "--exe", "--build", "-O3", "-CFLAGS", "-O3 -march=native", "-Wno-fatal",
                    "-Wno-lint", "-I" + str(REPO / "rtl"), "--default-language", "1364-2005", "--x-initial", "0", "--top-module", "core_top", "--Mdir", "obj",
                    "-o", program, "core_top.v", *verilog_files, HERE / "tb.cpp"],
                   cwd=BUILD, check=True, stdout=subprocess.DEVNULL)
    for f in data:
        shutil.copy(f.resolve(), BUILD)
    stamp.write_text(now)
    return program


def png(path, width, height, pixels):
    rows = b"".join(b"\0" + pixels[y * width * 3:(y + 1) * width * 3] for y in range(height))

    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data)))

    path.write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def pictures(ppm):
    """The shell shows each line twice, and the nearest pixel to the left in
    each of the 720 places of a line."""
    pixels = ppm.read_bytes().split(b"\n", 3)[3]
    png(ppm.with_name(ppm.stem + "-core.png"), 336, 240, pixels)
    wide = b"".join(
        b"".join(pixels[(y // 2 * 336 + x * 336 // 720) * 3:][:3] for x in range(720)) for y in range(480))
    png(ppm.with_suffix(".png"), 720, 480, wide)
    ppm.unlink()


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    out = pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    # the 68000's memory files are read from the folder it runs in
    subprocess.run([build(), pathlib.Path(sys.argv[1]).resolve(), out.resolve(), *sys.argv[3:]],
                   cwd=BUILD, check=True)
    for ppm in sorted(out.glob("*.ppm")):
        pictures(ppm)
    raw = out / "sound.raw"
    with wave.open(str(out / "sound.wav"), "wb") as f:
        f.setnchannels(2)
        f.setsampwidth(2)
        f.setframerate(55371)
        f.writeframes(raw.read_bytes())
    raw.unlink()


if __name__ == "__main__":
    main()
