#!/usr/bin/env python3
"""Runs BASIC test cases in the emulator and compares what BASIC prints.

A case is a pair of files:

  name.bas   what is typed, a line at a time, exactly as a person types it
  name.out   what BASIC must print in reply

The emulator runs headless with no speed limit. Every line of name.bas goes
to the console as typed, then the runner types PRINT "<sentinel>" and reads
what BASIC prints until the sentinel appears. What BASIC printed up to the
first OK (the banner) is dropped, as is everything from the sentinel on.
Line endings are compared as \\n. In a banner, the version line reads as
VERSION and the number that starts a "<n> BYTES FREE" line as N. In a case
that starts in dialect 5, a line that is just "Ok" (dialect 5's prompt)
reads as "OK" (dialect 4's), in what BASIC printed and in the .out, so
that one .out serves both when nothing else differs; a case marked
"#! banner" is compared as printed, and the banner cases pin each
dialect's prompt.

Lines at the top of name.bas that start with "#!" are directions to the
runner, not typed:

  #! timeout <seconds>   wall-clock limit, default 20
  #! args <word>...      arguments for BASIC (argv[1..])
  #! banner              keep the banner in the output
  #! startup             keep what BASIC prints after the BYTES FREE line,
                         such as an error from a file named in #! args
  #! nosentinel          type nothing extra; read until BASIC exits
  #! default             start in the boot ROM's default dialect: the
                         runner adds no -d<label>
  #! until <text>        type nothing extra; stop once <text> has been
                         printed, and keep the output up to and including it
                         (for a program left waiting for input)
  #! extras [4|5]        the case needs the EXTRAS build (PEEK, POKE, DEF
                         SEG, AUTO), always, or only when it starts in that
                         dialect (WORD-SEARCH-PUZZLE POKEs RND's start
                         value in dialect 5; see #! only)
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

Two directions may also stand between typed lines, anywhere in the file:

  #! wait <text>         stop typing until BASIC prints <text> (searched from
                         where the last wait matched)
  #! only <4|5> <line>   type <line> only when the case starts in that
                         dialect (for the replies to a game, which depend on
                         the dialect's RND). RUN sets dialect 5's RND
                         back to a start value whose top bytes come from
                         the OS, so the type-ins that call RND type, in
                         dialect 5, PRINT RND(-16300056);RND (which leaves
                         it at GW-BASIC 3.23's start value, &H4FC752) and
                         GOTO their first line in place of RUN (entering a
                         line clears as RUN does). One whose program does
                         CLEAR (WORD-SEARCH-PUZZLE) POKEs the start value
                         ({{rnd_start}}) instead, and says "#! extras 5".

Everything typed is queued at once unless a wait holds it back.

In a typed line, {{<name>}}, {{<name>+<n>}} or {{<name>-<n>}} is the
address of the symbol <name> in the dialect the case starts in, in
decimal, from that dialect's dialect-<label>.dbg beside the ROM or in the
folder above it (or --symbols). It is for a case that must reach one of
BASIC's own bytes, such as POKE {{LFTAB}},99 (file 1's OS fd), which
moves with every build.

Ctrl-C: the runner feeds stdin through a pipe, and by design only a terminal
turns 0x03 into SIGINT, so tests of breaking a program are emulator scripts
in tests/scripts, which type Ctrl-C as a key.

The EXTRAS build: a ROM whose dialects have EXTRAS=1 (the symbol EXTRAS
in their .dbg files), such as build/cc65/release/basic-extras/
basic-extras.rp6502. On it, a run of many cases runs only the cases that
need it in the run's dialect; on any other ROM it skips them. One case
(--case) that needs it on another ROM is skipped with exit code 77, which
ctest counts as skipped. CMakeLists.txt runs the cases marked "#! extras"
with no dialect, and tests/scripts/extras, on basic-extras.rp6502:

  tests/basic.py --dialect 5S --rom build/cc65/release/basic-extras/basic-extras.rp6502

With --dialect, name.<label>.out (such as name.5S.out), else
name.<dialect>.out (name.5.out), when it exists, is what that dialect must
print in place of name.out.

Two ways to run it:

  tests/basic.py [--update] [--dialect L] [-j N] [--emu E] [--rom R] [case-or-folder...]
      Runs many cases at once, by default every case under tests/cases.
      --update writes each .out from what BASIC printed (review the diff).
      In a dialect other than 4S, a difference goes to name.<dialect>.out
      from that dialect's S build (5S writes name.5.out), else to
      name.<label>.out (5D writes name.5D.out, as name.5.out is 5S's
      too; 4D writes name.4D.out). Nothing is written when the output
      matches the file it was compared with. A run ends with the cases'
      own times summed (the wall time depends on -j) and the slowest
      five, so growth shows as it happens.

  tests/basic.py --case path [--save-file F] rom.rp6502
      Runs one case. This is the form rp6502_test() runs under ctest.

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

CI (.github/workflows/ci.yml) runs this for 4S, 4D, 5S and 5D, and the
EXTRAS ROM in each dialect, as parallel jobs, besides ctest.

Rules for tests (owner, from the test audit of 2026-12-12):

 1. One behaviour per case. The name says what it guards, and every line
    of output has a label (PRINT "NEG GT";1>-1, not PRINT 1>-1), so a
    diff says what broke.
 2. Put a case where its feature is. errors/ holds only what cuts across
    features: the message format, the error line, the state after an
    error, CONT.
 3. Small value tables: one value per edge or region, never all 256
    bytes or all N.
 4. Time: under 1 s per build per case. Over 2 s needs a reason in a
    REM. A timeout over 20 s means memory is filled by brute force: fill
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
DEFAULT_ROM = os.path.join(ROOT, "build", "cc65", "release", "basic", "basic.rp6502")
# No letters, so it survives any caps mode a case leaves set.
SENTINEL = b"@@=#=#=#=@@"
DEFAULT_TIMEOUT = 20.0
# A case that prints more than this is a runaway; its output is cut here.
MAX_OUTPUT = 256 * 1024
# The dialect that name.out is written for. Other dialects use
# name.<label>.out or name.<dialect>.out where they print something else.
BASE_DIALECT = "4S"
# Failed runs whose work folders are kept (see the top of this file).
KEEP_FAILED = 3
# How many of the slowest cases a run of many names at its end.
SLOWEST = 5
FAILED_MARK = "FAILED"
STALE_SECONDS = 24 * 60 * 60


class Case:
    def __init__(self, path):
        self.path = path
        self.name = os.path.relpath(path, CASES)[:-4] if path.startswith(CASES) \
            else os.path.basename(path)[:-4]
        self.timeout = DEFAULT_TIMEOUT
        self.args = []
        self.banner = False
        self.startup = False
        self.sentinel = True
        self.until = None
        self.default = False
        self.extras = None   # None, or the dialects ("45", "4", "5") that
                             # need the EXTRAS build
        self.steps = []   # ("type", bytes, dialect or None), ("wait", bytes)
        self.files = []   # (name, bytes): made before BASIC starts
        with open(path, "rb") as f:
            raw = f.read()
        body = raw.split(b"\n")
        if body and body[-1] == b"":
            body.pop()
        directives = True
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
            if directives and line.startswith(b"#!"):
                self._directive(line[2:].decode().split())
                continue
            directives = False
            if line.startswith(b"#! wait ") or line == b"#! wait":
                self.steps.append(("wait", line[8:]))
            elif line.startswith(b"#! only "):
                m = re.match(rb"#! only ([45]) (.*)", line)
                if not m:
                    raise ValueError(f"{path}: #! only needs 4 or 5, then a line")
                self.steps.append(("type", m.group(2) + b"\n", m.group(1).decode()))
            elif line.startswith(b"#!"):
                raise ValueError(f"{path}: unknown direction {line.decode('latin-1')}")
            else:
                self.steps.append(("type", line + b"\n", None))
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
        elif key == "startup":
            self.startup = True
        elif key == "nosentinel":
            self.sentinel = False
        elif key == "default":
            self.default = True
        elif key == "until":
            self.sentinel = False
            self.until = " ".join(rest).encode("latin-1")
        elif key == "extras":
            if rest and rest[0] not in ("4", "5"):
                raise ValueError(f"{self.path}: #! extras takes 4, 5 or nothing")
            self.extras = rest[0] if rest else "45"
        else:
            raise ValueError(f"{self.path}: unknown direction #! {key}")

    def use_dialect(self, label):
        """Start in dialect <label> unless the case picks its own."""
        if not self.default and not any(a[:2].lower() == "-d" for a in self.args):
            self.args = ["-d" + label] + self.args

    def expected_paths(self, label=None):
        """The .out files that may hold what this case must print, most
        specific first: name.<label>.out (such as name.5S.out), then
        name.<dialect>.out (name.5.out), then name.out."""
        base = self.path[:-4]
        paths = []
        if label and label.upper() != BASE_DIALECT:
            paths += [f"{base}.{label}.out", f"{base}.{label[0]}.out"]
        return paths + [base + ".out"]

    def expected_path(self, label=None):
        for path in self.expected_paths(label):
            if os.path.exists(path):
                return path
        return self.expected_paths(label)[-1]

    def needs_extras(self):
        """True when the case, in the dialect it starts in, needs the
        EXTRAS build."""
        return self.extras is not None and start_label(self)[0] in self.extras

    def plan(self):
        """The steps, with the sentinel line typed last when there is one."""
        dialect = start_label(self)[0]
        steps = [step[:2] for step in self.steps
                 if step[0] != "type" or step[2] in (None, dialect)]
        if self.sentinel:
            steps.append(("type", b'PRINT "' + SENTINEL + b'"\n'))
        return steps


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
    """The dialect the case starts in: its last -d<label>, else 5S."""
    label = "5S"
    for a in case.args:
        if a[:2].lower() == "-d":
            label = a[2:].upper()
    return label


def rom_extras(label):
    """True when the ROM's dialect <label> is an EXTRAS build (a ROM's
    dialects are all EXTRAS builds or none)."""
    return dialect_symbols(label).get("EXTRAS", 0) == 1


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
    cmd = [emu, "--headless", "--phi2", "0", "--memseed", str(memseed),
           "--save-file", save_file, rom]
    if case.args:
        cmd += ["--"] + case.args
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, cwd=workdir)
    out = bytearray()
    err = bytearray()
    done = threading.Event()
    grew = threading.Condition()

    def reader():
        while True:
            chunk = proc.stdout.read1(65536)
            if not chunk:
                break
            with grew:
                out.extend(chunk)
                grew.notify_all()
            if case.sentinel and SENTINEL in out:
                break
            if case.until and case.until in after_banner(out):
                break
            if len(out) > MAX_OUTPUT:
                break           # a runaway program: stop reading
        done.set()
        with grew:
            grew.notify_all()

    def writer():
        seek = 0
        try:
            for kind, data in plan:
                if kind == "type":
                    proc.stdin.write(data)
                    proc.stdin.flush()
                    continue
                with grew:
                    while True:
                        at = bytes(out).find(data, seek)
                        if at >= 0:
                            seek = at + len(data)
                            break
                        if done.is_set():
                            return
                        grew.wait(0.5)
            if not case.sentinel and not case.until:
                proc.stdin.close()
        except (BrokenPipeError, ValueError, OSError):
            pass

    def err_reader():
        for chunk in iter(lambda: proc.stderr.read1(65536), b""):
            err.extend(chunk)

    threading.Thread(target=reader, daemon=True).start()
    threading.Thread(target=err_reader, daemon=True).start()
    threading.Thread(target=writer, daemon=True).start()
    finished = done.wait(case.timeout)
    problem = None
    if len(out) > MAX_OUTPUT:
        problem = f"printed more than {MAX_OUTPUT} bytes (memseed {memseed})"
    elif not finished:
        problem = f"timed out after {case.timeout:g}s (memseed {memseed})"
    elif case.sentinel and SENTINEL not in out:
        problem = f"BASIC exited (code {proc.poll()}) before the end of the test (memseed {memseed})"
    elif case.until and case.until not in after_banner(out):
        problem = f"BASIC exited (code {proc.poll()}) before it printed {case.until!r} (memseed {memseed})"
    if proc.poll() is None:
        proc.kill()
    proc.wait()
    text = bytes(out).replace(b"\r\n", b"\n")
    # A banner after a dialect switch shows the free memory, which changes
    # with every change to the interpreter.
    # Only a banner's line starts with the number: FILES prints a space
    # first, and its count of free bytes on the drive is compared.
    text = re.sub(rb"(?im)^\d+( BYTES FREE)", rb"N\1", text)
    # and the version, which is the build time on a developer's machine.
    text = re.sub(rb"(?im)^(picocomputer basic ).*\n", rb"\1VERSION\n", text)
    if case.sentinel:
        cut = text.find(SENTINEL)
        if cut >= 0:
            text = text[:cut]
    if case.startup:
        m = re.search(rb"(?i)BYTES FREE\n", text)
        if m:
            text = text[m.end():]
    elif not case.banner:
        text = after_banner(text)
    if case.until:
        cut = text.find(case.until.replace(b"\r\n", b"\n"))
        if cut >= 0:
            text = text[:cut + len(case.until.replace(b"\r\n", b"\n"))]
    if err:
        problem = (problem + "; " if problem else "") + "stderr: " + err.decode("latin-1").strip()
    return text, problem


def after_banner(text):
    """<text> after the first OK line, the end of the banner."""
    # Dialect 4 prompts "OK", dialect 5 "Ok", as GW-BASIC.
    m = re.search(rb"(?m)^O[Kk]\r?\n", text)
    return text[m.end():] if m else text


def show(data):
    return data.decode("latin-1").splitlines(keepends=True)


def prompts(case, text):
    """<text> with dialect 5's prompt line, Ok, read as dialect 4's OK when
    the case starts in dialect 5, so that a .out written for 4S serves both
    when nothing else differs. A case marked "#! banner" is compared as
    printed: the banner cases pin each dialect's prompt."""
    if case.banner or start_label(case)[0] != "5":
        return text
    return re.sub(rb"(?m)^Ok$", b"OK", text)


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
            # In another dialect, a difference goes to name.<dialect>.out
            # when the label is that dialect's S build (5S writes
            # name.5.out), else to name.<label>.out (5D, and 4D, whose
            # name.4.out would be read by no other label), unless a more
            # specific file already holds this case.
            paths = case.expected_paths(label)
            if len(paths) > 1 and expected_path in paths[1:]:
                shared = label[0] != BASE_DIALECT[0] and label.upper()[1:] == "S"
                if expected_path == paths[-1] or not shared:
                    expected_path = paths[1] if shared else paths[0]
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
    for p in paths or [CASES]:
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


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--case", help="run this one case (the ctest form)")
    parser.add_argument("--save-file", help="the .sav for the one case")
    parser.add_argument("--emu", help="the emulator; default $RP6502_EMU, or the one beside the ROM")
    parser.add_argument("--rom", help="the ROM; default the release build")
    parser.add_argument("--dialect", metavar="LABEL", default="4S",
                        help="run each case in this dialect (adds -d<LABEL> unless the "
                             "case picks one) and compare with name.<LABEL>.out where "
                             "there is one; default 4S")
    parser.add_argument("--update", action="store_true", help="write .out files from the output")
    parser.add_argument("--memseed", type=int,
                        help="fill memory from this seed; default a seed from the case's name")
    parser.add_argument("--symbols", metavar="DIR",
                        help="the folder of the dialects' .dbg files, for {{name}}; "
                             "default beside the ROM or the folder above it")
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("paths", nargs="*", help="cases or folders; a .rp6502 is the ROM")
    args = parser.parse_args()

    roms = [p for p in args.paths if p.endswith(".rp6502")]
    paths = [p for p in args.paths if not p.endswith(".rp6502")]
    rom = os.path.abspath(args.rom or (roms[0] if roms else DEFAULT_ROM))
    emu = args.emu or find_emu(rom)
    SYMBOL_DIRS[:] = [args.symbols] if args.symbols else \
        [os.path.dirname(rom), os.path.dirname(os.path.dirname(rom))]

    if args.case:
        case = Case(os.path.abspath(args.case))
        case.use_dialect(args.dialect)
        if case.needs_extras() and not rom_extras(args.dialect.upper()):
            print(f"{case.name}: skipped, needs the EXTRAS build")
            return 77
        passed, report, _ = check(case, emu, rom, os.getcwd(), args.dialect,
                                  save_file=args.save_file, memseed=args.memseed)
        if report:
            print(report, end="" if report.endswith("\n") else "\n")
        return 0 if passed else 1

    cases = collect(paths)
    for c in cases:
        c.use_dialect(args.dialect)
    # The EXTRAS build runs only the cases that need it; any other ROM
    # skips them.
    extras = rom_extras(args.dialect.upper())
    skipped = [c for c in cases if c.needs_extras() != extras]
    cases = [c for c in cases if c not in skipped]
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
          + (f" ({len(skipped)} skipped: {'not ' if extras else ''}"
             "for the EXTRAS build)" if skipped else ""))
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
