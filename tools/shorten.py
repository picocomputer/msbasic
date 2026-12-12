#!/usr/bin/env python3
"""Turns long branches and near JMPs into 2-byte branches.

ca65's longbranch macros (jeq jne jcc jcs jmi jpl jvc jvs) come out as
a 2-byte branch only when the target is behind them and in reach; a
forward one is always an inverted branch over a JMP, 5 bytes. A plain
JMP is 3 bytes; a BRA is 2 and, like JMP, sets no flags. This tool
finds every jxx and JMP whose target is in reach (-128..+127 from the
end of a 2-byte branch) in all eight builds (the four dialects, plain
and EXTRAS), since one source serves them all, and rewrites it as the matching bxx or BRA. Shortening one
can bring another in reach, so it repeats until nothing changes.

  tools/shorten.py [--build DIR]           rewrite src/*.s in place
  tools/shorten.py [--build DIR] --check   list what could be shorter;
                                           exit 1 if anything could

DIR is a configured cmake build directory (default build/cc65/release,
made by `cmake --preset cc65/Release`); the tool takes the assembler
command from its compile_commands.json and the linker from its cache.
It builds copies of src/ in a temporary directory: before each
candidate it puts an .assert that warns when the target is out of reach,
assembles and links each dialect, and reads the warnings.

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
SKIP_FILES = {"loader.s", "boot.s"}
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
        # basic-extras-dialect-<label>: the EXTRAS build (label X<label>)
        m = re.search(r"(basic-extras-)?dialect-(\w+)\.dir", e["command"])
        result.append((("X" if m.group(1) else "") + m.group(2), argv,
                       e.get("directory", build)))
    if len(result) != 8:
        raise SystemExit("shorten.py: expected 8 dialect builds (4 plain, "
                         "4 EXTRAS) in compile_commands.json, found %d"
                         % len(result))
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


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--build", default=os.path.join(ROOT, "build", "cc65",
                                                   "release"))
    p.add_argument("--check", action="store_true",
                   help="change nothing; exit 1 if anything could be shorter")
    a = p.parse_args()
    total = 0
    while True:
        texts, near = one_pass(a.build)
        if a.check:
            for f, i in near:
                print("src/%s:%d: could be %s: %s" % (
                    f, i + 1, SHORT[CAND.match(texts[f][i]).group("op")
                                    .lower()], texts[f][i].strip()))
            if near:
                print("shorten.py: %d branches or JMPs could be 2 bytes; "
                      "run tools/shorten.py" % len(near))
                return 1
            print("shorten.py: no long branch or JMP could be shorter")
            return 0
        if not near:
            break
        for f, i in near:
            texts[f][i] = shorten_line(texts[f][i])
        for f in {f for f, _ in near}:
            with open(os.path.join(SRC, f), "w") as out:
                out.write("\n".join(texts[f]) + "\n")
        total += len(near)
        print("shorten.py: shortened %d (%d in all)" % (len(near), total))
    print("shorten.py: nothing more to shorten")
    return 0


if __name__ == "__main__":
    sys.exit(main())
