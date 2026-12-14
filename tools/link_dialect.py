#!/usr/bin/env python3
"""Links a dialect image so that it ends exactly at the loader.

The loader's lowest address, SYS_LOADER (src/system.inc), is exported by
the image's objects, so the image is linked against the loader it was
assembled with. ld65 places a memory area from its start address, so the
image is linked twice: once to measure it, then with __IMAGE_START__ set
to SYS_LOADER - size and __IMAGE_TOP__ to SYS_LOADER. The size counts the
BUFFERS segment, the image's last, which holds no data and is not in the
file. The output starts with the 2-byte load address that the header
segment holds, then the image.

  link_dialect.py --ld65 LD65 --cfg CFG --out OUT
                  [--map MAP] [--dbg DBG] OBJECT...

--top is accepted and ignored: the top is SYS_LOADER.
"""

import argparse
import os
import re
import subprocess
import sys
import tempfile


def link(ld65, cfg, symbols, out, objects, map_file=None, dbg_file=None):
    """Links, and returns the file's bytes and the symbols ld65 lists."""
    with tempfile.TemporaryDirectory() as tmp:
        labels = os.path.join(tmp, "labels")
        cmd = [ld65, "-C", cfg, "-o", out, "-Ln", labels]
        for name, value in symbols.items():
            cmd += ["-D", f"{name}=${value:04X}"]
        if map_file:
            cmd += ["-m", map_file]
        if dbg_file:
            cmd += ["--dbgfile", dbg_file]
        cmd += objects
        result = subprocess.run(cmd, capture_output=True, text=True)
        if result.returncode:
            sys.stderr.write(result.stdout + result.stderr)
            raise SystemExit(result.returncode)
        found = {}
        with open(labels) as f:
            for line in f:
                m = re.match(r"al ([0-9A-Fa-f]+) \.(\S+)", line)
                if m:
                    found[m.group(2)] = int(m.group(1), 16)
    with open(out, "rb") as f:
        return f.read(), found


def need(found, name, out):
    if name not in found:
        raise SystemExit(f"{out}: the objects do not define {name}")
    return found[name]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ld65", required=True)
    parser.add_argument("--cfg", required=True)
    parser.add_argument("--top", help=argparse.SUPPRESS)
    parser.add_argument("--out", required=True)
    parser.add_argument("--map")
    parser.add_argument("--dbg")
    parser.add_argument("objects", nargs="+")
    args = parser.parse_args()

    with tempfile.TemporaryDirectory() as tmp:
        first, found = link(args.ld65, args.cfg, {"__IMAGE_START__": 0x0200},
                            os.path.join(tmp, "measure"), args.objects)
    top = need(found, "SYS_LOADER", args.out)
    end = (need(found, "__BUFFERS_LOAD__", args.out)
           + need(found, "__BUFFERS_SIZE__", args.out))
    size = end - 0x0200
    start = top - size
    image, found = link(args.ld65, args.cfg,
                        {"__IMAGE_START__": start, "__IMAGE_TOP__": top},
                        args.out, args.objects, args.map, args.dbg)
    if len(image) != len(first):
        raise SystemExit(f"{args.out}: size changed between links "
                         f"({len(first)} then {len(image)} bytes)")
    if image[0] | image[1] << 8 != start:
        raise SystemExit(f"{args.out}: header says ${image[0] | image[1] << 8:04X}, "
                         f"expected ${start:04X}")
    if found["__BUFFERS_LOAD__"] + found["__BUFFERS_SIZE__"] != top:
        raise SystemExit(f"{args.out}: the image does not end at ${top:04X}")
    txttab = need(found, "TXTTAB", args.out)
    if start < txttab:
        raise SystemExit(f"{args.out}: the image (${start:04X}) is below "
                         f"program memory (${txttab:04X})")
    # The pager's frames (src/paging.s): whole pages from TXTTAB up to the
    # image while INIT runs, then up to HEADER (MEMTOP + 1), less any
    # CACHE_FRAMES cap.
    header = need(found, "MEMTOP", args.out) + 1
    print(f"{os.path.basename(args.out)}: ${start:04X}-${top - 1:04X}, "
          f"{size} bytes ({len(image) - 2} in the file), program memory "
          f"{start - txttab} bytes before start-up code is reclaimed; "
          f"frames {(start >> 8) - (txttab >> 8)} while INIT runs, "
          f"{(header >> 8) - (txttab >> 8)} after")


if __name__ == "__main__":
    main()
