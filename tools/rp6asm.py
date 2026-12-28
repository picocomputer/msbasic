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
values afterwards, in build(), which lays the items out until nothing moves."""

# Keep this file working on Python 3.9 for macOS.

import argparse
import ast
import bisect
import difflib
import keyword
import os
import re
import sys
import unicodedata
import warnings

from rp6502 import ROM, Symbols

DEFAULT_ADDRESS = 0x0200
MAX_ERRORS = 20


# ---- Errors


class AsmError(Exception):
    """A mistake in a source. pos is an offset into the statement's text,
    or None for the statement's first word."""

    def __init__(self, text, pos=None):
        super().__init__(text)
        self.text = text
        self.pos = pos


class Broken(Exception):
    """A value that is missing because of a mistake reported elsewhere."""


class Unsettled(Exception):
    """A value that is not known until the whole source has run."""


class BuildError(Exception):
    """Every mistake found. errors is a list of (file, line, column, text)."""

    def __init__(self, errors):
        self.errors = errors
        lines = ["%s:%d:%d: error: %s" % e for e in errors[:MAX_ERRORS]]
        if len(errors) > MAX_ERRORS:
            lines.append(f"and {len(errors) - MAX_ERRORS} more errors")
        super().__init__("\n".join(lines))


def near(word, words):
    """The end of a message: the known word that this one may be."""
    same = [w for w in words if w.lower() == word.lower()]
    swapped = [w for w in words if sorted(w) == sorted(word)]
    alike = [w for w in words if abs(len(w) - len(word)) <= 2]
    close = same or swapped or difflib.get_close_matches(word, alike, 1, 0.6)
    return f"; did you mean {close[0]}?" if close else ""


def both(value):
    """A number as people read it and as assembly writes it."""
    if abs(value) >> 64:
        return f"a number of {value.bit_length()} bits"
    return f"{value} (${value:X})" if value > 9 else str(value)


# ---- Instructions
#
# An instruction has forms, named by how its operand is written; n is an
# address. Each form has a zero page opcode, an absolute one after a slash,
# or both.

OPCODES = {}


def _opcodes():
    forms = "a # n n,x n,y (n,x) (n),y (n)".split()
    table = """
        adc  .  69 65/6D 75/7D /79   61  71 72
        and  .  29 25/2D 35/3D /39   21  31 32
        cmp  .  C9 C5/CD D5/DD /D9   C1  D1 D2
        eor  .  49 45/4D 55/5D /59   41  51 52
        lda  .  A9 A5/AD B5/BD /B9   A1  B1 B2
        ora  .  09 05/0D 15/1D /19   01  11 12
        sbc  .  E9 E5/ED F5/FD /F9   E1  F1 F2
        sta  .  .  85/8D 95/9D /99   81  91 92
        asl  0A .  06/0E 16/1E .     .   .  .
        lsr  4A .  46/4E 56/5E .     .   .  .
        rol  2A .  26/2E 36/3E .     .   .  .
        ror  6A .  66/6E 76/7E .     .   .  .
        inc  1A .  E6/EE F6/FE .     .   .  .
        dec  3A .  C6/CE D6/DE .     .   .  .
        bit  .  89 24/2C 34/3C .     .   .  .
        cpx  .  E0 E4/EC .     .     .   .  .
        cpy  .  C0 C4/CC .     .     .   .  .
        ldx  .  A2 A6/AE .     B6/BE .   .  .
        ldy  .  A0 A4/AC B4/BC .     .   .  .
        stx  .  .  86/8E .     96    .   .  .
        sty  .  .  84/8C 94    .     .   .  .
        stz  .  .  64/9C 74/9E .     .   .  .
        tsb  .  .  04/0C .     .     .   .  .
        trb  .  .  14/1C .     .     .   .  .
        jmp  .  .  /4C   .     .     /7C .  /6C
        jsr  .  .  /20   .     .     .   .  ."""
    for row in table.strip().splitlines():
        op, *cells = row.split()
        entry = OPCODES[op] = {}
        for form, cell in zip(forms, cells):
            if cell != ".":
                short, _, long = cell.partition("/")
                entry[form] = (
                    int(short, 16) if short else None,
                    int(long, 16) if long else None,
                )
        if "a" in entry:  # "asl" alone is "asl a"
            entry[""] = entry["a"]
    alone = """
        brk 00 clc 18 cld D8 cli 58 clv B8 dex CA dey 88 inx E8 iny C8 nop EA
        pha 48 php 08 phx DA phy 5A pla 68 plp 28 plx FA ply 7A rti 40 rts 60
        sec 38 sed F8 sei 78 stp DB tax AA tay A8 tsx BA txa 8A txs 9A tya 98
        wai CB""".split()
    for op, code in zip(alone[::2], alone[1::2]):
        OPCODES[op] = {"": (int(code, 16), None)}
    OPCODES["brk"]["#"] = (0x00, None)  # a byte for the interrupt handler to read
    for bit in range(8):
        OPCODES[f"rmb{bit}"] = {"n": (0x07 + 16 * bit, None)}
        OPCODES[f"smb{bit}"] = {"n": (0x87 + 16 * bit, None)}
        OPCODES[f"bbr{bit}"] = {"n,n": (0x0F + 16 * bit, None)}
        OPCODES[f"bbs{bit}"] = {"n,n": (0x8F + 16 * bit, None)}
    for op, code in BRANCHES.items():
        OPCODES[op] = {"n": (code, None)}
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
    "endscope": ".end", "endproc": ".end", "endrepeat": ".end",
    "proc": ".scope", "repeat": ".for i in range(count)", "dc": ".byte or .word",
    "fcb": ".byte", "fdb": ".word", "align": ".res -* % 256 to go on at a multiple of 256",
}  # fmt: skip

# Words of other assemblers that nothing replaces, and why.
NEEDLESS = {
    word: why
    for words, why in (
        ("export import exportzp importzp global globalzp autoimport",
         "every name in the program can be used everywhere"),
        ("setcpu cpu p02 pc02 psc02", "the processor is always the 65C02"),
        ("code data rodata bss zeropage", "* = address says where the next bytes go"),
        ("incbin", "bytes from a file are not supported yet"),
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
    if "." + word in DIRECTIVES or "." + word in LATER:
        return f"; write .{word}"
    return ""


# ---- Expressions
#
# An expression is Python's, with a few spellings of its own. It is cut into
# tokens, those are written as Python, and Python compiles a function of the
# program names in it. A name in that function starts with a Greek letter
# for what it is. Program names are ASCII, so nothing can clash.

NAME, LOCAL, ANONYMOUS, HERE, CALLED = "λαβγδ"


class Known:
    """A value that does not depend on the program."""

    __slots__ = ("value", "pos")
    symbols = ()
    settled = True

    def __init__(self, value, pos=0):
        self.value = value
        self.pos = pos


# Python's functions that an expression can use.
FUNCTIONS = {
    f.__name__: Known(f)
    for f in (
        abs, all, any, bin, bool, bytes, chr, dict, divmod, enumerate, filter,
        float, hex, int, isinstance, len, list, map, max, min, oct, ord, pow,
        range, repr, reversed, round, set, sorted, str, sum, tuple, zip,
    )
}  # fmt: skip

# What other assemblers call the prefixes.
PREFIX_FOR = {
    "lo": "<", "low": "<", "lobyte": "<", "hi": ">", "high": ">", "hibyte": ">",
    "bank": "^", "bankbyte": "^",
}  # fmt: skip


def _low(value):
    return value & 0xFF


def _high(value):
    return value >> 8 & 0xFF


def _bank(value):
    return value >> 16 & 0xFF


PREFIXES = {"<": _low, ">": _high, "^": _bank}
GLOBALS = {"__builtins__": {}, **{f.__name__: f for f in PREFIXES.values()}}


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
    __slots__ = ("kind", "text", "pos", "python")

    def __init__(self, kind, text, pos, python=None):
        self.kind = kind  # number, text, name, local, anonymous, here, word, prefix or op
        self.text = text
        self.pos = pos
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
PLAIN = {'“': '"', '”': '"', "‘": "'", "’": "'"}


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
            elif word in "([{":
                opened.append((word, start))
            elif word in CLOSERS:
                if not opened:
                    raise AsmError(f"this {word} has no {CLOSERS[word]} before it", start)
                if opened[-1][0] != CLOSERS[word]:
                    raise AsmError(f"this {opened[-1][0]} is closed by a {word}", opened[-1][1])
                opened.pop()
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
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")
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
            kind = "word"
            is_value = word in ("None", "True", "False")
        if after_value and is_value and word not in CLOSERS:
            if not (kind == "text" and out[-1].kind == "text"):
                raise AsmError(
                    f"did not expect {word} after {out[-1].text}; "
                    "an operator or a comma is missing", start)
        out.append(Token(kind, word, start, python))
        after_value = is_value
    if opened:
        raise AsmError(f"this {opened[-1][0]} is never closed", opened[-1][1])
    return out


def unreadable(text, pos):
    """The error for text that starts no token."""
    pos = SPACE.match(text, pos).end()
    char = text[pos]
    if char == '"':
        return AsmError('this text has no closing "', pos)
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
    depth = 0
    for t in tokens:
        if t.kind == "op":
            depth += (t.text in "([{") - (t.text in ")]}")
            if t.text == "," and not depth:
                parts.append([])
                ends.append(t.pos)
                continue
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

        def visit_Name(self, node, kind=NAME):
            if node.id not in self.own:
                if node.id[0] not in (LOCAL, ANONYMOUS, HERE):
                    node.id = kind + node.id
                refs.setdefault(node.id, (node.id[0], node.id[1:], token_at(node.col_offset).pos))
            return node

        def visit_Call(self, node):
            called = isinstance(node.func, ast.Name)
            node.func = self.visit_Name(node.func, CALLED) if called else self.visit(node.func)
            node.args = [self.visit(a) for a in node.args]
            node.keywords = [self.visit(k) for k in node.keywords]
            return node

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

    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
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
            raise AsmError(f"cannot read this expression at {t.text}{hint}", t.pos) from None
        except (RecursionError, MemoryError):
            raise AsmError("this expression is too long for Python", tokens[0].pos) from None
    pos = tokens[0].pos
    if not refs:
        try:
            value = function()
        except Exception as e:
            raise AsmError(f"cannot work this out: {e}", pos) from None
        if isinstance(value, (int, float, str, bytes)):
            return Known(value, pos)
    return Formula(tuple(refs.values()), function, 0, pos)


def stored(tree):
    """The names that a part of an expression gives a value."""
    return {n.id for n in ast.walk(tree) if isinstance(n, ast.Name)}


def read_value(text):
    """The Known or Formula for a text that is one expression."""
    return expression(tokenize(text), len(text))


def kept(value):
    """The value as something that can be read again and again: Python's map,
    zip and the like are empty after the first time."""
    if hasattr(value, "__next__"):
        value = list(value)
    if isinstance(value, (list, tuple)):
        inside = [kept(v) for v in value]
        if any(new is not old for new, old in zip(inside, value)):
            return type(value)(inside)
    return value


# Everything that has a value has it in .value. .settled is whether it is the
# same wherever the program's items lie.


class Later:
    """A Formula where it stands in the program: its names mean what they
    mean there. Program.resolve() finds them."""

    __slots__ = ("formula", "item", "scope", "locals", "anonymous", "symbols")

    def __init__(self, formula, item, scope):
        self.formula = formula
        self.item = item
        self.scope = scope
        self.locals = scope.locals
        self.anonymous = len(scope.anonymous)  # how many came before
        self.symbols = ()  # what refs stand for, in their order

    @property
    def pos(self):
        return self.formula.pos

    @property
    def settled(self):
        return all(s.settled for s in self.symbols)

    @property
    def value(self):
        f = self.formula
        if f.function is None:
            value = self.symbols[0].value
            return value + f.plus if f.plus else value
        return kept(f.function(*[s.value for s in self.symbols]))


class Missing:
    """Stands for a value that a mistake, reported already, left out."""

    pos = 0
    symbols = ()
    settled = False

    @property
    def value(self):
        raise Broken


MISSING = Missing()


class Here:
    """* in an expression: the address of the item that it is in."""

    __slots__ = ("item",)
    settled = False

    def __init__(self, item):
        self.item = item

    @property
    def value(self):
        return self.item.addr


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
        self.addr = DEFAULT_ADDRESS
        self.size = 0
        self.where = None

    def measure(self, growing):
        """The size with the addresses of the moment. When growing, an
        instruction may no longer shrink, so that the layout ends."""
        return self.size

    def encode(self):
        """The bytes, or b"" for an item that has none."""
        return b""


class Label(Item):
    __slots__ = ("name",)
    settled = False

    def __init__(self, name):
        super().__init__()
        self.name = name

    @property
    def value(self):
        return self.addr


class Constant(Item):
    """name = value. Program.order() says when each is worked out, so that
    one constant never has to ask another to do it."""

    __slots__ = ("name", "source", "settled", "result")

    def __init__(self, name, source=MISSING):
        super().__init__()
        self.name = name
        self.source = source  # stays MISSING when its line has a mistake
        self.settled = False
        self.result = MISSING

    @property
    def value(self):
        return self.result.value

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
            return number(self.target.value, self.target.pos)
        except Exception:
            return addr  # encode() reports it

    def encode(self):
        address(self.target.value, self.target.pos, None)
        return b""


class Op(Item):
    """An instruction. short and long are its zero page and absolute
    opcodes, None where it has none."""

    __slots__ = ("op", "form", "short", "long", "operand")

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

    def measure(self, growing):
        if self.short is None or self.long is None or growing and self.size == 3:
            return self.size
        return 2 if 0 <= self.operand.value < 0x100 else 3

    def encode(self):
        if self.size == 1:
            return bytes([self.short])
        value, pos = self.operand.value, self.operand.pos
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


class Branch(Item):
    """beq and its like, and bbr and bbs, which also have a zero page
    operand."""

    __slots__ = ("op", "operand", "target")

    def __init__(self, op, bit_test):
        super().__init__()
        self.op = op
        self.size = 3 if bit_test else 2
        self.operand = None

    def encode(self):
        out = [OPCODES[self.op]["n,n" if self.operand else "n"][0]]
        if self.operand:
            value = number(self.operand.value, self.operand.pos)
            if not 0 <= value <= 0xFF:
                raise AsmError(f"{both(value)} is not in zero page, and {self.op} reaches only there", self.operand.pos)
            out.append(value)
        distance = address(self.target.value, self.target.pos) - self.addr - self.size
        if not -128 <= distance <= 127:
            raise AsmError(self.too_far(distance), self.target.pos)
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


class Jump(Item):
    """jeq and its like: a branch, or the opposite branch over a jmp. It never
    shrinks again, so in rare layouts it stays long where a branch would
    reach."""

    __slots__ = ("op", "target", "always")

    def __init__(self, op, force):
        super().__init__()
        self.op = op
        self.always = force == "a"
        self.size = 5 if self.always else 2

    def measure(self, growing):
        # Until the rest has settled a distance means nothing, and a jump
        # that grew for nothing would stay long.
        if not growing or self.size == 5:
            return self.size
        return 2 if -128 <= self.target.value - self.addr - 2 <= 127 else 5

    def encode(self):
        target = address(self.target.value, self.target.pos)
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

    def measure(self, growing):
        return sum(self.count(v.value) for v in self.values)

    def count(self, value):
        if isinstance(value, int):
            return self.unit
        if isinstance(value, (str, bytes)):
            return len(value)
        return sum(map(self.count, value))

    def encode(self):
        out = bytearray()
        for v in self.values:
            self.put(out, v.value, v.pos)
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


class Space(Item):
    """.res."""

    __slots__ = ("count", "fill")

    def measure(self, growing):
        count = number(self.count.value, self.count.pos)
        if not 0 <= count <= 0x10000:
            raise AsmError(f"{both(count)} is not a size; they go from 0 to $10000", self.count.pos)
        return count

    def encode(self):
        return fit(self.fill.value, 1, self.fill.pos) * self.measure(True)


# ---- Statements
#
# parse() turns text into Statements: the name of a Program method and its
# arguments. It knows nothing of the program, so its results are kept by
# text and shared.


class Statement:
    """line counts from 0. start is the column of the first word, col the
    column of text, which is what follows that word."""

    __slots__ = ("method", "args", "line", "start", "col", "text")

    def __init__(self, method, args, line, start, col, text):
        self.method = method
        self.args = args
        self.line = line
        self.start = start
        self.col = col
        self.text = text


class Where:
    """A statement's place: the file and the line where its text begins."""

    __slots__ = ("file", "first", "statement")

    def __init__(self, file, first, statement):
        self.file = file
        self.first = first
        self.statement = statement

    @property
    def line(self):
        return self.first + self.statement.line

    def place(self, pos):
        """(file, line, column) of a position in the statement's text."""
        s = self.statement
        if pos is None:
            return self.file, self.line, s.start + 1
        above = s.text.count("\n", 0, pos)
        if above:
            return self.file, self.line + above, pos - s.text.rfind("\n", 0, pos)
        return self.file, self.line, s.col + pos + 1

    def seen_from(self, other):
        """This place in a message that is shown at another."""
        return f"on line {self.line}" if self.file == other.file else f"at {self.file}:{self.line}"


DIRECTIVES = {}  # a dot word: its method and what reads its arguments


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


# Milestones 2 and 3. A block goes on to its .end.
LATER_BLOCKS = {".if", ".for", ".macro", ".scope", ".in"}
LATER = LATER_BLOCKS | {
    ".elif", ".else", ".end", ".region", ".window", ".segment", ".include", ".assert", ".asset",
}  # fmt: skip

# A lone ' is a slip or in a comment, so only one character goes between two.
QUOTED = r""""(?:\\.|[^"\\\n])*"|\b[rRbBfFuU]{1,2}'(?:\\.|[^'\\\n])*'|'(?:\\.[^'\n]*|[^'\\\n])'"""
COMMENT = re.compile(f";|{QUOTED}", re.ASCII)
STRINGS = re.compile(QUOTED, re.ASCII)
LABEL = re.compile(r"\s*(@?[A-Za-z_]\w*|):(?!=)", re.ASCII)
ASSIGN = re.compile(r"\s*(\*|@?[A-Za-z_]\w*)\s*(:=|\?=|==|[-+*/%&|^]=|=)\s*", re.ASCII)
WORD = re.compile(r"\s*([.@]?[A-Za-z_]\w*)\s*", re.ASCII)
ASSEMBLY = re.compile(
    rf"\s*(?:\.\w|(?:{'|'.join(OPCODES)})(?:\s*$|\s+(?![-+*/%&|^]?=)))", re.ASCII | re.IGNORECASE)
# A name with a character that names cannot have, or a space, and a colon.
BAD_LABEL = re.compile(r"""\s*(?=[^\W\d]|@)([^\s:;=,"'()\[\]{}#$]+)(\s*):(?![-+=])""")
# A second instruction or dot word after a whole operand, or after a colon.
SECOND = re.compile(
    rf"""(?:^\s*:|[\w)\]"]\s*:|[\w)\]"]\s)\s*((?:{'|'.join(op for op in OPCODES if op != 'and')})(?![\w:])|\.[a-z]+)""",
    re.ASCII | re.IGNORECASE)
OPERAND_LABEL = re.compile(r"(?![aAzZ]:)@?[A-Za-z_]\w*:(?![-+])", re.ASCII)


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
    text = STRINGS.sub("", text)
    return sum(map(text.count, "([{")) > sum(map(text.count, ")]}"))


def crowded(text, error):
    """The error to report for an operand or arguments that cannot be read:
    another instruction on the line explains it better than what the error
    says."""
    m = SECOND.search(STRINGS.sub(lambda m: '"' * len(m[0]), text))
    return AsmError("one instruction goes on each line", m.start(1)) if m else error


_parsed = {}


def parse(text):
    """The Statements of a text."""
    if text not in _parsed:
        _parsed[text] = Parser(text).out
    return _parsed[text]


class Parser:
    def __init__(self, text):
        self.lines = text.split("\n")
        self.next = 0  # the line after the ones that were read
        self.out = []
        while self.next < len(self.lines):
            self.next += 1
            self.read(self.next - 1, strip_comment(self.lines[self.next - 1]))

    def add(self, method, args, line, start, col=0, text=""):
        self.out.append(Statement(method, args, line, start, col, text))

    def read(self, n, code):
        """One line, and the ones it goes on in."""
        pos = 0
        name = None
        while True:
            m = LABEL.match(code, pos)
            if m and not keyword.iskeyword(m[1]):
                name = m[1]
                self.add("label", (name or None,), n, m.start(1))
            else:
                m = ":" in code and BAD_LABEL.match(code, pos)
                if not m or keyword.iskeyword(m[1]) or m[1].lower() in OPCODES or ASSIGN.match(code, pos):
                    break
                name = m[1]
                if re.fullmatch(r"@?\w+", name, re.ASCII):
                    self.add("label", (name,), n, m.start(1))
                    text = f"no space goes before the colon; write {name}:"
                    self.add("fault", (text,), n, m.start(1))
                else:
                    text = f"{name} cannot be a name; names have only the letters A to Z, digits and _"
                    self.add("fault", (text, None, True), n, m.start(1))
            pos = m.end()
        pos = SPACE.match(code, pos).end()
        if pos == len(code):
            return
        m = ASSIGN.match(code, pos)
        if m:
            self.assign(n, code, m)
            return
        m = WORD.match(code, pos)
        if not m:
            self.add("fault", (self.bad_start(code[pos:], name),), n, pos)
            return
        word = m[1]
        start, col = m.start(1), m.end()
        if word[0] == ".":
            self.dot_word(n, word.lower(), start, col, code)
        elif word.lower() in OPCODES:
            rest = code[col:]
            try:
                self.add("op", (word.lower(), read_operand(rest)), n, start, col, rest)
            except AsmError as e:
                e = crowded(rest, e)
                self.add("fault", (e.text, e.pos), n, start, col, rest)
        elif keyword.iskeyword(word) or code[m.end(1) :].startswith("("):
            self.add("fault", (f"lines of Python, such as this {word}, are not supported yet", None, True), n, start)
            self.skip_python(code)
        else:
            self.add("call", (word, code[col:]), n, start, col, code[col:])

    @staticmethod
    def bad_start(code, name):
        """The message for a line that starts with no word. name is its
        label."""
        char = code[0]
        if char == "{":
            return "{ } in a name is not supported yet"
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
        try:
            if sign != "=":
                raise AsmError(f"write {name} = value, with a plain =")
            value = read_value(text)
        except AsmError as e:
            self.add("fault", (e.text, e.pos), n, start, col, text)
        if name != "*":
            self.add("equ", (name, value), n, start, col, text)
        elif value:
            self.add("org", (value,), n, start, col, text)

    def dot_word(self, n, word, start, col, code):
        text = self.whole(code, col)
        if word in DIRECTIVES:
            method, read = DIRECTIVES[word]
            try:
                self.add(method, read(text), n, start, col, text)
            except AsmError as e:
                e = crowded(text, e)
                self.add("fault", (e.text, e.pos), n, start, col, text)
        elif word in LATER:
            self.add("fault", (f"{word} is not supported yet", None, True), n, start)
            if word in LATER_BLOCKS:
                self.skip_block()
        else:
            hint = advice(word[1:]) or near(word, [*DIRECTIVES, *LATER])
            self.add("fault", (f"there is no {word}{hint}",), n, start)

    def skip_block(self):
        depth = 1
        for n in range(self.next, len(self.lines)):
            m = WORD.match(strip_comment(self.lines[n]))
            word = m[1].lower() if m else ""
            depth += (word in LATER_BLOCKS) - (word == ".end")
            if not depth:
                self.next = n + 1
                return

    def skip_python(self, code):
        """Skips what belongs to a line of Python: deeper lines down to the
        first of assembly, and those of a text in triple quotes."""
        indent = len(code) - len(code.lstrip())
        quoted = code.count('"""') % 2
        while self.next < len(self.lines):
            line = self.lines[self.next]
            if not quoted and line.strip():
                if len(line) - len(line.lstrip()) <= indent or ASSEMBLY.match(line):
                    return
            quoted ^= line.count('"""') % 2
            self.next += 1


class Operand:
    """An instruction's operand as written. force is z or a."""

    __slots__ = ("form", "force", "values")

    def __init__(self, form, force=None, values=()):
        self.form = form
        self.force = force
        self.values = values


_operands = {"": Operand("")}


def read_operand(text):
    if text not in _operands:
        _operands[text] = _operand(text)
    return _operands[text]


def _operand(text):
    if text[0] in "!|":
        raise AsmError(f"there is no {text[0]} before an address; a: forces an absolute one, as in a:$12", 0)
    if text[0] == ".":
        size = re.match(r"\.\w*", text)[0]
        raise AsmError(f"leave out {size}; before an address z: forces zero page, and a: absolute", 0)
    if re.fullmatch(r"-+|\++", text):
        raise AsmError(f"write :{text} for the : label {'after' if text[0] == '+' else 'before'} this line", 0)
    if re.fullmatch(r"@?[A-Za-z_]\w*:", text, re.ASCII) and text.lower() not in ("a:", "z:"):
        raise AsmError(f"the colon goes only where the label is defined; write {text[:-1]}", len(text) - 1)
    if OPERAND_LABEL.match(text):
        raise AsmError("a label on an operand is not supported yet", 0)
    if text[0] == "#":
        parts = split(tokenize(text, 1), len(text))
        if len(parts) > 1:
            raise AsmError("nothing can follow a # value", parts[0][1])
        return Operand("#", None, [expression(*parts[0])])
    tokens = tokenize(text)
    first = tokens[0]
    if len(tokens) == 1 and first.text in ("a", "A"):
        return Operand("a")
    force = None
    if re.match("[azAZ]:", text) and len(tokens) > 1 and tokens[1].text == ":":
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
    if len(main) > 1 and main[0].text == "(" and closes(main) == len(main) - 1:
        inner = split(main[1:-1], main[-1].pos)
        form = "(n)"
        if len(inner) == 2 and len(inner[1][0]) == 1 and inner[1][0][0].text.lower() in ("x", "y"):
            form = f"(n,{inner[1][0][0].text.lower()})"
        elif len(inner) > 1:
            raise AsmError("inside the brackets only x can follow the comma: (address,x)", inner[0][1])
        main = inner[0][0]
    values = [expression(main, parts[0][1])]
    if not index:
        return Operand(form, force, values)
    if len(index) == 1 and index[0] in ("x", "y"):
        return Operand(f"{form},{index[0]}", force, values)
    if len(index) == 1 and form in ("n", "(n)"):  # for bbr and bbs
        return Operand("n,n", force, values + [expression(*parts[1])])
    raise AsmError("this comma does not belong here; an operand has one index, x or y", parts[-2][1])


def closes(tokens):
    """The index of the token that closes the bracket at the first."""
    depth = 0
    for i, t in enumerate(tokens):
        if t.kind == "op":
            depth += (t.text in "([{") - (t.text in ")]}")
        if not depth:
            return i


# ---- The program


class Segment:
    """Items that lie one after the other."""

    def __init__(self, name, start):
        self.name = name
        self.start = start
        self.items = []


class Scope:
    """What names mean in a part of the program. One that is not found here
    is looked for in the parent."""

    __slots__ = ("parent", "names", "locals", "ranges", "anonymous")

    def __init__(self, parent=None):
        self.parent = parent
        self.names = {}
        self.locals = {}  # the @names since the last ordinary label
        self.ranges = [self.locals]
        self.anonymous = []

    def find(self, name):
        scope = self
        while scope:
            if name in scope.names:
                return scope.names[name]
            scope = scope.parent

    def end_locals(self):
        self.locals = {}
        self.ranges.append(self.locals)


class Program:
    """A program being assembled. The keyword arguments are constants for
    it, as -D gives them on the command line."""

    def __init__(self, **defines):
        self.defines = defines
        self.clear()

    def clear(self):
        """Forgets all that was assembled, so that the source can run again."""
        self.segments = {"CODE": Segment("CODE", DEFAULT_ADDRESS)}
        self.segment = self.segments["CODE"]
        self.scope = self.outermost = Scope()
        self.laters = []
        self.errors = []
        self.incomplete = False  # something was skipped, which may hold names
        self.where = None
        self.sources = {}
        self.first_op = None
        self.pieces = None  # (address, bytes) after build()
        for name, value in self.defines.items():
            self.names[name] = Constant(name, Known(kept(value)))

    @property
    def names(self):
        """What can be named from everywhere."""
        return self.outermost.names

    # -- What statements are made with

    def error(self, text, pos=None, where=None):
        self.errors.append((where or self.here()).place(pos) + (text,))

    def here(self):
        """The Where of the statement that runs: for a call from Python, the
        line of the call."""
        if self.where:
            return self.where
        frame = sys._getframe(1)
        while frame.f_code.co_filename == __file__:
            frame = frame.f_back
        return Where(frame.f_code.co_filename, frame.f_lineno, Statement("", (), 0, 0, 0, ""))

    def add(self, item):
        item.where = self.here()
        self.segment.items.append(item)
        return item

    def later(self, value, item):
        """What item holds for an argument: an expression from a text, or
        any value from Python."""
        if isinstance(value, Known):
            return value
        if not isinstance(value, Formula):
            return Known(kept(value))
        later = Later(value, item, self.scope)
        self.laters.append(later)
        return later

    def now(self, value):
        """What an expression is worth while the source still runs. Raises
        Unsettled if that takes an address or a name that is not defined
        yet."""
        if not isinstance(value, Formula):
            return value.value if isinstance(value, Known) else value
        later = Later(value, None, self.scope)
        self.resolve(later)
        for constant in self.order(later.symbols)[0]:
            constant.work_out()
        if not later.settled:
            raise Unsettled
        try:
            return later.value
        except (AsmError, Broken):
            raise
        except Exception as e:
            raise AsmError(f"cannot work this out: {e}", later.pos) from None

    def define(self, name, item):
        reserved = cannot_name(name)
        if reserved:
            self.error(reserved)
            return
        names = self.scope.locals if name[0] == "@" else self.scope.names
        if name not in names:
            names[name] = item
            return
        first = names[name].where
        text = f"{name} is already defined "
        text += first.seen_from(self.here()) if first else "by -D"
        if name[0] == "@":
            text += "; an @name can be used again after the next ordinary label"
        self.error(text)

    # -- Statements

    def asm(self, text, file=None, line=1):
        """Runs a text. line is the number of its first line. A text with no
        file is in the source that makes this call."""
        if file is None:
            where = self.here()
            file, line = where.file, where.line
        else:
            self.sources.setdefault(file, text)
        self.run(parse(text), file, line)

    def run(self, statements, file, line):
        outer = self.where
        for s in statements:
            self.where = Where(file, line, s)
            try:
                getattr(self, s.method)(*s.args)
            except AsmError as e:
                self.error(e.text, e.pos)
        self.where = outer

    def fault(self, text, pos=None, incomplete=False):
        """A line that could not be read."""
        self.incomplete |= incomplete
        raise AsmError(text, pos)

    def label(self, name=None):
        """name: or, with no name, an anonymous label."""
        item = self.add(Label(name))
        if name is None:
            self.scope.anonymous.append(item)
            return
        self.define(name, item)
        if name[0] != "@":
            self.scope.end_locals()

    def equ(self, name, value):
        """name = value. None is a value that could not be read."""
        item = self.add(Constant(name))
        if value is not None:
            item.source = self.later(value, item)
        self.define(name, item)

    def org(self, address):
        """* = address"""
        item = self.add(Origin())
        item.target = self.later(address, item)

    def op(self, op, operand=Operand("")):
        """An instruction. From Python the operand can be text."""
        if isinstance(operand, str):
            operand = read_operand(operand.strip())
        form, force = operand.form, operand.force
        if form not in OPCODES[op]:
            raise AsmError(self.no_form(op, form), None if form == "" else 0)
        if op in BRANCHES or form == "n,n":
            if force and not (form == "n,n" and force == "z"):
                raise AsmError(f"{op} takes no {force}: before its address", 0)
            item = Branch(op, form == "n,n")
            *zero_page, target = operand.values
            item.target = self.later(target, item)
            if zero_page:
                item.operand = self.later(zero_page[0], item)
        elif op in JUMPS:
            if force == "z":
                raise AsmError(f"{op} takes no z: before its address", 0)
            item = Jump(op, force)
            item.target = self.later(operand.values[0], item)
        else:
            short, long = OPCODES[op][form]
            if force == "z" and short is None or force == "a" and long is None:
                kind = "zero page" if force == "z" else "absolute"
                raise AsmError(f"{op} {SHOWN[form]} has no {kind} form; leave out the {force}:", 0)
            item = Op(op, form, force)
            if operand.values:
                item.operand = self.later(operand.values[0], item)
        self.add(item)
        self.first_op = self.first_op or item

    @staticmethod
    def no_form(op, form):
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

    def call(self, word, rest):
        """A line whose first word is no instruction. Macros will be here."""
        following = re.match(r"\.?\w*", rest)[0].lower()
        if following.lstrip(".") in ("equ", "set"):
            self.equ(word, None)
            raise AsmError(f"write {word} = value")
        if following in OPCODES or following in DIRECTIVES or following in LATER:
            self.error(f"a label needs its colon; write {word}:")
            self.label(word)
            # The rest of the line, still in its columns.
            s = self.where.statement
            self.run(parse(" " * s.col + rest), self.where.file, self.where.line)
            return
        m = re.match(r"(?![azAZ]:)([A-Za-z_]\w*)\s*:(?![-+=])", rest, re.ASCII)
        if m:
            self.fault(f"a label is one word; write {word}_{m[1]}:", None, True)
        text = f"{word} is not an instruction"
        lower = word.lower()
        if rest or lower in ELSEWHERE:
            hint = advice(lower) or near(lower, OPCODES)
        else:
            self.label(word)
            hint = near(lower, OPCODES)
            hint += f"{'' if hint else ';'} {'If' if hint else 'if'} it is a label, it needs its colon: {word}:"
        raise AsmError(text + hint)

    def data(self, unit, args):
        item = self.add(Data(unit))
        item.values = [self.later(v, item) for v in args]

    @directive(".byte")
    def byte(self, *args):
        """Numbers, texts, bytes, and lists of them."""
        self.data(1, args)

    @directive(".word")
    def word(self, *args):
        """Two bytes for each number, low byte first."""
        self.data(2, args)

    @directive(".dword")
    def dword(self, *args):
        """Four bytes for each number, low byte first."""
        self.data(4, args)

    @directive(".res")
    def res(self, count, *fill):
        """count bytes, of 0 or of the value given."""
        if len(fill) > 1:
            raise AsmError(".res takes a count and at most one value to fill with", fill[1].pos)
        item = self.add(Space())
        item.count = self.later(count, item)
        item.fill = self.later(fill[0] if fill else 0, item)

    # -- From items to bytes

    def build(self):
        """Gives every name its value and every item its bytes. Raises
        BuildError with all the mistakes."""
        if self.pieces is None:
            self.bind()
            if self.layout() and self.fits():
                self.encode()
            self.check()
        return self

    def check(self):
        """Raises BuildError if there were mistakes."""
        if self.errors:
            files = list(self.sources)
            order = {f: i for i, f in enumerate(files)}
            raise BuildError(sorted(set(self.errors), key=lambda e: (order.get(e[0], len(files)), e)))

    def items(self):
        for segment in self.segments.values():
            yield from segment.items

    def bind(self):
        """Finds what each name in an expression refers to."""
        reported = set()
        for later in self.laters:
            for kind, name, pos in self.resolve(later):
                # One report for each name, at its first use.
                key = (kind, name, kind == LOCAL and id(later.locals))
                if key not in reported and not self.incomplete:
                    reported.add(key)
                    self.error(self.not_found(kind, name, later), pos, later.item.where)

    def resolve(self, later):
        """Finds the symbols of a Later among the names defined so far.
        Returns the refs that are not there."""
        refs = later.formula.refs
        found = [self.find(kind, name, later) for kind, name, _ in refs]
        later.symbols = [s or MISSING for s in found]
        return [ref for ref, s in zip(refs, found) if not s]

    def find(self, kind, name, later):
        if kind == NAME:
            return later.scope.find(name) or FUNCTIONS.get(name)
        if kind == CALLED:
            # A label sum: leaves the function sum() alone.
            symbol = later.scope.find(name)
            return FUNCTIONS.get(name) or (symbol if isinstance(symbol, Constant) else None)
        if kind == LOCAL:
            return later.locals.get("@" + name)
        if kind == HERE:
            return Here(later.item)
        count = int(name[1:])
        index = later.anonymous + (count - 1 if name[0] == "p" else -count)
        labels = later.scope.anonymous
        return labels[index] if 0 <= index < len(labels) else None

    def order(self, symbols):
        """The Constants among the symbols and all that those need, each
        after the ones it needs itself, and the rings of those that need
        each other."""
        out = []
        rings = []
        doing = []  # each needs the one after it
        done = {}  # False for those in doing
        for root in symbols:
            path = [root] if isinstance(root, Constant) else []
            while path:
                constant = path[-1]
                if constant in done:
                    path.pop()
                    if not done[constant]:
                        done[constant] = True
                        doing.pop()
                        out.append(constant)
                    continue
                done[constant] = False
                doing.append(constant)
                if isinstance(constant.source, Later):
                    self.resolve(constant.source)
                for needed in constant.source.symbols:
                    if not isinstance(needed, Constant):
                        continue
                    if needed not in done:
                        path.append(needed)
                    elif not done[needed]:
                        rings.append(doing[doing.index(needed) :])
        return out, rings

    def constants(self):
        """The constants in the order to work them out."""
        found = [*self.names.values(), *(i for i in self.items() if isinstance(i, Constant))]
        out, rings = self.order(found)
        for ring in rings:
            first = min(ring, key=found.index)
            i = ring.index(first)
            others = [c.name for c in ring[i + 1 :] + ring[:i]]
            through = f", through {', '.join(others)}" if others else ""
            self.error(f"the value of {first.name} depends on itself{through}", first.source.pos, first.where)
        for constant in {c for ring in rings for c in ring}:
            constant.source = MISSING
        return out

    def not_found(self, kind, name, later):
        if kind == ANONYMOUS:
            sign, way = ("+", "after") if name[0] == "p" else ("-", "before")
            count = int(name[1:])
            many = "is no : label" if count == 1 else f"are not {count} : labels"
            return f":{sign * count} finds nothing: there {many} {way} this line"
        if kind == LOCAL:
            name = "@" + name
            for names in later.scope.ranges:
                if name in names:
                    line = names[name].where.line
                    return f"{name} on line {line} cannot be seen from here; an @name lasts until the next ordinary label"
            return f"{name} is not defined" + near(name, [n for names in later.scope.ranges for n in names])
        if kind == CALLED:
            prefix = PREFIX_FOR.get(name.lower())
            hint = f"; write {prefix}value" if prefix else near(name, FUNCTIONS)
            return f"there is no function {name}{hint}"
        if name.lower() in ("x", "y", "a"):
            return f"the register {name} cannot be used here"
        return f"{name} is not defined" + near(name, self.names)

    def layout(self):
        """Sizes the items, again and again until nothing changes. Sizes can
        first go both ways; then instructions only grow, which has an end.
        Returns whether it reached one."""
        moving = []
        for constant in self.constants():
            constant.work_out()
            if not constant.settled:
                moving.append(constant)
        growing = False
        rounds = 0  # since an instruction last grew
        culprits = []
        others = set()  # the other items that changed, each of which may wait for the next
        while rounds <= 50 + len(others):
            moved, changed = self.place()
            for constant in moving:
                constant.work_out()
            changed += self.measure(growing)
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
            self.error(
                "the program cannot be laid out: this depends on an address "
                "that it moves itself, and never settles", 0, item.where)
        return False

    def place(self):
        """Gives the items their addresses, one after the other. Returns
        whether one moved, and the Origins that lead elsewhere now."""
        moved = False
        changed = []
        for segment in self.segments.values():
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

    def measure(self, growing):
        """Sizes the items with these addresses. Returns those that
        changed."""
        resized = []
        for item in self.items():
            try:
                size = item.measure(growing)
            except Exception:
                continue  # encode() reports it, if it lasts
            if size != item.size:
                item.size = size
                resized.append(item)
        return resized

    def fits(self):
        """Whether everything lies below $10000. If not, only that is worth
        a message: each name up there would give one more."""
        for item in self.items():
            if item.size and item.addr + item.size > 0x10000 and 0 <= item.addr <= 0x10000:
                self.error("the program goes past $FFFF, the last address, here", None, item.where)
                return False
        return True

    def encode(self):
        """Makes the pieces: runs of bytes with no "* =" between them."""
        pieces = []
        sound = True
        for segment in self.segments.values():
            piece = None
            for item in segment.items:
                data = b""
                try:
                    data = item.encode()
                except Broken:
                    sound = False
                except AsmError as e:
                    self.error(e.text, e.pos, item.where)
                except Exception as e:
                    self.error(f"cannot work this out: {e}", 0, item.where)
                sound = sound and len(data) == item.size
                if isinstance(item, Origin):
                    piece = None
                elif data:
                    if piece is None:
                        piece = (item.addr, bytearray(), item.where)
                        pieces.append(piece)
                    piece[1].extend(data)
        assert sound or self.errors, "bytes are missing and no mistake was reported"
        self.check_overlap(pieces)
        if not self.errors:
            self.pieces = [(addr, bytes(data)) for addr, data, _ in pieces]

    def check_overlap(self, pieces):
        last = None
        for piece in sorted(pieces, key=lambda p: p[0]):
            if last and piece[0] < last[0] + len(last[1]):
                # Blame the one that comes later in the source.
                first, second = sorted((last, piece), key=pieces.index)
                self.error(
                    f"the bytes from here, ${second[0]:04X} to ${second[0] + len(second[1]) - 1:04X}, "
                    f"overlap those from ${first[0]:04X} to ${first[0] + len(first[1]) - 1:04X} "
                    f"that begin {first[2].seen_from(second[2])}", None, second[2])
            if not last or piece[0] + len(piece[1]) > last[0] + len(last[1]):
                last = piece

    # -- Results

    def value(self, name):
        """The value of a name in the finished program."""
        self.build()
        return self.names[name].value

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
            rom.add_reset_vector(self.entry())
        elif len(vector) == 1:
            half = next(i for i in self.items() if i.addr <= vector[0] < i.addr + i.size)
            self.error("the reset vector is two bytes, at $FFFC and $FFFD, and this gives only one", None, half.where)
            self.check()
        return rom

    def entry(self):
        """The address where the program begins."""
        # A mistake of the whole program is shown at the first line.
        top = next((Where(f, 1, Statement("", (), 0, 0, 0, "")) for f in self.sources), None)
        start = self.names.get("start")
        if start:
            pos = start.source.pos if isinstance(start, Constant) and start.where else None
            try:
                return address(start.value, pos, None)
            except AsmError as e:
                self.error(f"start is where the program begins, and {e.text}", pos, start.where or top)
        elif self.first_op:
            return self.first_op.addr
        else:
            self.error("there is nothing to run: the program has no instructions", None, top)
        self.check()

    def symbols(self):
        """The Lines of the .sym file: a label is an address and a constant
        a define, as from C."""
        self.build()
        lines = []
        for name, item in self.names.items():
            if isinstance(item.value, int):
                kind = "address" if isinstance(item, Label) else "define"
                lines.append(Symbols.Line(name, kind, int(item.value), None, None, None))
        return lines

    def listing(self, file):
        """The source of a file with the address and the bytes of each
        line."""
        self.build()
        lines = {}
        for item in self.items():
            if item.where.file == file:
                lines.setdefault(item.where.line, []).append(item)
        out = []
        for n, source in enumerate(self.sources[file].split("\n"), 1):
            items = [i for i in lines.get(n, ()) if not isinstance(i, (Constant, Origin))]
            data = b"".join(i.encode() for i in items)
            addr = items[0].addr if items else None
            left = f"{addr:04X}  {data[:8].hex(' ').upper()}" if items else ""
            out.append(f"{left:<30}{source}".rstrip())
            for i in range(8, len(data), 8):
                out.append(f"{addr + i:04X}  {data[i:i + 8].hex(' ').upper()}")
        return "\n".join(out).rstrip("\n") + "\n"


# ---- The command


def define_argument(text):
    """NAME=value, where the value is an expression. NAME alone is 1."""
    name, sign, value = text.partition("=")
    if not re.fullmatch(r"[A-Za-z_]\w*", name, re.ASCII):
        raise argparse.ArgumentTypeError(f"{name!r} is not a name")
    if cannot_name(name):
        raise argparse.ArgumentTypeError(cannot_name(name))
    try:
        return name, Program().now(read_value(value if sign else "1"))
    except AsmError as e:
        raise argparse.ArgumentTypeError(f"{text}: {e.text}")
    except Unsettled:
        raise argparse.ArgumentTypeError(f'{value} is not a number; for text write {name}=\'"{value}"\'')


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
    parser.add_argument("-l", dest="listing", action="store_true",
                        help="also write a listing, hello.lst: each line with its address and bytes")
    args = parser.parse_args(argv)
    out = args.out or os.path.splitext(args.source)[0] + ".rp6502"
    base = os.path.splitext(out)[0]
    try:
        with open(args.source, encoding="utf-8-sig") as f:  # some editors begin a file with a mark
            text = f.read()
        problem = clash(args.source, [out, base + ".sym"] + [base + ".lst"] * args.listing)
        if problem:
            print(problem, file=sys.stderr)
            return 1
        program = Program(**dict(args.defines))
        program.asm(text, args.source)
        program.rom().write(out)
        Symbols.write(base + ".sym", program.symbols())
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
    return 0


if __name__ == "__main__":
    sys.exit(main())
