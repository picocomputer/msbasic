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

The link also writes each graphics mode's drawing code to a file of its
own, OUT.a to OUT.l (src/dialect.cfg), which the ROM carries as the
assets dialect-<label>a to dialect-<label>l, and the sound code to OUT.z,
the asset dialect-<label>z, and BASIC's tables in XRAM to OUT.y, the
asset dialect-<label>y. The sound code runs so that it ends exactly
at HEADER (MEMTOP + 1), under the image's start-up code: the first link
measures it (SND_RUN, its code and variables) with __SND_START__ at a
placeholder, and the second sets __SND_START__ to HEADER less that.

  link_dialect.py --ld65 LD65 --cfg CFG --out OUT
                  [--map MAP] [--dbg DBG] OBJECT...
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
    parser.add_argument("--out", required=True)
    parser.add_argument("--map")
    parser.add_argument("--dbg")
    parser.add_argument("--cache-frames", type=int, default=0,
                        help="the build's CACHE_FRAMES (0: no cap)")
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
    # The image only moves between the links, so HEADER moves with it.
    snd_run = need(found, "SND_RUN", args.out)
    snd_start = need(found, "MEMTOP", args.out) + 1 - 0x0200 + start - snd_run
    image, found = link(args.ld65, args.cfg,
                        {"__IMAGE_START__": start, "__IMAGE_TOP__": top,
                         "__SND_START__": snd_start},
                        args.out, args.objects, args.map, args.dbg)
    if len(image) != len(first):
        raise SystemExit(f"{args.out}: size changed between links "
                         f"({len(first)} then {len(image)} bytes)")
    if image[0] | image[1] << 8 != start:
        raise SystemExit(f"{args.out}: header says ${image[0] | image[1] << 8:04X}, "
                         f"expected ${start:04X}")
    if found["__BUFFERS_LOAD__"] + found["__BUFFERS_SIZE__"] != top:
        raise SystemExit(f"{args.out}: the image does not end at ${top:04X}")
    frames = need(found, "FRAMES", args.out)
    # INIT starts the image. It may not lie below the frames, where KBUF
    # and the paging tables go, nor over INBUF ($0200-$02FF), which a
    # dialect switch hands on to the dialect it loads (src/ram.s in_len,
    # src/init.s).
    init = need(found, "COLD_START", args.out)
    if init < frames or start < 0x0300:
        raise SystemExit(f"{args.out}: the image (${start:04X}, INIT "
                         f"${init:04X}) is below the pager's frames "
                         f"(${frames:04X})")
    # The pager's frames (src/paging.s): whole pages from FRAMES up to the
    # image while INIT runs, then up to HEADER (MEMTOP + 1), and no more
    # than a test build's CACHE_FRAMES (paging.s pg_limit).
    header = need(found, "MEMTOP", args.out) + 1
    if (need(found, "__SSZ_RUN__", args.out) != snd_start
            or snd_start + snd_run != header):
        raise SystemExit(f"{args.out}.z: the sound code (${snd_start:04X}, "
                         f"{snd_run} bytes) does not end at HEADER "
                         f"(${header:04X})")
    if snd_start < frames:
        raise SystemExit(f"{args.out}.z: the sound code (${snd_start:04X}) "
                         f"is below the pager's frames (${frames:04X})")
    def count(end):
        n = (end >> 8) - (frames >> 8)
        return min(n, args.cache_frames) if args.cache_frames else n
    cap = f" (CACHE_FRAMES {args.cache_frames})" if args.cache_frames else ""
    print(f"{os.path.basename(args.out)}: ${start:04X}-${top - 1:04X}, "
          f"{size} bytes ({len(image) - 2} in the file); "
          f"frames {count(init)} while INIT runs, "
          f"{count(header)} after{cap}")
    # The modes' drawing code: each file's code, and what it runs in
    # from the first frame, its variables before and after it
    # (src/msbasic.s GS_RUN_<letter>), in whole frames.
    for letter in "abcdefghijkl":
        path = f"{args.out}.{letter}"
        if not os.path.getsize(path):
            raise SystemExit(f"{path}: mode {ord(letter) - ord('a') + 1} "
                             f"has no drawing code")
        run = found.get(f"GS_RUN_{letter.upper()}")
        note = f", {run} bytes run: {(run + 255) // 256} frames" if run else ""
        print(f"  mode {ord(letter) - ord('a') + 1} ({os.path.basename(path)}): "
              f"{os.path.getsize(path) - 2} bytes of code{note}")

    # The sound code: what it runs in, and the frames it takes from the
    # top of the page cache, from its first page up to HEADER's (src/
    # paging.s: the frames end at the last whole page under HEADER).
    path = f"{args.out}.z"
    if not os.path.getsize(path):
        raise SystemExit(f"{path}: no sound code")
    taken = f"{(header >> 8) - (snd_start >> 8)} frames"
    if args.cache_frames and (frames >> 8) + args.cache_frames <= snd_start >> 8:
        taken = "above the capped cache, no frames"
    print(f"  sound ({os.path.basename(path)}): "
          f"{os.path.getsize(path) - 2} bytes of code, {snd_run} bytes run "
          f"from ${snd_start:04X} to HEADER: {taken}")

    # BASIC's tables in XRAM (src/dialect.cfg XRY): its XRAM address,
    # then the data, which INIT reads with the loader's XRAM mode.
    path = f"{args.out}.y"
    with open(path, "rb") as f:
        data = f.read()
    if len(data) < 3:
        raise SystemExit(f"{path}: no tables")
    at = data[0] | data[1] << 8
    print(f"  tables in XRAM ({os.path.basename(path)}): {len(data) - 2} "
          f"bytes, ${at:04X}-${at + len(data) - 3:04X}")

if __name__ == "__main__":
    main()
