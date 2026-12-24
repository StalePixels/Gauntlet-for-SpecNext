#!/usr/bin/env python3
# Gauntlet for SpecNext
# SPDX-License-Identifier: GPL-3.0-or-later
"""Adds the notices of this core to the NOTICES.TXT that shelltool.py prepare
wrote: who made the parts of others in it, the notices that two of them ask
for in what goes with a bitstream, and the GNU GPL.

usage: notices.py [core folder]    (core/ of this repository without it)
"""

import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
RULE = "\n" + "-" * 72 + "\n"
TITLE = "Gauntlet for SpecNext"
ABOUT = """The core is free software under the GNU General Public License, version 3 or
later. The text of the licence is at the end of this file. The source is the
Gauntlet-for-SpecNext repository of StalePixels, with third_party/ unchanged
from these projects:

- the Gauntlet board, (c) 2020 d18c7db, GNU GPL version 3 or later
- JT51, the YM2151, by Jose Tejada Gomez, GNU GPL version 3 or later
- J68, the 68000, (c) 2011-2018 Frederic Requin, ISC licence
- T65, the 6502, and the POKEY, with their notices below"""


def notice(path):
    """The first comment from its copyright line to the end of its disclaimer."""
    lines = (REPO / path).read_text(errors="replace").splitlines()
    first = next(i for i, line in enumerate(lines) if "Copyright" in line)
    last = next(i for i, line in enumerate(lines) if "POSSIBILITY OF SUCH DAMAGE" in line)
    return "\n".join(line[2:].strip() for line in lines[first:last + 1])


def main():
    core = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else REPO / "core"
    out = core / "build/out/NOTICES.TXT"
    text = out.read_text()
    if TITLE in text:
        return
    parts = [TITLE + "\n\n" + ABOUT,
             "T65, the 6502 of this core\n\n" + notice("third_party/t65/T65.vhd"),
             "The POKEY of this core\n\n" + notice("third_party/pokey/POKEY.vhd"),
             (REPO / "LICENSE").read_text().strip("\n")]
    out.write_text(text.rstrip("\n") + "\n" + "".join(RULE + p + "\n" for p in parts))


if __name__ == "__main__":
    main()
