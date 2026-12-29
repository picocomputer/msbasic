#!/usr/bin/env python3
#
# Copyright (c) 2026 Rumbledethumps
#
# SPDX-License-Identifier: BSD-3-Clause
# SPDX-License-Identifier: Unlicense

"""A 65C02 assembler for the Picocomputer 6502.

    python3 rp6asm.py hello.asm

writes hello.rp6502, which runs, and hello.sym, its names. From Python:

    p = Program()
    p.asm(text)
    p.rom().write("hello.rp6502")

A source runs once, top to bottom. Each statement is a call of the Program
method with its name, and most add an Item to a segment. Names get their
values afterwards, in build(), which lays the items out until nothing moves.
Python can ask for such a value while the source runs. It gets a guess, and
if that was wrong the source runs again, with the values that the names had
at the end of this run: see Program._settle()."""

# Keep this file working on Python 3.9 for macOS.
#
# Python that is imported writes opcodes with the function asm() below, which
# adds to the program that is being assembled:
#
#     from rp6asm import asm

import argparse
import ast
import bisect
import builtins
import collections
import contextlib
import difflib
import functools
import gc
import importlib.util
import inspect
import itertools
import keyword
import linecache
import operator
import os
import re
import sys
import unicodedata
import warnings
from collections.abc import Iterator

from rp6502 import ROM, Symbols

DEFAULT_ADDRESS = 0x0200
MAX_ERRORS = 20
MAX_DEPTH = 60  # of macros and files in each other; Python itself stops at 1000 calls
MAX_RUNS = 5  # of the source, until every guess in it was right
MAX_QUESTIONS = 100_000  # of Python in one run, about values that it cannot know yet
MAX_ANSWERS = 20  # of one statement, that Program._foresee() looks at
MAX_ITEMS = 300_000  # in one program; all of a large BASIC is 70,000


# ---- Errors


class AsmError(Exception):
    """A mistake in a source. pos is an offset into the text of the statement
    at where, None for its first word, or what holds the wrong value. With no
    where it is the statement that runs."""

    def __init__(self, text, pos=None, where=None):
        super().__init__(text)
        self.text = text
        self.pos = pos
        self.where = where


class Broken(Exception):
    """A value that is missing because of a mistake reported elsewhere."""


# kind is error or warning, and notes are the places that led there.
# top is the place in the main source that led there.
Message = collections.namedtuple("Message", "file line column text notes kind top")


def report(messages):
    """The lines that show the Messages."""
    lines = []
    for m in messages:
        lines.append(f"{m.file}:{m.line}:{m.column}: {m.kind}: {m.text}")
        lines += ["%s:%d:%d: note: used here" % note for note in m.notes]
    return lines


class Endless(BaseException):
    """Ends a source that would never end, past what catches an Exception."""


class BuildError(Exception):
    """Every mistake found. Its text has the warnings too."""

    def __init__(self, messages):
        self.errors = [m for m in messages if m.kind == "error"]
        more = self.errors[MAX_ERRORS:]
        lines = report(messages[: messages.index(more[0])] if more else messages)
        if more:
            lines.append(f"and {len(more)} more errors")
        super().__init__("\n".join(lines))


def near(word, words):
    """The end of a message: the known word that this one may be."""
    words = [w for w in words if w != word]
    same = [w for w in words if w.lower() == word.lower()]
    swapped = [w for w in words if sorted(w) == sorted(word)]
    alike = [w for w in words if abs(len(w) - len(word)) <= 2]
    close = same or swapped or difflib.get_close_matches(word, alike, 1, 0.6)
    return f"; did you mean {close[0]}?" if close else ""


def trouble(e):
    """The text for an exception from an expression."""
    text = str(e) or type(e).__name__
    if isinstance(e, TypeError) and "'float'" in text:
        return "a whole number is needed here; divide with //, or use int()"
    if isinstance(e, TypeError) and "'Cycles'" in text:
        return "write .max or .min after cycles(...)"
    return f"cannot work this out: {text}"


def both(value):
    """A number as people read it and as assembly writes it."""
    if abs(value) >> 64:
        return f"a number of {value.bit_length()} bits"
    return f"{value} (${value:X})" if value > 9 else str(value)


# ---- Instructions
#
# An instruction has forms, named by how its operand is written; n is an
# address. Each form has a zero page opcode, an absolute one after a slash,
# or both. The rows named cycles are for the instructions below them. A +
# is one cycle more if the index leads into another page.

class Cycles(collections.namedtuple("Cycles", "min max")):
    __slots__ = ()

    def __str__(self):
        """As the datasheet has it: a + is for more, if it comes to that."""
        return f"{self.min}+" if self.max > self.min else str(self.min)


OPCODES = {}
CYCLES = {}  # by opcode, the least and the most it takes, but for decimal mode


def _opcodes():
    forms = "a # n n,x n,y (n,x) (n),y (n)".split()
    table = """
        cycles .  2  3/4   4/4+  4/4+  6    5+ 5
        adc    .  69 65/6D 75/7D /79   61   71 72
        and    .  29 25/2D 35/3D /39   21   31 32
        cmp    .  C9 C5/CD D5/DD /D9   C1   D1 D2
        eor    .  49 45/4D 55/5D /59   41   51 52
        lda    .  A9 A5/AD B5/BD /B9   A1   B1 B2
        ora    .  09 05/0D 15/1D /19   01   11 12
        sbc    .  E9 E5/ED F5/FD /F9   E1   F1 F2
        bit    .  89 24/2C 34/3C .     .    .  .
        cpx    .  E0 E4/EC .     .     .    .  .
        cpy    .  C0 C4/CC .     .     .    .  .
        ldx    .  A2 A6/AE .     B6/BE .    .  .
        ldy    .  A0 A4/AC B4/BC .     .    .  .
        cycles .  .  3/4   4/5   4/5   6    6  5
        sta    .  .  85/8D 95/9D /99   81   91 92
        stx    .  .  86/8E .     96    .    .  .
        sty    .  .  84/8C 94    .     .    .  .
        stz    .  .  64/9C 74/9E .     .    .  .
        cycles 2  .  5/6   6/6+  .     .    .  .
        asl    0A .  06/0E 16/1E .     .    .  .
        lsr    4A .  46/4E 56/5E .     .    .  .
        rol    2A .  26/2E 36/3E .     .    .  .
        ror    6A .  66/6E 76/7E .     .    .  .
        cycles 2  .  5/6   6/7   .     .    .  .
        inc    1A .  E6/EE F6/FE .     .    .  .
        dec    3A .  C6/CE D6/DE .     .    .  .
        tsb    .  .  04/0C .     .     .    .  .
        trb    .  .  14/1C .     .     .    .  .
        cycles .  .  /3    .     .     /6   .  /6
        jmp    .  .  /4C   .     .     /7C  .  /6C
        cycles .  .  /6    .     .     .    .  .
        jsr    .  .  /20   .     .     .    .  ."""
    for row in table.strip().splitlines():
        op, *cells = row.split()
        if op == "cycles":
            cycles = cells
            continue
        entry = OPCODES[op] = {}
        for form, cell, times in zip(forms, cells, cycles):
            if cell != ".":
                codes = [int(code, 16) if code else None for code in cell.split("/")]
                entry[form] = (*codes, None)[:2]
                for code, time in zip(codes, times.split("/")):
                    if code is not None:
                        CYCLES[code] = Cycles(int(time[0]), int(time[0]) + len(time) - 1)
        if "a" in entry:  # "asl" alone is "asl a"
            entry[""] = entry["a"]
    alone = """
        2 clc 18 cld D8 cli 58 clv B8 sec 38 sed F8 sei 78 nop EA
        2 dex CA dey 88 inx E8 iny C8 tax AA tay A8 tsx BA txa 8A txs 9A tya 98
        3 pha 48 php 08 phx DA phy 5A stp DB wai CB
        4 pla 68 plp 28 plx FA ply 7A
        6 rti 40 rts 60
        7 brk 00"""
    for row in alone.strip().splitlines():
        time, *words = row.split()
        for op, code in zip(words[::2], words[1::2]):
            OPCODES[op] = {"": (int(code, 16), None)}
            CYCLES[int(code, 16)] = Cycles(int(time), int(time))
    OPCODES["brk"]["#"] = (0x00, None)  # a byte for the interrupt handler to read
    for bit in range(8):
        OPCODES[f"rmb{bit}"] = {"n": (0x07 + 16 * bit, None)}
        OPCODES[f"smb{bit}"] = {"n": (0x87 + 16 * bit, None)}
        OPCODES[f"bbr{bit}"] = {"n,n": (0x0F + 16 * bit, None)}
        OPCODES[f"bbs{bit}"] = {"n,n": (0x8F + 16 * bit, None)}
        for code in (0x07, 0x87):
            CYCLES[code + 16 * bit] = Cycles(5, 5)
            CYCLES[code + 8 + 16 * bit] = Cycles(5, 7)
    for op, code in BRANCHES.items():
        OPCODES[op] = {"n": (code, None)}
        CYCLES[code] = Cycles(3 if op == "bra" else 2, 4)
        if op != "bra":
            OPCODES["j" + op[1:]] = {"n": (code, None)}


BRANCHES = {
    "bcc": 0x90, "bcs": 0xB0, "beq": 0xF0, "bmi": 0x30, "bne": 0xD0,
    "bpl": 0x10, "bra": 0x80, "bvc": 0x50, "bvs": 0x70,
}  # fmt: skip
_opcodes()
JUMPS = {"j" + op[1:] for op in BRANCHES if op != "bra"}

# How a message shows a form.
SHOWN = {
    "a": "a", "#": "#value", "n": "address", "n,x": "address,x",
    "n,y": "address,y", "(n,x)": "(address,x)", "(n),y": "(address),y",
    "(n)": "(address)", "n,n": "address, label",
}  # fmt: skip

# What to write instead of a word that other assemblers have.
ELSEWHERE = {
    "org": "* = $0200", "equ": "name = value", "set": "name = value",
    "define": "name = value", "db": ".byte", "dfb": ".byte", "dcb": ".byte",
    "asc": ".byte", "ascii": ".byte", "text": ".byte", "string": ".byte",
    "asciiz": '.byte "text", 0', "dw": ".word", "dcw": ".word", "addr": ".word",
    "ds": ".res", "dsb": ".res", "fill": ".res", "blt": "bcc", "bge": "bcs",
    "ina": "inc a", "dea": "dec a", "endif": ".end", "endmacro": ".end",
    "endmac": ".end", "endscope": ".end", "endproc": ".end", "endrepeat": ".end",
    "endrep": ".end", "endfor": ".end", "endstruct": ".end", "endenum": ".end",
    "end": ".end", "elseif": ".elif", "elsif": ".elif", "mac": ".macro",
    "ifdef": ".if", "ifndef": ".if not", "enum": "name = value",
    "lobytes": ".byte [<v for v in (first, second)]",
    "hibytes": ".byte [>v for v in (first, second)]",
    "rept": ".for i in range(count)", "error": 'error("message")',
    "warning": 'warning("message")',
    "proc": ".scope", "repeat": ".for i in range(count)", "dc": ".byte or .word",
    "fcb": ".byte", "fdb": ".word", "align": ".res -* % 256 to go on at a multiple of 256",
}  # fmt: skip

# Words of other assemblers that nothing replaces, and why.
NEEDLESS = {
    word: why
    for words, why in (
        ("export import exportzp importzp global globalzp autoimport",
         "every name in the program can be used everywhere"),
        ("local", "a label in a .macro is private to each use"),
        ("setcpu cpu p02 pc02 psc02", "the processor is always the 65C02"),
        ("code data rodata bss zeropage", "* = address says where the next bytes go"),
        ("incbin", 'bytes from a file are not supported yet, but a def can return open("file", "rb").read()'),
        ("macpack", "jeq and its like are always there"),
        ("exitmacro exitmac", "put the rest of the macro in an .if"),
    )
    for word in words.split()
}  # fmt: skip


def advice(word):
    """The end of a message about a word of another assembler, given without
    its dot: what to write instead, if that is known."""
    if word in NEEDLESS:
        return f"; {NEEDLESS[word]}"
    if word in ELSEWHERE:
        return f"; write {ELSEWHERE[word]}"
    if is_later("." + word):
        return f"; write .{word}"
    return ""


# ---- Expressions
#
# An expression is Python's, with a few spellings of its own. It is cut into
# tokens, those are written as Python, and Python compiles a function of the
# program names in it. A name in that function starts with a Greek letter
# for what it is. Program names are ASCII, so nothing can clash.

NAME, LOCAL, ANONYMOUS, HERE, CALLED, PASSED, UNSAFE = "λαβγδεζ"
DOT = "ο"  # for the dot in a name such as sound.play


# What other assemblers call the prefixes, and other parts of an expression.
PREFIX_FOR = {
    "lo": "<", "low": "<", "lobyte": "<", "hi": ">", "high": ">", "hibyte": ">",
    "bank": "^", "bankbyte": "^",
}  # fmt: skip
OPERATOR_FOR = {
    **PREFIX_FOR, "and": "and", "or": "or", "not": "not", "mod": "%", "bitand": "&",
    "bitor": "|", "bitxor": "^", "bitnot": "~", "shl": "<<", "shr": ">>",
    "min": "min", "max": "max", "strlen": "len",
}  # fmt: skip


def prefix(function):
    """A < > or ^, which says what is wrong with a value that is no number."""

    @functools.wraps(function)
    def call(value):
        try:
            return function(value)
        except TypeError:
            number(value, None)
            raise

    return call


@prefix
def _low(value):
    return value & 0xFF


@prefix
def _high(value):
    return value >> 8 & 0xFF


@prefix
def _bank(value):
    return value >> 16 & 0xFF


PREFIXES = {"<": _low, ">": _high, "^": _bank}


class Formula:
    """An expression with program names in it. refs has a (kind, name, pos)
    for each. With no function it is the first name plus a number, which is
    most operands."""

    __slots__ = ("refs", "function", "plus", "pos")

    def __init__(self, refs, function, plus, pos):
        self.refs = refs
        self.function = function
        self.plus = plus
        self.pos = pos


class Token:
    __slots__ = ("kind", "text", "pos", "depth", "python")

    def __init__(self, kind, text, pos, depth, python=None):
        self.kind = kind  # number, text, name, local, anonymous, here, word, prefix or op
        self.text = text
        self.pos = pos
        self.depth = depth  # how many brackets it is in; for a bracket, those around the pair
        self.python = python or text


TOKEN = re.compile(
    r"""\s*(?:
      (?P<text>[rRbBfFuU]{0,2}"(?:\\.|[^"\\\n])*"|[rRbBfFuU]{1,2}'(?:\\.|[^'\\\n])*')
    | (?P<char>'(?:\\.[^'\n]*|[^'\\\n]+)')
    | (?P<hex>\$\w*)
    | (?P<number>0[xXbBoO]\w+|\d[\d_]*(?:\.\d+)?(?:[eE][-+]?\d+)?)
    | (?P<name>[A-Za-z_]\w*)
    | (?P<local>@[A-Za-z_]\w*)
    | (?P<anonymous>:(?:\++|-+)(?!\s*[\w$%("'@\[]))
    | (?P<op>&&|\|\||\*\*|//|<<|>>|<=|>=|==|!=|[-+*/%&|^~<>()\[\]{},.:=\#])
    | (?P<end>$)
    )""",
    re.VERBOSE | re.ASCII,
)
BINARY = re.compile(r"%(\w*)", re.ASCII)
# What can begin a value: after a "*" it means that the "*" unpacks a list.
VALUE_NEXT = re.compile(r"""\s*(?!(?:if|else|and|or|in|is|not|for)\b)[\w$("'@\[]""", re.ASCII)
SPACE = re.compile(r"\s*", re.ASCII)
CLOSERS = {")": "(", "]": "[", "}": "{"}
FOREIGN = re.compile(r"\.([A-Za-z]\w*)|((?:::\w+)+)", re.ASCII)  # .lobyte and ::name
BEGINS_VALUE = {"not", "lambda", "None", "True", "False", "await", "yield"}  # words of Python
PLAIN = {'“': '"', '”': '"', "‘": "'", "’": "'"}


@contextlib.contextmanager
def quiet():
    """Around what Python reads, for which it can print warnings of its own."""
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        yield


def tokenize(text, pos=0):
    """The tokens of an operand or of a dot word's arguments, from pos on."""
    out = []
    after_value = False
    opened = []
    while True:
        m = TOKEN.match(text, pos)
        if not m:
            raise unreadable(text, pos)
        kind = m.lastgroup
        word = m[kind]
        start = m.start(kind)
        pos = m.end()
        if kind == "end":
            break
        python = None
        is_value = kind != "op"
        depth = len(opened)
        if kind == "op":
            if not after_value and word in ("<<", ">>"):
                word = word[0]  # two prefixes
                pos -= 1
            if not after_value and word == "%":
                kind, is_value = "number", True
                word = "%" + BINARY.match(text, start)[1]
                pos = start + len(word)
                if not re.fullmatch("%[01_]*[01]", word):
                    raise AsmError(f"{word}: a number after % has only the digits 0 and 1", start)
                python = "0b" + word[1:].lstrip("_")
            elif not after_value and word == "*" and not VALUE_NEXT.match(text, pos):
                kind, python, is_value = "here", HERE, True
            elif not after_value and word in PREFIXES:
                kind, python = "prefix", "+"
            elif word == "#":
                text = "# goes only before an instruction's whole operand"
                raise AsmError(text + ("; a comment starts with ;" if after_value else ""), start)
            elif word in ("&&", "||"):
                raise AsmError(f"write {'and' if word == '&&' else 'or'} for {word}", start)
            elif word == "<" and text[pos : pos + 1] == ">":
                raise AsmError("write != for <>", start)
            elif word in ".:" and FOREIGN.match(text, start):
                other = FOREIGN.match(text, start)
                if other[2] and not (opened and opened[-1][0] == "["):  # there it is a slice
                    before = out[-1].text if after_value else ""
                    name = (before + other[2].replace("::", ".")).lstrip(".")
                    raise AsmError(f"write {name} for {before}{other[2]}", start - len(before))
                if other[1] and (not after_value or text[start - 1].isspace()):
                    plain = OPERATOR_FOR.get(other[1].lower())
                    raise AsmError(
                        f"write {plain} for {other[0]}" if plain else f"there is no {other[0]} in an expression", start)
            elif word in "([{":
                opened.append((word, start))
            elif word in CLOSERS:
                if not opened:
                    raise AsmError(f"this {word} has no {CLOSERS[word]} before it", start)
                if opened[-1][0] != CLOSERS[word]:
                    raise AsmError(f"this {opened[-1][0]} is closed by a {word}", opened[-1][1])
                opened.pop()
                depth -= 1
                is_value = True
        elif kind == "hex":
            if not re.fullmatch(r"\$[0-9A-Fa-f_]*[0-9A-Fa-f]", word):
                raise AsmError(f"{word}: a number after $ has the digits 0-9 and A-F", start)
            kind, python = "number", "0x" + word[1:].lstrip("_")
        elif kind == "number":
            try:
                # Python itself refuses 007.
                python = repr(int(word, 10 if word.isdigit() else 0))
            except ValueError:
                try:
                    float(word)
                except ValueError:
                    raise AsmError(f"{word} is not a number", start) from None
        elif kind == "char":
            with quiet():
                try:
                    value = ast.literal_eval(word)
                except SyntaxError:
                    value = word
            if len(value) != 1:
                if word[1] == "\\":
                    raise AsmError(f"{word} is not a character; a backslash is '\\\\'", start)
                raise AsmError(f'single quotes hold one character; for text write "{word[1:-1]}"', start)
            if not word.isascii():
                text = f'its number in the usual code page write "{value}".encode("cp437")[0]'
                raise AsmError(not_ascii(value) + text, start)
            kind, python = "number", str(ord(value))
        elif kind == "local":
            python = LOCAL + word[1:]
        elif kind == "anonymous":
            python = ANONYMOUS + ("p" if word[1] == "+" else "m") + str(len(word) - 1)
        elif kind == "name" and keyword.iskeyword(word):
            if not after_value and word not in BEGINS_VALUE and not (out and out[-1].text == "not"):
                raise AsmError(cannot_name(word), start)
            kind = "word"
            is_value = word in ("None", "True", "False")
        if after_value and is_value and word not in CLOSERS:
            if not (kind == "text" and out[-1].kind == "text"):
                raise AsmError(
                    f"did not expect {word} after {out[-1].text}; "
                    "an operator or a comma is missing", start)
        out.append(Token(kind, word, start, depth, python))
        after_value = is_value
    if opened:
        raise AsmError(f"this {opened[-1][0]} is never closed", opened[-1][1])
    return out


UNCLOSED = 'this text has no closing "'


def unreadable(text, pos):
    """The error for text that starts no token."""
    pos = SPACE.match(text, pos).end()
    char = text[pos]
    if char == '"':
        if text[:pos].endswith('""'):
            return AsmError('a """text""" goes only in Python; here a text ends on its line', pos - 2)
        return AsmError(UNCLOSED, pos)
    if text.startswith("'\\'", pos):
        return AsmError(r"a backslash is '\\'", pos)
    if char == "'":
        return AsmError("a character is written between two quotes, as 'A', and a text as \"ABC\"", pos)
    if char == "@":
        return AsmError("a name is missing after @", pos)
    if char == "!":
        return AsmError("write not for !", pos)
    if char in PLAIN:
        return AsmError(f"{char} is a typographic quote; write a plain {PLAIN[char]}", pos)
    return AsmError(invisible(char) or f"did not expect {char} here", pos)


def invisible(char):
    """The message for a character that cannot be seen, or None."""
    if char.isprintable():
        return None
    name = f"{unicodedata.name(char, 'a control character').lower()} (U+{ord(char):04X})"
    if char.isspace():
        return f"this is no plain space but a {name}; type a space"
    return f"there is a character here that cannot be seen, {name}; delete it"


def not_ascii(char):
    """The start of a message, which goes on with what to write."""
    return f"{char} is not an ASCII character; for "


def split(tokens, end):
    """The tokens between commas that no bracket holds, each part with the
    position to blame if it is empty."""
    parts = [[]]
    ends = []
    for t in tokens:
        if t.text == "," and t.depth == tokens[0].depth:
            parts.append([])
            ends.append(t.pos)
        else:
            parts[-1].append(t)
    return list(zip(parts, ends + [end]))


def expression(tokens, end=0):
    """A Known or a Formula for these tokens. end is the position to blame
    when there are none."""
    if not tokens:
        raise AsmError("a value is missing here", end)
    first = tokens[0]
    # These need no Python, and are four of five operands.
    if len(tokens) == 1 and first.kind == "number":
        return Known(ast.literal_eval(first.python), first.pos)
    if len(tokens) == 1 and first.kind == "name":
        return Formula(((NAME, first.text, first.pos),), None, 0, first.pos)
    if len(tokens) == 2 and first.kind == "prefix" and tokens[1].kind == "name":
        return Formula(((NAME, tokens[1].text, tokens[1].pos),), PREFIXES[first.text], 0, first.pos)
    if first.kind == "name" and all(
        t.text == "." if i % 2 else t.kind == "name" for i, t in enumerate(tokens)
    ) and len(tokens) % 2:
        name = "".join(t.text for t in tokens)
        return Formula(((NAME, name, first.pos),), None, 0, first.pos)
    if (
        len(tokens) == 3
        and first.kind == "name"
        and tokens[1].text in ("+", "-")
        and tokens[2].kind == "number"
    ):
        plus = ast.literal_eval(tokens[2].python)
        plus = -plus if tokens[1].text == "-" else plus
        return Formula(((NAME, first.text, first.pos),), None, plus, first.pos)
    return _compiled(tokens)


def _compiled(tokens):
    """An expression that Python compiles."""
    # Python's columns count the bytes of UTF-8.
    offsets = []
    size = 0
    for t in tokens:
        offsets.append(size)
        size += len(t.python.encode()) + 1
    source = " ".join(t.python for t in tokens)
    prefixes = {o: t.text for o, t in zip(offsets, tokens) if t.kind == "prefix"}

    def token_at(offset):
        return tokens[max(0, bisect.bisect_right(offsets, offset) - 1)]

    refs = {}

    class Names(ast.NodeTransformer):
        """Finds the program's names. Those that a comprehension or a lambda
        makes are Python's own, inside it."""

        own = frozenset()
        kind = NAME

        def visit_Name(self, node, kind=None):
            if node.id not in self.own:
                if node.id[0] not in (LOCAL, ANONYMOUS, HERE):
                    node.id = (self.kind if self.kind == UNSAFE else kind or NAME) + node.id
                name = node.id[1:].replace(DOT, ".")
                refs.setdefault(node.id, (node.id[0], name, token_at(node.col_offset).pos))
            return node

        def visit_Attribute(self, node):
            name = dotted(node)
            if name and name.split(".")[0] not in self.own and name[0].isascii():
                node = ast.copy_location(ast.Name(name.replace(".", DOT), ast.Load()), node)
                return self.visit_Name(node)
            return self.generic_visit(node)

        def visit_Compare(self, node):
            self.generic_visit(node)
            test = COMPARED.get(type(node.ops[0])) if len(node.ops) == 1 else None
            if not test:
                return node
            call = ast.Call(ast.Name(test.__name__, ast.Load()), [node.left, *node.comparators], [])
            negated = isinstance(node.ops[0], (ast.NotEq, ast.NotIn))
            return ast.UnaryOp(ast.Not(), call) if negated else call

        def visit_Call(self, node):
            called = isinstance(node.func, ast.Name)
            if called and node.func.id == "unsafe" and len(node.args) == 1:
                self.kind = UNSAFE
                inside = self.visit(node.args[0])
                self.kind = NAME
                return inside
            node.func = self.visit_Name(node.func, CALLED) if called else self.visit(node.func)
            node.args = [self.passed(a) for a in node.args]
            for k in node.keywords:
                k.value = self.passed(k.value)
            return node

        def passed(self, node):
            return self.visit_Name(node, PASSED) if isinstance(node, ast.Name) else self.visit(node)

        def visit_UnaryOp(self, node):
            self.generic_visit(node)
            prefix = prefixes.get(node.col_offset) if isinstance(node.op, ast.UAdd) else None
            if not prefix:
                return node
            return ast.Call(ast.Name(PREFIXES[prefix].__name__, ast.Load()), [node.operand], [])

        def visit_ListComp(self, node):
            # Python works out the first list outside the comprehension.
            first = node.generators[0]
            outside = self.visit(first.iter)
            first.iter = ast.Constant(None)
            outer = self.own
            self.own = outer.union(*(stored(g.target) for g in node.generators))
            self.generic_visit(node)
            self.own = outer
            first.iter = outside
            return node

        visit_SetComp = visit_DictComp = visit_GeneratorExp = visit_ListComp

        def visit_Lambda(self, node):
            args = node.args
            args.defaults = [self.visit(d) for d in args.defaults]
            args.kw_defaults = [d and self.visit(d) for d in args.kw_defaults]
            outer = self.own
            self.own = outer | {n.arg for n in ast.walk(args) if isinstance(n, ast.arg)}
            node.body = self.visit(node.body)
            self.own = outer
            return node

        def visit_Await(self, node):
            t = token_at(node.col_offset)
            raise AsmError(f"{t.text} cannot be used in an expression", t.pos)

        visit_Yield = visit_YieldFrom = visit_Await

    with quiet():
        try:
            body = Names().visit(ast.parse(source, "<expression>", "eval").body)
            params = [ast.arg(name, None) for name in refs]
            tree = ast.Expression(ast.Lambda(ast.arguments([], params, None, [], [], None, []), body))
            ast.copy_location(tree.body, body)
            function = eval(compile(ast.fix_missing_locations(tree), "<expression>", "eval"), dict(GLOBALS))
        except SyntaxError as e:
            last = tokens[-1]
            if last.kind in ("op", "prefix", "word") and last.text not in CLOSERS:
                raise AsmError(f"a value is missing after {last.text}", last.pos) from None
            t = token_at((e.offset or 1) - 1)
            hint = "; in a text a backslash is written \\\\" if t.kind == "text" and "\\" in t.text else ""
            hint = "; to compare, write ==" if t.text == "=" else hint
            raise AsmError(f"cannot read this expression at {t.text}{hint}", t.pos) from None
        except (RecursionError, MemoryError):
            raise AsmError("this expression is too long for Python", tokens[0].pos) from None
    pos = tokens[0].pos
    if not refs:
        try:
            value = function()
        except AsmError as e:
            raise AsmError(e.text, pos) from None
        except Exception as e:
            raise AsmError(trouble(e), pos) from None
        if isinstance(value, (int, float, str, bytes)):
            return Known(value, pos)
    return Formula(tuple(refs.values()), function, 0, pos)


def dotted(node):
    """The text of a tree that is only names with dots between, or None."""
    if isinstance(node, ast.Name):
        return node.id
    if isinstance(node, ast.Attribute):
        before = dotted(node.value)
        return before and f"{before}.{node.attr}"


def stored(tree):
    """The names that a part of an expression gives a value."""
    return {n.id for n in ast.walk(tree) if isinstance(n, ast.Name)}


def read_value(text):
    """The Known or Formula for a text that is one expression."""
    return expression(tokenize(text), len(text))


def listed(value):
    """The value, but a list for an iterator: Python's map, zip and the like
    are empty after the first time. A few characters can ask for more than
    the computer's memory holds, so there is a limit."""
    if isinstance(value, Iterator):
        value = list(itertools.islice(value, MAX_ITEMS + 1))
    if isinstance(value, (list, tuple, range)) and len(value) > MAX_ITEMS:
        raise AsmError(f"this gives more than {MAX_ITEMS} values, or has no end")
    return value


def kept(value):
    """The value as something that can be read again and again."""
    value = listed(value)
    if isinstance(value, (list, tuple)):
        inside = [kept(v) for v in value]
        if any(new is not old for new, old in zip(inside, value)):
            return rebuilt(value, inside)
    return value


def rebuilt(value, items):
    """A list, tuple or set like this one, with these items."""
    return value._make(items) if hasattr(value, "_make") else type(value)(items)


def frozen(value):
    """The value as it is now: Python can go on to change a list."""
    value = listed(value)
    if isinstance(value, (list, tuple, set)):
        return rebuilt(value, map(frozen, value))
    if isinstance(value, dict):
        return {k: frozen(v) for k, v in value.items()}
    return value


def _equal(a, b):
    """a == b, but a text is never the same as a number, so asking that is a
    mistake."""
    if isinstance(a, str) and isinstance(b, int) or isinstance(a, int) and isinstance(b, str):
        a, b = (b, a) if isinstance(a, str) else (a, b)
        raise AsmError(f'this compares the number {a} with the text "{b}"')
    return a == b


def _among(a, group):
    """a in group"""
    if isinstance(group, (list, tuple, set)):
        return any([_equal(a, b) for b in group])
    return a in group


# Everything that has a value has it in .value. .settled is whether it is the
# same wherever the program's items lie. .symbols are those that it needs.
# .answer is the value as Python sees it while the source runs, if it is
# known then.

UNKNOWN = object()


class Symbol:
    __slots__ = ()
    symbols = ()
    settled = False
    answer = UNKNOWN


class Known(Symbol):
    """A value that does not depend on the program."""

    __slots__ = ("value", "pos")
    settled = True

    def __init__(self, value, pos=0):
        self.value = value
        self.pos = pos

    @property
    def answer(self):
        return self.value


# Python's functions that an expression can use.
FUNCTIONS = {
    f.__name__: Known(f)
    for f in (
        abs, all, any, bin, bool, bytes, chr, dict, divmod, enumerate, filter,
        float, hex, int, isinstance, len, list, map, max, min, oct, ord, pow,
        range, repr, reversed, round, set, sorted, str, sum, tuple, zip,
    )
}  # fmt: skip

COMPARED = {ast.Eq: _equal, ast.NotEq: _equal, ast.In: _among, ast.NotIn: _among}
GLOBALS = {"__builtins__": {}, **{f.__name__: f for f in (*PREFIXES.values(), _equal, _among)}}


class Later(Symbol):
    """A value that is not known while the source runs. Python can calculate
    with it, which gives another Later. Where Python must know, as in an if,
    it gets a guess: Program._settle() has the rest."""

    __slots__ = ("program",)

    def __bool__(self):
        return self.program._decide(self, bool, False)

    def __index__(self):
        return self.program._decide(self, operator.index, 0)

    def __int__(self):
        return self.program._decide(self, int, 0)

    def __float__(self):
        return self.program._decide(self, float, 0.0)

    def __round__(self, digits=None):
        return Result(round, self, digits)

    def __divmod__(self, other):
        return self // other, self % other

    def __rdivmod__(self, other):
        return other // self, other % self

    def __len__(self):
        return self.program._decide(self, len, 0)

    def __iter__(self):
        return iter(self.program._decide(self, lambda value: listed(iter(value)), []))

    def __format__(self, spec):
        return self.program._decide(self, lambda value: format(value, spec), "0")

    def __str__(self):
        return format(self, "")

    def __hash__(self):
        raise AsmError("a value that is not known yet cannot be in a set or the key of a dict")

    def __call__(self, *args, **kwargs):
        raise AsmError("this is not a function")

    def __getitem__(self, key):
        return Result(operator.getitem, self, key)


def _operators():
    def forward(function):
        return lambda a, b: Result(function, a, b)

    def backward(function):
        return lambda a, b: Result(function, b, a)

    for name in "add sub mul floordiv truediv mod pow and_ or_ xor lshift rshift".split():
        function = getattr(operator, name)
        setattr(Later, f"__{name.rstrip('_')}__", forward(function))
        setattr(Later, f"__r{name.rstrip('_')}__", backward(function))
    for name in "lt le gt ge".split():
        setattr(Later, f"__{name}__", forward(getattr(operator, name)))
    Later.__eq__ = forward(_equal)
    Later.__ne__ = forward(lambda a, b: not _equal(a, b))
    for name in "neg pos invert abs".split():
        setattr(Later, f"__{name}__", lambda a, f=getattr(operator, name): Result(f, a))


_operators()


def laters(value):
    """Every Later in a value from Python."""
    if isinstance(value, Later):
        return [value]
    if isinstance(value, dict):
        value = value.values()
    if isinstance(value, (list, tuple, set, type({}.values()))):
        return [later for v in value for later in laters(v)]
    return []


def solid(value):
    """A value from Python with every Later in it replaced by its value."""
    if isinstance(value, Later):
        return value.value
    if isinstance(value, (list, tuple, set)):
        return rebuilt(value, map(solid, value))
    if isinstance(value, dict):
        return {k: solid(v) for k, v in value.items()}
    return value


class Result(Later):
    """What Python calculated with a Later."""

    __slots__ = ("function", "args", "symbols", "watched", "known", "stand")
    pos = None

    def __init__(self, function, *args):
        self.function = function
        self.args = args
        self.symbols = laters(args)
        self.program = self.symbols[0].program
        self.watched = False
        self.stand = None  # the Program._stand for which the value is known

    @property
    def settled(self):
        return all(s.settled for s in self.symbols)

    @property
    def value(self):
        # Kept, since each turn of a loop can calculate with that of the last.
        stand = self.program._stand
        if stand is None:
            return self.function(*map(solid, self.args))
        if self.stand is not stand:
            self.known = UNKNOWN
            try:
                self.known = self.function(*map(solid, self.args))
            finally:
                self.stand = stand
        if self.known is UNKNOWN:
            raise Broken  # it was a mistake the first time
        return self.known


def as_symbol(value):
    """The Symbol for a value from Python as it is now."""
    value = frozen(value)
    return Result(solid, value) if laters(value) else Known(value)


class Duration(Later):
    """The least or the most cycles between two addresses. They depend on
    the whole program, so they are only known when it is laid out."""

    __slots__ = ("args", "symbols", "most")
    pos = None

    def __init__(self, program, args, most):
        self.program = program
        self.args = args
        self.symbols = laters(args)
        self.most = most

    @property
    def value(self):
        return self.program._time(*map(solid, self.args))[self.most]


class Use(Later):
    """A Formula where it stands in the program: its names mean what they
    mean there. Program._resolve() finds them."""

    __slots__ = (
        "formula", "item", "scope", "range", "anonymous", "where",
        "found", "levels", "symbols", "answer", "watched")  # fmt: skip

    def __init__(self, program, formula, item, scope, where):
        self.program = program
        self.formula = formula
        self.item = item
        self.scope = scope
        self.range = scope.range
        self.anonymous = len(scope.anonymous)  # how many came before
        self.where = where
        self.found = None  # what the refs stand for, in their order
        self.levels = None  # and the Scopes that have them
        self.symbols = ()
        self.answer = UNKNOWN
        self.watched = False

    @property
    def pos(self):
        return self.formula.pos

    @property
    def settled(self):
        return all(s.settled for s in self.symbols)

    @property
    def value(self):
        if self.answer is not UNKNOWN:
            return solid(self.answer) if self.symbols else self.answer
        f = self.formula
        symbols = self.program._before(self) if self.program._running else self.symbols
        try:
            if f.function is None and not f.plus:
                return symbols[0].value
            return self.calculate([s.value for s in symbols])
        except AsmError as e:
            raise self.placed(e)

    def calculate(self, values):
        f = self.formula
        try:
            if f.function is None:
                return values[0] + f.plus if f.plus else values[0]
            value = kept(f.function(*values))
        except Broken:
            raise
        except Exception as e:
            raise self.placed(self.program._python_error(e, self.where)) from None
        return value if self.program._running else solid(value)

    def placed(self, error):
        """The AsmError, which is about this if nothing nearer is known."""
        if error.where is None:
            error.where = self.where
            error.pos = self if error.pos is None else error.pos
        return error

    @property
    def name(self):
        """The name that this is, if it is only one name of the program."""
        f = self.formula
        if f.function is None and not f.plus and f.refs[0][0] in (NAME, PASSED):
            return f.refs[0][1]

    def __getattr__(self, member):
        if member[:2] == "__" or not self.name:
            raise AttributeError(f"a value that is not known yet has no {member}")
        return self.program._seen(f"{self.name}.{member}", self.scope)

    def __call__(self, *args, **kwargs):
        raise AsmError(f"there is no function {self.name} here yet" if self.name else "this is not a function")


class Text(Later):
    """An argument that is no value, such as #5. It can only be put in with
    { }."""

    __slots__ = ("text", "error", "where")
    pos = 0

    def __init__(self, program, text, error, where):
        self.program = program
        self.text = text
        self.error = error
        self.where = where

    @property
    def value(self):
        raise AsmError(*self.error, self.where)


class Member(Symbol):
    """What comes after the dot of a symbol, when that is no scope."""

    __slots__ = ("symbols", "member", "pos")

    def __init__(self, symbol, member, pos):
        self.symbols = (symbol,)
        self.member = member
        self.pos = pos

    @property
    def settled(self):
        return self.symbols[0].settled

    @property
    def answer(self):
        answer = self.symbols[0].answer
        return UNKNOWN if answer is UNKNOWN else self.of(answer)

    @property
    def value(self):
        return self.of(self.symbols[0].value)

    def of(self, value):
        try:
            return getattr(value, self.member)
        except AttributeError as e:
            raise AsmError(str(e), self.pos) from None


class Missing(Symbol):
    """Stands for a value that a mistake, reported already, left out."""

    __slots__ = ()
    pos = 0

    @property
    def value(self):
        raise Broken


MISSING = Missing()


class Here(Symbol):
    """* in an expression: the address of the item that it is in."""

    __slots__ = ("item",)

    def __init__(self, item):
        self.item = item

    @property
    def value(self):
        return self.item.addr


# The functions that follow take, as the last thing to know about a value,
# what to blame if it is wrong: its position in the text, or what holds it.


def number(value, pos, before=""):
    """The value, which must be a whole number. before is what goes before a
    character's number there, None if it has no place there."""
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        raise AsmError(f"{value} is not a whole number; divide with //, or use int()", pos)
    if isinstance(value, str):
        hint = f"; write {before}'{value}' for the character's number" if len(value) == 1 and before is not None else ""
        raise AsmError(f'a number is needed here, not the text "{value}"{hint}', pos)
    if callable(value):
        raise AsmError(f"a number is needed here, not the function {value.__name__}", pos)
    if isinstance(value, Cycles):
        raise AsmError("a number is needed here; write .max or .min after cycles(...)", pos)
    raise AsmError(f"a number is needed here, not a {type(value).__name__}", pos)


def address(value, pos, before=""):
    """The value, which must be an address."""
    value = number(value, pos, before)
    if not 0 <= value <= 0xFFFF:
        raise AsmError(f"{both(value)} is not an address; they go from 0 to $FFFF", pos)
    return value


def fit(value, size, pos):
    """The value as bytes, low byte first."""
    value = number(value, pos)
    bits = 8 * size
    if -(1 << bits - 1) <= value < 1 << bits:
        return (value & (1 << bits) - 1).to_bytes(size, "little")
    room = {1: "one byte", 2: "two bytes", 4: "four bytes"}[size]
    limit = f"up to {(1 << bits) - 1}" if value > 0 else f"down to {-(1 << bits - 1)}"
    text = f"{both(value)} does not fit in {room}, which hold{'s' if size == 1 else ''} {limit}"
    if size == 1 and 0 <= value <= 0xFFFF:
        text += "; < before a value takes its low byte and > its high byte"
    raise AsmError(text, pos)


# ---- Items: what a program is made of


class Item:
    """Something with a place in the program."""

    __slots__ = ("addr", "size", "where")

    def __init__(self):
        self.addr = None  # until it is laid out
        self.size = 0
        self.where = None

    @property
    def loose(self):
        """Whether the size can change with the addresses."""
        return False

    def measure(self, growing):
        """The size with the addresses of the moment. When growing, an
        instruction may no longer shrink, so that the layout ends."""
        return self.size

    def encode(self):
        """The bytes, or b"" for an item that has none."""
        return b""


class Label(Symbol, Item):
    """A name for an address: where it stands, or offset bytes on."""

    __slots__ = ("name", "offset")

    def __init__(self, name, offset=0):
        super().__init__()
        self.name = name
        self.offset = offset

    @property
    def value(self):
        return self.addr + self.offset


class Constant(Symbol, Item):
    """name = value. Program._order() says when each is worked out, so that
    one constant never has to ask another to do it."""

    __slots__ = ("name", "source", "settled", "answer", "result")

    def __init__(self, name, source=MISSING):
        super().__init__()
        self.name = name
        self.source = source  # stays MISSING when its line has a mistake
        self.settled = False
        self.answer = UNKNOWN
        self.result = MISSING

    @property
    def symbols(self):
        return self.source.symbols

    @property
    def value(self):
        return self.result.value

    def look(self):
        """Takes the value that is known while the source runs."""
        self.answer = self.source.answer
        if self.answer is not UNKNOWN and self.source.settled:
            self.settled = True
            self.result = Known(self.answer)

    def work_out(self):
        self.settled = self.source.settled
        try:
            self.result = Known(self.source.value)
        except Exception:
            self.result = MISSING  # encode() reports it

    def encode(self):
        self.source.value
        return b""


class Origin(Item):
    """"* = address"."""

    __slots__ = ("target", "to")

    def __init__(self):
        super().__init__()
        self.to = None

    def leads_to(self, addr):
        """Where the next item goes."""
        try:
            return number(self.target.value, self.target)
        except Exception:
            return addr  # encode() reports it

    def encode(self):
        address(self.target.value, self.target, None)
        return b""


class Instruction(Item):
    """What Program.instructions() gives. addr, size, op, mode, cycles and
    encode() say what it is; segment, where.file and where.line whose."""

    __slots__ = ("op", "segment")

    def leaves_page(self, target, size):
        """Whether a branch of this size, here, leads to another page."""
        return self.addr + size >> 8 != target >> 8


class Op(Instruction):
    """An instruction that is no branch. short and long are its zero page
    and absolute opcodes, None where it has none."""

    __slots__ = ("form", "short", "long", "operand")

    def __init__(self, op, form, force):
        super().__init__()
        self.op = op
        self.form = form
        self.short, self.long = OPCODES[op][form]
        self.operand = None
        if force == "z":
            self.long = None
        elif force == "a":
            self.short = None
        if form in ("", "a"):
            self.size = 1
        else:
            self.size = 2 if self.long is None else 3

    @property
    def loose(self):
        return self.short is not None and self.long is not None and not self.operand.settled

    def measure(self, growing):
        if self.short is None or self.long is None or growing and self.size == 3:
            return self.size
        return 2 if 0 <= self.operand.value < 0x100 else 3

    @property
    def mode(self):
        return self.form.replace("n", "zp" if self.size == 2 else "abs")

    @property
    def cycles(self):
        cycles = CYCLES[self.long if self.size == 3 else self.short]
        if self.size == 3 and cycles.max > cycles.min and not number(self.operand.value, self.operand) & 0xFF:
            return Cycles(cycles.min, cycles.min)  # no index leads out of this page
        return cycles

    def encode(self):
        if self.size == 1:
            return bytes([self.short])
        value, pos = self.operand.value, self.operand
        if self.form == "#":
            return bytes([self.short]) + fit(value, 1, pos)
        value = address(value, pos, "#" if "#" in OPCODES[self.op] else None)
        if self.size == 3:
            return bytes([self.long]) + value.to_bytes(2, "little")
        if value > 0xFF:
            raise AsmError(
                f"${value:04X} is not in zero page, $00 to $FF, "
                f"and {self.op} {SHOWN[self.form]} reaches only there"
                if OPCODES[self.op][self.form][1] is None
                else f"${value:04X} is not in zero page, $00 to $FF; leave out the z:",
                pos,
            )
        return bytes([self.short, value])


class Branch(Instruction):
    """beq and its like, and bbr and bbs, which also have a zero page
    operand."""

    __slots__ = ("operand", "target")

    def __init__(self, op, bit_test):
        super().__init__()
        self.op = op
        self.size = 3 if bit_test else 2
        self.operand = None

    @property
    def mode(self):
        return "zp,rel" if self.operand else "rel"

    @property
    def cycles(self):
        least, most = CYCLES[OPCODES[self.op]["n,n" if self.operand else "n"][0]]
        most -= not self.leaves_page(number(self.target.value, self.target), self.size)
        return Cycles(most if self.op == "bra" else least, most)

    def encode(self):
        out = [OPCODES[self.op]["n,n" if self.operand else "n"][0]]
        if self.operand:
            value = number(self.operand.value, self.operand)
            if not 0 <= value <= 0xFF:
                raise AsmError(f"{both(value)} is not in zero page, and {self.op} reaches only there", self.operand)
            out.append(value)
        distance = address(self.target.value, self.target) - self.addr - self.size
        if not -128 <= distance <= 127:
            raise AsmError(self.too_far(distance), self.target)
        return bytes(out + [distance & 0xFF])

    def too_far(self, distance):
        if distance > 0:
            text = f"{self.op} cannot reach this: it is {distance} bytes ahead, and 127 is the most"
            over = distance - 127
        else:
            text = f"{self.op} cannot reach this: it is {-distance} bytes back, and 128 is the most"
            over = -distance - 128
        text += f" ({over} too many); "
        if self.op == "bra":
            return text + "write jmp"
        if self.operand:
            other = ("bbs" if self.op[:3] == "bbr" else "bbr") + self.op[3]
            return text + f"use {other} to skip over a jmp"
        return text + f"write j{self.op[1:]}, which reaches everywhere"


class Jump(Instruction):
    """jeq and its like: a branch, or the opposite branch over a jmp. It never
    shrinks again, so in rare layouts it stays long where a branch would
    reach."""

    __slots__ = ("target", "always")
    mode = "rel"

    def __init__(self, op, force):
        super().__init__()
        self.op = op
        self.always = force == "a"
        self.size = 5 if self.always else 2

    @property
    def loose(self):
        return not self.always

    def measure(self, growing):
        # Until the rest has settled a distance means nothing, and a jump
        # that grew for nothing would stay long.
        if not growing or self.size == 5:
            return self.size
        return 2 if -128 <= self.target.value - self.addr - 2 <= 127 else 5

    @property
    def cycles(self):
        if self.size == 2:
            return Cycles(2, 3 + self.leaves_page(self.target.value, 2))
        return Cycles(3 + self.leaves_page(self.addr + 5, 2), 5)  # over the jmp, or through it

    def encode(self):
        target = address(self.target.value, self.target)
        code = OPCODES[self.op]["n"][0]
        if self.size == 2:
            return bytes([code, target - self.addr - 2 & 0xFF])
        # Bit 5 of a branch opcode is the flag value that takes it.
        return bytes([code ^ 0x20, 3, OPCODES["jmp"]["n"][1]]) + target.to_bytes(2, "little")


class Data(Item):
    """.byte, .word and .dword."""

    __slots__ = ("unit", "values")

    def __init__(self, unit):
        super().__init__()
        self.unit = unit

    @property
    def loose(self):
        return not all(v.settled for v in self.values)

    def measure(self, growing):
        return self.checked(sum(self.count(v.value) for v in self.values))

    @staticmethod
    def checked(size):
        # A list whose length depends on where it ends can double each time.
        if size > 0x10000:
            raise AsmError(f"this is {size} bytes, and the 6502 can use only 65536")
        return size

    def count(self, value):
        if isinstance(value, int):
            return self.unit
        if isinstance(value, (str, bytes)):
            return len(value)
        return sum(map(self.count, value))

    def encode(self):
        out = bytearray()
        for v in self.values:
            self.put(out, v.value, v)
        self.checked(len(out))
        return bytes(out)

    def put(self, out, value, pos):
        if self.unit == 1 and isinstance(value, bytes):
            out += value
        elif self.unit == 1 and isinstance(value, str):
            if not value.isascii():
                bad = next(c for c in value if not c.isascii())
                raise AsmError(not_ascii(bad) + 'the text in the usual code page write "text".encode("cp437")', pos)
            out += value.encode("ascii")
        elif isinstance(value, (list, tuple, range)):
            for v in value:
                self.put(out, v, pos)
        else:
            out += fit(value, self.unit, pos)


class Check(Item):
    """.assert."""

    __slots__ = ("condition", "message")

    def encode(self):
        use = self.condition
        if not use.value:
            # In a macro, what it was given is wrong.
            given = isinstance(use, Use) and use.program._blame(use.formula, use.scope, use.where)[0] is not use.where
            raise AsmError(str(self.message.value), use if given else None)
        return b""


class Space(Item):
    """.res."""

    __slots__ = ("count", "fill")

    @property
    def loose(self):
        return not self.count.settled

    def measure(self, growing):
        count = number(self.count.value, self.count)
        if not 0 <= count <= 0x10000:
            raise AsmError(f"{both(count)} is not a size; they go from 0 to $10000", self.count)
        return count

    def encode(self):
        return fit(self.fill.value, 1, self.fill) * self.measure(True)


# ---- Statements
#
# parse() turns text into Statements: the name of a Program method and its
# arguments, among them the Statements inside a block. It knows nothing of
# the program, so its results are kept by text and shared.


class Statement:
    """line and start are where the first word is, col the column of text,
    which is what follows that word. Columns count from 0. holes is where
    { } was filled in: line, start and end now, and start and end before."""

    __slots__ = ("method", "args", "file", "line", "start", "col", "text", "holes")

    def __init__(self, method, args, file, line, start=0, col=0, text="", holes=()):
        self.method = method
        self.args = args
        self.file = file
        self.line = line
        self.start = start
        self.col = col
        self.text = text
        self.holes = holes

    def spot(self, pos):
        """The line and column of a position in the text, and the index of
        the hole that it is in, or None."""
        if pos is None:
            line, column = self.line, self.start
        else:
            above = self.text.count("\n", 0, pos)
            line = self.line + above
            column = pos - self.text.rfind("\n", 0, pos) - 1 if above else self.col + pos
        found, inside = column, None
        for i, (at, start, end, old_start, old_end) in enumerate(self.holes):
            if at == line and column >= start:
                inside = i if column < end else None
                found = old_start if column < end else column - end + old_end
        return line, found, inside


class Where:
    """A Statement that runs, or did. up is the Where that led to it: the use
    of a macro, or an .include. filled is what its { } hold, and the Scope
    they are in. built are the names made with them."""

    __slots__ = ("statement", "up", "filled", "built")

    def __init__(self, statement, up=None, filled=None, built=()):
        self.statement = statement
        self.up = up
        self.filled = filled
        self.built = built

    @property
    def file(self):
        return self.statement.file

    @property
    def line(self):
        return self.statement.line

    def place(self, pos):
        """(file, line, column) of a position in the statement's text."""
        line, column, _ = self.statement.spot(pos)
        return self.file, line, column + 1

    def chain(self):
        """This and all that led to it."""
        where = self
        while where:
            yield where
            where = where.up

    def seen_from(self, other):
        """This place in a message that is shown at another."""
        return f"on line {self.line}" if self.file == other.file else f"at {self.file}:{self.line}"


UNITS = {"byte": 1, "word": 2, "dword": 4}
DIRECTIVES = {}  # a dot word: its method and what reads its arguments
BLOCKS = {}  # a dot word that goes on to its .end: its method


def values(text):
    """The arguments of most dot words: expressions between commas."""
    tokens = tokenize(text)
    return [expression(part, end) for part, end in split(tokens, len(text))]


def directive(word, read=values):
    """Makes a Program method the dot word of that name."""

    def register(method):
        DIRECTIVES[word] = (method.__name__, read)
        return method

    return register


def nothing(text):
    """The arguments of a dot word that has none."""
    if text:
        raise AsmError("nothing goes after this", 0)
    return []


def block(word):
    """The same for a dot word with an .end. Its method gets the text after
    the word and the Statements up to the .end."""

    def register(method):
        BLOCKS[word] = method.__name__
        return method

    return register


# Milestone 3.
LATER_BLOCKS = {".in"}
LATER = LATER_BLOCKS | {".region", ".window", ".segment", ".asset", ".struct"}
INNER = {".elif", ".else", ".end"}

# A lone ' is a slip or in a comment, so only one character goes between two.
QUOTED = r""""(?:\\.|[^"\\\n])*"|\b[rRbBfFuU]{1,2}'(?:\\.|[^'\\\n])*'|'(?:\\.[^'\n]*|[^'\\\n])'"""
COMMENT = re.compile(f";|{QUOTED}", re.ASCII)
STRINGS = re.compile(QUOTED, re.ASCII)
BRACKETS = re.compile(rf"{QUOTED}|[()\[\]{{}},]", re.ASCII)
LABEL = re.compile(r"\s*(@?[A-Za-z_]\w*|):(?!=)", re.ASCII)
ASSIGN = re.compile(r"\s*(\*|@?[A-Za-z_]\w*)\s*(:=|\?=|==|[-+*/%&|^]=|=)\s*", re.ASCII)
WORD = re.compile(r"\s*([.@]?[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*", re.ASCII)
WORDS = re.compile(r"@?\w+", re.ASCII)
# A name with a character that names cannot have, or a space, and a colon.
BAD_LABEL = re.compile(r"""\s*(?=[^\W\d]|@)([^\s:;=,"'()\[\]{}#$]+)(\s*):(?![-+=])""")
# A second instruction or dot word after a whole operand, or after a colon.
SECOND = re.compile(
    rf"""(?:^\s*:|[\w)\]"]\s*:|[\w)\]"]\s)\s*((?:{'|'.join(op for op in OPCODES if op != 'and')})(?![\w:])|\.[a-z]+)""",
    re.ASCII | re.IGNORECASE)
OPERAND_LABEL = re.compile(r"(?![aAzZ]:)(@?[A-Za-z_]\w*):(?![-+:])\s*", re.ASCII)
KEYWORD_ARGUMENT = re.compile(r"\s*([A-Za-z_]\w*)\s*=(?!=)", re.ASCII)

# Lines of Python: which begin as some, and which end it although they are
# deeper. Two words in a row are Python only if one of them is a word of it.
OP = rf"(?i:{'|'.join(OPCODES)})\b"
KEYWORDS = rf"(?:{'|'.join(keyword.kwlist)}|match|case)\b"
PYTHON = re.compile(
    r"""\s*[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*(?:
        [(\[]
      | (?:\s*,\s*\*?[A-Za-z_][\w.]*)+\s*,?\s*=(?!=)
      | (?<=[\w.])(?<!^)\s*(?:[-+*/%&|^]|//|\*\*|<<|>>)?=(?!=)
    )""", re.VERBOSE | re.ASCII)
COMPOUND = re.compile(r"\s*(?:@|(?:def|class|for|if|while|with|try|async)\b)")
GOES_ON = re.compile(r"\s*(?:elif|else|except|finally)\b")
NOT_PYTHON = re.compile(
    rf"""\s*(?:
        ; | @?: | @\w+: | (?!{KEYWORDS})\w+:\s*(?:$|;|\.\w|{OP})
      | (?P<op>\.\w+ | {OP}(?!\s*[-+*/%&|^]?=|\()
          | (?!{KEYWORDS})[A-Za-z_][\w.]*(?=\s*(?:$|;)|\s+(?!{KEYWORDS})(?:[\w$\#"'@<>^{{]|-\w|\*[\w(\[]|%[01])))
    )""", re.VERBOSE | re.ASCII)
PYTHON_PARTS = re.compile(
    r'''\#.*|"""|\'\'\'|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|[()\[\]{}]''')


def cannot_name(name):
    """Why the program cannot have this name, or None."""
    if keyword.iskeyword(name):
        return f"{name} is a word of Python and cannot be a name"
    if name.lower() in ("a", "x", "y"):
        return f"{name} is a register and cannot be a name"


def strip_comment(line):
    if ";" in line:
        for m in COMMENT.finditer(line):
            if m[0] == ";":
                return line[: m.start()].rstrip()
    return line.rstrip()


def is_open(text):
    """Whether a bracket in the text is still open."""
    if "(" not in text and "[" not in text and "{" not in text:
        return False
    text = STRINGS.sub("", text)
    return sum(map(text.count, "([{")) > sum(map(text.count, ")]}"))


def is_later(word):
    """Whether a word with a dot has a meaning, now or later."""
    return word in DIRECTIVES or word in BLOCKS or word in LATER or word in INNER


def crowded(text, error):
    """The error to report for an operand or arguments that cannot be read:
    another instruction on the line explains it better than what the error
    says."""
    m = SECOND.search(STRINGS.sub(lambda m: '"' * len(m[0]), text))
    if not m or m[1][0] == "." and not is_later(m[1]):
        return error
    return AsmError("one instruction goes on each line", m.start(1))


@functools.lru_cache(None)
def template(text):
    """The { } in a text that something is put in for: the start and end of
    each, and what it holds. Python's own { } have a comma, a colon or a for
    between them, or nothing."""
    holes = []
    opened = []
    for m in BRACKETS.finditer(text):
        if m[0] == ",":
            if opened:
                opened[-1][1] = True
        elif m[0] in "([{":
            opened.append([m.start(), False, m[0]])
        elif m[0] in CLOSERS and opened:
            start, several, _ = opened.pop()
            inside = STRINGS.sub("", text[start + 1 : m.start()])
            if m[0] != "}" or several or not inside.strip() or re.search(r":|\bfor\b", inside):
                continue
            while holes and holes[-1][0] > start:
                holes.pop()
            tokens = tokenize(text[: m.start()], start + 1)
            holes.append((start, m.end(), expression(tokens, m.start())))
    for start, _, bracket in opened:
        if bracket == "{":
            raise AsmError("this { is never closed", start)
    return holes


def has_holes(text):
    try:
        return "{" in text and bool(template(text))
    except AsmError:
        return True  # and the Program reports it


@functools.lru_cache(None)
def parse(text, file, line=1, col=0, step=1, holes=()):
    """The Statements of a text. line and col are where it begins, and step
    is how many lines of the file each of its lines is, 0 or 1."""
    return Parser(text, file, line, col, step, holes).out


class Parser:
    def __init__(self, text, file, line, col, step, holes):
        self.lines = text.split("\n")
        self.file = file
        self.line = line
        self.col = col
        self.step = step
        self.holes = holes
        self.next = 0  # the line after the ones that were read
        self.out = []
        self.blocks = []  # for each open one: its word, its Statement, what self.out was
        while self.next < len(self.lines):
            self.next += 1
            self.read(self.next - 1, strip_comment(self.lines[self.next - 1]))
        for word, statement, out in reversed(self.blocks):
            self.out = out
            statement.method = "_fault"
            statement.args = (f"this {word} has no .end", None, True)

    def add(self, method, args, n, start, col=0, text=""):
        first = 0 if n else self.col
        s = Statement(
            method, args, self.file, self.line + n * self.step, start + first, col + first, text, self.holes)
        self.out.append(s)
        return s

    def read(self, n, code):
        """One line, and the ones it goes on in."""
        pos = 0
        name = None
        if ("{" in code or is_open(code)) and not self.is_python(n, code, 0) and not self.is_block(code):
            following = self.next
            text = self.whole(code, 0)
            if has_holes(text):
                self.add("_filled", (text,), n, 0, 0, text)
                return
            self.next = following
        while True:
            m = LABEL.match(code, pos)
            if m and m[1] not in ("else", "try", "finally"):
                name = m[1]
                if keyword.iskeyword(name):
                    self.add("_fault", (cannot_name(name),), n, m.start(1))
                else:
                    self.add("label", (name or None,), n, m.start(1))
            else:
                m = ":" in code and BAD_LABEL.match(code, pos)
                if not m or keyword.iskeyword(m[1]) or m[1].lower() in OPCODES or ASSIGN.match(code, pos):
                    break
                name = m[1]
                if re.fullmatch(r"@?\w+", name, re.ASCII):
                    self.add("label", (name,), n, m.start(1))
                    text = f"no space goes before the colon; write {name}:"
                    self.add("_fault", (text,), n, m.start(1))
                else:
                    text = f"{name} cannot be a name; names have only the letters A to Z, digits and _"
                    self.add("_fault", (text, None, True), n, m.start(1))
            pos = m.end()
        pos = SPACE.match(code, pos).end()
        if pos == len(code):
            return
        m = ASSIGN.match(code, pos)
        if m:
            self.assign(n, code, m)
            return
        if self.is_python(n, code, pos):
            self.python(n, pos)
            return
        m = WORD.match(code, pos)
        if not m:
            self.add("_fault", (self.bad_start(code[pos:], name),), n, pos)
            return
        word = m[1]
        start, col = m.start(1), m.end()
        if "." in word[1:] and word.split(".")[0].lower() in OPCODES:  # lda.w, for read_operand()
            word = word.split(".")[0]
            col = start + len(word)
        if word[0] == ".":
            self.dot_word(n, word.lower(), start, col, code)
        elif word.lower() in OPCODES:
            rest = code[col:]
            try:
                self.add("op", (word.lower(), read_operand(rest)), n, start, col, rest)
            except AsmError as e:
                e = crowded(rest, e)
                self.add("_fault", (e.text, e.pos), n, start, col, rest)
        else:
            rest = self.whole(code, col)
            self.add("_call", (word, rest), n, start, col, rest)

    def is_python(self, n, code, pos):
        """Whether a line without its comment is Python from pos on."""
        m = WORD.match(code, pos)
        if not m or m[1].lower() in OPCODES or m[1][0] == ".":
            return False
        if m[1][0] == "@":  # a decorator, or a label that lacks its colon
            below = next((s for s in self.lines[n + 1 :] if s.strip()), "")
            return code[m.end() : m.end() + 1] != ":" and bool(re.match(r"\s*(?:@|(?:def|class|async)\b)", below))
        return keyword.iskeyword(m[1]) or bool(PYTHON.match(code, pos)) and not ASSIGN.match(code, pos)

    @staticmethod
    def is_block(code):
        m = re.match(r"\s*(?:@?\w*:\s*)*(\.\w+)", code)
        return m and (m[1].lower() in BLOCKS or m[1].lower() in INNER)

    @staticmethod
    def bad_start(code, name):
        """The message for a line that starts with no word. name is its
        label."""
        char = code[0]
        if char.isdigit():
            return "a name or an instruction starts with a letter"
        if char == "=" and name:
            return f"write {name} = value, without the colon"
        text = invisible(char) or f"a line cannot start with {char}"
        if char in "/#":
            text += "; a comment starts with ;"
        elif char == "*":
            text += "; * = $0200 sets the address, and a comment starts with ;"
        elif char in "+-":
            text += "; write : for a label with no name, and :- or :+ to use it"
        elif char == "!":
            text += advice(re.match(r"!(\w*)", code)[1].lower())
        return text

    def whole(self, code, col):
        """The text from a column on, with the next lines while a bracket is
        open. One that never closes takes no other line."""
        text = code[col:]
        following = self.next
        while is_open(text):
            if following == len(self.lines):
                return code[col:]
            text += "\n" + strip_comment(self.lines[following])
            following += 1
        self.next = following
        return text

    def assign(self, n, code, m):
        name, sign = m[1], m[2]
        start, col = m.start(1), m.end()
        text = self.whole(code, col)
        value = None
        if sign != "=":
            self.add("_no_assign", (name, sign), n, start, col, text)
            return
        try:
            value = read_value(text)
        except AsmError as e:
            self.add("_fault", (e.text, e.pos), n, start, col, text)
        if name != "*":
            self.add("equ", (name, value), n, start, col, text)
        elif value:
            self.add("org", (value,), n, start, col, text)

    # -- Dot words

    def misplaced(self, text, n, start):
        """A mistake in what the blocks are. It is reported once, whether or
        not the program comes to it, so it goes before all open ones."""
        out = self.blocks[0][2] if self.blocks else self.out
        out.insert(len(out) - bool(self.blocks), Statement(
            "_fault", (text,), self.file, self.line + n * self.step, start + (0 if n else self.col), holes=self.holes))

    def dot_word(self, n, word, start, col, code):
        text = self.whole(code, col)
        if text[-1:] == ":" and (word in BLOCKS or word in INNER):
            self.misplaced(f"no colon goes at the end of {word}", n, start)
            text = text[:-1].rstrip()
        if word in DIRECTIVES:
            method, read = DIRECTIVES[word]
            try:
                self.add(method, read(text), n, start, col, text)
            except AsmError as e:
                e = crowded(text, e)
                self.add("_fault", (e.text, e.pos), n, start, col, text)
        elif word in BLOCKS or word in LATER_BLOCKS:
            s = self.add(None, None, n, start, col, text)
            self.blocks.append([word, s, self.out])
            self.out = []
            if word == ".if":
                clause = Statement("", (), self.file, s.line, s.start, s.col, text)
                s.method, s.args = "_if_block", ([(clause, self.out)],)
            elif word in BLOCKS:
                s.method, s.args = BLOCKS[word], (text, self.out)
            else:
                s.method, s.args = "_fault", (f"{word} is not supported yet", None, True)
        elif word in INNER:
            self.inner(n, word, start, col, text)
        elif word in LATER:
            self.add("_fault", (f"{word} is not supported yet", None, True), n, start)
        else:
            hint = advice(word[1:]) or near(word, [*DIRECTIVES, *BLOCKS, *INNER, *LATER])
            self.misplaced(f"there is no {word}{hint}", n, start)
            if ELSEWHERE.get(word[1:]) == ".end" and self.blocks:
                self.out = self.blocks.pop()[2]

    def inner(self, n, word, start, col, text):
        """.elif, .else and .end: what belongs to an open block."""
        problem = None
        if not self.blocks:
            problem = f"this {word} has no block to {'end' if word == '.end' else 'belong to'}"
        elif word != ".end" and self.blocks[-1][0] != ".if":
            problem = f"this {word} is in a {self.blocks[-1][0]}, not in an .if; an .end may be missing"
        elif text and word != ".elif":
            problem = f"nothing goes after {word}"
            if word == ".else" and text.split()[0] == "if":
                problem = "write .elif for .else if"
        elif word != ".end" and self.blocks[-1][1].args[0][-1][0].method:
            problem = f"this {word} comes after the .else"
        if problem:
            self.misplaced(problem, n, start)
        if not self.blocks:
            return
        opened, s, out = self.blocks[-1]
        if word == ".end":
            self.blocks.pop()
            self.out = out
        elif opened == ".if":
            self.out = []
            clause = Statement("", (), self.file, self.line + n * self.step, start, col, text)
            clause.method = "else" if word == ".else" else ""
            s.args[0].append((clause, self.out))

    # -- Python

    def python(self, n, pos):
        """The lines of Python that begin on line n, at column pos."""
        word = WORD.match(self.lines[n], pos)[1]
        if word in ("else", "elif"):
            self.add("_fault", (f"this {word} belongs to no if of Python; an .if goes on with .{word}",), n, pos)
            return
        end, stray = self.python_end(n)
        self.next = end
        if stray:
            line, op = stray
            text = f'{op} is in lines of Python here, where instructions go in asm("""...""")'
            if word in ("if", "for"):
                text += f"; or write .{word} and .end"
            self.add("_fault", (text, None, True), line, SPACE.match(self.lines[line]).end())
            return
        text = " " * pos + "\n".join(self.lines[n:end])[pos:]
        try:
            self.add("_python", compile_python(text, self.file, self.line + n * self.step), n, pos)
        except SyntaxError as e:
            message = f"{type(e).__name__}: {e.msg}"
            line = min(max((e.lineno or 0) - self.line, n), len(self.lines) - 1)
            if ";" in STRINGS.sub("", self.lines[line]):
                message += "; a comment on a line of Python starts with #"
            self.add("_fault", (message, None, True, text), line, max((e.offset or 1) - 1, 0))

    def python_end(self, n):
        """The line after the Python that begins on line n, and the line and
        word of an instruction that is in it by mistake, or None."""

        def indent(line):
            line = line.expandtabs()
            return len(line) - len(line.lstrip())

        lines = self.lines
        outer = indent(lines[n])
        compound = COMPOUND.match(lines[n])
        levels = set()  # the indents so far
        i = n
        while True:
            # One statement, over as many lines as it has.
            first = i
            quote, depth, last = None, 0, ""
            while True:
                last = lines[i]
                code = last
                for m in PYTHON_PARTS.finditer(last):
                    part = m[0]
                    if quote:
                        quote = None if part == quote else quote
                    elif part in ('"""', "'''"):
                        quote = part
                    elif part[0] == "#":
                        code = last[: m.start()]
                    else:
                        depth += (part in "([{") - (part in ")]}")
                i += 1
                if not quote and depth <= 0 and code[-1:] != "\\":
                    break
                if i == len(lines):
                    end = i if quote else first + 1
                    while compound and end < i and indent(lines[end]) > outer and not NOT_PYTHON.match(lines[end]):
                        end += 1
                    return end, None
            header = code.rstrip()[-1:] == ":"
            levels.add(indent(lines[first]))
            if not compound:
                return i, None
            j = i
            while j < len(lines) and (not lines[j].strip() or lines[j].lstrip()[0] == "#"):
                j += 1
            if j == len(lines):
                return i, None
            deeper = indent(lines[j]) > outer
            m = NOT_PYTHON.match(lines[j])
            if deeper and m:
                if header or j == i and indent(lines[j]) in levels:
                    if m["op"]:
                        end = j
                        while end < len(lines) and (not lines[end].strip() or indent(lines[end]) > outer):
                            end += 1
                        return end, (j, m["op"])
                return i, None
            decorated = lines[first].lstrip()[0] == "@" and indent(lines[first]) == outer
            # Python has no line deeper than a whole statement before it.
            if deeper and not header and indent(lines[j]) > indent(lines[first]):
                return i, None
            if not deeper and not GOES_ON.match(lines[j]) and not decorated or indent(lines[j]) < outer:
                return i, None
            i = j


AT = "λ"  # the keyword with which asm() in a source learns its place


class AsmCalls(ast.NodeTransformer):
    """Gives each asm() in the Python of a source the place of its text. A
    lambda there, which never runs, has the names of the functions around
    it: Python keeps a function's variables for the functions inside it only
    if they mention them, and an asm() mentions them in a text."""

    def __init__(self, lines, first):
        self.lines = lines
        self.first = first  # the number of the first line
        self.names = None

    def visit_FunctionDef(self, node):
        outer = self.names
        if outer is None:
            parts = {getattr(n, part, None) for n in ast.walk(node) for part in ("id", "arg", "name", "asname")}
            self.names = sorted(p for p in parts if isinstance(p, str) and p.isidentifier() and p[:2] != "__")
        self.generic_visit(node)
        self.names = outer
        return node

    visit_AsyncFunctionDef = visit_Lambda = visit_FunctionDef

    def visit_Call(self, node):
        self.generic_visit(node)
        if isinstance(node.func, ast.Name) and node.func.id == "unsafe" and len(node.args) == 1:
            name = dotted(node.args[0])
            node.args = [ast.Constant(name)] if name else node.args
        if dotted(node.func) in ("asm", "rp6asm.asm") and node.args:
            text = node.args[0]
            line, col, step = text.lineno, 0, 0
            if isinstance(text, ast.Constant) and isinstance(text.value, str):
                source = self.lines[line - self.first].encode()[text.col_offset :].decode()
                col = text.col_offset + re.match(r"\w*(?:\"\"\"|'''|\"|')", source).end()
                step = int(text.end_lineno - line == text.value.count("\n"))
            names = ast.Tuple([ast.Name(name, ast.Load()) for name in self.names or ()], ast.Load())
            mention = ast.Lambda(ast.arguments([], [], None, [], [], None, []), names)
            place = ast.Tuple([ast.Constant(line), ast.Constant(col), ast.Constant(step), mention], ast.Load())
            node.keywords.append(ast.keyword(AT, place))
        return ast.fix_missing_locations(ast.copy_location(node, node))


@functools.lru_cache(None)
def compile_python(text, file, line):
    """The code for lines of Python, the first of which has this number, and
    the line of each name that they give a value."""
    lines = text.split("\n")
    indented = text[:1] in (" ", "\t")
    if indented:
        text = "if 1:\n" + text
    above = line - 1 - indented
    with quiet():
        tree = ast.parse("\n" * above + text, file)
        if indented:
            tree.body = tree.body[0].body
        if above < 0:
            ast.increment_lineno(tree, -1)
        stored = {n.id: n.lineno for n in ast.walk(tree) if isinstance(n, ast.Name) and isinstance(n.ctx, ast.Store)}
        return compile(AsmCalls(lines, line).visit(tree), file, "exec"), stored


# -- What the Program reads when it comes to it, since { } can be in it


read_condition = functools.lru_cache(None)(read_value)


@functools.lru_cache(None)
def read_for(text):
    """The names of a .for, as a tree, and the values for them."""
    m = re.match(r"(.+?)\s+in\b\s*", text, re.DOTALL)
    if not m:
        raise AsmError("a .for is written .for i in range(8)", 0)
    try:
        with quiet():
            target = ast.parse(m[1].strip(), mode="eval").body
    except SyntaxError:
        target = None
    for node in ast.walk(target) if target else ():
        if isinstance(node, ast.Name):
            reserved = cannot_name(node.id)
            if reserved:
                raise AsmError(reserved, 0)
        elif not isinstance(node, (ast.Tuple, ast.List, ast.expr_context)):
            target = None
            break
    if not target:
        raise AsmError(f"before the in of a .for go names, not {m[1]}", 0)
    return target, expression(tokenize(text, m.end()), len(text))


def split_text(text, pos=0):
    """(position, text) of the parts between the commas that no bracket
    holds."""
    parts = []
    depth = 0
    for m in BRACKETS.finditer(text, pos):
        if m[0] == "," and not depth:
            parts.append((pos, text[pos : m.start()]))
            pos = m.end()
        elif len(m[0]) == 1:
            depth += (m[0] in "([{") - (m[0] in ")]}")
    return parts + [(pos, text[pos:])]


@functools.lru_cache(None)
def read_macro(text):
    """The name of a .macro and its parameters, each with its default or
    None. The one that takes the rest of the arguments keeps its *."""
    m = re.match(r"([A-Za-z_]\w*)(?:\s+|$|(?=\())", text, re.ASCII)
    if not m:
        raise AsmError("a .macro is written .macro name first, second", 0)
    name = m[1]
    if text[m.end() : m.end() + 1] == "(":
        raise AsmError(f"write .macro {name} {text[m.end() :].strip('()')}, with no brackets", m.end())
    reserved = cannot_name(name) or name.lower() in OPCODES and f"{name} is an instruction"
    if reserved:
        raise AsmError(reserved, 0)
    params = {}
    for pos, part in split_text(text, m.end()) if m.end() < len(text) else ():
        p = re.match(r"\s*(\*?)([A-Za-z_]\w*)\s*(=(?!=)|$)", part, re.ASCII)
        start = SPACE.match(text, pos).end()
        if not p or p[1] and p[3]:
            raise AsmError(f"a parameter is a name, name=value or *name, not {part.strip() or 'nothing'}", start)
        reserved = cannot_name(p[2]) or p[2] in [n.lstrip("*") for n in params] and f"{p[2]} is there twice"
        if not reserved and any(n[0] == "*" for n in params):
            reserved = "nothing goes after the parameter with the *, which takes the rest"
        if reserved:
            raise AsmError(reserved, start)
        end = pos + len(part)
        params[p[1] + p[2]] = expression(tokenize(text[:end], pos + p.end()), end) if p[3] else None
    return name, params


@functools.lru_cache(None)
def read_scope(text):
    """The name of a .scope and its public names, None for all, each with
    its position."""
    m = re.match(r"([A-Za-z_]\w*)\s*(?:,\s*public\s*=\s*(?:\(([^()]*)\)|(\w+))\s*)?$", text, re.ASCII)
    if not m:
        raise AsmError("a .scope is written .scope name, or .scope name, public=(first, second)", 0)
    public = 2 if m[2] is not None else 3
    if m[public] is None:
        return m[1], None
    return m[1], {n[0]: m.start(public) + n.start() for n in re.finditer(r"\w+", m[public])}


class Argument:
    """An argument of a macro as written: its value, or the error of a text
    that is none, such as #5. name is for name=value, and spread is whether
    it is a *list."""

    __slots__ = ("name", "text", "pos", "value", "error", "spread")

    def __init__(self, text, pos, end):
        m = KEYWORD_ARGUMENT.match(text, pos, end)
        self.name = m and m[1]
        self.pos = SPACE.match(text, m.end() if m else pos).end()
        # Any other * is the address.
        self.spread = not m and text[self.pos : self.pos + 1] == "*" and bool(VALUE_NEXT.match(text, self.pos + 1))
        self.pos += self.spread
        self.text = text[self.pos : end].strip()
        self.value = self.error = None
        try:
            self.value = expression(tokenize(text[:end], self.pos), self.pos)
        except AsmError as e:
            self.error = (e.text, e.pos)
            if not self.text:
                raise


@functools.lru_cache(None)
def read_arguments(text):
    return [Argument(text, pos, pos + len(part)) for pos, part in split_text(text)] if text else []


class Operand:
    """An instruction's operand as written. force is z or a, label the name
    given to its place, and doubt a warning, with its position, for an
    instruction that has a # form."""

    __slots__ = ("form", "force", "values", "label", "doubt")

    def __init__(self, form, force=None, values=(), doubt=None):
        self.form = form
        self.force = force
        self.values = values
        self.label = None
        self.doubt = doubt


@functools.lru_cache(None)
def read_operand(text):
    if not text:
        return Operand("")
    if re.fullmatch(r"@?[A-Za-z_]\w*:", text, re.ASCII) and text.lower() not in ("a:", "z:"):
        raise AsmError(f"the colon goes only where the label is defined; write {text[:-1]}", len(text) - 1)
    m = OPERAND_LABEL.match(text)
    if not m:
        return _operand(text, 0)
    operand = _operand(text, m.end())
    operand.label = m[1]
    return operand


def _operand(text, start):
    """The operand from start on."""
    if text[start] in "!|":
        raise AsmError(f"there is no {text[start]} before an address; a: forces an absolute one, as in a:$12", start)
    size = re.compile(r"\.[a-z]?(?!\w)", re.IGNORECASE).match(text, start)
    if size:
        raise AsmError(f"leave out {size[0]}; before an address z: forces zero page, and a: absolute", start)
    if re.compile(r"-+|\++").fullmatch(text, start):
        way = "after" if text[start] == "+" else "before"
        raise AsmError(f"write :{text[start:]} for the : label {way} this line", start)
    if text[start] == "#":
        parts = split(tokenize(text, start + 1), len(text))
        if len(parts) > 1:
            raise AsmError("nothing can follow a # value", parts[0][1])
        return Operand("#", None, [expression(*parts[0])], doubt_prefix(text, parts[0][0]))
    tokens = tokenize(text, start)
    first = tokens[0]
    if len(tokens) == 1 and first.text in ("a", "A"):
        return Operand("a")
    force = None
    if re.compile("[azAZ]:").match(text, start) and len(tokens) > 1 and tokens[1].text == ":":
        force = first.text.lower()
        tokens = tokens[2:]
        if not tokens:
            raise AsmError(f"an address is missing after {force}:", len(text))
    if tokens[0].text == "[":
        raise AsmError("a pointer goes in round brackets: (address),y", tokens[0].pos)
    parts = split(tokens, len(text))
    main, _ = parts[0]
    index = [p[0].text.lower() if len(p) == 1 else "" for p, _ in parts[1:]]
    form = "n"
    if main and main[0].text == "(" and all(t.depth for t in main[1:-1]) and main[-1].text == ")":
        inner = split(main[1:-1], main[-1].pos)
        form = "(n)"
        if len(inner) == 2 and len(inner[1][0]) == 1 and inner[1][0][0].text.lower() in ("x", "y"):
            form = f"(n,{inner[1][0][0].text.lower()})"
        elif len(inner) > 1:
            raise AsmError("inside the brackets only x can follow the comma: (address,x)", inner[0][1])
        main = inner[0][0]
    values = [expression(main, parts[0][1])]
    if not index:
        doubt = None
        if len(tokens) == 1 and first.text[0] == "'":  # so no z: and no a:
            doubt = (f"this is the address ${values[0].value:02X}; write #{first.text} for the character, "
                     f"or z:{first.text} if you mean the address", first.pos)
        return Operand(form, force, values, doubt)
    if len(index) == 1 and index[0] in ("x", "y"):
        return Operand(f"{form},{index[0]}", force, values)
    if len(index) == 1 and form in ("n", "(n)"):  # for bbr and bbs
        return Operand("n,n", force, values + [expression(*parts[1])])
    raise AsmError("this comma does not belong here; an operand has one index, x or y", parts[-2][1])


def doubt_prefix(text, tokens):
    """The warning for a # value such as <table+1, which is (<table)+1."""
    if not tokens or tokens[0].text not in ("<", ">") or any(t.text in ("<", ">") for t in tokens[1:]):
        return None
    prefix = tokens[0]
    after_value = False
    for t in tokens[1:]:
        if after_value and not t.depth and (t.kind == "word" or t.kind == "op" and t.text not in "([.)]}"):
            break
        after_value = t.kind not in ("op", "prefix") or t.text in CLOSERS
    if not after_value or t.text not in ("+", "-", "*"):
        return None
    whole = text[prefix.pos + 1 :].strip()
    part = text[prefix.pos + 1 : t.pos].strip()
    return (f"{prefix.text} takes only {part}, not {whole}; write #{prefix.text}({whole}), "
            f"or #({prefix.text}{part}){whole[len(part) :]} if you mean that", prefix.pos)


# ---- The program


class Segment:
    """Items that lie one after the other."""

    def __init__(self, name, start):
        self.name = name
        self.start = start
        self.items = []


class Room(Item):
    """What goes after a Fork: nothing, but in Program._foresee()."""

    __slots__ = ()


class Fork:
    """A statement that asked for values that are not known yet, so that
    others of them put in other items: an .if, a .for, some Python or the use
    of a function. place is the same for all that run the same lines, asked
    has each question with its value and answer, and clauses the index in it
    of the condition of each clause of an .if. A with is around what runs."""

    __slots__ = ("program", "place", "body", "keep", "scope", "asked", "clauses", "items", "start", "outer", "room")

    def __init__(self, program, place, body=(), keep=False):
        self.program = program
        self.place = place
        self.body = body
        self.keep = keep  # in Program._forks, which one that asks always is
        self.scope = program._scope
        self.asked = []
        self.clauses = []

    def __enter__(self):
        self.outer = self.program._fork
        self.program._fork = self
        self.items = self.program._segment.items
        self.start = len(self.items)
        return self

    def __exit__(self, mistake, *_):
        self.program._fork = self.outer
        if not mistake and self.keep:
            self.items = self.items[self.start :]
            self.room = self.program._add(Room())
            self.program._forks.append(self)

    def size(self):
        return sum(i.size for i in self.items)

    def keys(self):
        """What Program._sizes has its size by: the place, with none of the
        answers, the first one, the first two and so on."""
        answers = tuple(repr(answer) for _, _, answer in self.asked[:MAX_ANSWERS])
        return [(self.place, answers[:n]) for n in range(len(answers) + 1)]

    def turn(self):
        """The index of the first answer that is another one with the values
        of the moment, and that answer, or None."""
        for i, (value, question, answer) in enumerate(self.asked[:MAX_ANSWERS]):
            new = question(solid(value))
            if new != answer:
                return i, new


class Range:
    """The @names since the last ordinary label. One that is not found is
    looked for in the Range around it."""

    __slots__ = ("names", "outer", "scope", "label")

    def __init__(self, scope, label=None, outer=None):
        self.names = {}
        self.outer = outer
        self.scope = scope
        self.label = label

    def find(self, name):
        while self:
            if name in self.names:
                return self.names[name]
            self = self.outer


class Scope(Symbol):
    """What names mean in a part of the program: a .scope, one turn of a
    .for, one use of a macro. env has Python's variables, names the program's
    names. One that is in neither is looked for in the parent, and last where
    a macro is used, in user."""

    __slots__ = (
        "program", "parent", "env", "names", "range", "ranges", "anonymous",
        "user", "outside", "given", "turns", "in_string", "name", "public", "where")  # fmt: skip

    def __init__(self, program, parent=None, env=None, names=None, user=None, outside=None):
        self.program = program
        self.parent = parent
        self.env = {} if env is None else env
        self.names = {} if names is None else names
        self.range = Range(self)
        self.ranges = {None: self.range}  # by the label that begins each
        self.anonymous = []
        self.user = user
        self.outside = outside or self  # where a name made with { } goes
        self.given = None  # a macro's Given
        self.turns = (), None  # the names of a .for, and its list
        self.in_string = False  # whether its lines are from an asm()
        self.name = self.public = self.where = None
        program._scopes.append(self)
        program._limit(program._scopes)
        if parent:
            program._pair(self, user or parent)

    @property
    def value(self):
        raise AsmError(f"{self.name} is a scope; a name in it is written {self.name}.name")

    def member(self, name):
        """What the scope has under a name, or None."""
        if name in self.names:
            return self.names[name]
        value = self.env.get(name)
        return value if value is None or isinstance(value, Later) else Known(value)

    def known(self):
        """The names that it has, of the program and of Python."""
        return [n for n in (*self.names, *self.env) if n[:2] != "__"]

    def inner(self, env=None, names=None):
        """A Scope for a part of this one, which sees its @names too."""
        scope = Scope(self.program, self, env, names, None, self.outside)
        scope.range.outer = self.range
        scope.anonymous = self.anonymous
        return scope

    def end_locals(self, label):
        self.range = self.ranges[label] = Range(self, label, self.ranges[None].outer)

    def levels(self):
        """The Scopes to look in, in order. Those around the use of a macro
        come last, and count only when the whole source has run: the name
        can still be defined where the macro is."""
        scope = self
        while scope:
            user = None
            while scope:
                yield scope
                user = user or scope.user
                scope = scope.parent
            scope = user

    def find(self, name, called=False):
        """What a name stands for, and the Scope that has it. The name of a
        function of Python is free for the program: only where it is called
        it is the function, and else the Scope is None."""
        function = None
        scope = self
        while scope:
            if name in scope.env:
                value = scope.env[name]
                if isinstance(value, Later):
                    return value, scope
                if called or not callable(value):
                    return Known(value), scope
                function = function or Known(value)
            if name in scope.names and not (called and isinstance(scope.names[name], Label)):
                return scope.names[name], scope
            scope = scope.parent
        return function, None


class Macro(Symbol):
    __slots__ = ("name", "params", "body", "scope", "where")

    def __init__(self, name, params, body, scope, where):
        self.name = name
        self.params = params
        self.body = body
        self.scope = scope
        self.where = where

    @property
    def value(self):
        raise AsmError(f"{self.name} is a macro; it goes where an instruction does")


class Given:
    """The arguments of one use of a macro, and their values, by the names
    it has for them. A *name has a list of them. where and scope are those of the use."""

    __slots__ = ("args", "values", "where", "scope")

    def __init__(self, args, values, where, scope):
        self.args = args
        self.values = values
        self.where = where
        self.scope = scope


class Outside(dict):
    """Python's built-in functions, and after them what a Scope's env does
    not have: the names around it and those of the program. Python looks
    here, as __builtins__, for a name that it does not find."""

    __slots__ = ("scope",)

    def __init__(self, scope):
        super().__init__(vars(builtins))
        self.scope = scope

    def __missing__(self, name):
        if name[:2] == "__":
            raise KeyError(name)
        return self.scope.program._seen(name, self.scope)


def statement(method):
    """Makes a method a statement that Python can call."""

    @functools.wraps(method)
    def call(self, *args):
        if self._where:
            return method(self, *args)
        self._called(method.__name__, args, outside_frame(sys._getframe(1)))

    return call


def addresses(method):
    """Makes a method a function of the source that takes two addresses."""

    @functools.wraps(method)
    def call(self, *args, **names):
        try:
            return method(self, *args, **names)
        except TypeError as e:
            if e.__traceback__.tb_next:  # it comes from inside
                raise
            name = method.__name__
            raise AsmError(f"{name}() takes two addresses: {name}(start, end)") from None

    return call


def assign(target, value, env):
    """Gives the names of a .for their values, as Python's for does."""
    if isinstance(target, ast.Name):
        env[target.id] = value
        return
    try:
        values = list(value)
    except TypeError:
        raise AsmError(f"there are {len(target.elts)} names for one value", 0) from None
    if len(values) != len(target.elts):
        raise AsmError(f"there are {len(target.elts)} names for {len(values)} values", 0)
    for part, v in zip(target.elts, values):
        assign(part, v, env)


OURS = (cannot_name.__code__.co_filename, "<expression>")  # not lines of the user
LIBRARY = os.path.dirname(os.__file__), "<frozen"


def outside_frame(frame):
    """The frame of the script that called, or rp6asm's own command."""
    while frame.f_code.co_filename in OURS and frame.f_back:
        frame = frame.f_back
    return frame


current = None  # the Program that is running a source


def asm(text, /, **names):
    """Program.asm(), for the program that is being assembled."""
    running().asm(text, **names)


def error(text):
    """A mistake in the source, at the line that is running."""
    running()._complain(text)


def warning(text):
    """The same for a warning, with which there still is a ROM."""
    running()._warn(text)


def running():
    if not current:
        raise RuntimeError("no program is being assembled; from a script, call the asm() of a Program")
    return current


class Imports:
    """How the Python of a source finds the .py files that it imports:
    beside the file with the import, then in the program's folders. Such a
    module belongs to one run of the source. The next has its own, or what a
    module collects would be there twice."""

    def __init__(self, file):
        self.file = file

    @classmethod
    def find_spec(cls, name, path=None, target=None):
        frame = sys._getframe(1)
        while frame.f_code.co_filename.startswith("<frozen importlib"):
            frame = frame.f_back
        around, _, last = name.rpartition(".")
        if not current:
            return None
        ours = around in current._modules if around else (
            isinstance(frame.f_globals.get("__builtins__"), Outside)
            or frame.f_globals.get("__name__") in current._modules)
        if not ours:
            return None
        folders = path if around else [os.path.dirname(frame.f_code.co_filename), *current._folders]
        bases = [os.path.join(folder, last) for folder in folders]
        found = [(f, inside) for base in bases for f, inside in (
            (os.path.join(base, "__init__.py"), [base]), (base + ".py", None)) if os.path.isfile(f)]
        if not found and (around or not importlib.machinery.PathFinder.find_spec(name)):
            found = [(base, [base]) for base in bases if os.path.isdir(base)]  # a package needs no __init__.py
        if found:
            file, inside = found[0]
            current._modules[name] = None  # filled in by Program._start()
            return importlib.util.spec_from_file_location(
                name, file, loader=cls(file), submodule_search_locations=inside)

    def create_module(self, spec):
        return None

    def exec_module(self, module):
        if os.path.isfile(self.file):
            with open(self.file, encoding="utf-8-sig") as f:
                text = current._sources[self.file] = f.read()
            exec(compile_python(text, self.file, 1)[0], vars(module))


sys.meta_path.insert(0, Imports)


CHANGED = "{} is a constant, and its value cannot change; count in a def and return the result"


class Program:
    """A program being assembled. The keyword arguments are constants for
    it, as -D gives them on the command line, and the others are folders to
    look in for .include and import, as with -I. After build(), warnings has
    the Messages for what may be a mistake; write() prints them."""

    def __init__(self, *folders, **defines):
        self._folders = folders
        self._defines = defines
        self._sizes = {}  # that statements had, by Fork.keys()
        self._log = []  # the Statements that Python called, each with the Where of the call
        self._begin()

    def _start(self, calls):
        """Runs Statements from the log."""
        global current
        outer, current = current, self
        sys.modules.update(self._modules)
        try:
            for s, up in calls:
                self._run([s], up)
        finally:
            current = outer
            self._modules = {name: sys.modules.pop(name) for name in self._modules if name in sys.modules}

    def _called(self, method, args, frame):
        """Python outside the source called a statement. It is kept, since
        the source may have to run again."""
        where = self._here()
        self._log.append((
            Statement(method, args, frame.f_code.co_filename, frame.f_lineno), where and where.up))
        if self._running:
            self._start(self._log[-1:])
        else:  # it was laid out in between
            self._begin(True)
            self._start(self._log)

    def _begin(self, again=False):
        """Forgets all that was assembled, so that the source can run. When
        it runs again, what the last run made has the values that Python gets
        for those it asks for."""
        last = self._outermost if again else None
        self._last_items = [*self._items()] if again else []
        self._last_made = self._made if again else {}
        self._made = {}  # by the Scope and the lines that led there, the Scopes and Items made there
        self._twins = {}  # for each of those, the same one of the last run
        self._stand = object()  # another one when values change, None while they do
        self._segments = {"CODE": Segment("CODE", DEFAULT_ADDRESS)}
        self._segment = self._segments["CODE"]
        self._scopes = []
        self._scope = self._outermost = Scope(self)
        self._twins[self._outermost] = last
        self._outermost.env.update(
            asm=self.asm, error=self._complain, warning=self._warn, unsafe=self._unsafe,
            cycles=self.cycles, size=self.size)
        self._uses = []
        self._open = []  # the Uses whose names are not all final
        self.errors = []
        self.warnings = []
        self._incomplete = False  # something was skipped, which may hold names
        self._unknown = []  # words that were no macro when they were used
        self._hints = {}
        self._where = None
        self._depth = 0  # of macros in macros
        self._calls = []  # the functions that are used as macros now
        self._sources = {}
        self._once_in = set()  # each file with a .once, and the id of the names that it added to
        self._modules = {}  # those that the source imported from its own files
        self._changes = {}  # by name and Scope, the Python that gives a constant a value
        self._lost = set()  # words on lines with a mistake, which may have made names
        self._first_op = None
        self._forks = []
        self._fork = None  # the innermost that runs
        self._decisions = []  # a value that Python asked for, the question, the answer, and the Where
        self._running = True
        self.pieces = None  # (address, bytes) after build()
        self._clock = None  # what cycles() needs, for the addresses of the moment
        for name, value in self._defines.items():
            self._names[name] = constant = Constant(name, Known(kept(value)))
            constant.look()

    @property
    def _names(self):
        """What can be named from everywhere."""
        return self._outermost.names

    # -- Errors, and places

    def _error(self, text, pos=None, where=None):
        self.errors.append(self._message("error", text, pos, where or self._here()))

    def _message(self, kind, text, pos, where):
        for w in where.chain():
            s = w.statement
            if s.start is None:  # a line of Python, which nobody looked at yet
                source = self._line(w)
                s.start = len(source) - len(source.lstrip())
        blamed = where
        if isinstance(pos, Use):
            blamed, pos, holder = *self._blame(pos.formula, pos.scope, pos.where), pos
            place = blamed.place(pos)
            where = holder.where
        else:
            pos = pos.pos if isinstance(pos, (Symbol, Formula)) else pos
            place = where.place(pos)
            hole = where.statement.spot(pos)[2] if where.filled else None
            if hole is not None:
                holes, scope = where.filled
                blamed, pos = self._blame(holes[hole][2], scope, where)
                place = place if blamed is where else blamed.place(pos)
        notes = dict.fromkeys(w.place(None) for w in where.chain())
        return Message(*place, text, tuple(n for n in notes if n[:2] != place[:2]), kind, [*notes][-1])

    def _line(self, where):
        """The line of the source at where."""
        file, line = where.file, where.line
        return self._sources[file].split("\n")[line - 1] if file in self._sources else linecache.getline(file, line)

    def _blame(self, formula, scope, where):
        """The Where and position to blame for a value: those of the
        argument, if it is one that a macro was given."""
        for _, name, pos in getattr(formula, "refs", ()):
            level = next((s for s in scope.levels() if name in s.env), None)
            given = level and level.given
            if level and name in level.turns[0]:  # of a .for, whose list may be an argument
                found = self._blame(level.turns[1], level.parent, where)
                if found[0] is not where:
                    return found
            if given and name in given.args:
                arg = given.args[name]
                if isinstance(arg, list):  # the rest of them, any of which it can be
                    if len(arg) != 1:
                        return given.where, None
                    arg, = arg
                if arg.value:
                    return self._blame(arg.value, given.scope, given.where)
                return given.where, arg.pos
        return where, formula.pos

    def _here(self):
        """The Where of what runs: a statement, or a line of its Python."""
        frame = sys._getframe(1)
        frames = []
        while frame and frame.f_code is not Program._run.__code__:
            frames.insert(0, (frame.f_code, frame.f_lineno))
            frame = frame.f_back
        return self._within(frames)

    def _within(self, frames, where=None):
        """The Where of the last of these lines of Python, each a call of the
        next, which the statement at where runs."""
        where = where or self._where
        for code, line in frames:
            if code.co_filename in OURS or code.co_filename.startswith(LIBRARY):
                continue
            # The statement's own lines say more than its first one.
            own = where and code.co_name == "<module>" and code.co_filename == where.file
            where = Where(Statement("", (), code.co_filename, line, None), where.up if own else where)
        return where

    def _python_error(self, e, where=None):
        """The AsmError for an exception in the user's Python, which the
        statement at where runs."""
        known = isinstance(e, AsmError)
        if known and e.where:
            return e
        frames = []
        tb = e.__traceback__
        while tb:
            frames.append((tb.tb_frame.f_code, tb.tb_lineno))
            tb = tb.tb_next
        before = where or self._where
        where = self._within(frames, where)
        if isinstance(e, SyntaxError) and e.filename in self._sources:  # in a file that is imported
            where = Where(Statement("", (), e.filename, e.lineno, max((e.offset or 1) - 1, 0)), where)
            return AsmError(f"{type(e).__name__}: {e.msg}", None, where)
        if where is before:
            return e if known else AsmError(trouble(e))
        text = e.text if known else f"{type(e).__name__}: {e}" if str(e) else type(e).__name__
        if isinstance(e, SystemExit):
            text = 'a source cannot end rp6asm; for a mistake write error("message")'
        return AsmError(text, None, where)

    def _complain(self, text):
        """error() in the Python of a source. What has to change is the line
        that used the Python."""
        self._error(str(text), None, self._asked())

    def _warn(self, text, pos=None, where=None):
        """warning() in the Python of a source, and what else gives one."""
        self.warnings.append(self._message("warning", str(text), pos, where or self._asked()))

    def _doubt(self, text, pos):
        """A warning about how the statement is written, given once however
        often it runs."""
        message = self._message("warning", text, pos, self._where)
        if all(message[:3] != m[:3] for m in self.warnings):
            self.warnings.append(message)

    def _asked(self):
        """The Where of the line outside all functions that runs."""
        where = self._here()
        while self._where and where is not self._where and where.up is not self._where.up:
            where = where.up
        return where

    # -- What statements are made with

    def _add(self, item):
        item.where = self._where
        self._segment.items.append(item)
        self._limit(self._segment.items)
        return item

    def _limit(self, made):
        """Stops a source that makes things without end, before the memory
        is full."""
        if len(made) > MAX_ITEMS:
            self._error(f"the source goes on here after {MAX_ITEMS} statements; a loop may have no end")
            raise Endless

    def _later(self, value, item):
        """What item holds for an argument: an expression from a text, or
        any value from Python."""
        if isinstance(value, Known):
            return value
        if isinstance(value, Formula):
            use = self._use(value, item)
            if use.answer is not UNKNOWN:
                use.symbols = ()
                if type(use.answer) is not int:
                    use.symbols = laters(use.answer)
                    if not isinstance(item, Constant):
                        use.answer = frozen(use.answer)
            self._watch(use)
            return use
        for later in laters(value):
            self._watch(later)
        if isinstance(value, Later):
            return value
        return as_symbol(value)

    def _use(self, formula, item, scope=None):
        """A Formula where the program is now, worked out if that can be
        done already."""
        use = Use(self, formula, item, scope or self._scope, self._where)
        self._resolve(use)
        answers = [s.answer for s in use.symbols]
        if any(a is UNKNOWN for a in answers):
            if formula.function is None:
                return use
            if not any(hasattr(a, "__code__") for a in answers) and not any(
                    isinstance(s, Scope) for s in use.symbols):
                # It is worked out later, but with what Python has now.
                use.symbols = [
                    s if a is UNKNOWN else as_symbol(a) for s, a in zip(use.symbols, answers)]
                return use
            # A function of the source runs once, now. What is done with a
            # scope is to ask it for names, which a Use of it can answer.
            answers = [
                self._view(s, ref, use) if a is UNKNOWN else a
                for s, a, ref in zip(use.symbols, answers, formula.refs)]
        use.answer = use.calculate(answers)
        return use

    def _view(self, symbol, ref, use):
        """What Python gets for a symbol that has no value yet."""
        if isinstance(symbol, Later):
            return symbol
        view = Use(self, Formula((ref,), None, 0, ref[2]), use.item, use.scope, use.where)
        self._resolve(view)
        return view

    def _evaluate(self, formula, scope=None):
        """What an expression is worth to Python now: a value, or a Later."""
        if isinstance(formula, Known):
            return formula.value
        use = self._use(formula, None, scope)
        if use.answer is not UNKNOWN:
            self._watch(use)
            return use.answer
        if formula.function is None and not formula.plus and isinstance(use.symbols[0], Later):
            return use.symbols[0]
        return use

    def _seen(self, name, scope, kind=PASSED):
        """What a name of the program is to Python."""
        value = self._evaluate(Formula(((kind, name, None),), None, 0, None), scope)
        if isinstance(value, Use):
            value.where = self._here()
        return value

    def _unsafe(self, name):
        """unsafe(scope.name) in Python, which AsmCalls makes a text."""
        frame = sys._getframe(1)
        return self._seen(name, frame.f_globals["__builtins__"].scope, UNSAFE)

    def _watch(self, later):
        """Something depends on this value, so a name in it that means
        nothing is a mistake."""
        if isinstance(later, (Use, Result)):
            if later.watched:
                return
            later.watched = True
        if isinstance(later, Use):
            self._uses.append(later)
            if any(level is not later.scope for level in later.levels):
                self._open.append(later)
        for s in later.symbols:
            while isinstance(s, Member):
                s, = s.symbols
            if isinstance(s, Later):
                self._watch(s)

    def _decide(self, later, question, first):
        """The answer to a question that Python has about a value. While the
        source runs it is the one that was right for the last run, or first
        if that did not have the value."""
        if not self._running:
            return question(later.value)
        if len(self._decisions) == MAX_QUESTIONS:
            # Only this statement ends: the names further down can be what the loop waits for.
            raise AsmError(f"Python asked for {MAX_QUESTIONS} values here that depend on the program; "
                           "a loop may have no end")
        self._watch(later)
        try:
            answer = question(later.value)
        except Exception:
            answer = first
        self._decisions.append((later, question, answer, self._here()))
        if self._fork:
            self._fork.asked.append((later, question, answer))
            self._fork.keep = True
        return answer

    def _pair(self, made, scope):
        """Finds what the last run made where this Scope or Item is made now,
        in a Scope. A loop that goes on for longer has its last turn."""
        if made in self._twins:
            return
        path = tuple((w.file, w.line) for w in self._here().chain())
        here = self._made.setdefault((scope, path), [])
        here.append(made)
        last = self._last_made.get((self._twins.get(scope), path))
        self._twins[made] = last and last[min(len(here), len(last)) - 1]

    def _before(self, use):
        """The symbols of a Use as the last run left them, which has those
        that are only defined further down too."""
        symbols = []
        for ref, s in zip(use.formula.refs, use.symbols):
            last = None if isinstance(s, Later) or s.settled else self._last(ref, use)
            symbols.append(s if last is None else last)
        return symbols

    def _last(self, ref, use):
        """What a ref stood for at the end of the last run, or None."""
        kind, name, pos = ref
        if kind == HERE:
            item = self._twins.get(use.item)
            return item and Here(item)
        if kind == LOCAL:
            around = use.range
            while around:
                scope = self._twins.get(around.scope)
                last = scope and scope.ranges.get(around.label)
                if last and "@" + name in last.names:
                    return last.names["@" + name]
                around = around.outer
            return None
        if kind == ANONYMOUS:
            scope = self._twins.get(use.scope)
            return scope and self._nameless(name, use, scope)
        base, *members = name.split(".")
        for level in use.scope.levels():
            scope = self._twins.get(level)
            if scope and base in scope.names:
                symbol = scope.names[base]
                for member in members:
                    symbol = symbol.member(member) if isinstance(symbol, Scope) else Member(symbol, member, pos)
                return symbol
        return None

    def _define(self, name, item):
        reserved = cannot_name(name)
        if reserved:
            self._error(reserved)
            return
        local = name[0] == "@"
        if local:
            names = self._scope.range.names
        else:
            names = (self._scope.outside if name in self._where.built else self._scope).names
        if name not in names:
            names[name] = item
            return
        first = names[name].where
        text = f"{name} is already defined "
        if first and (first.file, first.line) == (self._where.file, self._where.line):
            # The same line, which runs a second time.
            up = self._where.up
            if up and up.statement.method == "include":
                before = f", first {first.up.seen_from(up)}" if first.up else ""
                self._error(
                    f"{first.file} is included twice{before}; to let it go in only the first time, "
                    "write .once on a line of its own in that file", None, up)
                return
            again = up and first.up.line != up.line
            text += f"by the use of this {first.up.seen_from(up)}" if again else "by this line, which runs more than once"
        else:
            text += first.seen_from(self._where) if first else "by -D"
        if local:
            text += "; an @name can be used again after the next ordinary label"
        self._error(text)

    # -- Statements

    def _run(self, statements, up=None, filled=None, built=()):
        """Runs Statements. up is the Where that led to them."""
        outer, scope = self._where, self._scope
        for s in statements:
            self._where = Where(s, up, filled, built)
            try:
                getattr(Program, s.method)(self, *s.args)  # not what a subclass has under the name
            except AsmError as e:
                self._error(e.text, e.pos, e.where)
            except Broken:
                pass
            except RecursionError:
                self._scope = scope
                self._error("something here holds itself or calls itself without end")
            except SystemExit as e:
                self._scope = scope
                e = self._python_error(e)
                self._error(e.text, None, e.where)
            except Endless:
                if outer:
                    raise
                self._scope = scope
                self._incomplete = True
        self._where = outer

    def _inside(self, scope, statements, up):
        """Runs Statements where names mean what they mean in a Scope."""
        outer = self._scope
        self._scope = scope
        self._run(statements, up)
        self._scope = outer

    @contextlib.contextmanager
    def _deeper(self, name):
        """Around what a macro or a file does, which can lead to itself."""
        self._depth += 1
        if self._depth > MAX_DEPTH:
            self._error(f"{name} uses itself without end", None, self._where)
            raise Endless
        try:
            yield
        finally:
            self._depth -= 1

    def asm(self, text, /, **names):
        """Assembles a text, in which a name means what it means in the
        Python around the call. The keyword arguments are more names."""
        frame = outside_frame(sys._getframe(1))
        code = frame.f_code
        line, col, step, _ = names.pop(AT, (frame.f_lineno, 0, 1, None))
        place = code.co_filename, line, col, step
        function = code.co_flags & inspect.CO_OPTIMIZED
        if function:
            names = {**frame.f_locals, **names}
        outside = frame.f_globals.get("__builtins__")
        parent = self._outermost
        if isinstance(outside, Outside):
            parent = outside.scope
        else:
            names = {**frame.f_globals, **names}
            names.pop("__builtins__", None)
        if not self._where:
            self._called("_text", (text, names, place), frame)
        elif function:
            # As a macro, it has labels of its own.
            scope = Scope(self, parent, names, None, self._scope, self._scope.outside)
            if self._calls and self._calls[-1][0] is code:
                scope.given = self._calls[-1][1]
            scope.in_string = True
            self._inside(scope, parse(text, *place), self._here().up)
        else:
            self._text(text, names, place, parent)

    def _text(self, text, names, place, parent=None):
        """Runs a text that belongs to the scope that it is in."""
        parent = parent or self._scope
        scope = parent.inner(dict(names), parent.names)
        scope.in_string = True
        self._inside(scope, parse(text, *place), self._here().up)

    @statement
    def source(self, text, file):
        """Assembles the text of a file."""
        self._sources[file] = text
        self._file(file)

    def _file(self, file, up=None):
        """Assembles a file that was read. One with a .once is skipped where
        its names can be seen already."""
        statements = parse(self._sources[file], file)
        body = [s for s in statements if s.method != "_once"]
        if len(body) < len(statements):
            path = os.path.realpath(file)
            scope = self._scope
            while scope:
                if (path, id(scope.names)) in self._once_in:
                    return
                scope = scope.parent
            self._once_in.add((path, id(self._scope.names)))
        self._run(body, up)

    @directive(".once", nothing)
    def _once(self):
        raise AsmError(".once goes in a file, outside its blocks")

    @directive(".include")
    @statement
    def include(self, path, *more):
        """Goes on in another file, whose name begins at this one's folder,
        one of the program's or rp6asm's own."""
        if more:
            raise AsmError(".include takes one file", more[0])
        name, pos = (path, None) if isinstance(path, str) else (self._evaluate(path), path.pos)
        if not isinstance(name, str):
            raise AsmError('.include takes the name of a file: .include "file.asm"', pos)
        folders = os.path.dirname(self._where.file), *self._folders, os.path.dirname(os.path.abspath(__file__))
        files = [os.path.normpath(os.path.join(folder, name)) for folder in folders]
        file = next(filter(os.path.isfile, files), files[0])
        if file not in self._sources:
            try:
                with open(file, encoding="utf-8-sig") as f:
                    self._sources[file] = f.read()
            except UnicodeDecodeError:
                raise AsmError(f"{file} is not a text file in UTF-8", pos) from None
            except OSError as e:
                raise AsmError(f"cannot read {file}: {e.strerror}", pos) from None
        with self._deeper(name):
            self._file(file, self._where)

    def _python(self, code, stored):
        """Lines of Python. stored has the names that they give a value, and
        where."""
        env = self._scope.env
        for name, line in stored.items():
            if isinstance(self._scope.names.get(name), Constant):
                where = Where(Statement("", (), self._where.file, line, None), self._where.up)
                self._changes.setdefault((name, self._scope), where)
        if "__builtins__" not in env:
            env["__builtins__"] = Outside(self._scope)
        try:
            with Fork(self, (self._where.file, self._where.line)):
                exec(code, env)
        except Exception as e:
            self._lost.update(code.co_names)
            raise self._python_error(e) from None

    def _fault(self, text, pos=None, incomplete=False, lost=""):
        """A line that could not be read. lost is text with the names that
        it would have made."""
        self._incomplete |= incomplete
        self._lost.update(WORDS.findall(lost))
        if self._scope.in_string and text == UNCLOSED:
            text += r'; for a \n in the text of an asm(), begin that with r"""'
        raise AsmError(text, pos)

    def _fill(self, text):
        """The text with its { } filled in, their holes for a Statement, and
        the names that they made."""
        if "{" not in text:
            return text, (), ()
        out, end, spans = "", 0, []
        for start, after, formula in template(text):
            out += text[end:start]
            word = self._given_name(formula, self._scope) or self._spelled(self._evaluate(formula), formula)
            spans.append((len(out), start, after))
            out += word
            spans[-1] += (len(out),)
            end = after
        out += text[end:]
        s = self._where.statement
        holes = []
        for start, old_start, old_end, end in spans:
            line = out.count("\n", 0, start)
            new = -out.rfind("\n", 0, start) - 1 if line else s.col
            old = -text.rfind("\n", 0, old_start) - 1 if line else s.col
            holes.append((s.line + line, start + new, end + new, old_start + old, old_end + old))
        built = [m[0] for m in WORDS.finditer(out) if any(m.start() < h[3] and h[0] < m.end() for h in spans)]
        return out, tuple(holes), built

    def _given_name(self, formula, scope):
        """The name that a macro was given for a parameter, or None if that
        is no name of the program. The value of the name plays no part: it
        can be defined further down."""
        if isinstance(formula, Known) or formula.function or formula.plus:
            return None
        name = formula.refs[0][1]
        level = scope.find(name)[1]
        given = level and level.given
        if not given or name not in given.args or level.env[name] is not given.values[name]:
            return None
        arg = given.args[name]
        if isinstance(arg, list) or arg.spread:
            return None
        arg = arg.value
        if isinstance(arg, Formula) and not arg.function and not arg.plus:
            symbol, level = given.scope.find(arg.refs[0][1].split(".")[0])
            if symbol is None or level and arg.refs[0][1].split(".")[0] not in level.env:
                return arg.refs[0][1]
            return self._given_name(arg, given.scope)

    def _spelled(self, value, formula):
        """What { } puts in the text for a value."""
        if isinstance(value, Text):
            return value.text
        if isinstance(value, Use) and value.formula is not formula and value.name:
            return value.name  # an argument that is an opcode or a name to define
        if isinstance(value, Later):
            value = self._decide(value, operator.index, None)
            if value is None:
                raise Broken  # until the next run, which has the value
        if isinstance(value, (int, str)):
            return str(value)
        raise AsmError(f"{{ }} puts in a name or a number, not a {type(value).__name__}", formula.pos)

    def _filled(self, text):
        """A line with { }."""
        new, holes, built = self._fill(text)
        s = self._where.statement
        self._run(parse(new, s.file, s.line, s.col, 1, holes), self._where.up, (template(text), self._scope), built)

    # -- Blocks

    @block(".if")
    def _if_block(self, clauses):
        first = clauses[0][0]
        with Fork(self, (first.file, first.line), clauses) as fork:
            for clause, body in clauses:
                self._where = Where(clause, self._where.up)
                condition = clause.method == "else" or self._evaluate(read_condition(self._fill(clause.text)[0]))
                chosen = bool(condition)
                if not isinstance(condition, Later):
                    fork.asked.append((condition, bool, chosen))
                fork.clauses.append(len(fork.asked) - 1)
                if chosen:
                    self._run(body, self._where.up)
                    break

    @block(".for")
    def _for_block(self, text, body):
        """Runs the body for each value. Every turn has names of its own."""
        target, formula = read_for(self._fill(text)[0])
        outer = self._scope
        turns = stored(target), formula
        with Fork(self, (self._where.file, self._where.line), body):
            values = self._evaluate(formula)
            try:
                values = listed(iter(values))  # the body can change the list
            except TypeError:
                raise AsmError(f"a .for needs a list or a range, not {type(values).__name__}", 0) from None
            for value in values:
                scope = outer.inner()
                scope.turns = turns
                assign(target, value, scope.env)
                self._inside(scope, body, self._where.up)

    @block(".macro")
    def _macro_block(self, text, body):
        filled, _, built = self._fill(text)
        try:
            name, params = read_macro(filled)
        except AsmError:
            self._lost.update(WORDS.findall(text)[:1])
            read_macro(text)  # which has the words as they were written
            raise
        self._where = Where(self._where.statement, self._where.up, None, built)
        if any(word == name for word, *_ in self._unknown):
            self._scope.names.pop(name, None)  # the word was taken for a label
        self._define(name, Macro(name, params, body, self._scope, self._where))

    @block(".scope")
    def _scope_block(self, text, body):
        """Names that are used from outside as scope.name."""
        text, holes, built = self._fill(text)
        name, public = read_scope(text)
        self._where = Where(self._where.statement, self._where.up, None, built)
        scope = self._scope.inner()
        scope.outside = scope
        scope.name, scope.public, scope.where = name, public, self._where
        self._define(name, scope)
        self._inside(scope, body, self._where.up)
        for missing in public or ():
            if scope.member(missing) is None:
                self._error(f"{missing} is not defined in {name}" + near(missing, scope.known()), public[missing])

    # -- Macros

    def _call(self, word, rest):
        """A line whose first word is no instruction: a macro or a function,
        or a mistake."""
        macro = self._macro_for(word, self._scope)
        if macro is None:
            self._no_macro(word, rest)
        elif isinstance(macro, Macro):
            self._use_macro(macro, read_arguments(rest))
        else:
            self._use_function(macro, read_arguments(rest))

    def _macro_for(self, word, scope):
        """The Macro or the function of Python that a word stands for, or
        None."""
        symbol = self._find((PASSED, word, None), scope)[0]
        if isinstance(symbol, Macro):
            return symbol
        if symbol is not None and symbol.answer is not UNKNOWN and symbol is not FUNCTIONS.get(word):
            return symbol.answer if callable(symbol.answer) else None

    def _argument(self, arg):
        """The value of an argument, for Python."""
        if arg.value:
            return self._evaluate(arg.value)
        return Text(self, arg.text, arg.error, self._where)

    def _arguments(self, args):
        """Each Argument with its value. A *list is one for each value."""
        for arg in args:
            value = self._argument(arg)
            if not arg.spread:
                yield arg, value
                continue
            try:
                several = listed(iter(value))
            except TypeError:
                raise AsmError(f"* goes before a list, and {value} is none", arg.pos) from None
            for v in several:
                yield arg, v

    def _use_macro(self, macro, args):
        given, values = {}, {}
        names = list(macro.params)
        rest = names[-1][1:] if names and names[-1][0] == "*" else None
        if rest:
            given[rest], values[rest] = [], []
        for arg, value in self._arguments(args):
            name = arg.name or next((n for n in names if n not in given and n[0] != "*"), None)
            if rest and not name:
                given[rest].append(arg)
                values[rest].append(value)
                continue
            if name not in macro.params:
                text = f"takes no more than {len(names)}:" if names else "takes nothing"
                text = f"has no {name}, only" if name and names else text
                raise AsmError(f"{macro.name} {text}" + (f" {', '.join(names)}" if names else ""), arg.pos)
            if name in given:
                raise AsmError(f"{macro.name} gets {name} twice", arg.pos)
            given[name], values[name] = arg, value
        scope = Scope(self, macro.scope, dict(values), None, self._scope, self._scope.outside)
        scope.given = Given(given, values, self._where, self._scope)
        for name, default in macro.params.items():
            if name not in given and name[0] != "*":
                if default is None:
                    needed = ", ".join(n for n in names if n[0] != "*")
                    raise AsmError(f"{macro.name} needs {needed}, and {name} is missing")
                scope.env[name] = self._evaluate(default, scope)
        with self._deeper(macro.name):
            self._inside(scope, macro.body, self._where)

    def _use_function(self, function, args):
        """A function of Python in the place of an instruction."""
        code = getattr(function, "__code__", None)
        pairs = [*self._arguments(args)]
        values = [v for a, v in pairs if not a.name]
        named = {a.name: v for a, v in pairs if a.name}
        params = code.co_varnames[: code.co_argcount] if code else ()
        self._calls.append((code, Given(
            {**{a.name: a for a in args}, **dict(zip(params, (a for a, _ in pairs if not a.name)))},
            {**named, **dict(zip(params, values))}, self._where, self._scope)))
        try:
            # The same function in each run, and for all its uses.
            place = (code.co_filename, code.co_firstlineno) if code else (self._where.file, self._where.line)
            with self._deeper(function.__name__), Fork(self, place, keep=True):
                function(*values, **named)
        except TypeError as e:
            if e.__traceback__.tb_next:  # it comes from inside the function
                raise self._python_error(e) from None
            raise AsmError(str(e)) from None
        except Exception as e:
            raise self._python_error(e) from None
        finally:
            self._calls.pop()

    def _no_macro(self, word, rest):
        following = re.match(r"\.?\w*", rest)[0].lower()
        if following.lstrip(".") in ("equ", "set"):
            Program.equ(self, word, None)
            raise AsmError(f"write {word} = value")
        if following in OPCODES or is_later(following):
            self._error(f"a label needs its colon; write {word}:")
            Program.label(self, word)
            # The rest of the line, still in its columns.
            s = self._where.statement
            self._run(parse(" " * s.col + rest, s.file, s.line), self._where.up)
            return
        m = re.match(r"(?![azAZ]:)([A-Za-z_]\w*)\s*:(?![-+=])", rest, re.ASCII)
        if m:
            self._fault(f"a label is one word; write {word}_{m[1]}:", None, True)
        lower = word.lower()
        hint = advice(lower) if rest or lower in ELSEWHERE else ""
        label = not rest and lower not in ELSEWHERE
        if label:
            Program.label(self, word)
        self._unknown.append((word, self._scope, self._where, hint, label))

    # -- Statements that add an item

    @statement
    def label(self, name=None):
        """name: or, with no name, an anonymous label."""
        item = self._add(Label(name))
        if name is None:
            self._scope.anonymous.append(item)
            return
        self._define(name, item)
        if name[0] != "@":
            self._scope.end_locals(name)

    def _no_assign(self, name, sign):
        """name += value and the like."""
        if name in self._scope.names and sign[0] in "-+*/%&|^":
            raise AsmError(CHANGED.format(name))
        self._error(f"write {name} = value, with a plain =")
        if name != "*":
            Program.equ(self, name, None)

    @statement
    def equ(self, name, value):
        """name = value. None is a value that could not be read."""
        if isinstance(value, Formula) and not value.function and not value.plus:
            scope = self._symbol(value.refs[0][1], self._scope)
            if isinstance(scope, Scope):  # another name for it
                self._define(name, scope)
                return
        item = self._add(Constant(name))
        try:
            if value is not None:
                item.source = self._later(value, item)
                item.look()
        finally:
            self._define(name, item)

    @statement
    def org(self, address):
        """* = address"""
        item = Origin()
        item.target = self._later(address, item)
        self._add(item)

    @statement
    def op(self, op, operand=Operand("")):
        """An instruction. From Python the operand can be text."""
        if isinstance(operand, str):
            operand = read_operand(operand.strip())
        form, force = operand.form, operand.force
        if form not in OPCODES[op]:
            raise AsmError(self._no_form(op, form), None if form == "" else 0)
        if operand.label:
            if op in JUMPS or not operand.values:
                raise AsmError(f"{op}{' a' if form == 'a' else ''} has no place for a name", 0)
            self._define(operand.label, self._add(Label(operand.label, 1)))
        if op in BRANCHES or form == "n,n":
            if force and not (form == "n,n" and force == "z"):
                raise AsmError(f"{op} takes no {force}: before its address", 0)
            item = Branch(op, form == "n,n")
            *zero_page, target = operand.values
            item.target = self._later(target, item)
            if zero_page:
                item.operand = self._later(zero_page[0], item)
        elif op in JUMPS:
            if force == "z":
                raise AsmError(f"{op} takes no z: before its address", 0)
            item = Jump(op, force)
            item.target = self._later(operand.values[0], item)
        else:
            short, long = OPCODES[op][form]
            if force == "z" and short is None or force == "a" and long is None:
                kind = "zero page" if force == "z" else "absolute"
                raise AsmError(f"{op} {SHOWN[form]} has no {kind} form; leave out the {force}:", 0)
            item = Op(op, form, force)
            if operand.values:
                item.operand = self._later(operand.values[0], item)
        item.segment = self._segment.name
        self._add(item)
        self._first_op = self._first_op or item
        if operand.doubt and "#" in OPCODES[op]:
            self._doubt(*operand.doubt)

    @staticmethod
    def _no_form(op, form):
        """Why op cannot have this form, and the ones it has."""
        if form and form not in SHOWN:
            return (
                f"no instruction has {form.replace('n', 'address')}; through a pointer it is "
                "(address),y or (address,x)"
            )
        forms = [f for f in OPCODES[op] if f]
        if not forms:
            return f"{op} takes no operand"
        if form == "n,n":
            return f"after the comma in {op}'s operand comes x or y"
        shown = ", ".join(f"{op} {SHOWN[f]}" for f in forms)
        if form == "":
            return f"{op} needs an operand: {shown}"
        return f"there is no {op} {SHOWN[form]}; there is {shown}"

    def _data(self, unit, args):
        item = Data(unit)
        item.values = [self._later(v, item) for v in args]
        self._add(item)

    @directive(".byte")
    @statement
    def byte(self, *args):
        """Numbers, texts, bytes, and lists of them."""
        self._data(1, args)

    @directive(".word")
    @statement
    def word(self, *args):
        """Two bytes for each number, low byte first."""
        self._data(2, args)

    @directive(".dword")
    @statement
    def dword(self, *args):
        """Four bytes for each number, low byte first."""
        self._data(4, args)

    @directive(".res")
    @statement
    def res(self, count, *fill):
        """count bytes, of 0 or of the value given."""
        if len(fill) > 1:
            raise AsmError(".res takes a count and at most one value to fill with", fill[1])
        item = Space()
        item.count = self._later(count, item)
        item.fill = self._later(fill[0] if fill else 0, item)
        self._add(item)

    @directive(".assert")
    @statement
    def assert_(self, condition, *message):
        """A mistake unless the condition is true in the finished program."""
        if len(message) > 1:
            raise AsmError(".assert takes a condition and at most one message", message[1])
        item = Check()
        item.condition = self._later(condition, item)
        item.message = self._later(message[0] if message else "this is not true", item)
        self._add(item)

    def instructions(self):
        """Every Instruction of the finished program, for a script that
        looks for something in it."""
        self.build()
        return (i for i in self._items() if isinstance(i, Instruction))

    @addresses
    def cycles(self, start, end):
        """The least and the most cycles, .min and .max, of the instructions
        from start up to end, each run once. In decimal mode every adc and
        sbc takes one more."""
        if self._running:
            return Cycles(Duration(self, (start, end), 0), Duration(self, (start, end), 1))
        return self._time(start, end)

    def _time(self, start, end):
        """The Cycles between two addresses, while the source runs those of
        the last run."""
        start, end = self._stretch("cycles", start, end)
        if self._clock is None:
            items = self._last_items if self._running else self._items()
            found = sorted(
                ((i.addr, i.cycles) for i in items if isinstance(i, Instruction)), key=operator.itemgetter(0))
            self._clock = [addr for addr, _ in found], [
                [0, *itertools.accumulate(cycles[i] for _, cycles in found)] for i in (0, 1)]
        addrs, totals = self._clock
        first, last = bisect.bisect_left(addrs, start), bisect.bisect_left(addrs, end)
        return Cycles(*(total[last] - total[first] for total in totals))

    @addresses
    def size(self, start, end):
        """The bytes from start up to end."""
        if laters((start, end)):
            return Result(self.size, start, end)
        start, end = self._stretch("size", start, end)
        return end - start

    @staticmethod
    def _stretch(name, start, end):
        """The two addresses that cycles() and size() get."""
        start, end = number(start, None), number(end, None)
        if end < start:
            raise AsmError(f"{name}() goes from ${start:04X} to ${end:04X}, which is before it")
        return start, end

    # What Python calls them in the message for a wrong argument.
    for method, name in (_complain, "error"), (_warn, "warning"), (_unsafe, "unsafe"):
        method.__qualname__ = name
    del method, name

    # -- What names mean

    def _symbol(self, name, scope):
        """What a name stands for in a Scope, or None."""
        return self._find((NAME, name, None), scope)[0]

    def _find(self, ref, scope, use=None):
        """What a ref stands for as far as the source has run, or None, and
        the Scope that has it. With the Scope of the Use itself this is
        final; from any other, a nearer name can still take its place."""
        kind, name, _ = ref
        if kind in (NAME, UNSAFE, CALLED, PASSED):
            base, *members = name.split(".")
            symbol, level = scope.find(base, kind == CALLED)
            # (is: to ask a Later for its truth is a question to the program.)
            if base in FUNCTIONS and (symbol is None or kind == CALLED and isinstance(symbol, Constant)):
                symbol, level = FUNCTIONS[base], kind == CALLED and scope
            if kind == NAME and not level and not members:
                symbol = None  # a function here is a name that the program defines later, or a mistake
            if members and symbol is not None:
                symbol = self._member(symbol, base, members, ref, scope)
            return symbol, None if symbol is None else level
        if kind == LOCAL:
            name = "@" + name
            return use.range.find(name), name in use.range.names and scope
        if kind == HERE:
            use.item = use.item or self._add(Label(None))
            if self._running:
                self._pair(use.item, scope)
            return Here(use.item), scope
        symbol = self._nameless(name, use, scope)
        return symbol, symbol and scope

    @staticmethod
    def _nameless(name, use, scope):
        """The anonymous label of a Scope that a :+ or :- in a Use means, or
        None."""
        count = int(name[1:])
        index = use.anonymous + (count - 1 if name[0] == "p" else -count)
        return scope.anonymous[index] if 0 <= index < len(scope.anonymous) else None

    def _member(self, symbol, base, members, ref, scope):
        """What symbol.member stands for, or None."""
        for member in members:
            if isinstance(symbol, Scope):
                found = symbol.member(member)
                private = symbol.public is not None and member not in symbol.public
                if private and found and ref[0] != UNSAFE and symbol not in scope.levels():
                    raise AsmError(
                        f"{member} is private to {base}; to use it all the same, write unsafe({ref[1]})", ref[2])
                if found is None:
                    return None
                symbol = found
            elif isinstance(symbol, Use) and symbol.name:
                # The argument of a macro, say: the name is found where that was written.
                formula = Formula(((ref[0], f"{symbol.name}.{member}", ref[2]),), None, 0, ref[2])
                symbol = self._use(formula, None, symbol.scope)
            else:
                symbol = Member(symbol, member, ref[2])
            base += "." + member
        return symbol

    def _resolve(self, use):
        """Finds what the names in a Use stand for, as far as the source has
        run."""
        use.symbols, use.levels = [], []
        for ref in use.formula.refs:
            symbol, level = self._find(ref, use.scope, use)
            use.symbols.append(MISSING if symbol is None else symbol)
            use.levels.append(level)
        use.found = use.symbols

    # -- From items to bytes

    def build(self):
        """Gives every name its value and every item its bytes. Raises
        BuildError with all the mistakes."""
        if self.pieces is None:
            if self._settle() and self._fits():
                self._encode()
            self._check()
        return self

    def _check(self):
        """Raises BuildError if there were mistakes."""
        if self.errors:
            raise BuildError(self._in_order(self.errors + self.warnings))

    def _in_order(self, messages):
        """Messages, each once, by the line of the main source that led
        there."""
        files = list(self._sources)
        order = {f: i for i, f in enumerate(files)}
        once = {m[:4]: m for m in reversed(messages)}
        return sorted(once.values(), key=lambda m: (order.get(m.top[0], len(files)), m.top, m))

    def _items(self):
        for segment in self._segments.values():
            yield from segment.items

    def _settle(self):
        """Lays the program out. If that shows that Python got a wrong
        answer about a value, the source runs again, and gets its answers
        from the values that are known now. Returns whether the layout has
        an end."""
        tried = []  # the answers in each run, which are all that can make it another program
        foreseen = True
        changes = collections.Counter()  # by line, the wrong ones in all the runs
        while True:
            self._running = False
            self._stand = None
            self._bind()
            laid_out = self._layout()
            self._stand = object()
            wrong = []
            for later, question, answer, where in self._decisions:
                try:
                    if question(later.value) != answer:
                        wrong.append((where, answer))
                        changes[where.file, where.line] += 1
                except Broken:
                    pass
                except AsmError as e:
                    self._error(e.text, later if e.pos is None else e.pos, e.where or where)
                except Exception as e:
                    self._error(trouble(e), later, where)
            if not wrong:
                return laid_out
            answers = [answer for _, _, answer, _ in self._decisions]
            again = answers in tried
            if again and not foreseen or len(tried) + 1 == MAX_RUNS:
                where, answer = wrong[0]
                self.errors = []
                text = "this value never settles: what the source makes of it changes it"
                if isinstance(answer, bool):
                    text = "this condition contradicts itself: taken as true it comes out false, and as false true"
                if not again:
                    where, answer = max(wrong, key=lambda w: changes[w[0].file, w[0].line])
                    what = "condition" if isinstance(answer, bool) else "value"
                    line = strip_comment(self._line(where)).strip()
                    text = f"this {what} still changes after the source ran {MAX_RUNS} times; " \
                        f"define what it depends on further up: {line}"
                self._error(text, None, where)
                return False
            tried.append(answers)
            # What _foresee() expects can be wrong each time. Without it the
            # same answers twice show that the source has no end.
            foreseen = not again
            if foreseen:
                self._foresee()
            self._begin(True)
            self._start(self._log)

    def _foresee(self):
        """Moves everything to about where it will be when each Fork goes the
        way that it should. It is only for the guesses of the next run.
        Without it an .if that depends on the size of another waits a run
        for it, and a chain of them as many runs."""
        now = {}
        for fork in self._forks:
            size = fork.size()
            for key in fork.keys():
                self._sizes[key] = size if now.setdefault(key, size) == size else None  # it varies
        loose = [i for i in self._items() if i.loose]
        constants = [i for i in self._items() if isinstance(i, Constant) and not i.settled]
        for _ in range(50 if self._forks else 0):
            for fork in self._forks:
                with contextlib.suppress(Exception):
                    fork.room.size = 0
                    turn = fork.turn()
                    if turn:
                        fork.room.size = self._size_after(fork, *turn) - fork.size()
            self._stand = object()
            moved, _ = self._place()
            for constant in constants:
                constant.work_out()
            self._stand = object()
            if not self._measure(loose, False) and not moved:
                break

    def _size_after(self, fork, i, answer):
        """About the bytes of a Fork whose answer i is this one: as many as
        when that was last so, or else what its statements look like."""
        place, answers = fork.keys()[i]
        size = self._sizes.get((place, (*answers, repr(answer))))
        if size is not None:
            return size
        here = (fork.items or [fork.room])[0].addr
        if i in fork.clauses:
            way = fork.clauses.index(i) + (not answer)
            return self._expected(fork.body[way][1], fork.scope, here) if way < len(fork.body) else 0
        if fork.body:  # of a .for, which asks for its list or for the number in a range()
            before, turns = (a if isinstance(a, int) else len(a) for a in (fork.asked[i][2], answer))
            return fork.size() * turns // before if before else turns * self._expected(fork.body, fork.scope, here)
        return fork.size()

    def _expected(self, statements, scope, here, depth=0):
        """About the bytes of Statements that did not run, at an address."""
        start = here
        for s in statements if depth < 9 else ():
            with contextlib.suppress(Exception):
                if s.method == "op":
                    op, form = s.args[0], s.args[1].form if len(s.args) > 1 else ""
                    here += 1 if form in ("", "a") else 2 if op in JUMPS or OPCODES[op][form][1] is None else 3
                elif s.method in UNITS:
                    data = Data(UNITS[s.method])
                    here += sum(data.count(v.value if isinstance(v, Known) else 0) for v in s.args)
                elif s.method == "res":
                    here += self._worth(s.args[0], scope, here)
                elif s.method == "_if_block":
                    for clause, body in s.args[0]:
                        chosen = True
                        with contextlib.suppress(Exception):
                            chosen = clause.method == "else" or self._worth(read_condition(clause.text), scope, here)
                        if chosen:
                            here += self._expected(body, scope, here, depth + 1)
                            break
                elif s.method == "_for_block":
                    turns = len(self._worth(read_for(s.args[0])[1], scope, here))
                    here += turns * self._expected(s.args[1], scope, here, depth + 1)
                elif s.method == "_call":
                    macro = self._macro_for(s.args[0], scope)
                    if isinstance(macro, Macro):
                        here += self._expected(macro.body, macro.scope, here, depth + 1)
                    else:
                        place = macro.__code__.co_filename, macro.__code__.co_firstlineno
                        here += self._sizes.get((place, ())) or 0
        return here - start

    def _worth(self, formula, scope, here):
        """The value of an expression in a line that did not run."""
        if isinstance(formula, Known):
            return formula.value
        values = [here if ref[0] == HERE else solid(self._find(ref, scope)[0].value) for ref in formula.refs]
        return formula.function(*values) if formula.function else values[0] + formula.plus

    def _bind(self):
        """Finds what each name in an expression means now that the program
        has all its names."""
        reported = set()
        for word, scope, where, hint, label in self._unknown:
            if word in self._lost:
                continue
            with contextlib.suppress(AsmError):
                if self._macro_for(word, scope) is not None:
                    self._error(f"{word} is only defined further down; a macro comes before its first use", None, where)
                    continue
            hint = hint or self._near(CALLED, word, [
                *OPCODES, *(n for s in scope.levels() for n in s.names if isinstance(s.names[n], Macro))])
            if label:
                hint += f"{'' if hint else ';'} {'If' if hint else 'if'} it is a label, it needs its colon: {word}:"
            self._error(f"{word} is not an instruction{hint}", None, where)
        for use in self._open:
            for i, ref in enumerate(use.formula.refs):
                old, level = use.found[i], use.levels[i]
                if level is use.scope:
                    continue
                kind, name, pos = ref
                try:
                    symbol = self._find_again(ref, use, old, level)
                except AsmError as e:
                    self._error(e.text, e.pos, use.where)
                    continue
                if use.answer is UNKNOWN:
                    if symbol is not old:
                        use.symbols[i] = symbol
                    # One report for each name, at its first use, and for each place in the source.
                    keys = {(kind, name, id(use.range if kind == LOCAL else use.scope)), (id(use.where.statement), pos)}
                    if symbol is MISSING and not self._incomplete and not keys & reported:
                        reported |= keys
                        if name.split(".")[0] not in self._lost:
                            self._error(self._not_found(kind, name, use), pos, use.where)
                elif symbol is not old and old is not MISSING:
                    self._error(
                        f"{name} is used here with the value from outside, but it is defined "
                        f"{symbol.where.seen_from(use.where)} too; define that one before this line", pos, use.where)
        for scope in self._scopes:
            for name in scope.env.keys() & scope.names.keys():
                value = scope.env[name]
                if not callable(value) or isinstance(value, Later):
                    self._check_clash(name, scope)
                elif isinstance(scope.names[name], Macro) and getattr(value, "__self__", None) is not self:
                    self._error(f"{name} is a .macro and a def too; give one of them another name",
                               None, scope.names[name].where)

    def _find_again(self, ref, use, old, level):
        """What a ref stands for in the end: what it did, unless a nearer
        Scope has the name now."""
        kind, name, _ = ref
        if kind in (LOCAL, ANONYMOUS):
            return self._find(ref, use.scope, use)[0] or MISSING
        if kind == CALLED and old is not MISSING:
            return old
        base, *members = name.split(".")
        for scope in use.scope.levels():
            if scope is level:
                break
            if base in scope.names:
                return self._member(scope.names[base], base, members, ref, use.scope) or MISSING
        return old

    def _check_clash(self, name, scope):
        """A name of the program that is a variable of Python too: nobody
        can know which one a use of it means."""
        clashes = [
            (use, ref[2]) for use in self._uses for ref, level in zip(use.formula.refs, use.levels)
            if level is scope and ref[1].split(".")[0] == name]
        if not clashes:
            return
        use, pos = clashes[0]
        if (name, scope) in self._changes:
            self._error(CHANGED.format(name), None, self._changes[name, scope])
        else:
            first = scope.names[name].where
            place = first.seen_from(use.where) if first else "by -D"
            self._error(
                f"{name} is a name of the program, defined {place}, and a variable "
                "of Python too; give one of them another name", pos, use.where)
        for use, _ in clashes:  # what they lead to is no news
            use.answer = UNKNOWN
            use.symbols = [MISSING] * len(use.formula.refs)

    def _order(self, symbols):
        """The Constants among the symbols and all that those need, each
        after the ones it needs itself, and the rings of those that need
        each other."""
        out = []
        rings = []
        doing = []  # each needs the one after it
        done = {}  # by id, since a Later is equal to nothing: False for those in doing
        for root in symbols:
            path = [root]
            while path:
                symbol = path[-1]
                if id(symbol) in done:
                    path.pop()
                    if not done[id(symbol)]:
                        done[id(symbol)] = True
                        doing.pop()
                        if isinstance(symbol, Constant):
                            out.append(symbol)
                    continue
                done[id(symbol)] = False
                doing.append(symbol)
                for needed in symbol.symbols:
                    if id(needed) not in done:
                        path.append(needed)
                    elif not done[id(needed)]:
                        start = next(i for i, s in enumerate(doing) if s is needed)
                        rings.append([s for s in doing[start:] if isinstance(s, Constant)])
        return out, rings

    def _constants(self):
        """The constants that the source left open, in the order to work them
        out."""
        found = [i for i in self._items() if isinstance(i, Constant) and not i.settled]
        out, rings = self._order(found)
        for ring in rings:
            first = min(ring, key=found.index)
            i = ring.index(first)
            others = [c.name for c in ring[i + 1 :] + ring[:i]]
            through = f", through {', '.join(others)}" if others else ""
            self._error(f"the value of {first.name} depends on itself{through}", first.source.pos, first.where)
            for constant in ring:
                constant.source = MISSING
        return out

    def _near(self, kind, word, words):
        """near(), but only for as many words as there are errors shown: it
        takes long."""
        key = kind, word
        if key not in self._hints:
            self._hints[key] = near(word, words) if len(self._hints) < MAX_ERRORS else ""
        return self._hints[key]

    def _not_found(self, kind, name, use):
        """Why a name means nothing."""
        if kind == ANONYMOUS:
            sign, way = ("+", "after") if name[0] == "p" else ("-", "before")
            count = int(name[1:])
            many = "is no : label" if count == 1 else f"are not {count} : labels"
            return f":{sign * count} finds nothing: there {many} {way} this line"
        if kind == LOCAL:
            name = "@" + name
            for r in use.scope.ranges.values():
                if name in r.names:
                    line = r.names[name].where.line
                    return f"{name} on line {line} cannot be seen from here; an @name lasts until the next ordinary label"
            return f"{name} is not defined" + self._near(kind, name, [n for r in use.scope.ranges.values() for n in r.names])
        if kind == CALLED:
            prefix = PREFIX_FOR.get(name.lower())
            functions = [n for s in use.scope.levels() for n in s.env if callable(s.env[n])]
            if name in functions:
                return f"{name} is only defined further down; a def comes before its first use"
            if hasattr(builtins, name):
                return f"{name}() cannot be used in an expression; call a def that uses it"
            hint = f"; write {prefix}value" if prefix else self._near(kind, name, [*FUNCTIONS, *functions])
            return f"there is no function {name}{hint}"
        if name.lower() in ("x", "y", "a"):
            return f"the register {name} cannot be used here"
        base, dot, member = name.rpartition(".")
        scope = self._symbol(base, use.scope) if dot else None
        if isinstance(scope, Scope):
            return f"{base} has no {member}" + self._near(kind, member, scope.known())
        name = name.split(".")[0]
        found = FUNCTIONS.get(name) or use.scope.find(name)[0]
        if isinstance(found, Known) and callable(found.value):
            return f"{name} is a function of Python, not a value"
        if found is None and any(name in s.env for s in use.scope.levels()):
            return f"{name} is a variable where this macro is used; give it to the macro as an argument"
        if re.search(rf"\bfor\b.*\b{name}\b.*\bin\b", use.where.statement.text):
            return f"{name} is not known yet: {{ }} is filled in before the line runs; use a .for"
        for other in self._scopes:
            if name in other.names:
                place = other.names[name].where.seen_from(use.where)
                hint = f"; write {other.name}.{name}" if other.name else ""
                return f"{name} {place} cannot be seen from here{hint}"
        return f"{name} is not defined" + self._near(
            kind, name, [n for s in use.scope.levels() for n in [*s.names, *s.env]])

    def _layout(self):
        """Sizes the items, again and again until nothing changes. Sizes can
        first go both ways; then instructions only grow, which has an end.
        Returns whether it reached one."""
        moving = []
        for constant in self._constants():
            constant.work_out()
            if not constant.settled:
                moving.append(constant)
        growing = False
        rounds = 0  # since an instruction last grew
        culprits = []
        others = set()  # the other items that changed, each of which may wait for the next
        loose = list(self._items())
        while rounds <= 50 + len(others):
            moved, changed = self._place()
            for constant in moving:
                constant.work_out()
            changed += self._measure(loose, growing)
            if len(loose) and not rounds and not growing:
                loose = [i for i in loose if i.loose]
            if not moved and not changed and growing:
                return True
            culprits = changed or culprits
            rounds += 1
            if not growing and (rounds > 8 or not moved and not changed):
                growing, rounds = True, 0
            elif growing:
                grown = [i for i in changed if isinstance(i, (Op, Jump))]
                if grown:
                    rounds = 0
                others.update(i for i in changed if i not in grown)
        for item in culprits[:3]:
            self._error(
                "the program cannot be laid out: this depends on an address "
                "that it moves itself, and never settles", 0, item.where)
        return False

    def _place(self):
        """Gives the items their addresses, one after the other. Returns
        whether one moved, and the Origins that lead elsewhere now."""
        moved = False
        changed = []
        self._clock = None
        for segment in self._segments.values():
            addr = segment.start
            for item in segment.items:
                if item.addr != addr:
                    item.addr = addr
                    moved = True
                if isinstance(item, Origin):
                    addr = item.leads_to(addr)
                    if item.to != addr:
                        item.to = addr
                        changed.append(item)
                else:
                    addr += item.size
        return moved, changed

    def _measure(self, items, growing):
        """Sizes the items with these addresses. Returns those that
        changed."""
        resized = []
        for item in items:
            try:
                size = item.measure(growing)
            except Exception:
                continue  # encode() reports it, if it lasts
            if size != item.size:
                item.size = size
                resized.append(item)
        return resized

    def _fits(self):
        """Whether everything lies below $10000. If not, only that is worth
        a message: each name up there would give one more."""
        for item in self._items():
            if item.size and item.addr + item.size > 0x10000 and 0 <= item.addr <= 0x10000:
                if not self.errors:
                    self._error("the program goes past $FFFF, the last address, here", None, item.where)
                return False
        return True

    def _encode(self):
        """Makes the pieces: runs of bytes with no "* =" between them."""
        pieces = []
        sound = True
        for segment in self._segments.values():
            piece = None
            for item in segment.items:
                data = b""
                try:
                    data = item.encode()
                except Broken:
                    sound = False
                except AsmError as e:
                    self._error(e.text, e.pos, e.where or item.where)
                except RecursionError:
                    self._error("this value depends on itself, or on too long a chain of others", 0, item.where)
                except Exception as e:
                    self._error(trouble(e), 0, item.where)
                sound = sound and len(data) == item.size
                if isinstance(item, Origin):
                    piece = None
                elif data:
                    if piece is None:
                        piece = (item.addr, bytearray(), item.where)
                        pieces.append(piece)
                    piece[1].extend(data)
        assert sound or self.errors, "bytes are missing and no mistake was reported"
        self._check_overlap(pieces)
        if not self.errors:
            self.pieces = [(addr, bytes(data)) for addr, data, _ in pieces]

    def _check_overlap(self, pieces):
        last = None
        for piece in sorted(pieces, key=lambda p: p[0]):
            if last and piece[0] < last[0] + len(last[1]):
                # Blame the one that comes later in the source.
                first, second = sorted((last, piece), key=pieces.index)
                self._error(
                    f"the bytes from here, ${second[0]:04X} to ${second[0] + len(second[1]) - 1:04X}, "
                    f"overlap those from ${first[0]:04X} to ${first[0] + len(first[1]) - 1:04X} "
                    f"that begin {first[2].seen_from(second[2])}", None, second[2])
            if not last or piece[0] + len(piece[1]) > last[0] + len(last[1]):
                last = piece

    # -- Results

    def value(self, name):
        """The value of a name in the finished program."""
        self.build()
        return self._symbol(name, self._outermost).value

    def rom(self):
        """The program as a ROM. It starts at the name start or, with none,
        at the first instruction in the source, unless the program fills in
        the reset vector itself."""
        self.build()
        rom = ROM()
        for addr, data in self.pieces:
            rom.add_binary_data(data, addr)
        vector = [a for a in (0xFFFC, 0xFFFD) if a in rom.data]
        if not vector:
            rom.add_reset_vector(self._entry())
        elif len(vector) == 1:
            half = next(i for i in self._items() if i.addr <= vector[0] < i.addr + i.size)
            self._error("the reset vector is two bytes, at $FFFC and $FFFD, and this gives only one", None, half.where)
            self._check()
        return rom

    def _entry(self):
        """The address where the program begins."""
        # A mistake of the whole program is shown at the first line.
        top = next((Where(Statement("", (), f, 1)) for f in self._sources), None)
        start = self._names.get("start")
        if start:
            pos = start.source.pos if isinstance(start, Constant) and start.where else None
            try:
                return address(start.value, pos, None)
            except AsmError as e:
                self._error(f"start is where the program begins, and {e.text}", pos, start.where or top)
        elif self._first_op:
            return self._first_op.addr
        else:
            self._error("there is nothing to run: the program has no instructions", None, top)
        self._check()

    def write(self, path):
        """Writes the ROM and, beside it, the .sym file with its names. The
        warnings go to stderr."""
        rom = self.rom()
        for line in report(self._in_order(self.warnings)):
            print(line, file=sys.stderr)
        rom.write(path)
        Symbols.write(os.path.splitext(path)[0] + ".sym", self.symbols())

    def symbols(self):
        """The Lines of the .sym file: a label is an address and a constant
        a define, as from C."""
        self.build()
        lines = []

        def add(names, before):
            for name, item in names.items():
                if isinstance(item, Scope):
                    if item.name != name:
                        continue  # another name for one that is there
                    add(item.names, f"{before}{name}.")
                elif not isinstance(item, Macro) and isinstance(item.value, int):
                    kind = "address" if isinstance(item, Label) else "define"
                    lines.append(Symbols.Line(before + name, kind, int(item.value), None, None, None))

        add(self._names, "")
        return lines

    def listing(self, file):
        """The source of a file with the address, the bytes and the cycles
        of each line. The lines of an included file follow its .include."""
        self.build()
        return "\n".join(self._listed(file, [(i, [*i.where.chain()][::-1]) for i in self._items()])).rstrip("\n") + "\n"

    def _listed(self, file, items):
        """The lines for a file. items has each Item with the Wheres that
        led to it, from the outermost on."""
        lines, included = collections.defaultdict(list), collections.defaultdict(list)
        for item, path in items:
            # What a macro makes belongs to the line that uses it.
            i = next((i for i, w in enumerate(path) if w.file == file), None)
            if i is None:
                continue
            if path[i].statement.method == "include":
                included[path[i].line].append((item, path[i + 1 :]))
            elif not isinstance(item, (Constant, Origin, Check, Room)):
                lines[path[i].line].append(item)
        out = []
        text = self._sources.get(file) or "".join(linecache.getlines(file))
        for n, source in enumerate(text.rstrip("\n").split("\n"), 1):
            shown = self._shown(lines[n]) or [""]
            out.append(f"{shown[0]:<30}{source}".rstrip())
            out += [s.rstrip() for s in shown[1:]]
            if included[n]:
                out += self._listed(included[n][0][1][0].file, included[n])
        return out

    @staticmethod
    def _shown(items):
        """The address, bytes and cycles of the Items of one line, in rows."""
        runs = []  # the bytes that lie together
        for item in items:
            if not runs or item.addr != runs[-1][0] + len(runs[-1][1]):
                runs.append((item.addr, bytearray()))
            runs[-1][1].extend(item.encode())
        times = [i.cycles for i in items if isinstance(i, Instruction)]
        width = 4 if times else 8  # leaves room for the cycles
        rows = [
            f"{addr + i:04X}  {data[i : i + width].hex(' ').upper()}"
            for addr, data in runs for i in range(0, len(data) or 1, width)]
        if times:
            rows[0] = f"{rows[0]:<19}{Cycles(*map(sum, zip(*times)))}"
        elif len(rows) > 2 and all(isinstance(i, (Space, Label)) for i in items):
            rows[1:] = ["      ..."]
        return rows


# ---- The command


def define_argument(text):
    """NAME=value, where the value is an expression. NAME alone is 1."""
    name, sign, given = text.partition("=")
    if not re.fullmatch(r"[A-Za-z_]\w*", name, re.ASCII):
        raise argparse.ArgumentTypeError(f"{name!r} is not a name")
    if cannot_name(name):
        raise argparse.ArgumentTypeError(cannot_name(name))
    try:
        value = Program()._evaluate(read_value(given if sign else "1"))
    except AsmError as e:
        raise argparse.ArgumentTypeError(f"{text}: {e.text}")
    if isinstance(value, Later):
        raise argparse.ArgumentTypeError(f'{given} is not a number; for text write {name}=\'"{given}"\'')
    return name, value


def clash(source, outputs):
    """What is wrong with the names of the files to write, or None."""
    for i, path in enumerate(outputs):
        if os.path.exists(path) and os.path.samefile(path, source):
            return f"{path}: error: this would overwrite the source; give another name with -o"
        if path in outputs[:i]:
            return f"{path}: error: two files would get this name; give another with -o"


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog="rp6asm.py", description="Assembles a program for the Picocomputer 6502.")
    parser.add_argument("source", help="the program, as hello.asm")
    parser.add_argument("-o", dest="out", metavar="FILE", help="the ROM to write; hello.rp6502 if not given")
    parser.add_argument("-D", dest="defines", metavar="NAME=value", type=define_argument,
                        action="append", default=[], help="define a constant")
    parser.add_argument("-I", dest="folders", metavar="FOLDER", action="append", default=[],
                        help="look here too for files to .include or import")
    parser.add_argument("-l", dest="listing", action="store_true",
                        help="also write a listing, hello.lst: each line with its address and bytes")
    args = parser.parse_args(argv)
    out = args.out or os.path.splitext(args.source)[0] + ".rp6502"
    base = os.path.splitext(out)[0]
    gc.disable()  # a fifth of the time, and it finds next to nothing
    program = Program(*args.folders, **dict(args.defines))
    try:
        with open(args.source, encoding="utf-8-sig") as f:  # some editors begin a file with a mark
            text = f.read()
        problem = clash(args.source, [out, base + ".sym"] + [base + ".lst"] * args.listing)
        if problem:
            print(problem, file=sys.stderr)
            return 1
        program.source(text, args.source)
        program.write(out)
        if args.listing:
            with open(base + ".lst", "w", encoding="utf-8") as f:
                f.write(program.listing(args.source))
    except BuildError as e:
        print(e, file=sys.stderr)
        return 1
    except UnicodeDecodeError:
        print(f"{args.source}: error: this is not a text file in UTF-8", file=sys.stderr)
        return 1
    except OSError as e:
        print(f"{e.filename}: error: {e.strerror}", file=sys.stderr)
        return 1
    except KeyboardInterrupt as e:
        where = program._python_error(e).where or program._where
        if where:
            print(*report([program._message("error", "stopped here", None, where)]), sep="\n", file=sys.stderr)
        return 130
    return 0


if __name__ == "__main__":
    sys.modules["rp6asm"] = sys.modules["__main__"]  # one copy, for a source that imports it
    sys.exit(main())
