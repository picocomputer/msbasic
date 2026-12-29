#!/usr/bin/env python3
"""Builds the ROM of BASIC, basic.rp6502, from src/*.asm with rp6asm.py.

  build_basic.py [-o FILE] [--version TEXT] [-D NAME=value]... [-m]

The version is what the banner says, as "Version 1.2"; without it, the
time of the build. -D sets a build switch of both dialects (src/defines.asm).
-m prints what is where in the memory of each dialect.
"""

import argparse
import gc
import os
import sys
import time

import rp6asm

SRC = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src")


def assemble(name, **defines):
    program = rp6asm.Program(**defines)
    path = os.path.join(SRC, name)
    with open(path, encoding="utf-8") as f:
        program.source(f.read(), path)
    program.build()
    for warning in program.warnings:
        print(warning, file=sys.stderr)
    return program


def overlays_only(program):
    """The program, if all of its bytes are in overlays, and so in assets,
    where the loader finds them. Any others would not be in the ROM."""
    for address, data in program.pieces:
        item, segment = program._loaded_from(address)
        sys.exit(f"{item.where.file}:{item.where.line}: error: {segment.title} has {len(data)} bytes that are "
                 "in no asset; put it in the holds= of an .overlay")
    return program


def main():
    parser = argparse.ArgumentParser(description="Builds the ROM of BASIC.")
    parser.add_argument("-o", dest="out", metavar="FILE", default="basic.rp6502", help="the ROM to write")
    parser.add_argument("--version", metavar="TEXT", default=time.strftime("%b %d %Y %H:%M:%S %Z"),
                        help="what the banner says; the time if not given")
    parser.add_argument("-D", dest="defines", metavar="NAME=value", type=rp6asm.define_argument,
                        action="append", default=[], help="a build switch, as PAGER_TEST=1")
    parser.add_argument("-m", dest="memory", action="store_true", help="print what is where in memory")
    args = parser.parse_args()
    for name, _ in args.defines:
        if name in ("DIALECT", "BASIC_VERSION"):
            parser.error(f"-D {name}: " + ("both dialects are always built" if name == "DIALECT" else "use --version"))
    gc.disable()  # a fifth of the time, as in rp6asm.py
    try:
        rom = assemble("boot.asm").rom()
        assets = overlays_only(assemble("gm.asm")).assets()
        for dialect in 5, 4:
            program = assemble("msbasic.asm", DIALECT=dialect, BASIC_VERSION=args.version, **dict(args.defines))
            assets.update(overlays_only(program).assets())
            if args.memory:
                print(f"Dialect {dialect}\n{program.memory()}")
    except rp6asm.BuildError as e:
        sys.exit(str(e))
    with open(os.path.join(SRC, "help.txt"), "rb") as f:
        assets["help"] = f.read()
    # The RIA searches the assets in order, so what starts BASIC comes
    # first: the images, then the modes' code, the sound's and the tables.
    names = [f"dialect-{dialect}{part}" for parts in ([""], "abcdefghijkl", "z", "y")
             for dialect in (5, 4) for part in parts]
    for name in names + ["dialect-gm", "help"]:
        rom.add_asset(name, assets.pop(name))
    assert not assets, f"assets with no place in the ROM: {', '.join(assets)}"
    rom.write(args.out)


if __name__ == "__main__":
    main()
