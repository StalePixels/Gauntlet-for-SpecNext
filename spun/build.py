#!/usr/bin/env python3
# Gauntlet for SpecNext
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the SPUN package, build/spun/gauntlet-<version>.zip.

spun/build.py <version> [<core folder>]

<version> is the one that SPUN shows. <core folder> has the files for
/machines/gauntlet, and is core/build/out unless another is given.

SPUN puts gauntlet.core/ in /machines/gauntlet/. README.TXT stays in the install
directory.
"""
import pathlib
import sys
import zipfile

HERE = pathlib.Path(__file__).resolve().parent
TOP = HERE.parent
CORE_FILES = ("core.bit", "core2.bit", "core3.bit", "core.cfg", "shell.cfg", "NOTICES.TXT")
LIMIT = 4 * 1024 * 1024         # of a package on SPUN

if len(sys.argv) < 2:
    sys.exit(__doc__)
core = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else TOP / "core" / "build" / "out"
files = {f"gauntlet.core/{name}": core / name for name in CORE_FILES}
files["README.TXT"] = HERE / "README.TXT"
missing = [str(path) for path in files.values() if not path.is_file()]
if missing:
    sys.exit("spun/build.py: missing " + ", ".join(missing))
if not files["README.TXT"].read_text().isascii():
    sys.exit("spun/build.py: README.TXT must be plain ASCII")

out = TOP / "build" / "spun" / f"gauntlet-{sys.argv[1]}.zip"
out.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as package:
    for name, path in files.items():
        info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = 0o644 << 16
        package.writestr(info, path.read_bytes())
if out.stat().st_size > LIMIT:
    sys.exit(f"spun/build.py: {out.name} is larger than 4 MB")
print(out)
