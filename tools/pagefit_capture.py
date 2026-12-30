#!/usr/bin/env python3
"""Captures the branch profiles that tools/pagefit.py fits the code to.

For each dialect, 5 and 4, it starts BASIC in an emulator that counts
branches, types tools/pagefit.bas in a line at a time, gives the
emulator's script command "profile start" just before it types RUN,
waits for the program's last line (PAGEFIT DONE), then gives "profile
stop" and "profile dump <file>". So the profile holds the program's run
and nothing of start-up or of the typing.

The emulator is driven as the tests drive it (tests/basic.py, whose
Machine this uses): under its script language, with no window and no
speed limit (--script - --phi2 0), typing when the console shows that
BASIC reads a line, never by time.

  tools/pagefit_capture.py --emu EMU [--rom ROM] [--out DIR]
                           [--dialect 5] [--dialect 4] [--program FILE]
                           [--no-profile]

EMU is the emulator with the profile commands. ROM is the .rp6502 to
run, by default the release build's (build/rp6asm/release/basic/
basic.rp6502): the dumps are of that build, so read them before the
source changes. The dumps go to DIR (default the build's folder,
build/rp6asm/release) as pagefit-5.dump and pagefit-4.dump. Then:

  tools/pagefit.py weights --dump 5=DIR/pagefit-5.dump --dump 4=DIR/pagefit-4.dump

--program names another program: its last line must print PAGEFIT DONE.
--no-profile gives no profile command and writes no dump: it shows that
the program runs to its end in an emulator that has no profile, and
prints what BASIC printed.

The dump: a text file, one line for each branch
instruction that ran at least once while the profile was on, "AAAA E T":
its address, 4 hex digits; how many times it ran; how many of those it
was taken. Rising addresses, and nothing else.
"""

import argparse
import os
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tests"))
import basic  # noqa: E402  (tests/basic.py: Machine, the prompts)

PROGRAM = os.path.join(ROOT, "tools", "pagefit.bas")
DONE = b"PAGEFIT DONE"
# How long one wait may last, in the machine's own seconds.
TIMEOUT = 120
MEMSEED = 6502


def capture(emu, rom, label, lines, dump, profile):
    """Runs the program in dialect <label>; returns what BASIC printed."""
    prompt = basic.PROMPTS[label.encode()]
    with tempfile.TemporaryDirectory() as work:
        cmd = [emu, "--phi2", "0", "--script", "-", "--memseed", str(MEMSEED),
               "--save-file", os.path.join(work, "save.sav"), rom,
               "--", "-d" + label]
        machine = basic.Machine(cmd, work, TIMEOUT)
        doing = "BASIC to start"
        try:
            machine.command(f"seed {MEMSEED}")
            machine.wait_line(prompt)
            for line in lines:
                doing = f"line {line.split()[0].decode()} to be read"
                machine.type(line + b"\n")
                machine.wait_line()
            if profile:
                doing = "profile start"
                machine.command("profile start")
            doing = "the program to end"
            machine.type(b"RUN\n")
            machine.wait_text(DONE)
            if profile:
                # A name with no folder and no space, in the folder the
                # emulator runs in.
                doing = "profile stop"
                machine.command("profile stop")
                doing = "profile dump"
                machine.command('profile dump "pagefit.dump"')
            machine.wait_line(prompt)
        except basic.Stopped as e:
            text = machine.close().decode("latin-1")
            tail = "\n".join("  " + t for t in text.splitlines()[-basic.SHOWN_LINES:])
            raise SystemExit(f"dialect {label}: waiting for {doing}: {e}\n"
                             f"BASIC printed last:\n{tail}")
        text = machine.close()
        if profile:
            made = os.path.join(work, "pagefit.dump")
            if not os.path.exists(made):
                raise SystemExit(f"dialect {label}: the emulator wrote no dump")
            # The profile has a row for each instruction; "-" in its third
            # column says that the instruction is no branch.
            with open(made) as rows, open(dump, "w") as f:
                for row in rows:
                    addr, ran, taken = row.split(" ", 3)[:3]
                    if taken != "-":
                        f.write(f"{addr} {ran} {taken}\n")
    return text.replace(b"\r\n", b"\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--emu", required=True, help="the emulator with the profile commands")
    parser.add_argument("--rom", default=basic.DEFAULT_ROM, help="the ROM; default the release build's")
    parser.add_argument("--out", metavar="DIR", help="where the dumps go; default the build's folder")
    parser.add_argument("--dialect", action="append", choices=["5", "4"],
                        help="capture this dialect only (may be given twice)")
    parser.add_argument("--program", default=PROGRAM, help="the program; default tools/pagefit.bas")
    parser.add_argument("--no-profile", action="store_true",
                        help="only run the program: no profile commands, no dump")
    args = parser.parse_args()
    rom = os.path.abspath(args.rom)
    out = os.path.abspath(args.out) if args.out \
        else os.path.dirname(os.path.dirname(rom))
    with open(args.program, "rb") as f:
        lines = [line.rstrip(b"\r") for line in f.read().split(b"\n") if line.strip()]
    if DONE not in lines[-1] and not any(DONE in line for line in lines):
        raise SystemExit(f"{args.program}: no line prints {DONE.decode()}")
    dumps = []
    for label in args.dialect or ["5", "4"]:
        dump = os.path.join(out, f"pagefit-{label}.dump")
        text = capture(os.path.abspath(args.emu), rom, label, lines, dump,
                       not args.no_profile)
        bad = [t for t in text.decode("latin-1").splitlines()
               if t.startswith("?") or " error" in t.lower() or " ERROR" in t]
        if bad:
            raise SystemExit(f"dialect {label}: the program failed: {bad[0]}")
        if args.no_profile:
            shown = text.decode("latin-1").split("RUN\n", 1)[-1]
            print(f"dialect {label}:\n{shown}")
        else:
            with open(dump) as f:
                count = sum(1 for _ in f)
            print(f"dialect {label}: {count} branches in {dump}")
            dumps.append(f"--dump {label}={dump}")
    if dumps:
        print("next: tools/pagefit.py weights " + " ".join(dumps))


if __name__ == "__main__":
    main()
