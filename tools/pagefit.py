#!/usr/bin/env python3
"""Orders the includes of src/sources-dialect.asm so that few taken branches cross a page.

A taken branch whose target is in another 256-byte page than the byte
after the branch costs a cycle more. src/sources-dialect.asm includes every
source file, and the resident image is placed by its top, so the order
of the includes decides where each file's code sits, and with it which
branches cross. This tool counts what the crossings cost, from a profile
of taken branches, and fits the order.

  tools/pagefit.py weights --dump 5=FILE --dump 4=FILE [--mode N]
      Reads an emulator's branch profile of each dialect (made by
      tools/pagefit_capture.py from tools/pagefit.bas), assembles
      BASIC, and writes tools/pagefit.weights: each taken branch as source
      file, label + offset, the same for its target, and its counts, so
      that it holds for any layout, and until the code between a label
      and its branch changes. A dialect that is not given keeps the
      lines it has in the file. --mode N names the graphics mode (1 to
      12) the program ran in, if any: branches in loaded code (a mode's
      drawing code from $0900, the overlays' window, the sound code) are
      kept apart, for the report only. Ends with the self-test below,
      against the dump.

  tools/pagefit.py --check [--seconds S] [--units]
      The report: what the page crossings of the current layout cost, in
      cycles for one run of the profile program, in each dialect; the 20
      costliest crossings; the constraints; and the best order the fit
      finds, with its cost. --seconds 0: no fit. --units lists each
      file's code, where it starts and how big it is. Exit 1 if the fit
      found a cheaper order than the current one.

  tools/pagefit.py --apply [--seconds S]
      Fits, rewrites the include lines of src/sources-dialect.asm to the order
      found and its comment to say whose order it is, assembles BASIC,
      and checks both dialects against what the model said: every
      file's code the size it was, the cost the cost foretold. If they
      do not assemble or disagree, src/sources-dialect.asm is put back as it was.

  tools/pagefit.py synth LABEL FILE
      For testing this tool with no profiling emulator: writes a dump in
      the emulator's format with a made-up count for every branch of the
      build. Never commit weights made from it.

  Options of all: --include DIR, a folder with the sources that the
  build makes (default build/rp6asm/release); --weights FILE (default
  tools/pagefit.weights); --seed N and --iters N for the fit.

The dump: a text file, one line for each branch instruction that ran at
least once, "AAAA E T": its address in 4 hex digits, how many times it
ran, how many of those it was taken; rising addresses, nothing else.

The model. A unit is one included file's run of bytes in the CODE
segment (with the files it includes itself). CODE ends at the same
address whatever the order, so a unit starts at CODE's end less its own
size and the sizes of the units after it. A branch costs its taken count
when (its unit's start + the offset of the byte after it) and (its
target's unit's start + the target's offset) are in different pages. For
each unit and dialect the cost is tabulated for each of the 256 values
of its start's low byte, so an order's cost is a sum of look-ups.

The self-test, run every time and fatal: for the current layout, the
model's cost must equal the cost counted straight from the branches'
absolute addresses, and with a dump at hand (weights), from the dump's
own addresses and the image's bytes.

The fit: simulated annealing over the orders of the movable units, the
cost summed over both dialects (one include order serves both; the sizes
differ), from a fixed seed and for a fixed number of steps, so a run
repeats; --seconds (default 20) only stops a slow machine early, and the
tool says so when it does. Among orders of the least cost it then takes
one that moves few files from the current order.

The constraints it holds, each found from the source:
- Only the includes between the comment "New code goes low in CODE" and
  the comment "Settled, cold code" in src/sources-dialect.asm move. The files
  before stay first: new code goes low, where it moves no other. The
  cold files after stay after the busy code, and the test builds'
  includes (PAGER_TEST, SCRATCH_CHECK) and init.asm stay last.
- A file with no bytes in CODE keeps its line.
- A file whose code runs on into the next file's (its last instruction
  in CODE is not jmp, rts, rti or bra, nor data) is tied to it, and so
  are files that a branch joins, from one into the other.
- Every other segment keeps its layout: two files that both put bytes
  in a segment other than CODE (an overlay, INITPARTS, VARIABLES, ...) keep
  their order.
What it cannot see is checked by --apply: an order that changes a file's
size (a jeq or its like now in or out of reach) or that fails an .assert
is refused.
"""

import argparse
import bisect
import collections
import gc
import math
import os
import random
import re
import sys
import time
import zlib

import rp6asm

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
MSBASIC = os.path.join(SRC, "msbasic.asm")  # the program: it includes the sources
SOURCES = os.path.join(SRC, "sources-dialect.asm")
DEFAULT_INCLUDE = os.path.join(ROOT, "build", "rp6asm", "release")
DEFAULT_WEIGHTS = os.path.join(ROOT, "tools", "pagefit.weights")
DIALECTS = ("5", "4")
# The resident segments that hold code. Only CODE's order is fitted.
RESIDENT = ("CODE", "HEADER", "EXTRA", "CHRCODE")
# The comments in src/sources-dialect.asm between which the includes may move.
LOW_MARK = "New code goes low in CODE"
COLD_MARK = "Settled, cold code"
# The comment --apply writes over what said how the order was chosen.
OLD_NOTE = "; Where code sits is chosen for speed"
NOTE = """\
; Where code sits is chosen for speed: a taken branch that crosses a
; 256-byte page costs a cycle, so any code moved or resized moves the
; busy loops above it. The order from here to the cold code is
; tools/pagefit.py's, fitted to the taken branches counted in
; tools/pagefit.weights: when code changes size, run it again.
"""
BRANCH2 = {0x10, 0x30, 0x50, 0x70, 0x90, 0xB0, 0xD0, 0xF0, 0x80}
# The instructions after which nothing runs on.
TRANSFER = {"jmp", "rts", "rti", "bra"}
INCLUDE = re.compile(r'^\s*\.include\s+"([^"]+)"')
# The words of src/sources-dialect.asm that begin a block, which an .end closes.
BLOCKS = (".if", ".for", ".macro", ".overlay", ".weak")
TOP = 20                # the report's costliest crossings
STALE_LIMIT = 0.2       # of the taken count: more than this stale is fatal
DEFAULT_ITERS = 6000000


def die(text):
    raise SystemExit("pagefit: " + text)


# --- src/sources-dialect.asm ---------------------------------------------------

class Layout:
    """The include lines of src/sources-dialect.asm, and which of them may move."""

    def __init__(self, path=SOURCES):
        self.path = path
        with open(path) as f:
            self.lines = f.read().split("\n")
        self.tops = []          # the files included, in order
        self.line_of = {}       # file: index in self.lines
        self.region = {}        # file: "head", "middle" or "tail"
        low = cold = None
        blocks = []             # the words of the blocks a line is in
        for n, line in enumerate(self.lines):
            word = line.split()[0].lower() if line.split() else ""
            if LOW_MARK in line:
                low = n
            if COLD_MARK in line:
                cold = n
            if word in BLOCKS:
                blocks.append(word)
            elif word == ".end":
                blocks.pop()
            m = INCLUDE.match(line)
            if not m:
                continue
            name = m.group(1)
            if name in self.line_of:
                die(f"src/sources-dialect.asm includes {name} twice")
            self.tops.append(name)
            self.line_of[name] = n
            where = "head" if low is None else "middle" if cold is None else "tail"
            if ".if" in blocks and where == "middle":
                die(f"src/sources-dialect.asm: {name} is included under .if among the files that move")
            self.region[name] = where
        if low is None or cold is None:
            die(f'src/sources-dialect.asm: no comment "{LOW_MARK}" or no comment "{COLD_MARK}": '
                "they say which includes may move")
        self.low, self.cold = low, cold

# --- a dialect's build -----------------------------------------------

def assemble(folder):
    """BASIC, assembled: both dialects are in the one program."""
    program = rp6asm.Program(folder)
    with open(MSBASIC) as f:
        program.source(f.read(), MSBASIC)
    program.build()
    return program


class Build:
    """One dialect of the program: segments, units, labels, bytes."""

    def __init__(self, label, program, layout):
        self.label = label
        self.dialect = f"dialect{label}."
        self.seg = {}           # name: (start, size, bytes)
        for place in program._places:
            name = self.name_of(place)
            if name and isinstance(place, rp6asm.Segment):
                self.seg[name] = (place.start, place.size, program.value(f"{place.path}.data"))
        # items[seg]: (address, item, top, file, line), rising. top is the
        # file of sources-dialect.asm it is part of; file and line are where a
        # macro is used, not the macro's own.
        self.items = collections.defaultdict(list)
        self.units = collections.defaultdict(dict)   # seg: top: [lo, hi]
        for stream in program._streams:
            name = self.name_of(stream.segment)
            if not name:
                continue
            for item in stream.items:
                if not item.size:
                    continue
                top, src, line = self._origin(item)
                start, end = item.addr, item.addr + item.size
                self.items[name].append((start, item, top, src, line))
                unit = self.units[name].setdefault(top, [start, end])
                unit[0] = min(unit[0], start)
                unit[1] = max(unit[1], end)
        for items in self.items.values():
            items.sort(key=lambda i: i[0])
        self._check_code(layout)
        # Labels: named ones only (no @name, no unnamed), by their name
        # in the dialect, with its overlays and namespaces.
        self.labels = {}        # name: (address, segment, file)
        self._add_labels(program._named[self.dialect[:-1]].inner.names, "")
        self.by_unit = collections.defaultdict(list)   # (seg, top): (addr, name, file)
        for name, (addr, seg, src) in self.labels.items():
            top = self.unit_of(seg, addr)
            if top is not None:
                self.by_unit[seg, top].append((addr, name, src))
        for rows in self.by_unit.values():
            rows.sort()

    def name_of(self, place):
        """The name here of a segment of this dialect: its own, with the
        number of its mode after it (DRAW of mode1 is DRAW1) or the name of
        its group of statements before it (OV of disk is disk.OV); None for
        a segment of something else."""
        path = place.path or ""
        if not path.startswith(self.dialect):
            return None
        *overlays, name = path[len(self.dialect):].split(".")
        m = re.fullmatch(r"mode(\d+)", overlays[-1]) if overlays else None
        if m:
            return name + m.group(1)
        return f"{overlays[-1]}.{name}" if name == "OV" else name

    @staticmethod
    def _origin(item):
        """(top, file, line) of an item. top is the file that sources-dialect.asm
        includes, which msbasic.asm includes."""
        path = [*item.where.chain()][::-1]
        n = next(n for n, w in enumerate(path) if w.statement.method != "include")
        return (os.path.basename(path[min(n, 2)].file),
                os.path.basename(path[n].file), path[n].line)

    def _add_labels(self, names, before):
        for name, item in names.items():
            if isinstance(item, rp6asm.Overlay):
                item = item.inner
            if isinstance(item, rp6asm.Scope):
                self._add_labels(item.names, f"{before}{name}.")
            elif isinstance(item, rp6asm.Label) and self.name_of(item.stream.segment):
                self.labels[before + name] = (int(item.value), self.name_of(item.stream.segment),
                                              self._origin(item)[1])

    def _check_code(self, layout):
        """CODE must be its units, in the order of the includes."""
        start, size = self.seg["CODE"][:2]
        at = start
        for top in layout.tops:
            if top not in self.units["CODE"]:
                continue
            lo, hi = self.units["CODE"][top]
            if lo != at:
                die(f"dialect {self.label}: {top}'s code starts at ${lo:04X}, not at "
                    f"${at:04X} where the file before it ends: the units are not "
                    "the includes' order")
            at = hi
        if at != start + size:
            die(f"dialect {self.label}: the units end at ${at:04X}, CODE at ${start + size:04X}")
        if any(top not in layout.line_of for top in self.units["CODE"]):
            die(f"dialect {self.label}: CODE has bytes of a file sources-dialect.asm does not include")

    def unit_of(self, seg, addr):
        for top, (lo, hi) in self.units[seg].items():
            if lo <= addr < hi:
                return top
        return None

    def byte(self, seg, addr):
        start, _, data = self.seg[seg]
        return data[addr - start] if start <= addr < start + len(data) else None

    def branch(self, seg, addr):
        """(length, target) of the branch at <addr>, or None."""
        op = self.byte(seg, addr)
        if op in BRANCH2:
            length = 2
        elif op is not None and op & 0x0F == 0x0F:
            length = 3          # BBR, BBS
        else:
            return None
        rel = self.byte(seg, addr + length - 1)
        if rel is None:
            return None
        return length, addr + length + (rel - 256 if rel > 127 else rel)

    def classify(self, addr, mode=None):
        """(where, segment or None) for an address code ran at."""
        for name in RESIDENT:
            start, size = self.seg[name][:2]
            if start <= addr < start + size:
                return name, name
        start, size = self.seg["SOUNDCODE"][:2]
        if start <= addr < start + size:
            return "snd", "SOUNDCODE"
        window = [self.seg[n] for n in self.seg if n.endswith(".OV")]
        if window and window[0][0] <= addr < window[0][0] + max(w[1] for w in window):
            return "ov", None
        modes = [n for n in self.seg if re.fullmatch(r"DRAW\d+", n)]
        if mode:
            name = f"DRAW{mode}"
            start, size = self.seg[name][:2]
            if start <= addr < start + size:
                return f"gs{mode}", name
        elif modes and self.seg[modes[0]][0] <= addr < self.seg[modes[0]][0] \
                + max(self.seg[n][1] for n in modes):
            return "gs", None
        return "other", None

    def anchor(self, seg, addr):
        """(file, "label+offset") for an address in <seg>."""
        if seg is None or self.unit_of(seg, addr) is None:
            return "-", f"${addr:04X}+0"
        top = self.unit_of(seg, addr)
        rows = self.by_unit[seg, top]
        n = bisect.bisect_right(rows, (addr, "\x7f", "")) - 1
        if n < 0:
            return top, f"*+{addr - self.units[seg][top][0]}"
        return rows[n][2], f"{rows[n][1]}+{addr - rows[n][0]}"

    def resolve(self, seg, src, text):
        """The address of "label+offset", or None when it is gone."""
        name, _, off = text.rpartition("+")
        if name.startswith("$"):
            return int(name[1:], 16) + int(off)
        if name == "*":
            unit = self.units[seg].get(src) if seg else None
            return unit[0] + int(off) if unit else None
        found = self.labels.get(name)
        if found is None or (seg and found[1] != seg):
            return None
        return found[0] + int(off)


def load_builds(folder, layout, labels=DIALECTS):
    gc.disable()  # a fifth of the time, and it finds next to nothing
    program = assemble(folder)
    return {label: Build(label, program, layout) for label in labels}


def where_seg(where):
    """The segment a weights line's place names, or None."""
    if where in RESIDENT:
        return where
    if where == "snd":
        return "SOUNDCODE"
    m = re.fullmatch(r"gs(\d+)", where)
    return "DRAW" + m.group(1) if m else None


# --- the dump and the weights ----------------------------------------

def read_dump(path):
    rows = []
    last = -1
    with open(path) as f:
        for n, line in enumerate(f, 1):
            m = re.fullmatch(r"([0-9A-F]{4}) (\d+) (\d+)\n?", line)
            if not m:
                die(f'{path}:{n}: not "AAAA E T": {line.strip()!r}')
            addr, ran, taken = int(m.group(1), 16), int(m.group(2)), int(m.group(3))
            if addr <= last or taken > ran or not ran:
                die(f"{path}:{n}: addresses must rise, and 0 < E >= T")
            last = addr
            rows.append((addr, ran, taken))
    if not rows:
        die(f"{path}: empty")
    return rows


def weigh(build, dump, mode):
    """The weights lines of one dialect's dump, and the dump's own count
    of what each resident segment's crossings cost."""
    lines = []
    direct = collections.Counter()
    odd = []
    for addr, ran, taken in dump:
        where, seg = build.classify(addr, mode)
        found = build.branch(seg, addr) if seg else None
        if seg and found is None:
            odd.append(addr)
            continue
        if not taken:
            continue
        if found is None:
            lines.append((build.label, where, "-", f"${addr:04X}+0", "-", "?+0", taken, ran))
            continue
        length, target = found
        if where in RESIDENT and (addr + length) >> 8 != target >> 8:
            direct[where] += taken
        tseg = seg if build.unit_of(seg, target) else build.classify(target, mode)[1]
        src, text = build.anchor(seg, addr)
        tsrc, ttext = build.anchor(tseg, target)
        if tseg != seg and tseg:
            ttext = f"${target:04X}+0"     # into another segment
            tsrc = "-"
        lines.append((build.label, where, src, text, tsrc, ttext, taken, ran))
    if odd:
        shown = " ".join(f"${a:04X}" for a in odd[:8])
        print(f"dialect {build.label}: {len(odd)} of the dump's {len(dump)} lines are no "
              f"branch in the image (code that is patched as it runs?): {shown}")
        if len(odd) * 50 > len(dump):
            die(f"dialect {build.label}: the dump is not of this build")
    return lines, direct


def line_key(row):
    name, _, off = row[3].rpartition("+")
    return (row[0], row[1], row[2], name, int(off))


def read_weights(path):
    rows = []
    if not os.path.exists(path):
        return rows
    with open(path) as f:
        for n, line in enumerate(f, 1):
            if line.startswith("#") or not line.strip():
                continue
            w = line.split()
            if len(w) != 8:
                die(f"{path}:{n}: 8 columns, not {len(w)}")
            rows.append((w[0], w[1], w[2], w[3], w[4], w[5], int(w[6]), int(w[7])))
    return rows


WEIGHTS_HEAD = """\
# tools/pagefit.weights: the branches taken while tools/pagefit.bas ran, in
# each dialect, for tools/pagefit.py, which fits the order of src/sources-dialect.asm's
# includes to them. Made by
#   tools/pagefit_capture.py --emu EMU
#   tools/pagefit.py weights --dump 5=FILE --dump 4=FILE
# from the emulator's branch profile, and not to be edited. A line:
#   dialect  where  file label+offset  file label+offset  taken  ran
# the branch, then its target: the source file, the nearest label before
# it there and the bytes from it (* is the start of the file's bytes in
# the segment). where: CODE, whose order is fitted; HEADER, EXTRA,
# CHRCODE, resident but not moved, for the report; and loaded code, for
# the report only: snd the sound code, gs<n> graphics mode n's drawing
# code, ov the overlays' window and other, these last by address ($AAAA).
"""


def write_weights(path, rows):
    rows = sorted(rows, key=line_key)
    with open(path, "w") as f:
        f.write(WEIGHTS_HEAD)
        for row in rows:
            f.write(" ".join(str(x) for x in row) + "\n")


# --- the model -------------------------------------------------------

class Model:
    """The units of CODE, the counted branches in them, and the cost of
    an order."""

    def __init__(self, layout, builds, rows):
        self.layout = layout
        self.builds = builds
        self.labels = [d for d in DIALECTS if d in builds]
        # Resolve each line in its dialect's build; a line whose branch
        # or target is no longer where it says is stale.
        self.branches = collections.defaultdict(list)   # dialect: rows
        self.loaded = collections.defaultdict(collections.Counter)
        self.stale = collections.Counter()
        self.total = collections.Counter()
        for row in rows:
            d, where, src, text, tsrc, ttext, taken, _ = row
            if d not in builds:
                continue
            b = builds[d]
            seg = where_seg(where)
            if where not in RESIDENT:
                cross = None
                addr = b.resolve(seg, src, text) if seg else None
                found = b.branch(seg, addr) if addr is not None else None
                if found:
                    cross = (addr + found[0]) >> 8 != found[1] >> 8
                self.loaded[d][where, cross] += taken
                continue
            self.total[d] += taken
            addr = b.resolve(seg, src, text)
            found = b.branch(seg, addr) if addr is not None else None
            target = b.resolve(None if tsrc == "-" else seg, tsrc, ttext)
            if not found or found[1] != target:
                self.stale[d] += taken
                continue
            self.branches[d].append((where, addr, found[0], target, taken, row))
        for d in self.labels:
            if self.stale[d]:
                share = self.stale[d] / self.total[d]
                print(f"dialect {d}: {share:.1%} of the taken count is of branches that "
                      "are no longer where the weights say: the code changed; capture again")
                if share > STALE_LIMIT:
                    die("too much of the weights is stale to fit by")
        # The units: every file with bytes in CODE in a dialect.
        self.files = [t for t in layout.tops
                      if any(t in builds[d].units["CODE"] for d in self.labels)]
        n = len(self.files)
        self.start = {}
        self.size = {}
        for d in self.labels:
            units = builds[d].units["CODE"]
            end = sum(builds[d].seg["CODE"][:2])
            starts, sizes = [0] * n, [0] * n
            for i in range(n - 1, -1, -1):
                lo, hi = units.get(self.files[i], (end, end))
                starts[i], sizes[i] = lo, hi - lo
                end = lo
            self.start[d], self.size[d] = starts, sizes
        # Ties: why unit i must be followed by unit i + 1.
        self.tie = [None] * n
        for d in self.labels:
            for i in range(n - 1):
                why = self._runs_on(d, i)
                if why and not self.tie[i]:
                    self.tie[i] = why
            # A branch from one file into another, counted or not,
            # holds all the files from the one to the other together.
            b = builds[d]
            for addr, item, _, src, line in b.items["CODE"]:
                if item.size != 2 or not isinstance(item, (rp6asm.Branch, rp6asm.Jump)):
                    continue
                target = b.branch("CODE", addr)[1]
                i, j = self.unit_at(d, addr), self.unit_at(d, target)
                if j is None:
                    j = n - 1 if target >= self.start[d][-1] else 0
                for k in range(min(i, j), max(i, j)):
                    if not self.tie[k]:
                        self.tie[k] = f"a branch at {src}:{line} joins them"
        # Blocks: runs of tied units. One moves if all its files may.
        self.blocks = []        # lists of unit indices
        for i in range(n):
            if i and self.tie[i - 1]:
                self.blocks[-1].append(i)
            else:
                self.blocks.append([i])
        free = [all(layout.region[self.files[i]] == "middle" for i in blk)
                for blk in self.blocks]
        self.movable = [k for k, f in enumerate(free) if f]
        if self.movable and self.movable != list(range(self.movable[0], self.movable[-1] + 1)):
            die("a file that may not move is tied among the files that may")
        m = len(self.movable)
        self.bsize = {d: [sum(self.size[d][i] for i in self.blocks[k]) for k in self.movable]
                      for d in self.labels}
        last = self.blocks[self.movable[-1]][-1] if m else 0
        self.base = {d: self.start[d][last] + self.size[d][last] for d in self.labels} if m else {}
        # The tables, and the cost of what does not move.
        index = {k: p for p, k in enumerate(self.movable)}
        block_of = {i: k for k, blk in enumerate(self.blocks) for i in blk}
        self.table = {d: [[0] * 256 for _ in range(m)] for d in self.labels}
        self.fixed = {d: 0 for d in self.labels}
        self.other = {d: collections.Counter() for d in self.labels}
        for d in self.labels:
            for where, addr, length, target, taken, row in self.branches[d]:
                cross = (addr + length) >> 8 != target >> 8
                if where != "CODE":
                    self.other[d][where] += taken * cross
                    continue
                k = block_of[self.unit_at(d, addr)]
                if self.unit_at(d, target) is None \
                        or block_of[self.unit_at(d, target)] != k:
                    die(f"dialect {d}: the branch at {row[2]} {row[3]} leaves its files")
                if k not in index:
                    self.fixed[d] += taken * cross
                    continue
                first = self.start[d][self.blocks[k][0]]
                after, to = addr + length - first, target - first
                table = self.table[d][index[k]]
                for r in range(256):
                    if (r + after) >> 8 != (r + to) >> 8:
                        table[r] += taken
        self.pred = self._order_rules(index, block_of)
        self.current = list(range(m))

    def unit_at(self, d, addr):
        n = bisect.bisect_right(self.start[d], addr) - 1
        while n >= 0 and not self.size[d][n]:
            n -= 1
        if n < 0 or addr >= self.start[d][n] + self.size[d][n]:
            return None
        return n

    def _runs_on(self, d, i):
        """Why unit i's code runs on into the next unit's, or None."""
        b = self.builds[d]
        if not self.size[d][i]:
            return None
        end = self.start[d][i] + self.size[d][i]
        n = bisect.bisect_left(b.items["CODE"], (end,))
        _, item, _, src, line = b.items["CODE"][n - 1]
        if not isinstance(item, rp6asm.Instruction) or item.op in TRANSFER:
            return None
        return f"{self.files[i]} ends in {item.op} ({src}:{line}), which runs on"

    def _order_rules(self, index, block_of):
        """pred[p]: the movable blocks that must stay before block p, as
        bits: files that share a segment other than CODE keep their
        order. Also notes the rules, for the report."""
        m = len(self.movable)
        pred = [0] * m
        unit = {name: i for i, name in enumerate(self.files)}
        self.rules = collections.defaultdict(list)     # segment: files in order
        self.seg_order = {}
        for d in self.labels:
            for seg, units in self.builds[d].units.items():
                if seg == "CODE":
                    continue
                order = sorted((t for t in units if t in self.layout.line_of),
                               key=self.layout.tops.index)
                self.seg_order[d, seg] = order
                movers = [t for t in order if t in unit
                          and block_of[unit[t]] in index]
                if len(movers) > 1 and movers not in self.rules[seg]:
                    self.rules[seg].append(movers)
                for x, a in enumerate(movers):
                    for c in movers[x + 1:]:
                        p, q = index[block_of[unit[a]]], index[block_of[unit[c]]]
                        if p != q:
                            pred[q] |= 1 << p
        return pred

    def cost(self, order, d):
        """The cost in dialect d of the movable blocks in <order>."""
        pos = self.base[d]
        size, table = self.bsize[d], self.table[d]
        total = 0
        for p in reversed(order):
            pos -= size[p]
            total += table[p][pos & 255]
        return total

    def costs(self, order):
        return {d: self.fixed[d] + self.cost(order, d) for d in self.labels}

    def direct(self, d, where="CODE"):
        """The cost counted from the absolute addresses."""
        return sum(taken for w, addr, length, target, taken, _ in self.branches[d]
                   if w == where and (addr + length) >> 8 != target >> 8)

    def self_test(self):
        for d in self.labels:
            got, want = self.costs(self.current)[d], self.direct(d)
            if got != want:
                die(f"SELF-TEST FAILED, dialect {d}: the model says the current layout "
                    f"costs {got}, the addresses say {want}")

    def valid(self, order):
        later = 0
        for p in reversed(order):
            if self.pred[p] & later:
                return False
            later |= 1 << p
        return True

    def names(self, order):
        """The files of the movable blocks in <order>."""
        return [self.files[i] for p in order for i in self.blocks[self.movable[p]]]

    def kept(self, order):
        """How many files keep their place: the most that still stand in
        the current order among themselves."""
        weight = [len(self.blocks[self.movable[p]]) for p in order]
        best = []
        for x, p in enumerate(order):
            here = weight[x] + max([best[y] for y in range(x) if order[y] < p], default=0)
            best.append(here)
        return max(best, default=0)


# --- the fit ---------------------------------------------------------

def fit(model, iters, seconds, seed):
    """The best order found, and whether time ran out first."""
    m = len(model.current)
    if m < 2 or iters <= 0 or seconds <= 0:
        return model.current, False
    labels = model.labels
    size = [[model.bsize[d][p] for d in labels] for p in range(m)]
    table = [[model.table[d][p] for d in labels] for p in range(m)]
    base = [model.base[d] for d in labels]
    pred = model.pred
    nd = range(len(labels))

    def measure(order):
        pos = list(base)
        ends = [None] * (m + 1)     # ends[k]: where block k's end is
        cost = [0] * m
        ends[m] = tuple(pos)
        for k in range(m - 1, -1, -1):
            p = order[k]
            c = 0
            for d in nd:
                pos[d] -= size[p][d]
                c += table[p][d][pos[d] & 255]
            cost[k] = c
            ends[k] = tuple(pos)
        return ends, cost

    def total(order):
        return sum(measure(order)[1])

    deadline = time.monotonic() + seconds
    best, best_cost = list(model.current), total(model.current)
    out_of_time = False
    runs = 1
    for run in range(runs):
        rng = random.Random(seed * 1000 + run)
        order = list(model.current)
        ends, cost = measure(order)
        cur = sum(cost)
        steps = iters // runs
        # The temperature falls from a unit's share of the cost, where
        # most moves are taken, to a thousandth of it, where few are.
        # (Tried on made-up counts: one long run found a cheaper order
        # than several short ones, or than a cooler start.)
        hot = max(1.0, cur / max(1, m))
        cold = max(0.2, hot * 1e-3)
        ratio = (cold / hot) ** (1.0 / max(1, steps))
        temp = hot
        for step in range(steps):
            if not step & 0xFFF and time.monotonic() > deadline:
                out_of_time = True
                break
            temp *= ratio
            i = rng.randrange(m)
            j = rng.randrange(m)
            if i == j:
                continue
            if i > j:
                i, j = j, i
            part = order[i:j + 1]
            kind = rng.random()
            if kind < 0.4:
                part[0], part[-1] = part[-1], part[0]
            elif kind < 0.7:
                part.append(part.pop(0))
            else:
                part.insert(0, part.pop())
            pos = list(ends[j + 1])
            new_cost = []
            new_ends = []
            later = 0
            ok = True
            c = 0
            for p in reversed(part):
                if pred[p] & later:
                    ok = False
                    break
                later |= 1 << p
                s, t = size[p], table[p]
                here = 0
                for d in nd:
                    q = pos[d] - s[d]
                    pos[d] = q
                    here += t[d][q & 255]
                c += here
                new_cost.append(here)
                new_ends.append(tuple(pos))
            if not ok:
                continue
            delta = c - sum(cost[i:j + 1])
            if delta > 0 and rng.random() >= math.exp(-delta / temp):
                continue
            order[i:j + 1] = part
            new_cost.reverse()
            new_ends.reverse()
            cost[i:j + 1] = new_cost
            ends[i:j + 1] = new_ends
            cur += delta
            if cur < best_cost:
                best, best_cost = list(order), cur
        if out_of_time:
            break
    # Among orders of that cost, one that moves few files: take any one
    # move that costs no more and keeps more files in place, until none.
    score = (best_cost, -model.kept(best))
    better = True
    while better:
        better = False
        for i in range(m):
            for j in range(m):
                if i == j:
                    continue
                for swap in (False, True):
                    trial = list(best)
                    if swap:
                        if i > j:
                            continue
                        trial[i], trial[j] = trial[j], trial[i]
                    else:
                        trial.insert(j, trial.pop(i))
                    if not model.valid(trial):
                        continue
                    got = (total(trial), -model.kept(trial))
                    if got < score:
                        best, score, better = trial, got, True
    return best, out_of_time


# --- the report ------------------------------------------------------

def show_units(model):
    print("the units of CODE (start and size in dialect "
          + ", ".join(model.labels) + "):")
    for k, blk in enumerate(model.blocks):
        for i in blk:
            cells = "  ".join(f"${model.start[d][i]:04X} {model.size[d][i]:5d}"
                              for d in model.labels)
            name = model.files[i]
            mark = "moves" if k in model.movable else model.layout.region[name]
            tied = "  tied to the next" if model.tie[i] else ""
            print(f"  {name:14} {cells}  {mark}{tied}")


def show_costs(model, order=None):
    costs = model.costs(order or model.current)
    for d in model.labels:
        other = "  ".join(f"{w} {model.other[d][w]}" for w in RESIDENT[1:])
        loaded = collections.Counter()
        unknown = collections.Counter()
        for (where, cross), taken in model.loaded[d].items():
            if cross is None:
                unknown[where] += taken
            else:
                loaded[where] += taken * cross
        extra = "".join(f"  {w} {n}" for w, n in sorted(loaded.items())) \
            + "".join(f"  {w} ? (taken {n})" for w, n in sorted(unknown.items()))
        print(f"  dialect {d}: CODE {costs[d]}   not fitted: {other}{extra}")
    return costs


def show_top(model):
    found = []
    for d in model.labels:
        for where, addr, length, target, taken, row in model.branches[d]:
            if (addr + length) >> 8 != target >> 8:
                found.append((taken, d, where, row[2], row[3], row[5], addr))
    found.sort(key=lambda r: (-r[0],) + r[1:])
    print(f"the {min(TOP, len(found))} costliest crossings of {len(found)} "
          "(taken, dialect, segment, file, branch -> target, address):")
    for taken, d, where, src, text, ttext, addr in found[:TOP]:
        print(f"  {taken:9d}  {d} {where:6} {src:12} {text} -> {ttext}  ${addr:04X}")


def show_rules(model):
    lay = model.layout
    print("constraints:")
    head = [t for t in model.files if lay.region[t] == "head"]
    tail = [t for t in model.files if lay.region[t] == "tail"]
    print(f"  stay first (before \"{LOW_MARK}\"): {' '.join(head)}")
    print(f"  stay last (cold code, the test builds' includes, init.asm): {' '.join(tail)}")
    for i, why in enumerate(model.tie):
        if why:
            print(f"  {model.files[i]} and {model.files[i + 1]} stay together: {why}")
    for seg in sorted(model.rules):
        for movers in model.rules[seg]:
            print(f"  keep their order, for {seg}: {' '.join(movers)}")
    print(f"  free to move: {len(model.movable)} runs of files, "
          f"{sum(len(model.blocks[k]) for k in model.movable)} files")


def moved(model, order):
    """The files that the order moves: those not in the longest run that
    keeps the current order."""
    now, new = model.names(model.current), model.names(order)
    rank = {name: n for n, name in enumerate(now)}
    best = {}
    for name in new:
        prev = max((best[o] for o in best if rank[o] < rank[name]),
                   key=len, default=[])
        best[name] = prev + [name]
    keep = set(max(best.values(), key=len, default=[]))
    return [name for name in new if name not in keep]


# --- apply -----------------------------------------------------------

def rewrite(model, order):
    """src/sources-dialect.asm's lines with the movable includes in <order>."""
    lay = model.layout
    lines = list(lay.lines)
    now, new = model.names(model.current), model.names(order)
    slots = sorted(lay.line_of[name] for name in now)
    for n, name in zip(slots, new):
        lines[n] = f'.include "{name}"'
    # Every other segment must come out as it was.
    tops = [INCLUDE.match(lines[lay.line_of[t]]).group(1) for t in lay.tops]
    for (d, seg), was in model.seg_order.items():
        if sorted(was, key=tops.index) != was:
            die(f"the order would change segment {seg}'s layout")
    # The comment: who chose the order.
    first = min(n for n, line in enumerate(lines) if n > lay.low and INCLUDE.match(line))
    note = NOTE.rstrip("\n").split("\n")
    at = next((n for n in range(lay.low, first) if lines[n].startswith(OLD_NOTE)), None)
    if at is None:
        lines[first:first] = note
    else:
        lines[at:first] = note
    return "\n".join(lines)


def apply(model, order, args, weights_rows):
    before = model.costs(model.current)
    want = model.costs(order)
    if order == model.current and NOTE in "\n".join(model.layout.lines):
        print("src/sources-dialect.asm is already in the best order found")
        return 0
    old = "\n".join(model.layout.lines)
    with open(SOURCES, "w") as f:
        f.write(rewrite(model, order))
    print("src/sources-dialect.asm rewritten")
    def undo(why):
        with open(SOURCES, "w") as f:
            f.write(old)
        print(f"pagefit: {why}\nsrc/sources-dialect.asm is as it was", file=sys.stderr)
        return 1

    try:
        layout = Layout()
        new = Model(layout, load_builds(args.include, layout), weights_rows)
    except rp6asm.BuildError as e:
        return undo(f"it does not assemble in that order:\n{e}")
    for d in new.labels:
        was = dict(zip(model.files, model.size[d]))
        now = dict(zip(new.files, new.size[d]))
        changed = [f"{name} {was[name]} -> {now.get(name)}" for name in was
                   if was[name] != now.get(name)]
        if changed:
            return undo(f"dialect {d}: code changed size in that order: {', '.join(changed)}")
    new.self_test()
    got = new.costs(new.current)
    if got != want:
        return undo(f"the build costs {got}, the model said {want}")
    for d in new.labels:
        print(f"  dialect {d}: CODE {before[d]} -> {got[d]} cycles a run, as the model said")
    return 0


# --- synth -----------------------------------------------------------

def synth(build, path):
    """A dump with a made-up count for every branch of the build."""
    out = {}
    for seg in ("CODE", "HEADER", "EXTRA", "SOUNDCODE"):
        for addr, item, *_ in build.items[seg]:
            if item.size != 2 or not isinstance(item, (rp6asm.Branch, rp6asm.Jump)):
                continue
            h = zlib.crc32(f"{seg} {build.anchor(seg, addr)}".encode())
            ran = int(10 ** ((h % 1000) / 1000 * 5)) + 1
            out[addr] = (ran, ran * ((h >> 10) % 101) // 100)
    with open(path, "w") as f:
        for addr in sorted(out):
            f.write(f"{addr:04X} {out[addr][0]} {out[addr][1]}\n")
    print(f"{path}: {len(out)} made-up branches of dialect {build.label}")


# --- main ------------------------------------------------------------

def do_weights(args):
    layout = Layout()
    dumps = {}
    for item in args.dump or []:
        label, _, path = item.partition("=")
        if label not in DIALECTS or not path:
            die("--dump 5=FILE or --dump 4=FILE")
        dumps[label] = read_dump(path)
    if not dumps:
        die("weights: give --dump 5=FILE, --dump 4=FILE or both")
    builds = load_builds(args.include, layout, dumps)
    rows = [r for r in read_weights(args.weights) if r[0] not in dumps]
    direct = {}
    for label, dump in dumps.items():
        lines, direct[label] = weigh(builds[label], dump, args.mode)
        rows += lines
    write_weights(args.weights, rows)
    # The self-test, from the file as written: the model's cost of the
    # current layout against the dump's own addresses.
    model = Model(layout, builds, read_weights(args.weights))
    model.self_test()
    costs = model.costs(model.current)
    for label in dumps:
        if model.stale[label]:
            die(f"SELF-TEST FAILED, dialect {label}: lines just written do not resolve")
        got = dict(model.other[label], CODE=costs[label])
        for seg in RESIDENT:
            if got.get(seg, 0) != direct[label][seg]:
                die(f"SELF-TEST FAILED, dialect {label}, {seg}: the model says "
                    f"{got.get(seg, 0)}, the dump's addresses say {direct[label][seg]}")
        n = sum(1 for r in rows if r[0] == label)
        print(f"dialect {label}: {n} taken branches; self-test ok: the model and the "
              f"dump agree that CODE's crossings cost {costs[label]} cycles")
    print(f"wrote {args.weights}")
    return 0


def do_fit(args):
    layout = Layout()
    rows = read_weights(args.weights)
    if not rows:
        die(f"no weights in {args.weights}: run tools/pagefit.py weights")
    builds = load_builds(args.include, layout)
    model = Model(layout, builds, rows)
    model.self_test()
    missing = [d for d in model.labels if not model.branches[d]]
    if missing:
        die(f"the weights have no dialect {' or '.join(missing)}")
    print("self-test ok: the model's cost of the current layout is the addresses'")
    if args.units:
        show_units(model)
    print("the current layout, cycles lost to page crossings in one run of the profile:")
    before = show_costs(model)
    show_top(model)
    show_rules(model)
    start = time.monotonic()
    order, late = fit(model, args.iters, args.seconds, args.seed)
    if not model.valid(order):
        die("the fit broke a constraint")
    after = model.costs(order)
    if args.seconds <= 0:
        return 0
    took = time.monotonic() - start
    if late:
        print(f"the fit ran out of time ({args.seconds:g} s): another run may differ; "
              "give more --seconds")
    if sum(after.values()) >= sum(before.values()):
        order = model.current
        after = before
        print(f"the fit ({took:.0f} s) found no cheaper order than the current one")
    else:
        names = moved(model, order)
        print(f"the best order found ({took:.0f} s): "
              + ", ".join(f"dialect {d} CODE {before[d]} -> {after[d]}" for d in model.labels)
              + f"; total {sum(before.values())} -> {sum(after.values())}")
        print(f"  it moves {len(names)} files: {' '.join(names)}")
        for name in model.names(order):
            print(f'  .include "{name}"')
    if args.apply:
        return apply(model, order, args, rows)
    return 1 if order != model.current else 0


def main():
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n")[0],
        epilog="The top of tools/pagefit.py says what each part does.")
    parser.add_argument("command", nargs="*",
                        help="weights, or synth LABEL FILE; none with --check or --apply")
    parser.add_argument("--check", action="store_true", help="report, and fit")
    parser.add_argument("--apply", action="store_true",
                        help="fit, rewrite src/sources-dialect.asm and verify")
    parser.add_argument("--dump", action="append", metavar="L=FILE",
                        help="weights: dialect L's dump")
    parser.add_argument("--mode", type=int, choices=range(1, 13), metavar="N",
                        help="weights: the graphics mode the program ran in")
    parser.add_argument("--include", default=DEFAULT_INCLUDE, metavar="DIR",
                        help="a folder with the sources that the build makes")
    parser.add_argument("--weights", default=DEFAULT_WEIGHTS, metavar="FILE")
    parser.add_argument("--seconds", type=float, default=20, help="the fit's time limit")
    parser.add_argument("--iters", type=int, default=DEFAULT_ITERS, help="the fit's steps")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--units", action="store_true", help="list the units")
    args = parser.parse_args()
    if args.command[:1] == ["weights"] and len(args.command) == 1:
        return do_weights(args)
    if args.command[:1] == ["synth"] and len(args.command) == 3:
        layout = Layout()
        label = args.command[1]
        synth(load_builds(args.include, layout, [label])[label], args.command[2])
        return 0
    if args.command or not (args.check or args.apply):
        parser.error("weights, synth LABEL FILE, --check or --apply")
    return do_fit(args)


if __name__ == "__main__":
    sys.exit(main())
