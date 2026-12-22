#!/usr/bin/env python3
"""Runs BASIC test cases in the emulator and compares what BASIC prints.

A case is a pair of files:

  name.bas   what is typed, a line at a time, exactly as a person types it
  name.out   what BASIC must print in reply

The emulator runs under its script language (--script -), with no window and
no speed limit. The runner decides when to type from what the console shows,
never from how long BASIC has run. The OS line editor starts each line it reads
with ESC [4l ESC [?2004h (insert mode, then bracketed paste on; term.rst, Modes)
and ends it, at Enter, with ESC [?2004l. Those bytes are on the console only,
so what BASIC printed is left whole for the comparison. Each wait looks only
after what the last one found:

  after a direct statement   the prompt, Ok (OK in dialect 4), and right after
                             it the start of a line. BASIC throws away the keys
                             typed while a program ran before it prints Ok, so
                             nothing typed then is lost
  after a numbered or an     the start of a line: BASIC owes no prompt
  empty line
  where a direction says     what the direction waits for (below)

The end of a case waits the same way. A wait that does not come, because the
program never ends, stopped to ask a question, or left BASIC, fails the case
when the case's time is up, and the failure says what was typed last, what the
runner waited for and what BASIC printed. Everything BASIC printed is compared
at the end: output after the first OK (the banner is dropped).

Line endings are compared as \\n. In a banner, the version line reads as
VERSION and the number that starts a "<n> BYTES FREE" line as N. In a case
that starts in dialect 5, a line that is just "Ok" (dialect 5's prompt)
reads as "OK" (dialect 4's), in what BASIC printed and in the .out, so
that one .out serves both when nothing else differs; a case marked
"#! banner" is compared as printed, and the banner cases pin each
dialect's prompt. Characters past 127 are UTF-8 in both files.

Lines at the top of name.bas that start with "#!" are directions to the
runner, not typed:

  #! timeout <seconds>   how long one wait may last, default 10, in the
                         machine's own time: a program that never ends takes
                         about a tenth of that to fail
  #! args <word>...      arguments for BASIC (argv[1..])
  #! banner              keep the banner in the output
  #! startup             keep what BASIC prints after the BYTES FREE line,
                         such as an error from a file named in #! args
  #! default             start in the boot ROM's default dialect: the
                         runner adds no -d<label>
  #! mode                the case puts BASIC in a graphics mode (SCREEN
                         1 to 12), whose code takes 30 of the page
                         cache's frames and leaves it 8 at least: a build
                         with the cache capped below that (Frames7)
                         leaves it out, under ctest and with --no-modes
  #! colors              at the end of the output, the colour each palette
                         entry was last sent (OSC 4) since the palette's
                         last reset (OSC 104), a line each
  #! file <name> [crlf|cr] [noend] [escapes]
                         the lines that follow, up to "#! endfile", are
                         written to the file <name> in the folder BASIC
                         starts in, before it starts (after the folder is
                         emptied). Each line ends in LF, or CR LF with
                         crlf, or CR with cr; noend leaves the last line
                         without one. With escapes, \\xHH in a line is
                         that byte and \\\\ is a backslash. A case may
                         make any number of files; lines between are not
                         typed, and no direction inside is read.

These directions stand between typed lines, or before the first:

  #! reply [<n>]         the next line, or each of the next <n>, is typed when
                         BASIC reads a line, with no prompt first: the answer
                         to INPUT, LINE INPUT or RANDOMIZE, or what follows
                         the last line AUTO numbers. An "#! only" line is one
                         of the <n> in either dialect. With no line after it,
                         the case ends when BASIC asks for one
  #! wait <text>         the next line is typed once <text> is on the console
                         after the last one typed: for a program that reads
                         keys with no line editor (INKEY$, INPUT$, TTY:), and
                         for the number AUTO offers. At the end of a case that
                         never ends, the output is compared up to it
  #! ahead               the next line is typed at once, while the program runs
  #! prompt              one more prompt comes first: after a line typed ahead
                         that BASIC keeps, so there are two
  #! dialect <4|5|same>  the line before this one changed BASIC to that
                         dialect, so its prompt is the one to wait for. A typed
                         NEW DIALECT 4 or 5 needs no mark, but one that fails
                         is marked "same"
  #! exit                the line before this one ends BASIC: the case ends
                         here, when it has
  #! key <name>          press a key, named as the emulator's key command
                         names it, such as c+ctrl
  #! press <key>...      hold keys down in the keyboard's HID bitmap (the
  #! release <key>...    RIA's key map, which KEYBOARD(n) and ON KEYBOARD
                         read), by name or 0xNN, as the emulator's
                         press and release commands; at once, with no
                         wait: put a #! wait before, for what the program
                         prints when it is ready
  #! lock <num|caps|scroll> [on|off]
                         set a lock light, or toggle it, as the emulator's
                         lock command (the key map's bits 1 to 3); at
                         once, as press
  #! pad <n> <words>...  a gamepad, as the emulator's pad command: player
                         n 0 to 3 (GAMEPAD's 1 to 4) connects, presses,
                         releases, or moves a stick or a trigger; at once,
                         as press
  #! tablet <words>...   the tablet, as the emulator's tablet command:
                         the pointer at x y with buttons, touches, the
                         wheel and the pan, or clear; at once, as press
  #! only <4|5> <line>   type <line> only when the case starts in that
                         dialect (for the replies to a game that plays
                         differently there, as dialect 4 drops fractions
                         where dialect 5 rounds)

A graphics mode's PALETTE reaches the terminal from a worker that sends one
colour a frame (src/gset.s gs_palw), so where its OSC 4 lands in the output, and
how many there are, is a matter of speed. They are taken out before the
comparison: ESC ]4;nn;... BEL, nn two digits. The console's PALETTE sends no
leading zero, so entries 0 to 9 and 100 to 255 of it are compared in place.

The seed of the OS's random numbers and of the memory fill is the case's own,
so a run repeats exactly; --memseed gives another.

In a typed line, {{<name>}}, {{<name>+<n>}} or {{<name>-<n>}} is the
address of the symbol <name> in the dialect the case starts in, in
decimal, from that dialect's dialect-<label>.dbg beside the ROM or in the
folder above it (or --symbols). It is for a case that must reach one of
BASIC's own bytes, such as DEF SEG=0:POKE {{LFTAB}},99 (file 1's OS
fd), which moves with every build.

With --dialect 5, name.5.out, when it exists, is what that dialect must
print in place of name.out.

Two ways to run it:

  tests/basic.py [--update] [--dialect L] [-j N] [--emu E] [--rom R] [case-or-folder...]
      Runs many cases at once, by default every case under tests/cases
      and tests/g (the screen's).
      --update writes each .out from what BASIC printed (review the diff).
      In dialect 5, a difference goes to name.5.out. Nothing is written when the output
      matches the file it was compared with. A run ends with the cases'
      own times summed (the wall time depends on -j) and the slowest
      five, so growth shows as it happens.

  tests/basic.py --case path [--save-file F] rom.rp6502
      Runs one case. This is the form rp6502_test() runs under ctest.

The pager's own cases, tests/pager, use PGT, a statement only the test
build has (cmake --preset cc65/PagerTest; src/pgtest.s). Run them with
--rom build/cc65/pagertest/basic/basic.rp6502 tests/pager; that build's
ctest runs them and nothing else.

Each run of many cases works in a folder of its own, run-*, under
test-basic beside the ROM (build/cc65/release/basic/test-basic). A run
that passes removes its folder. A run that fails keeps it for a look,
prints its path, and marks it with a file named FAILED. Every run then
prunes test-basic: it keeps the newest KEEP_FAILED (3) failed runs and
removes older ones, any run folder with no mark that is more than a day
old (a run that was killed), and anything else there (folders from older
versions of this runner). A run still in progress has no mark and is
never touched, so runs may share test-basic. To clear them all, remove
test-basic.

Skipping: --skip FILE, or the environment variable BASIC_SKIP naming the
file, lists cases not to run, one a line: the case's name as the runner
prints it (strings/gc), then why. "#" starts a comment. A listed case is
reported as skipped and does not fail the run; under ctest (--case) it
prints why and passes. For a case that a stage of work breaks on
purpose, until a later stage mends it. --skip may be given more than
once.

Slow builds: --slow N, or the environment variable BASIC_SLOW, multiplies
every case's time limit by N, for a build that runs slower on purpose,
such as one with BASIC_CACHE_FRAMES=7 (preset cc65/Frames7), which
pages all the time. That build has too few frames for a graphics mode:
run it with --no-modes too, which leaves out the cases marked #! mode.

CI (.github/workflows/ci.yml) runs this for 4 and 5, as
parallel jobs, besides ctest.

Rules for tests:

 1. One behaviour per case. The name says what it guards, and every line
    of output has a label (PRINT "NEG GT";1>-1, not PRINT 1>-1), so a
    diff says what broke.
 2. Put a case where its feature is. errors/ holds only what cuts across
    features: the message format, the error line, the state after an
    error, CONT.
 3. Small value tables: one value per edge or region, never all 256
    bytes or all N.
 4. Time: under 1 s per build per case. Over 2 s needs a reason in a
    REM. A timeout over 60 s means memory is filled by brute force: fill
    it with DIM instead (only a program filling memory needs lines).
 5. Before adding a case, look for one to extend; a batch adds few.
 6. No name.<dialect>.out unless that dialect really prints something
    else, and never one that is the same as its fallback.
 7. Read every --update diff, and check a new value against GW-BASIC
    3.23 where it runs. A wrong answer blessed by --update stays hidden.
 8. No layout trivia: no PEEKs of system areas, no byte counts or
    overhead constants (print a check such as FRE(0)=F0), no lines of
    255 characters.
 9. Events, timers, sound: wait for printed text, never for wall time.
"""

import argparse
import concurrent.futures
import difflib
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CASES = os.path.join(HERE, "cases")
G_CASES = os.path.join(HERE, "g")
DEFAULT_ROM = os.path.join(ROOT, "build", "cc65", "release", "basic", "basic.rp6502")
# How long one wait may last, in the machine's own seconds (60 frames).
DEFAULT_TIMEOUT = 10.0
# --slow: every case's time limit is multiplied by this.
SLOW = [1.0]
# Seconds of real time after which an emulator that does not answer is killed.
WALL_LIMIT = 120
# What the line editor writes when it starts to read a line, and when it ends
# one (term.rst, Modes: 4 and ?2004).
LINE_START = b"\x1b[4l\x1b[?2004h"
LINE_END = b"\x1b[?2004l"
# The directions that stand between typed lines, or before the first.
STEP_DIRECTIONS = (b"reply", b"wait", b"ahead", b"prompt", b"dialect", b"exit", b"key", b"only",
                   b"press", b"release", b"lock", b"pad", b"tablet")
# Each dialect's prompt, as the console shows it.
PROMPTS = {b"4": b"OK\r\n", b"5": b"Ok\r\n"}
# How many of the last lines BASIC printed a failed wait shows.
SHOWN_LINES = 10
# The dialect that name.out is written for. Other dialects use
# name.<label>.out where they print something else.
BASE_DIALECT = "4"
# Failed runs whose work folders are kept (see the top of this file).
KEEP_FAILED = 3
# How many of the slowest cases a run of many names at its end.
SLOWEST = 5
FAILED_MARK = "FAILED"
STALE_SECONDS = 24 * 60 * 60

class Case:
    def __init__(self, path):
        self.path = path
        self.name = os.path.relpath(path, CASES)[:-4] if path.startswith(CASES + os.sep) \
            else os.path.relpath(path, HERE)[:-4] if path.startswith(G_CASES + os.sep) \
            else os.path.basename(path)[:-4]
        self.timeout = DEFAULT_TIMEOUT
        self.args = []
        self.banner = False
        self.colors = False
        self.startup = False
        self.default = False
        self.mode = False
        self.steps = []   # (kind, bytes, dialect or None): kind "type" or
                          # the name of a direction between typed lines
        self.files = []   # (name, bytes): made before BASIC starts
        with open(path, "rb") as f:
            raw = f.read()
        body = raw.split(b"\n")
        if body and body[-1] == b"":
            body.pop()
        directives = True
        replies = 0      # how many of the next lines #! reply covers

        def typed(line, dialect=None):
            nonlocal replies
            if replies:
                self.steps.append(("reply", b"", dialect))
                replies -= 1
            self.steps.append(("type", line + b"\n", dialect))

        making = None     # [name, options, lines] while in a #! file
        for line in body:
            line = line.rstrip(b"\r")
            if making is not None:
                if line.strip() == b"#! endfile":
                    self.files.append((making[0], self._file_bytes(*making[1:])))
                    making = None
                else:
                    making[2].append(line)
                continue
            if directives and line.startswith(b"#! file "):
                words = line[2:].decode().split()
                if len(words) < 2:
                    raise ValueError(f"{path}: #! file needs a name")
                making = [words[1], words[2:], []]
                continue
            if line.split()[1:2] and line.split()[1] in STEP_DIRECTIONS:
                directives = False
            if directives and line.startswith(b"#!"):
                self._directive(line[2:].decode().split())
                continue
            directives = False
            if line.startswith(b"#! wait "):
                self.steps.append(("wait", line[8:], None))
            elif line.startswith(b"#! key "):
                self.steps.append(("key", line[7:], None))
            elif line.startswith((b"#! press ", b"#! release ", b"#! lock ", b"#! pad ",
                                  b"#! tablet ")):
                kind, keys = line[3:].split(b" ", 1)
                self.steps.append((kind.decode(), keys, None))
            elif re.fullmatch(rb"#! reply( \d+)?", line):
                replies = int(line[9:] or 1)
            elif line in (b"#! ahead", b"#! prompt", b"#! exit"):
                self.steps.append((line[3:].decode(), b"", None))
            elif line in (b"#! dialect 4", b"#! dialect 5", b"#! dialect same"):
                self.steps.append(("dialect", line[11:], None))
            elif line.startswith(b"#! only "):
                m = re.match(rb"#! only ([45]) (.*)", line)
                if not m:
                    raise ValueError(f"{path}: #! only needs 4 or 5, then a line")
                typed(m.group(2), m.group(1).decode())
            elif line.startswith(b"#!"):
                raise ValueError(f"{path}: unknown direction {line.decode('latin-1')}")
            else:
                typed(line)
        if replies == 1:    # the case ends at a question
            self.steps.append(("reply", b"", None))
        elif replies:
            raise ValueError(f"{path}: #! reply counts {replies} lines too many")
        if making is not None:
            raise ValueError(f"{path}: #! file {making[0]} has no #! endfile")

    def _file_bytes(self, options, lines):
        """The bytes of a #! file: its lines, each with its line end."""
        bad = [o for o in options if o not in ("crlf", "cr", "noend", "escapes")]
        if bad:
            raise ValueError(f"{self.path}: unknown #! file option {bad[0]}")
        end = b"\r\n" if "crlf" in options else b"\r" if "cr" in options else b"\n"
        if "escapes" in options:
            def unescape(line):
                return re.sub(rb"\\(x[0-9A-Fa-f]{2}|\\)",
                              lambda m: b"\\" if m.group(1) == b"\\"
                              else bytes([int(m.group(1)[1:], 16)]), line)
            lines = [unescape(l) for l in lines]
        data = end.join(lines)
        if lines and "noend" not in options:
            data += end
        return data

    def _directive(self, words):
        if not words:
            return
        key, rest = words[0], words[1:]
        if key == "timeout":
            self.timeout = float(rest[0])
        elif key == "args":
            self.args = rest
        elif key == "banner":
            self.banner = True
        elif key == "colors":
            self.colors = True
        elif key == "startup":
            self.startup = True
        elif key == "default":
            self.default = True
        elif key == "mode":
            self.mode = True
        else:
            raise ValueError(f"{self.path}: unknown direction #! {key}")

    def use_dialect(self, label):
        """Start in dialect <label> unless the case picks its own."""
        if not self.default and not any(a[:2].lower() == "-d" for a in self.args):
            self.args = ["-d" + label] + self.args

    def expected_paths(self, label=None):
        """The .out files that may hold what this case must print, most
        specific first: name.<label>.out (name.5.out), then name.out."""
        base = self.path[:-4]
        paths = []
        if label and label.upper() != BASE_DIALECT:
            paths += [f"{base}.{label}.out"]
        return paths + [base + ".out"]

    def expected_path(self, label=None):
        for path in self.expected_paths(label):
            if os.path.exists(path):
                return path
        return self.expected_paths(label)[-1]

    def plan(self):
        """The steps of the dialect the case starts in."""
        label = start_label(self)
        return [step[:2] for step in self.steps
                if step[2] is None or label.startswith(step[2])]


# Where the dialects' .dbg files are: set by main from the ROM it was given.
SYMBOL_DIRS = []
_symbols = {}
_symbols_lock = threading.Lock()


def dialect_symbols(label):
    """{name: value} for the dialect <label>, from dialect-<label>.dbg."""
    with _symbols_lock:
        if label in _symbols:
            return _symbols[label]
        table = {}
        for folder in SYMBOL_DIRS:
            path = os.path.join(folder, f"dialect-{label}.dbg")
            if os.path.exists(path):
                with open(path) as f:
                    for line in f:
                        if not line.startswith("sym\t"):
                            continue
                        fields = dict(kv.split("=", 1) for kv in line[4:].strip().split(","))
                        if fields.get("scope") == "0" and "val" in fields:
                            table[fields["name"].strip('"')] = int(fields["val"], 0)
                break
        else:
            raise ValueError(f"no dialect-{label}.dbg in {', '.join(SYMBOL_DIRS) or 'no folder'}")
        _symbols[label] = table
        return table


def start_label(case):
    """The dialect the case starts in: its last -d<label>, else 5."""
    label = "5"
    for a in case.args:
        if a[:2].lower() == "-d":
            label = a[2:].upper()
    return label


def with_symbols(case, data):
    """<data> with each {{name[+-n]}} replaced by the symbol's address."""
    def value(m):
        table = dialect_symbols(start_label(case))
        name = m.group(1).decode()
        if name not in table:
            raise ValueError(f"{case.path}: no symbol {name} in dialect {start_label(case)}")
        return str(table[name] + int(m.group(2) or b"0")).encode()
    return re.sub(rb"\{\{([A-Za-z_][A-Za-z0-9_]*)([+-]\d+)?\}\}", value, data)


def find_emu(rom):
    env = os.environ.get("RP6502_EMU")
    if env:
        return env
    beside = os.path.join(os.path.dirname(rom), "rp6502-emu")
    if os.path.exists(beside):
        return beside
    return "rp6502-emu"


class Stopped(Exception):
    """A command failed or the emulator ended: why, and the status line."""

    def __init__(self, why, status=""):
        super().__init__(why)
        self.exited = " EXIT=" in status


class Machine:
    """BASIC in the emulator, driven by script commands (--script -, reply)."""

    def __init__(self, cmd, cwd, seconds):
        self.frames = round(seconds * 60)
        self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, cwd=cwd)
        self.err = bytearray()
        self.failed = False     # a failed command ended the run
        self.editing = False    # the line editor was seen to start, and what
                                # is typed next goes to it
        self.err_thread = threading.Thread(
            target=lambda: self.err.extend(self.proc.stderr.read()), daemon=True)
        self.err_thread.start()
        # Only for an emulator that stops answering: BASIC's own time is
        # counted in frames.
        self.guard = threading.Timer(WALL_LIMIT, self.proc.kill)
        self.guard.start()
        self.command("reply on")

    def command(self, line):
        try:
            self.proc.stdin.write(line.encode("latin-1") + b"\n")
            self.proc.stdin.flush()
        except OSError:
            raise Stopped("the emulator stopped")
        answer = self.proc.stdout.readline().decode("utf-8", "replace").rstrip("\n")
        if answer != "ok" and not answer.startswith("ok "):
            self.failed = True
            # A failure ends the run. The status line is next, and then what
            # the program printed, which close reads.
            raise Stopped(answer.removeprefix("fail ") or "the emulator stopped",
                          self.proc.stdout.readline().decode("utf-8", "replace"))
        return answer[3:]

    def wait(self, data):
        """Until <data> is on the console, after what the last wait found."""
        self.command(f"wait console {self.quoted(data)} {self.frames}")

    def wait_line(self, prompt=b""):
        """Until BASIC reads a line in the line editor, right after
        <prompt>."""
        self.wait(prompt + LINE_START)
        self.editing = True

    def wait_text(self, text):
        """Until <text> is on the console after the last line typed, not in
        its echo."""
        if self.editing:
            self.wait(LINE_END)
            self.editing = False
        self.wait(text)

    def quoted(self, data):
        return '"' + "".join("\\" + c if c in '"\\' else c if c >= " "
                             else f"\\x{ord(c):02X}"
                             for c in data.decode("latin-1")) + '"'

    def type(self, data):
        keys = self.quoted(data.replace(b"\n", b"\r"))
        self.command(f"type {keys} {self.frames}")

    def close(self):
        """Ends the emulator and returns what BASIC printed: a command that
        fails makes the emulator print all of it."""
        if not self.failed:
            try:
                self.command('expect console "\\x01\\x02\\x03"')
            except Stopped:
                pass
        out = self.proc.stdout.read()
        self.guard.cancel()
        self.proc.kill()
        self.proc.wait()
        self.err_thread.join()
        return out


def run_case(case, emu, rom, workdir, save_file=None, memseed=None):
    """Runs one case and returns (output bytes, problem or None). The
    emulator runs in <workdir>/files, emptied first, so the files a case
    writes with SAVE or OPEN start from nothing on every run."""
    try:
        plan = [(kind, with_symbols(case, data) if kind == "type" else data)
                for kind, data in case.plan()]
    except ValueError as e:
        return b"", str(e)
    workdir = os.path.join(workdir, "files")
    shutil.rmtree(workdir, ignore_errors=True)
    os.makedirs(workdir)
    for name, data in case.files:
        path = os.path.join(workdir, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)
    if save_file is None:
        save_file = os.path.join(workdir, "save.sav")
    else:
        try:
            os.remove(save_file)
        except FileNotFoundError:
            pass
    if memseed is None:
        memseed = int.from_bytes(hashlib.sha256(case.name.encode()).digest()[:4], "little")
    cmd = [emu, "--phi2", "0", "--script", "-", "--memseed", str(memseed), "--save-file", save_file, rom]
    if case.args:
        cmd += ["--"] + case.args
    machine = Machine(cmd, workdir, case.timeout * SLOW[0])
    problem = None
    # The prompt to wait for, and the one before the last line typed. A
    # dialect that is neither 4 nor 5 never gets to a prompt.
    before = prompt = PROMPTS.get(start_label(case).encode(), PROMPTS[b"5"])
    last = "BASIC started"
    # What comes before the next thing typed: "prompt", "line" (BASIC reads a
    # line, with no prompt) or None (nothing is left to wait for).
    owed = "prompt"
    marked = False      # a direction says when the next line is typed, so
                        # that line is for a program, whatever it looks like
    waiting = ""

    def settle():
        nonlocal waiting
        if owed == "prompt":
            waiting = f"the prompt {prompt.strip().decode()}"
            machine.wait_line(prompt)
        elif owed == "line":
            waiting = "BASIC to read a line"
            machine.wait_line()

    try:
        machine.command(f"seed {memseed}")
        for kind, data in plan:
            if kind == "reply":
                owed, marked = "line", True
            elif kind == "ahead":
                owed, marked = None, True
            elif kind == "prompt":
                settle()
                owed = "prompt"
            elif kind == "dialect":
                prompt = before if data == b"same" else PROMPTS[data]
            elif kind == "wait":
                waiting = repr(data.decode("latin-1"))
                machine.wait_text(data)
                owed, marked = None, True
            elif kind == "exit":
                waiting = "BASIC to exit"
                machine.command(f"wait exit {machine.frames}")
                owed = None
                break
            elif kind in ("press", "release", "lock", "pad", "tablet"):
                last = f"{kind} {data.decode()}"
                machine.command(last)
            elif kind == "key":
                settle()
                last = f"key {data.decode()}"
                machine.command(last)
                owed, marked = "line", False
            else:
                settle()
                last = repr(data.rstrip(b"\n").decode("latin-1")) + " was typed"
                waiting = "room to type"
                machine.type(data)
                numbered = re.match(rb" *(\d|$)", data)
                owed = "line" if numbered and not marked else "prompt"
                marked = False
                m = re.fullmatch(rb"(?i) *new +dialect +([45]) *\n", data)
                before = prompt
                if m:
                    prompt = PROMPTS[m.group(1)]
        settle()
    except Stopped as e:
        why = "BASIC exited" if e.exited else str(e) if "timed out" not in str(e) \
            else f"not in {machine.frames / 60:g}s"
        problem = f"after {last}, waited for {waiting}: {why}"
    text = machine.close().replace(b"\r\n", b"\n")
    if problem:
        tail = text.decode("latin-1").splitlines()[-SHOWN_LINES:]
        problem += f" (memseed {memseed})\n" \
            + ("BASIC printed last:\n" if tail else "BASIC printed nothing\n") \
            + "".join(f"  {line}\n" for line in tail)
    text = take_colors(text, case.colors)
    # A banner after a dialect switch shows the free memory, which changes
    # with every change to the interpreter.
    # Only a banner's line starts with the number: FILES prints a space
    # first, and its count of free bytes on the drive is compared.
    text = re.sub(rb"(?im)^\d+( BYTES FREE)", rb"N\1", text)
    # and the version, which is the build time on a developer's machine.
    text = re.sub(rb"(?im)^(picocomputer basic ).*\n", rb"\1VERSION\n", text)
    if case.startup:
        m = re.search(rb"(?i)BYTES FREE\n", text)
        if m:
            text = text[m.end():]
    elif not case.banner:
        text = after_banner(text)
    if plan and plan[-1][0] == "wait":
        # The program may go on: only the line waited for is compared.
        text = re.sub(rb"(?s)(.*" + re.escape(plan[-1][1]) + rb"\n?).*", rb"\1", text)
    err = re.sub(rb"(?m)^rp6502-emu: .*\n?", b"", bytes(machine.err)).strip()
    if err:
        problem = (problem or "") + "stderr: " + err.decode("latin-1")
    return text, problem


def take_colors(text, last):
    """<text> without the palette worker's OSC 4; with <last>, the colour each
    entry was last sent, at its end: the five bits of each channel that the
    terminal keeps, or rgba:0/0/0/0 for one that is see-through."""
    worker = rb"\x1b\]4;\d\d;rgba:[0-9A-F]{2}/[0-9A-F]{2}/[0-9A-F]{2}/[0-9A-F]\x07"

    def kept(color):
        m = re.fullmatch(rb"rgba:(..)/(..)/(..)/(.)", color)
        if m and int(m.group(4), 16) < 8:
            return b"rgba:0/0/0/0"
        rgb = b"".join(m.groups()[:3]) if m else color[1:]
        return b"#%06X" % (int(rgb, 16) & 0xF8F8F8)

    if last:
        sent = {}
        for m in re.finditer(rb"\x1b\]4;(\d+);([^\x07\x1b]*)\x07|\x1b\]104\x07", text):
            if m.group(1):
                sent[int(m.group(1))] = kept(m.group(2))
            else:
                sent.clear()
        tail = b"".join(b"%d %s\n" % item for item in sorted(sent.items()))
        return re.sub(worker, b"", text) + tail
    return re.sub(worker, b"", text)


def after_banner(text):
    """<text> after the first OK line, the end of the banner."""
    # Dialect 4 prompts "OK", dialect 5 "Ok", as GW-BASIC.
    m = re.search(rb"(?m)^O[Kk]\r?\n", text)
    return text[m.end():] if m else text


def show(data):
    return data.decode("latin-1").splitlines(keepends=True)


def prompts(case, text):
    """<text> with dialect 5's prompt line, Ok, read as dialect 4's OK when
    the case starts in dialect 5, so that a .out written for 4 serves both
    when nothing else differs. A case marked "#! banner" is compared as
    printed: the banner cases pin each dialect's prompt."""
    if case.banner or start_label(case)[0] != "5":
        return text
    # (SCREEN's sequences can come right before it.)
    return re.sub(rb"(?m)(^|\x07|\x1b\[H|\x1b\[48;5;0m)Ok$", rb"\1OK", text)


def check(case, emu, rom, workdir, label=None, update=False, save_file=None,
          memseed=None):
    """Returns (passed, report, seconds)."""
    start = time.time()
    passed, report = _check(case, emu, rom, workdir, label, update, save_file,
                            memseed)
    return passed, report, time.time() - start


def _check(case, emu, rom, workdir, label, update, save_file, memseed):
    got, problem = run_case(case, emu, rom, workdir, save_file, memseed)
    expected_path = case.expected_path(label)
    if update and not problem:
        old = None
        if os.path.exists(expected_path):
            with open(expected_path, "rb") as f:
                old = f.read()
        if old is None or prompts(case, old) != prompts(case, got):
            # In dialect 5, a difference goes to name.5.out.
            expected_path = case.expected_paths(label)[0]
            with open(expected_path, "wb") as f:
                f.write(got)
            return True, f"updated {os.path.relpath(expected_path, ROOT)}"
        return True, None
    if not os.path.exists(expected_path):
        return False, (f"{case.name}: no {os.path.basename(expected_path)}"
                       + (f"; {problem}" if problem else "")
                       + "\n" + got.decode("latin-1"))
    with open(expected_path, "rb") as f:
        want = prompts(case, f.read())
    got = prompts(case, got)
    if want == got and not problem:
        return True, None
    report = [f"FAIL {case.name}" + (f": {problem}" if problem else "")]
    if want != got:
        report += difflib.unified_diff(show(want), show(got), "expected", "got")
    return False, "".join(line if line.endswith("\n") else line + "\n" for line in report)


def prune(base, keep=KEEP_FAILED):
    """Removes the work folders under base that are no longer wanted: all
    but the newest keep failed runs, unmarked runs more than a day old,
    and anything that is not a run folder."""
    now = time.time()
    failed = []
    for name in os.listdir(base):
        path = os.path.join(base, name)
        if not (name.startswith("run-") and os.path.isdir(path)):
            if os.path.isdir(path):
                shutil.rmtree(path, ignore_errors=True)
            else:
                try:
                    os.remove(path)
                except OSError:
                    pass
            continue
        mark = os.path.join(path, FAILED_MARK)
        try:
            failed.append((os.path.getmtime(mark), path))
        except OSError:
            try:
                if now - os.path.getmtime(path) > STALE_SECONDS:
                    shutil.rmtree(path, ignore_errors=True)
            except OSError:
                pass
    failed.sort(reverse=True)
    for _, path in failed[keep:]:
        shutil.rmtree(path, ignore_errors=True)


def collect(paths):
    cases = []
    for p in paths or [CASES, G_CASES]:
        p = os.path.abspath(p)
        if os.path.isdir(p):
            for dirpath, _, files in os.walk(p):
                cases += [os.path.join(dirpath, f) for f in files if f.endswith(".bas")]
        elif p.endswith(".bas"):
            cases.append(p)
        elif os.path.exists(p + ".bas"):
            cases.append(p + ".bas")
        else:
            raise SystemExit(f"no case at {p}")
    return [Case(p) for p in sorted(cases)]


def read_skips(path):
    """The cases the file at path lists, each with why: {name: why}."""
    skips = {}
    if not path:
        return skips
    with open(path) as f:
        for line in f:
            line = line.split("#", 1)[0].strip()
            if line:
                name, _, why = line.partition(" ")
                skips[name] = why.strip()
    return skips


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--case", help="run this one case (the ctest form)")
    parser.add_argument("--save-file", help="the .sav for the one case")
    parser.add_argument("--emu", help="the emulator; default $RP6502_EMU, or the one beside the ROM")
    parser.add_argument("--rom", help="the ROM; default the release build")
    parser.add_argument("--dialect", metavar="LABEL", default="4",
                        help="run each case in this dialect (adds -d<LABEL> unless the "
                             "case picks one) and compare with name.<LABEL>.out where "
                             "there is one; default 4")
    parser.add_argument("--update", action="store_true", help="write .out files from the output")
    parser.add_argument("--memseed", type=int,
                        help="fill memory from this seed; default a seed from the case's name")
    parser.add_argument("--symbols", metavar="DIR",
                        help="the folder of the dialects' .dbg files, for {{name}}; "
                             "default beside the ROM or the folder above it")
    parser.add_argument("--skip", metavar="FILE", action="append",
                        help="do not run the cases this file lists (may be "
                             "given more than once); default $BASIC_SKIP")
    parser.add_argument("--no-modes", action="store_true",
                        help="leave out the cases marked #! mode, for a build "
                             "with too few frames for a graphics mode (Frames7)")
    parser.add_argument("--slow", type=float, default=float(os.environ.get("BASIC_SLOW") or 1),
                        help="multiply every case's time limit by this; "
                             "default $BASIC_SLOW, else 1")
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("paths", nargs="*", help="cases or folders; a .rp6502 is the ROM")
    args = parser.parse_args()

    roms = [p for p in args.paths if p.endswith(".rp6502")]
    paths = [p for p in args.paths if not p.endswith(".rp6502")]
    rom = os.path.abspath(args.rom or (roms[0] if roms else DEFAULT_ROM))
    emu = args.emu or find_emu(rom)
    SYMBOL_DIRS[:] = [args.symbols] if args.symbols else \
        [os.path.dirname(rom), os.path.dirname(os.path.dirname(rom))]

    skips = {}
    for path in args.skip or [os.environ.get("BASIC_SKIP")]:
        skips.update(read_skips(path))
    SLOW[0] = args.slow

    if args.case:
        case = Case(os.path.abspath(args.case))
        if args.no_modes and case.mode:
            print(f"left out {case.name}: it needs a graphics mode (--no-modes)")
            return 0
        if case.name in skips:
            print(f"skipped {case.name}: {skips[case.name]}")
            return 0
        case.use_dialect(args.dialect)
        passed, report, _ = check(case, emu, rom, os.getcwd(), args.dialect,
                                  save_file=args.save_file, memseed=args.memseed)
        if report:
            print(report, end="" if report.endswith("\n") else "\n")
        return 0 if passed else 1

    cases = collect(paths)
    if args.no_modes:
        cases = [c for c in cases if not c.mode]
    skipped = [c for c in cases if c.name in skips]
    cases = [c for c in cases if c.name not in skips]
    for c in skipped:
        print(f"skipped {c.name}: {skips[c.name]}")
    for c in cases:
        c.use_dialect(args.dialect)
    # Each run has its own folder under test-basic, and its own copy of the
    # ROM, so runs at the same time (or a build that rewrites the ROM while
    # cases run) never share a case's files. It is removed when every case
    # passes and kept for a look otherwise.
    base = os.path.join(os.path.dirname(rom), "test-basic")
    os.makedirs(base, exist_ok=True)
    work = tempfile.mkdtemp(prefix="run-", dir=base)
    private = os.path.join(work, os.path.basename(rom))
    shutil.copyfile(rom, private)
    rom = private
    failed = 0
    times = []
    start = time.time()
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        jobs = {pool.submit(check, c, emu, rom,
                            os.path.join(work, c.name.replace(os.sep, "_")),
                            args.dialect, args.update, None, args.memseed): c for c in cases}
        for job in concurrent.futures.as_completed(jobs):
            passed, report, seconds = job.result()
            times.append((seconds, jobs[job].name))
            if not passed:
                failed += 1
            if report:
                print(report, end="" if report.endswith("\n") else "\n")
    print(f"{len(cases) - failed} passed, {failed} failed, "
          f"{len(cases)} cases in {time.time() - start:.1f}s"
          + (f" ({len(skipped)} skipped)" if skipped else ""))
    # The cost of the suite, so that growth shows as it happens: the cases'
    # own times summed (the wall time above depends on -j), and the
    # slowest few. See "Rules for tests" at the top of this file.
    times.sort(reverse=True)
    if times:
        print(f"case time {sum(t for t, _ in times):.1f}s; slowest: "
              + ", ".join(f"{n} {t:.1f}s" for t, n in times[:SLOWEST]))
    if failed:
        with open(os.path.join(work, FAILED_MARK), "w") as f:
            f.write(f"{failed} of {len(cases)} cases failed in {args.dialect}\n")
        print(f"work folder kept: {work} (the newest {KEEP_FAILED} failed runs are kept)")
    else:
        shutil.rmtree(work, ignore_errors=True)
    prune(base)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
