#!/usr/bin/env python3
"""Turns long branches and near JMPs into 2-byte branches.

ca65's longbranch macros (jeq jne jcc jcs jmi jpl jvc jvs) come out as
a 2-byte branch only when the target is behind them and in reach; a
forward one is always an inverted branch over a JMP, 5 bytes. A plain
JMP is 3 bytes; a BRA is 2 and, like JMP, sets no flags. This tool
finds every jxx and JMP whose target is in reach (-128..+127 from the
end of a 2-byte branch) in both builds (dialects 4 and 5), since one
source serves them all, and rewrites it as the
matching bxx or BRA. Shortening one can bring another in reach, so it
repeats until nothing changes.

Then hops: a jxx whose target is out of reach becomes a bxx to a JMP to
the same target nearby (a plain JMP, or the JMP of another jxx, which
is then written out as its inverted branch over the JMP), 2 bytes for
5, one cycle more when taken. A jxx with "no hop" in its comment is
left long: a hot path. Hops that build are kept, and shortening runs
again, until neither changes anything. How the JMP is named is below,
at "Hops".

  tools/shorten.py [--build DIR]           rewrite src/*.s in place
  tools/shorten.py [--build DIR] --check   list what could be shorter;
                                           exit 1 if anything could

DIR is a configured cmake build directory (default build/cc65/release,
made by `cmake --preset cc65/Release`; build/cc65/g, cmake --preset
cc65/G, for the G dialects' code: GRAPHICS follows the directory's
BASIC_GRAPHICS); the tool takes the assembler
command from its compile_commands.json and the linker from its cache.
It builds copies of src/ in a temporary directory: before each
candidate it puts an .assert that warns when the target is out of reach,
assembles and links each dialect, and reads the warnings. A hop out of
reach is a range error there, and is dropped.

Left alone, whatever the reach:
- loader.s and boot.s: the boot ROM's code, whose size is fixed.
- a JMP through a pointer, JMP (x).
- an instruction whose label someone patches (label+1 or label+2 is
  referenced anywhere) or that is followed by "name = * - n" (its
  operand is patched): the operand must stay 2 bytes.
"""

import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
# fparith.s is assembled twice, once for each size of number (fp.s), and
# gset.s three times, once for each depth (msbasic.s), so no one answer
# holds for a branch in them.
SKIP_FILES = {"loader.s", "boot.s", "fparith.s", "fpconst.s", "gset.s"}
SHORT = {"jeq": "beq", "jne": "bne", "jcc": "bcc", "jcs": "bcs",
         "jmi": "bmi", "jpl": "bpl", "jvc": "bvc", "jvs": "bvs",
         "jmp": "bra"}
TAG = "SHORTEN_OUT_OF_REACH"
SEEN = "SHORTEN_ASSEMBLED"

LABEL = r"(?:[A-Za-z_@][A-Za-z_0-9@]*:|:)"
CAND = re.compile(
    r"^(?P<label>\s*(?:" + LABEL + r"\s*)?)"
    r"(?P<op>j(?:eq|ne|cc|cs|mi|pl|vc|vs|mp))(?P<sp>\s+)"
    r"(?P<arg>[^;\s(][^;]*?)(?P<rest>\s*(?:;.*)?)$",
    re.IGNORECASE)
LABEL_ONLY = re.compile(r"^\s*(" + LABEL + r")\s*(?:;.*)?$")
LABEL_ON = re.compile(r"^\s*([A-Za-z_@][A-Za-z_0-9@]*):")
STAR_AFTER = re.compile(r"^\s*[A-Za-z_@][A-Za-z_0-9@]*\s*:?=\s*\*\s*-")


def sources():
    return sorted(f for f in os.listdir(SRC)
                  if f.endswith(".s") and f not in SKIP_FILES)


def patched_names(texts):
    """Names referenced as name+1 or name+2 anywhere: patched operands."""
    names = set()
    for text in texts.values():
        for line in text:
            code = line.split(";", 1)[0]
            for m in re.finditer(r"([A-Za-z_@][A-Za-z_0-9@]*)\s*\+\s*[12]\b",
                                 code):
                names.add(m.group(1))
    return names


def candidates(texts):
    """(file, line index) of every jxx and JMP the tool may shorten."""
    patched = patched_names(texts)
    found = []
    for name, text in texts.items():
        for i, line in enumerate(text):
            m = CAND.match(line)
            if not m:
                continue
            labels = []
            lm = LABEL_ON.match(line)
            if lm:
                labels.append(lm.group(1))
            j = i - 1
            while j >= 0 and LABEL_ONLY.match(text[j]):
                labels.append(LABEL_ONLY.match(text[j]).group(1).rstrip(":"))
                j -= 1
            if any(lbl in patched for lbl in labels):
                continue
            k = i + 1
            while k < len(text) and re.match(r"^\s*(;.*)?$", text[k]):
                k += 1
            if k < len(text) and STAR_AFTER.match(text[k]):
                continue
            found.append((name, i))
    return found


def instrument(texts, cands, outdir):
    """Writes src copies with an out-of-reach .assert before each candidate."""
    by_file = {}
    for n, (name, i) in enumerate(cands):
        by_file.setdefault(name, {})[i] = n
    for f in os.listdir(SRC):
        path = os.path.join(SRC, f)
        if os.path.isfile(path):
            shutil.copy(path, os.path.join(outdir, f))
    for name, text in texts.items():
        marks = by_file.get(name, {})
        out = []
        for i, line in enumerate(text):
            if i in marks:
                m = CAND.match(line)
                label = m.group("label")
                if label.strip():
                    out.append(label)       # the label first: the scope of
                rel = "((%s) - (* + 2))" % m.group("arg")   # @names stays
                out.append("\t.assert %s >= -128 .and %s <= 127, warning, "
                           "\"%s %d\"" % (rel, rel, TAG, marks[i]))
                out.append("\t.assert 0, warning, \"%s %d\""
                           % (SEEN, marks[i]))
                out.append("\t" + line[len(label):])
            else:
                out.append(line)
        with open(os.path.join(outdir, name), "w") as f:
            f.write("\n".join(out) + "\n")


def builds(build):
    """(label, argv) per dialect from compile_commands.json, and ld65."""
    with open(os.path.join(build, "compile_commands.json")) as f:
        entries = json.load(f)
    result = []
    for e in entries:
        argv = shlex.split(e["command"])
        if not e["file"].endswith("msbasic.s"):
            continue
        m = re.search(r"dialect-(\w+)\.dir", e["command"])
        result.append((m.group(1), argv, e.get("directory", build)))
    if len(result) != 2:
        raise SystemExit("shorten.py: expected 2 dialect builds in "
                         "compile_commands.json, found %d" % len(result))
    ld65 = None
    with open(os.path.join(build, "CMakeCache.txt")) as f:
        for line in f:
            if line.startswith("CMAKE_LINKER:"):
                ld65 = line.split("=", 1)[1].strip()
    return sorted(result), ld65 or "ld65"


def build_all(build, srcdir, tmp):
    """Assembles and links each dialect from srcdir. Returns everything
    the tools printed, and whether all of them built."""
    dialects, ld65 = builds(build)
    out = ""
    for label, argv, cwd in dialects:
        obj = os.path.join(tmp, "dialect-%s.o" % label)
        args = list(argv)
        args[args.index("-o") + 1] = obj
        args[-1] = os.path.join(srcdir, "msbasic.s")
        r = subprocess.run(args, cwd=cwd, capture_output=True, text=True)
        out += r.stdout + r.stderr
        if r.returncode:
            return out, False
        r = subprocess.run(
            [sys.executable, os.path.join(ROOT, "tools", "link_dialect.py"),
             "--ld65", ld65, "--cfg", os.path.join(SRC, "dialect.cfg"),
             "--out", os.path.join(tmp, "dialect-%s.bin" % label), obj],
            capture_output=True, text=True)
        out += r.stdout + r.stderr
        if r.returncode:
            return out, False
        # link_dialect.py keeps ld65's warnings to itself: link once more
        # where it placed the image, to read the .asserts the linker checks.
        m = re.search(r"\$([0-9A-F]{4})-\$([0-9A-F]{4})", r.stdout)
        start, top = int(m.group(1), 16), int(m.group(2), 16) + 1
        r = subprocess.run(
            [ld65, "-C", os.path.join(SRC, "dialect.cfg"),
             "-o", os.path.join(tmp, "final.bin"),
             "-D", "__IMAGE_START__=$%04X" % start,
             "-D", "__IMAGE_TOP__=$%04X" % top, obj],
            capture_output=True, text=True)
        out += r.stdout + r.stderr
        if r.returncode:
            return out, False
    return out, True


def read_texts():
    texts = {}
    for name in sources():
        with open(os.path.join(SRC, name)) as f:
            texts[name] = f.read().split("\n")
        if texts[name] and texts[name][-1] == "":
            texts[name].pop()
    return texts


def shorten_line(line):
    m = CAND.match(line)
    op = m.group("op")
    new = SHORT[op.lower()]
    if op.isupper():
        new = new.upper()
    return line[:m.start("op")] + new + line[m.end("op"):]


def one_pass(build):
    """The candidates that can be shortened now, as (file, index)."""
    texts = read_texts()
    cands = candidates(texts)
    with tempfile.TemporaryDirectory() as tmp:
        srcdir = os.path.join(tmp, "src")
        os.mkdir(srcdir)
        # Which are in reach in every build that assembles them.
        instrument(texts, cands, srcdir)
        out, ok = build_all(build, srcdir, tmp)
        if not ok:
            sys.stderr.write(out)
            raise SystemExit("shorten.py: the sources do not build")
        far = {int(n) for n in re.findall(TAG + r" (\d+)", out)}
        seen = {int(n) for n in re.findall(SEEN + r" (\d+)", out)}
        near = {(f, i) for n, (f, i) in enumerate(cands)
                if n in seen and n not in far}
        # A branch can't go to another segment (ca65: "Range error"), in
        # reach or not: CHRGET in zero page, HEADER to CODE. Try them all
        # short and drop the ones ca65 refuses until the copy builds.
        while near:
            for name, text in texts.items():
                lines = [shorten_line(l) if (name, i) in near else l
                         for i, l in enumerate(text)]
                with open(os.path.join(srcdir, name), "w") as f:
                    f.write("\n".join(lines) + "\n")
            out, ok = build_all(build, srcdir, tmp)
            if ok:
                break
            bad = {(os.path.basename(m.group(1)), int(m.group(2)) - 1)
                   for m in re.finditer(r"(\S+\.s):(\d+): Error: Range error",
                                        out, re.IGNORECASE)}
            if not bad & near:
                sys.stderr.write(out)
                raise SystemExit("shorten.py: the shortened copy does not "
                                 "build")
            near -= bad
    return texts, sorted(near)


# ---------------------------------------------------------------------------
# Hops. A long branch "jxx T" out of reach of T becomes "bxx" to a JMP T
# nearby (a plain "jmp T", or the JMP inside another "jxx T", which is
# then written out as its inverted branch over a JMP): 2 bytes for 5. On
# the taken path it costs one cycle more (branch taken + JMP against
# branch not taken + JMP), on the other path one less. A jxx whose
# comment says "no hop" is left alone: a hot taken path.
#
# The JMP gets a name the long branch can see without a new symbol
# splitting an @-scope (ca65 starts a new one at every symbol, a
# constant too): a label it already has; else, with no symbol between
# the two, a new @ label (@to_T); else an unnamed label (":", reached as
# :+ / :- with a sign for each unnamed label passed, those in macros
# too). A new ":" changes what every :+ / :- across it means: those get
# one sign more. Unnamed labels are counted in each of the two builds
# (.if DIALECT), and an edit is made only if it is
# right in every build that assembles the line; :+++ at most, and a new
# ":" only where the branch to it is in every build the ":" is (ca65
# warns of a ":" nothing refers to). Else, for a plain JMP, a new normal
# name (hop_T), where splitting the @-scope there leaves no @ name used
# on both sides; this way a JMP in the file before or after serves too
# (the sources are one assembly, in msbasic.s's .include order).
# ---------------------------------------------------------------------------

INV = {"jeq": "bne", "jne": "beq", "jcc": "bcs", "jcs": "bcc",
       "jmi": "bpl", "jpl": "bmi", "jvc": "bvs", "jvs": "bvc"}
HOP_WINDOW = 80                 # lines; the build decides the real reach
CROSS_WINDOW = 120              # lines, to a JMP in the next file
MAX_SIGNS = 3                   # :+++ at most, new or renumbered
ID = re.compile(r"\s*;@@H(\d+)$")
REPEAT = re.compile(r"^\s*\.(?:include|repeat|endrep\w*)\b", re.IGNORECASE)
IFLINE = re.compile(r"^\s*\.(if|ifdef|ifndef|elseif|else|endif)\b\s*(.*)$",
                    re.IGNORECASE)
# The release builds: the test builds' switches (CMakeLists.txt) are off.
# GRAPHICS is the build directory's (BASIC_GRAPHICS, main): a G build
# directory checks the G dialects' code, the release one the others'.
BUILDS = [{"DIALECT": d, "CACHE_FRAMES": 0, "PAGER_TEST": 0, "GRAPHICS": 0}
          for d in (4, 5)]
MACRO_ON = re.compile(r"^\s*\.macro\s+(\w+)", re.IGNORECASE)
MACRO_OFF = re.compile(r"^\s*\.endmacro\b", re.IGNORECASE)
UDEF = re.compile(r"^\s*:(?=\s|$)")
UREF = re.compile(r"(?<![\w@:]):(\++|-+)")
ATNAME = re.compile(r"(?<![\w@])@[A-Za-z_]\w*")
# (not "bne :+": a reference to an unnamed label, not a definition)
SYMDEF = re.compile(r"^\s*[A-Za-z_][A-Za-z_0-9]*\s*(?::(?![-+<>])|:?=)")
SCOPE = re.compile(r"^\s*(?:" + LABEL + r"\s*)?\.(?:proc|endproc|scope|"
                   r"endscope|include|segment|code|data|rodata|bss|"
                   r"zeropage)\b", re.IGNORECASE)


def code(line):
    return line.split(";", 1)[0]


def cond(kind, expr, build):
    """An .if's value in one build (names given on the command line)."""
    expr = code(expr).strip()
    if kind == "ifdef":
        return expr in build
    if kind == "ifndef":
        return expr not in build
    py = re.sub(r"(?<![<>=])=(?!=)", "==", expr)
    py = py.replace("&&", " and ").replace("||", " or ")
    py = re.sub(r"\.(not|and|or)\b", r" \1 ", py, flags=re.IGNORECASE)
    py = py.replace("!", " not ")
    names = set(re.findall(r"[A-Za-z_]\w*", py)) - {"not", "and", "or"}
    if not names <= set(build):
        raise SystemExit("shorten.py: can't work out .if %s" % expr)
    return bool(eval(py, {}, dict(build)))


class Text:
    """One source file as lines, with what the hop pass needs to know."""

    def __init__(self, lines, unnamed_macros, symbol_macros):
        self.lines = lines
        self.um = unnamed_macros
        self.sm = symbol_macros

    def scan(self):
        """Per line: in a macro's body; the builds (a tuple of four
        flags, BUILDS' order) assembling the place before it. Unnamed
        definitions as (line, count per build) and references as
        (line, sign, count, match on the code)."""
        inmac, act, defs, refs = [], [], [], []
        m = False
        stack = []                      # [taken so far, on now] per .if
        for i, line in enumerate(self.lines):
            on = tuple(all(s[1][b] for s in stack) for b in range(len(BUILDS)))
            act.append(on)
            if MACRO_ON.match(line):
                m = True
            inmac.append(m)
            if MACRO_OFF.match(line):
                m = False
                continue
            if m:
                continue
            c = IFLINE.match(line)
            if c:
                kind, expr = c.group(1).lower(), c.group(2)
                if kind in ("if", "ifdef", "ifndef"):
                    v = [cond(kind, expr, B) for B in BUILDS]
                    stack.append([v, v])
                elif kind == "elseif":
                    top = stack[-1]
                    v = [cond("if", expr, B) for B in BUILDS]
                    top[1] = [not t and x for t, x in zip(top[0], v)]
                    top[0] = [t or x for t, x in zip(top[0], v)]
                elif kind == "else":
                    top = stack[-1]
                    top[1] = [not t for t in top[0]]
                    top[0] = [True] * len(BUILDS)
                else:
                    stack.pop()
                continue
            if UDEF.match(line):
                defs.append((i, tuple(int(x) for x in on)))
            w = code(line).split()
            if w and w[0].endswith(":") and len(w) > 1:
                w = w[1:]
            if w and w[0] in self.um:
                defs.append((i, tuple(self.um[w[0]][b] if on[b] else 0
                                      for b in range(len(BUILDS)))))
            cc = code(line)
            if UDEF.match(cc):
                cc = cc[cc.index(":") + 1:]
            for r in UREF.finditer(cc):
                refs.append((i, r.group(1)[0], len(r.group(1)), r))
        act.append(tuple(all(s[1][b] for s in stack) for b in range(len(BUILDS))))
        return inmac, act, defs, refs

    @staticmethod
    def target(defs, i, sign, n, b):
        """The line of the definition a reference on line i reaches in
        build b."""
        if sign == "+":
            for d, cnt in defs:
                if d > i:
                    n -= cnt[b]
                    if n <= 0:
                        return d
            return None
        for d, cnt in reversed(defs):
            if d <= i:
                n -= cnt[b]
                if n <= 0:
                    return d
        return None

    def insert_def(self, p):
        """A ":" line before line p, renumbering the references across
        it. False (nothing changed) where one edit can't be right in
        every build."""
        inmac, act, defs, refs = self.scan()
        new = act[p]
        fix = []
        for i, sign, n, m in refs:
            need = set()
            for b in range(len(BUILDS)):
                if not act[i][b]:
                    continue
                d = self.target(defs, i, sign, n, b)
                if d is None:
                    return False        # reaches past the file: unsure
                across = (i < p <= d) if sign == "+" else (d < p <= i)
                need.add(int(across and new[b]))
            if len(need) > 1:
                return False
            if need == {1}:
                if n >= MAX_SIGNS:
                    return False        # too many to read
                fix.append((i, m))
        for i, m in sorted(fix, key=lambda x: (x[0], -x[1].start())):
            line = self.lines[i]
            # m was matched on the code part, after any ":" label
            c = code(line)
            base = c.index(":") + 1 if UDEF.match(c) else 0
            s = base + m.start(1)
            self.lines[i] = line[:s] + m.group(1)[0] + line[s:]
        self.lines.insert(p, ":")
        return True

    def ref(self, b, q):
        """The :+ / :- on line b that reaches the ":" on line q in every
        build that assembles line b; None if there is no such one."""
        inmac, act, defs, refs = self.scan()
        for k in range(min(b, q) + 1, max(b, q)):
            if REPEAT.match(self.lines[k]):
                return None
        counts = set()
        for x in range(len(BUILDS)):
            if not act[b][x]:
                continue
            if not act[q][x]:
                return None             # the JMP isn't there
            if q > b:
                counts.add(sum(c[x] for d, c in defs if b < d < q))
            else:
                counts.add(sum(c[x] for d, c in defs if q < d <= b))
        if len(counts) != 1 or 1 + min(counts) > MAX_SIGNS:
            return None
        return ":" + ("+" if q > b else "-") * (1 + counts.pop())

    def same_scope(self, b, q):
        """No symbol defined between lines b and q: an @ name defined
        at one is seen from the other (ca65 starts a new @-scope at
        every symbol, a constant too)."""
        lo, hi = min(b, q) + 1, max(b, q)
        for k in range(lo, hi + 1):
            if k == q and q > b:
                break                   # the JMP's own label is before it
            line = self.lines[k]
            if SYMDEF.match(line) or SCOPE.match(line):
                return False
            w = code(line).split()
            if w and w[0].rstrip(":") in self.sm:
                return False
            if w and len(w) > 1 and w[0].endswith(":") and w[1] in self.sm:
                return False
        if q > b:
            k = q
            while k > 0 and LABEL_ONLY.match(self.lines[k - 1]):
                k -= 1
            for j in range(k, q):
                if SYMDEF.match(self.lines[j]):
                    return False
        return True

    def bound(self, k, inmac, act):
        """Line k surely starts a new @-scope, in every build."""
        line = self.lines[k]
        if inmac[k] or not all(act[k]):
            return False
        w = code(line).split()
        if w and w[0].endswith(":") and len(w) > 1:
            w = w[1:]
        return bool(SYMDEF.match(line) or SCOPE.match(line)
                    or (w and w[0] in self.sm))

    def new_name(self, q, base, then):
        """A new normal label before line q, if it splits no @-scope
        that an @ name is used across; then(name) makes the branch."""
        inmac, act = self.scan()[:2]
        lo = next((k for k in range(q - 1, -1, -1)
                   if self.bound(k, inmac, act)), None)
        hi = next((k for k in range(q, len(self.lines))
                   if self.bound(k, inmac, act)), None)
        if lo is None or hi is None:
            return False                # the scope runs on past the file
        at = lambda a, z: {n for k in range(a, z) if not inmac[k]
                           for n in ATNAME.findall(code(self.lines[k]))}
        if at(lo, q) & at(q, hi):
            return False
        name, n = "hop_" + base, 1
        while name in self.symbols:
            n += 1
            name = "hop_%s%d" % (base, n)
        self.symbols[name] = 1
        self.lines.insert(q, name + ":")
        return then(name)

    def split_label(self, q):
        """"@x: jmp T" on line q as "@x:" and "jmp T": a new name can then
        go between. True if it was split (the JMP is now on q + 1)."""
        lm = re.match(r"^(\s*@[A-Za-z_0-9]+:)\s*(\S.*)$", self.lines[q])
        if not lm or not CAND.match(self.lines[q]):
            return False
        self.lines[q:q + 1] = [lm.group(1), " " * 8 + lm.group(2)]
        return True

    def once(self, name):
        """name: defined on exactly one line of this file."""
        pat = re.compile(r"^\s*" + re.escape(name) + r"\s*:")
        return sum(1 for l in self.lines if pat.match(l)) == 1

    def fresh(self, name):
        """An @ name not yet defined in this file."""
        n, cand = 1, name
        pat = lambda c: re.compile(r"^\s*" + re.escape(c) + r"\s*:")
        while any(pat(cand).match(l) for l in self.lines):
            n += 1
            cand = "%s%d" % (name, n)
        return cand


def macro_unnamed(texts):
    """Per macro defining unnamed labels: how many, in each build."""
    bodies, name = {}, None
    for text in texts.values():
        for line in text:
            m = MACRO_ON.match(line)
            if m:
                name = m.group(1)
                bodies[name] = []
                continue
            if MACRO_OFF.match(line):
                name = None
            elif name:
                bodies[name].append(line)
    found = {}
    for name, body in bodies.items():
        if not any(UDEF.match(l) for l in body):
            continue
        counts = []
        for B in BUILDS:
            stack, n = [], 0
            for line in body:
                c = IFLINE.match(line)
                if c:
                    kind, expr = c.group(1).lower(), c.group(2)
                    if kind in ("if", "ifdef", "ifndef"):
                        v = cond(kind, expr, B)
                        stack.append([v, v])
                    elif kind == "elseif":
                        v = cond("if", expr, B)
                        stack[-1] = [stack[-1][0] or v,
                                     not stack[-1][0] and v]
                    elif kind == "else":
                        stack[-1] = [True, not stack[-1][0]]
                    else:
                        stack.pop()
                elif UDEF.match(line) and all(x[1] for x in stack):
                    n += 1
            counts.append(n)
        found[name] = tuple(counts)
    return found


def macros_defining(texts, pattern):
    """Macros with a body line matching pattern (a label they define)."""
    found, name = set(), None
    for text in texts.values():
        for line in text:
            m = MACRO_ON.match(line)
            if m:
                name = m.group(1)
                continue
            if MACRO_OFF.match(line):
                name = None
            elif name and pattern.match(line):
                found.add(name)
    return found


def tag(texts):
    """Marks every jxx and JMP the tool may use with a unique id."""
    cands = set(candidates(texts))
    n = 0
    out = {}
    for name, text in texts.items():
        lines = list(text)
        for i, line in enumerate(lines):
            if (name, i) in cands:
                lines[i] = line + " ;@@H%d" % n
                n += 1
        out[name] = lines
    return out


def untag(lines):
    return [ID.sub("", l) for l in lines]


def jumps_longs(t):
    """Of Text t: {target: [(line, op, id)]} of every jxx and JMP the
    tool may use, and [(line, op, target, id)] of the jxx it may hop."""
    inmac, act = t.scan()[:2]
    jumps, longs = {}, []
    for i, line in enumerate(t.lines):
        m = CAND.match(line)
        idm = ID.search(line)
        if not m or not idm or inmac[i] or not any(act[i]):
            continue                    # (no build assembles it: the
                                        # other build directory's code)
        arg = m.group("arg").strip()
        if not re.fullmatch(r"[A-Za-z_@][A-Za-z_0-9@]*", arg):
            continue
        op = m.group("op").lower()
        jumps.setdefault(arg, []).append((i, op, int(idm.group(1))))
        if op != "jmp" and "no hop" not in line:
            longs.append((i, op, arg, int(idm.group(1))))
    return jumps, longs


def hop_plan_one(t, drop):
    """Applies one hop in Text t; returns (long id, provider id) or None."""
    jumps, longs = jumps_longs(t)
    for b, op, arg, lid in longs:
        opts = []
        for q, qop, pid in jumps[arg]:
            if q == b or abs(q - b) > HOP_WINDOW or (lid, pid) in drop:
                continue
            opts.append((0 if qop == "jmp" else 1, abs(q - b), q, qop, pid))
        for _, _, q, qop, pid in sorted(opts):
            saved = list(t.lines)
            if hop_apply(t, b, q, qop):
                return lid, pid
            t.lines[:] = saved
    return None


def hop_apply(t, b, q, qop):
    """Long branch on line b to the JMP of line q (a jmp, or a jxx)."""
    lines = t.lines
    named = t.same_scope(b, q)
    m = CAND.match(lines[q])
    base = m.group("arg").strip().lstrip("@")

    def insert(p):
        nonlocal b
        if not t.insert_def(p):
            return False
        if b >= p:
            b += 1
        return True

    def covered(d):
        """Line b is there in every build the new ":" on line d is: a
        ":" nothing refers to is a warning."""
        act = t.scan()[1]
        return all(act[b][x] or not act[d][x] for x in range(len(BUILDS)))

    if qop != "jmp":
        # [label] jxx T  ->  [label] binv past / to: jmp T / past:
        lab = m.group("label")
        ind = lab if not lab.strip() else " " * 8
        jmp = ind + "jmp" + m.group("sp") + m.group("arg") + m.group("rest")
        if named:
            to, past = t.fresh("@to_" + base), t.fresh("@past_" + base)
            lines[q:q + 1] = [lab + INV[qop] + m.group("sp") + past,
                              to + ":", jmp, past + ":"]
            return finish(t, b + 3 if b > q else b, to)
        saved, b0 = list(lines), b
        lines[q:q + 1] = [lab + INV[qop] + m.group("sp") + "@@SKIP", jmp]
        if b > q:
            b += 1
        jl = q + 1
        if not (jl + 1 < len(lines) and UDEF.match(lines[jl + 1])):
            if not insert(jl + 1):      # the skip label, after the JMP
                return False
        b1, nolab = b, list(lines)
        skip = t.ref(q, jl + 1)
        if skip is None:
            return False
        if insert(jl):                  # the hop label, at the JMP
            skip = t.ref(q, jl + 2)
            r = t.ref(b, jl)
            if skip is not None and r is not None and covered(jl):
                lines[q] = lines[q].replace("@@SKIP", skip)
                return finish(t, b, r)
        # else a new name at the JMP, the skip label as it was
        lines[:] = nolab
        lines[q] = lines[q].replace("@@SKIP", t.ref(q, jl + 1))
        if t.new_name(jl, base, lambda n:
                      finish(t, b1 + 1 if b1 >= jl else b1, n)):
            return True
        lines[:] = saved
        return False
    else:
        # a label on the JMP (a normal one defined once, or an @ one
        # defined once in the file in the same scope) serves
        k = q
        while k > 0 and LABEL_ONLY.match(lines[k - 1]):
            k -= 1
        for j in range(k, q + 1):
            lm = LABEL_ON.match(lines[j])
            if not lm:
                continue
            name = lm.group(1)
            if name.startswith("@"):
                if named and t.once(name):
                    return finish(t, b, name)
            elif t.defined_once(name):
                return finish(t, b, name)
        # a ":" it already has; a new @ name; a new ":"; a new name
        old = [j for j in range(k, q + 1) if UDEF.match(lines[j])]
        if old and t.ref(b, old[0]) is not None:
            return finish(t, b, t.ref(b, old[0]))
        if named:
            to = t.fresh("@to_" + base)
            lines.insert(q, to + ":")
            return finish(t, b + 1 if b >= q else b, to)
        saved, b0 = list(lines), b
        if not old and insert(q) and covered(q) and t.ref(b, q):
            return finish(t, b, t.ref(b, q))
        lines[:] = saved
        if t.split_label(q):
            q += 1
            if b0 >= q:
                b0 += 1
        if t.new_name(q, base, lambda n:
                      finish(t, b0 + 1 if b0 >= q else b0, n)):
            return True
        lines[:] = saved
        return False
    return False


def finish(t, b, ref):
    line = t.lines[b]
    m = CAND.match(line)
    head = (line[:m.start("op")] + SHORT[m.group("op").lower()]
            + line[m.end("op"):m.start("arg")] + ref)
    rest = line[m.end("arg"):]
    if rest.strip() and not ID.fullmatch(rest):
        # the comment stays in its column (one space at least)
        col = len(line) - len(rest.lstrip())
        rest = " " * max(1, col - len(head)) + rest.lstrip()
    t.lines[b] = head + rest
    return True


def include_order(names):
    """The sources in msbasic.s's .include order (one assembly)."""
    with open(os.path.join(SRC, "msbasic.s")) as f:
        order = re.findall(r'^\s*\.include\s+"([^"]+)"', f.read(), re.M)
    return [n for n in order if n in names]


def hop_cross(ts, order, drop):
    """One hop to a plain JMP in the file before or after, by a new
    name there; returns (long id, (file, provider id)) or None."""
    for i, f in enumerate(order):
        t = ts[f]
        jumps, longs = jumps_longs(t)
        for b, op, arg, lid in longs:
            if arg.startswith("@"):
                continue
            for k in (i - 1, i + 1):
                if not 0 <= k < len(order):
                    continue
                g = ts[order[k]]
                for q, qop, pid in jumps_longs(g)[0].get(arg, []):
                    dist = (b + len(g.lines) - q if k < i
                            else len(t.lines) - b + q)
                    if (qop != "jmp" or dist > CROSS_WINDOW
                            or (lid, pid) in drop):
                        continue
                    saved = list(g.lines)
                    if g.split_label(q):
                        q += 1
                    if g.new_name(q, arg, lambda n: finish(t, b, n)):
                        return lid, (order[k], pid)
                    g.lines[:] = saved
    return None


def hop_texts(texts, drop):
    """All the hops that fit the text, as {(long id): (file, provider
    id)}, and the edited (still tagged) texts."""
    um = macro_unnamed(texts)
    sm = macros_defining(texts, SYMDEF)
    counts = {}
    for text in texts.values():
        for line in text:
            nm = SYMDEF.match(line)
            if nm:
                n = re.match(r"\s*(\w+)", line).group(1)
                counts[n] = counts.get(n, 0) + 1
    done = {}
    ts = {}
    for name, text in texts.items():
        t = Text(list(text), um, sm)
        t.defined_once = lambda s: counts.get(s) == 1
        t.symbols = counts
        ts[name] = t
        while True:
            r = hop_plan_one(t, drop)
            if not r:
                break
            done[r[0]] = (name, r[1])
    order = include_order(ts)
    while True:
        r = hop_cross(ts, order, drop)
        if not r:
            break
        done[r[0]] = r[1]
    return done, {n: t.lines for n, t in ts.items()}


def hop_pass(build):
    """Applies every hop that builds; returns the texts and the long
    branches hopped, as (file, line, text) of the sources before."""
    texts = tag(read_texts())
    drop = set()
    while True:
        done, out = hop_texts(texts, drop)
        if not done:
            return None, []
        with tempfile.TemporaryDirectory() as tmp:
            srcdir = os.path.join(tmp, "src")
            os.mkdir(srcdir)
            for f in os.listdir(SRC):
                path = os.path.join(SRC, f)
                if os.path.isfile(path):
                    shutil.copy(path, os.path.join(srcdir, f))
            for name, lines in out.items():
                with open(os.path.join(srcdir, name), "w") as f:
                    f.write("\n".join(lines) + "\n")
            res, ok = build_all(build, srcdir, tmp)
        if ok:
            hopped = sorted((f, i + 1, ID.sub("", l).strip())
                            for f, text in texts.items()
                            for i, l in enumerate(text)
                            if ID.search(l)
                            and int(ID.search(l).group(1)) in done)
            return {n: untag(l) for n, l in out.items()}, hopped
        bad = set()
        for m in re.finditer(r"(\S+\.s):(\d+): Error:", res, re.IGNORECASE):
            f, ln = os.path.basename(m.group(1)), int(m.group(2)) - 1
            if f in out and ln < len(out[f]):
                idm = ID.search(out[f][ln])
                if idm and int(idm.group(1)) in done:
                    lid = int(idm.group(1))
                    bad.add((lid, done[lid][1]))
        if not bad - drop:
            sys.stderr.write(res)
            raise SystemExit("shorten.py: a hop does not build")
        drop |= bad


def shorten_all(build, check):
    """Shortens until nothing changes; in check mode lists and counts."""
    total = 0
    while True:
        texts, near = one_pass(build)
        if check:
            for f, i in near:
                print("src/%s:%d: could be %s: %s" % (
                    f, i + 1, SHORT[CAND.match(texts[f][i]).group("op")
                                    .lower()], texts[f][i].strip()))
            return len(near)
        if not near:
            return total
        for f, i in near:
            texts[f][i] = shorten_line(texts[f][i])
        for f in {f for f, _ in near}:
            with open(os.path.join(SRC, f), "w") as out:
                out.write("\n".join(texts[f]) + "\n")
        total += len(near)
        print("shorten.py: shortened %d (%d in all)" % (len(near), total))


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--build", default=os.path.join(ROOT, "build", "cc65",
                                                   "release"))
    p.add_argument("--check", action="store_true",
                   help="change nothing; exit 1 if anything could be shorter")
    a = p.parse_args()
    with open(os.path.join(a.build, "CMakeCache.txt")) as f:
        g = any(re.match(r"BASIC_GRAPHICS:BOOL=(ON|1|TRUE|YES)$", l.strip(),
                         re.IGNORECASE) for l in f)
    for B in BUILDS:
        B["GRAPHICS"] = int(g)
    if a.check:
        n = shorten_all(a.build, True)
        texts, hops = hop_pass(a.build)
        for f, i, line in hops:
            print("src/%s:%d: could hop to a JMP nearby: %s" % (f, i, line))
        if n or hops:
            print("shorten.py: %d branches or JMPs could be 2 bytes, %d long "
                  "branches could hop; run tools/shorten.py"
                  % (n, len(hops)))
            return 1
        print("shorten.py: no long branch or JMP could be shorter")
        return 0
    while True:
        shorten_all(a.build, False)
        texts, hops = hop_pass(a.build)
        if not hops:
            break
        for f, lines in texts.items():
            with open(os.path.join(SRC, f), "w") as out:
                out.write("\n".join(lines) + "\n")
        print("shorten.py: %d long branches hop to a JMP nearby" % len(hops))
    print("shorten.py: nothing more to shorten")
    return 0


if __name__ == "__main__":
    sys.exit(main())
