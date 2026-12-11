#!/usr/bin/env python3
"""Links a dialect image so that it ends exactly at the system page.

ld65 places a memory area from its start address, so the image is linked
twice: once to measure it, then with __IMAGE_START__ set to top - size.
The output starts with the 2-byte load address that the header segment
holds, then the image.

  link_dialect.py --ld65 LD65 --cfg CFG --top 0xFD00 --out OUT
                  [--map MAP] [--dbg DBG] OBJECT...
"""

import argparse
import os
import subprocess
import sys
import tempfile


def link(ld65, cfg, start, out, objects, map_file=None, dbg_file=None):
    cmd = [ld65, "-C", cfg, "-D", f"__IMAGE_START__=${start:04X}", "-o", out]
    if map_file:
        cmd += ["-m", map_file]
    if dbg_file:
        cmd += ["--dbgfile", dbg_file]
    cmd += objects
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode:
        sys.stderr.write(result.stdout + result.stderr)
        raise SystemExit(result.returncode)
    with open(out, "rb") as f:
        return f.read()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ld65", required=True)
    parser.add_argument("--cfg", required=True)
    parser.add_argument("--top", required=True, type=lambda v: int(v, 0))
    parser.add_argument("--out", required=True)
    parser.add_argument("--map")
    parser.add_argument("--dbg")
    parser.add_argument("objects", nargs="+")
    args = parser.parse_args()

    with tempfile.TemporaryDirectory() as tmp:
        first = link(args.ld65, args.cfg, 0x0200, os.path.join(tmp, "measure"),
                     args.objects)
    size = len(first) - 2
    start = args.top - size
    image = link(args.ld65, args.cfg, start, args.out, args.objects,
                 args.map, args.dbg)
    if len(image) != len(first):
        raise SystemExit(f"{args.out}: size changed between links "
                         f"({len(first)} then {len(image)} bytes)")
    if image[0] | image[1] << 8 != start:
        raise SystemExit(f"{args.out}: header says ${image[0] | image[1] << 8:04X}, "
                         f"expected ${start:04X}")
    print(f"{os.path.basename(args.out)}: ${start:04X}-${args.top - 1:04X}, "
          f"{size} bytes, program memory {start - 0x200} bytes before start-up "
          f"code is reclaimed")


if __name__ == "__main__":
    main()
