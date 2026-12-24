#!/usr/bin/env python3
# Gauntlet for SpecNext
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes the three memory files of rtl/j68.v from the microcode of
third_party/j68, one for each block RAM that the KS1's 68000 has.

usage: j68_memory.py
"""

import pathlib

REPO = pathlib.Path(__file__).resolve().parent.parent
# the bits of a microcode word in each file, highest first
PARTS = {"low": [16, *range(7, -1, -1)], "high": [17, *range(15, 7, -1)], "top": [19, 18]}


def main():
    words = (REPO / "third_party/j68/j68_ram.mem").read_text().split()
    for name, bits in PARTS.items():
        lines = ("".join(w[19 - b] for b in bits) for w in words)
        (REPO / f"rtl/j68_{name}.mem").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
