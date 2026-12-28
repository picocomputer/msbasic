#!/usr/bin/env python3
"""Tests of tools/rp6asm.py.

    python3 tests/rp6asm/test_rp6asm.py
"""

import argparse
import os
import random
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.join(HERE, "..", "..", "tools")
sys.path.insert(0, TOOLS)

import rp6asm  # noqa: E402
from rp6502 import Symbols  # noqa: E402

EMU = os.environ.get("RP6502_EMU") or os.path.expanduser(
    "~/rp6502/build/sokol/linux/release/rp6502-emu"
)

# The W65C02S, 16 opcodes a row from $00, "-" where there is none. Checked
# against ca65 --cpu W65C02, which accepts and refuses the same operands.
MATRIX = """
brk | ora ($12,x) | - | - | tsb $12 | ora $12 | asl $12 | rmb0 $12 | php | ora #$12 | asl | - | tsb $1234 | ora $1234 | asl $1234 | bbr0 $12,*
bpl * | ora ($12),y | ora ($12) | - | trb $12 | ora $12,x | asl $12,x | rmb1 $12 | clc | ora $1234,y | inc | - | trb $1234 | ora $1234,x | asl $1234,x | bbr1 $12,*
jsr $1234 | and ($12,x) | - | - | bit $12 | and $12 | rol $12 | rmb2 $12 | plp | and #$12 | rol | - | bit $1234 | and $1234 | rol $1234 | bbr2 $12,*
bmi * | and ($12),y | and ($12) | - | bit $12,x | and $12,x | rol $12,x | rmb3 $12 | sec | and $1234,y | dec | - | bit $1234,x | and $1234,x | rol $1234,x | bbr3 $12,*
rti | eor ($12,x) | - | - | - | eor $12 | lsr $12 | rmb4 $12 | pha | eor #$12 | lsr | - | jmp $1234 | eor $1234 | lsr $1234 | bbr4 $12,*
bvc * | eor ($12),y | eor ($12) | - | - | eor $12,x | lsr $12,x | rmb5 $12 | cli | eor $1234,y | phy | - | - | eor $1234,x | lsr $1234,x | bbr5 $12,*
rts | adc ($12,x) | - | - | stz $12 | adc $12 | ror $12 | rmb6 $12 | pla | adc #$12 | ror | - | jmp ($1234) | adc $1234 | ror $1234 | bbr6 $12,*
bvs * | adc ($12),y | adc ($12) | - | stz $12,x | adc $12,x | ror $12,x | rmb7 $12 | sei | adc $1234,y | ply | - | jmp ($1234,x) | adc $1234,x | ror $1234,x | bbr7 $12,*
bra * | sta ($12,x) | - | - | sty $12 | sta $12 | stx $12 | smb0 $12 | dey | bit #$12 | txa | - | sty $1234 | sta $1234 | stx $1234 | bbs0 $12,*
bcc * | sta ($12),y | sta ($12) | - | sty $12,x | sta $12,x | stx $12,y | smb1 $12 | tya | sta $1234,y | txs | - | stz $1234 | sta $1234,x | stz $1234,x | bbs1 $12,*
ldy #$12 | lda ($12,x) | ldx #$12 | - | ldy $12 | lda $12 | ldx $12 | smb2 $12 | tay | lda #$12 | tax | - | ldy $1234 | lda $1234 | ldx $1234 | bbs2 $12,*
bcs * | lda ($12),y | lda ($12) | - | ldy $12,x | lda $12,x | ldx $12,y | smb3 $12 | clv | lda $1234,y | tsx | - | ldy $1234,x | lda $1234,x | ldx $1234,y | bbs3 $12,*
cpy #$12 | cmp ($12,x) | - | - | cpy $12 | cmp $12 | dec $12 | smb4 $12 | iny | cmp #$12 | dex | wai | cpy $1234 | cmp $1234 | dec $1234 | bbs4 $12,*
bne * | cmp ($12),y | cmp ($12) | - | - | cmp $12,x | dec $12,x | smb5 $12 | cld | cmp $1234,y | phx | stp | - | cmp $1234,x | dec $1234,x | bbs5 $12,*
cpx #$12 | sbc ($12,x) | - | - | cpx $12 | sbc $12 | inc $12 | smb6 $12 | inx | sbc #$12 | nop | - | cpx $1234 | sbc $1234 | inc $1234 | bbs6 $12,*
beq * | sbc ($12),y | sbc ($12) | - | - | sbc $12,x | inc $12,x | smb7 $12 | sed | sbc $1234,y | plx | - | - | sbc $1234,x | inc $1234,x | bbs7 $12,*
"""


def build(text, **defines):
    program = rp6asm.Program(**defines)
    program.asm(text, "t.asm")
    return program.build()


def code(text, **defines):
    """The bytes of a program that is one piece."""
    ((_, data),) = build(text, **defines).pieces
    return data


def errors(text):
    """The mistakes in a text, each as "line:column: message"."""
    try:
        build(text)
    except rp6asm.BuildError as e:
        return ["%d:%d: %s" % error[1:] for error in e.errors]
    return []


class Instructions(unittest.TestCase):
    def test_every_opcode(self):
        cells = [c.strip() for row in MATRIX.strip().splitlines() for c in row.split(" | ")]
        self.assertEqual(len(cells), 256)
        for opcode, cell in enumerate(cells):
            if cell == "-":
                continue
            with self.subTest(cell):
                op, _, operand = cell.partition(" ")
                if operand == "*":
                    want = bytes([opcode, 0xFE])
                elif operand == "$12,*":
                    want = bytes([opcode, 0x12, 0xFD])
                elif "$1234" in operand:
                    want = bytes([opcode, 0x34, 0x12])
                else:
                    want = bytes([opcode, 0x12] if operand else [opcode])
                self.assertEqual(code(" " + cell), want)
        # And rp6asm has nothing that is not in the matrix.
        want = {}
        for opcode, cell in enumerate(cells):
            op, _, operand = cell.partition(" ")
            form = operand.replace("$1234", "n").replace("$12", "n").replace("*", "n").replace("#n", "#")
            if cell != "-":
                want[op, form, "$1234" in operand] = opcode
        want["brk", "#", False] = 0x00
        have = {
            (op, form, long): opcode
            for op, forms in rp6asm.OPCODES.items() if op not in rp6asm.JUMPS
            for form, codes in forms.items() if form != "a"
            for long, opcode in zip((False, True), codes) if opcode is not None
        }
        self.assertEqual(have, want)

    def test_spellings(self):
        self.assertEqual(code(" LDA #1\n ASL A\n asl\n Inc a"), bytes.fromhex("A901 0A 0A 1A"))
        self.assertEqual(code(" brk\n brk #7"), bytes.fromhex("00 0007"))

    def test_zero_page_by_value(self):
        self.assertEqual(code(" lda v\n sta v,x\n lda v,y\nv = $FF"), bytes.fromhex("A5FF 95FF B9FF00"))
        self.assertEqual(code(" lda v\nv = $100"), bytes.fromhex("AD0001"))
        self.assertEqual(code(" lda v-1\nv = $1234"), bytes.fromhex("AD3312"))
        self.assertEqual(code(" lda a:5\n lda z:v\nv = 9"), bytes.fromhex("AD0500 A509"))

    def test_brackets_that_only_group(self):
        self.assertEqual(code(" lda (v+1)*2,x\nv = $20"), bytes.fromhex("B542"))
        self.assertEqual(code(" bbr0 (v+1),*\nv = 4"), bytes.fromhex("0F05FD"))


class Branches(unittest.TestCase):
    def test_reach(self):
        self.assertEqual(code(" beq far\n .res 127\nfar: nop")[:2], bytes.fromhex("F07F"))
        self.assertEqual(code("back: .res 126\n bne back")[-2:], bytes.fromhex("D080"))
        self.assertIn("(1 too many); write jeq", errors(" beq far\n .res 128\nfar: nop")[0])
        self.assertIn("(1 too many); write jne", errors("back: .res 127\n bne back")[0])

    def test_long_form_only_when_needed(self):
        self.assertEqual(code(" jeq far\n .res 127\nfar: nop")[:2], bytes.fromhex("F07F"))
        self.assertEqual(code(" jeq far\n .res 128\nfar: nop")[:5], bytes.fromhex("D003 4C8502"))
        self.assertEqual(code(" jcs a:l\nl: nop")[:5], bytes.fromhex("9003 4C0502"))

    def test_random_layouts_settle_with_nothing_too_long(self):
        rng = random.Random(1)
        lines = [" jeq l%d", " jcs l%d", " lda l%d", " lda l%d,x", " .res k%d", " jne a:l%d", " .res 20 ; %d"]
        for _ in range(20):
            text = [f" * = {rng.choice((0x20, 0xC0, 0x200))}"]
            for i in range(60):
                text += [f"l{i}:", rng.choice(lines) % rng.randrange(60)]
            text += [f"k{i} = {i % 7}" for i in range(60)]
            for item in build("\n".join(text)).items():
                if isinstance(item, rp6asm.Jump) and item.size == 5 and not item.always:
                    self.assertFalse(-125 <= item.target.value - item.addr - 2 <= 124)
                if isinstance(item, rp6asm.Op) and item.size == 3:
                    self.assertGreater(item.operand.value, 0xFF)


class Names(unittest.TestCase):
    def test_locals_are_private(self):
        text = "one: bra @on\n@on: nop\ntwo: bra @on\n nop\n@on: nop"
        self.assertEqual(code(text), bytes.fromhex("8000 EA 8001 EA EA"))

    def test_a_constant_does_not_end_locals(self):
        self.assertEqual(code("@on: nop\nv = 1\n bra @on"), bytes.fromhex("EA 80FD"))

    def test_anonymous(self):
        self.assertEqual(
            code(": bra :-\n bra :++\n: nop\n: bra :--"), bytes.fromhex("80FE 8001 EA 80FD"))

    def test_forward_sizes(self):
        self.assertEqual(code(" .res n, 1\n .byte [i * m for i in range(n)]\nn = m + 1\nm = 2"),
                         bytes.fromhex("010101 000204"))

    def test_long_chains(self):
        # Each constant needs the one before, and each size the next one.
        text = " lda #k999\nk0 = 5\n" + "".join(f"k{i} = k{i - 1}\n" for i in range(1, 1000))
        self.assertEqual(code(text), bytes.fromhex("A905"))
        text = "".join(f"a{i}: .res e{i + 1} - a{i + 1} + 1\ne{i}:\n" for i in range(99))
        self.assertEqual(build(text + "a99: nop\ne99:").value("e0"), 0x200 + 100)

    def test_a_constant_follows_what_moves(self):
        self.assertEqual(code(" lda n\n jeq far\n .res 200\nfar: nop\nn = far")[:3], bytes.fromhex("ADD002"))

    def test_values_during_the_run(self):
        program = rp6asm.Program(D=5)
        source = "e = D + 1\n lda f\nhere = *"
        program.asm(source, "t.asm")
        self.assertEqual(program.now(rp6asm.read_value("e * 2")), 12)
        for text in ("f", "here"):
            with self.assertRaises(rp6asm.Unsettled):
                program.now(rp6asm.read_value(text))
        with self.assertRaises(rp6asm.BuildError):
            program.build()
        program.clear()
        program.asm(source + "\nf = 7", "t.asm")
        self.assertEqual(program.build().pieces, [(0x200, bytes.fromhex("A507"))])

    def test_address_in_a_constant(self):
        self.assertEqual(code(' lda #n\nmsg: .byte "Hi"\nn = * - msg\nv = *\n .word v'), bytes.fromhex("A902 4869 0402"))

    def test_address(self):
        program = build(" * = $0300\n nop\n * = * + 4\nhere: .word here, *")
        self.assertEqual(program.pieces, [(0x300, b"\xEA"), (0x305, bytes.fromhex("0503 0503"))])
        self.assertEqual(program.value("here"), 0x305)

    def test_defines(self):
        self.assertEqual(code(" lda #SPEED", SPEED=3), bytes.fromhex("A903"))


class Expressions(unittest.TestCase):
    def test_values(self):
        for text, want in {
            "$FF, %101, 0x10, 0b11, 1_0, 007": "FF 05 10 03 0A 07",
            "'A', ';', '\\''": "41 3B 27",
            "<v, >v, ^v, <v+1, >v*2, -<v, <-v": "34 12 00 35 24 CC CC",
            "5 % 3, 5 %%11, 6 * 2, 2 ** 3": "02 02 0C 08",
            "1 if v > 5 else 2, v == $1234 and 7": "01 07",
            "-1, -128": "FF 80",
            '"a;b", "it\'s", b"\\xFF"': "613B62 69742773 FF",
            'len("abc"), max(1, 2), sum([1, 2])': "03 02 03",
            "[1, [2, 3]], (4, 5), range(2), [*range(2)]": "0102030405 0001 0001",
            "<*, >*": "00 02",
            'f"{v:X}"': "31323334",
            "[1,   ; one\n  2]": "01 02",
            "<(* if v else 9)": "00",
            "[v for v in range(2)] + [<v]": "00 01 34",
            'sorted(["bb", "a"], key=len)': "61 6262",
        }.items():
            with self.subTest(text):
                self.assertEqual(code(f" .byte {text}\nv = $1234"), bytes.fromhex(want))

    def test_words(self):
        self.assertEqual(code(" .word $1234, -1\n .dword $12345678"), bytes.fromhex("3412 FFFF 78563412"))

    def test_a_value_can_be_read_twice(self):
        for text in ("map(lambda q: q + 1, [0, w])", "[reversed([w, 1])]", "(i for i in (1, w))"):
            with self.subTest(text):
                self.assertEqual(code(f"t = {text}\n .byte t, t, 9\nw = 2")[-1:], b"\x09")
                self.assertEqual(len(code(f"t = {text}\n .byte t, t, 9\nw = 2")), 5)
        program = rp6asm.Program()
        program.byte(i for i in range(3))
        self.assertEqual(program.build().pieces, [(0x200, bytes(range(3)))])

    def test_a_name_and_a_function(self):
        self.assertEqual(code("sum: .byte sum([1, 2]), <sum"), bytes.fromhex("0300"))


class Errors(unittest.TestCase):
    """Each wrong text with its line, column and a part of its message."""

    def test_messages(self):
        for text, *wanted in (
            (" ldq #5", "1:2: ldq is not an instruction; did you mean ldy?"),
            (" lad #5", "1:2: lad is not an instruction; did you mean lda?"),
            (" ldx (5)", "1:6: there is no ldx (address); there is ldx #value, ldx address, ldx address,y"),
            (" lda (5),x", "1:6: no instruction has (address),x; through a pointer"),
            (" lda (5,y)", "1:6: no instruction has (address,y); through a pointer"),
            (" stx $1234,y", "1:6: $1234 is not in zero page"),
            (" inx 5", "1:6: inx takes no operand"),
            (" sta", "1:2: sta needs an operand: sta address,"),
            (" lda 5,z", "1:6: after the comma in lda's operand comes x or y"),
            (" lda #300", "1:7: 300 ($12C) does not fit in one byte"),
            (" .byte 1, -200", "1:11: -200 does not fit in one byte, which holds down to -128"),
            (" .word 70000", "1:8: 70000 ($11170) does not fit in two bytes"),
            (" lda mesage\nmessage: rts", "1:6: mesage is not defined; did you mean message?"),
            (" lda Message\nmessage: rts", "1:6: Message is not defined; did you mean message?"),
            ("@a: nop\nb: jmp @a", "2:8: @a on line 1 cannot be seen from here"),
            (" jmp :-", "1:6: :- finds nothing"),
            ("start ldx #0\n bra start", "1:1: a label needs its colon; write start:"),
            ("loop\n bra loop", "1:1: loop is not an instruction; if it is a label, it needs its colon: loop:"),
            ("a1: nop\na1: nop", "2:1: a1 is already defined on line 1"),
            ("v = 1\nv = 2", "2:1: v is already defined on line 1"),
            ("x = 1", "1:1: x is a register"),
            ("v = w\nw = v", "1:5: the value of v depends on itself, through w"),
            ("v = v + 1\n lda #v", "1:5: the value of v depends on itself"),
            ("v = 1 +\n lda v", "1:7: a value is missing after +"),
            (' .byte "hi', '1:8: this text has no closing "'),
            (" .byte 'hi'", '1:8: single quotes hold one character; for text write "hi"'),
            (" lda (5,x", "1:6: this ( is never closed"),
            (" .byte [1, 2\nv: ldq", "1:8: this [ is never closed", "2:4: ldq"),
            (" lda #5 6", "1:9: did not expect 6 after 5"),
            (" lda #", "1:7: a value is missing here"),
            (" .byte 1 +", "1:10: a value is missing after +"),
            (" .byte 5/2", "1:8: 2.5 is not a whole number; divide with //"),
            (" .byte 0x1G", "1:8: 0x1G is not a number"),
            (" .byte 1//0", "1:8: cannot work this out: "),
            (" .byte table(3)", "1:8: there is no function table"),
            (" .byt 5", "1:2: there is no .byt; did you mean .byte?"),
            (" .org $200", "1:2: there is no .org; write * = $0200"),
            (' .incbin "x"', "1:2: there is no .incbin; bytes from a file"),
            (" .setcpu 5", "1:2: there is no .setcpu; the processor is always the 65C02"),
            (" byte 5", "1:2: byte is not an instruction; write .byte"),
            ("!text 5", "1:1: a line cannot start with !; write .byte"),
            ("// hi", "1:1: a line cannot start with /; a comment starts with ;"),
            ("- dex", "1:1: a line cannot start with -; write : for a label"),
            ("v equ 5", "1:1: write v = value"),
            ("v += 5\n lda v", "1:1: write v = value"),
            ("v: = 5", "1:4: write v = value, without the colon"),
            ("my-label: dex\n jmp my-label", "1:1: my-label cannot be a name"),
            ("caf\u00e9: dex", "1:1: caf\u00e9 cannot be a name"),
            ("v : dex\n jmp v", "1:1: no space goes before the colon; write v:"),
            ("my label: dex\n jmp label", "1:1: a label is one word; write my_label:"),
            ("\u00a0dex", "1:1: this is no plain space but a no-break space (U+00A0)"),
            (" lda \u200b5", "1:6: there is a character here that cannot be seen, zero width space (U+200B)"),
            (" lda v #1\nv = 5", "1:8: # goes only before an instruction's whole operand; a comment"),
            (" .byte #1", "1:8: # goes only before"),
            (" lda #1 : ldx #2", "1:11: one instruction goes on each line"),
            (" dex : dex", "1:8: one instruction goes on each line"),
            (" asl a ldx #2", "1:8: one instruction goes on each line"),
            (" .byte 1 : .byte 2", "1:12: one instruction goes on each line"),
            (" bne -", "1:6: write :- for the : label before"),
            ("v: bne v:", "1:9: the colon goes only where the label is defined; write v"),
            (" lda.w 5", "1:5: leave out .w; before an address"),
            (" lda !5", "1:6: there is no ! before an address; a: forces"),
            (' lda "A"', "1:6: a number is needed here, not the text \"A\"; write #'A'"),
            (" lda #'A ; it's", "1:7: a character is written between two quotes"),
            (" .byte '\u00e9'", "1:8: \u00e9 is not an ASCII character"),
            (' .byte "\u00e9"', "1:8: \u00e9 is not an ASCII character"),
            (r' .byte "C:\xyz"', '1:8: cannot read this expression at "C:'),
            (" .byte (await v)", "1:9: await cannot be used"),
            (" .byte " + "-" * 20000 + "1", "1:8: this expression is too long"),
            (" .byte high(5)", "1:8: there is no function high; write >value"),
            (" .byte 1 && 2", "1:10: write and for &&"),
            (" .byte (1]", "1:8: this ( is closed by a ]"),
            (" lda [5],y", "1:6: a pointer goes in round brackets"),
            (" lda (5,x),y", "1:6: no instruction has (address,x),y"),
            (" bne a:*", "1:6: bne takes no a: before its address"),
            (" sta a:($12),y", "1:6: sta (address),y has no absolute form"),
            (" lda z:v\nv = $1234", "1:8: $1234 is not in zero page, $00 to $FF; leave out the z:"),
            (" * = 4\n beq -4", "2:6: -4 is not an address"),
            (" lda #1 << 99", "1:7: a number of 100 bits does not fit"),
            (" .res -1", "1:7: -1 is not a size"),
            (" .res 9\n * = $0204\n nop", "3:2: the bytes from here, $0204"),
            (" * = $FFFF\n lda #5", "2:2: the program goes past $FFFF"),
            ("s: .res 10 - (e - s)\ne:", "1:9: the program cannot be laid out"),
            (".if v\n ldq\n.end\n ldq", "1:1: .if is not supported yet", "4:2: ldq"),
            ("def f(v):\n    return v\n lda f\n ldq", "1:1: lines of Python", "4:2: ldq"),
            (" .byte (1,\n  300", "1:8: this ( is never closed", "2:3: a name or an instruction"),
            (" .byte [1,\n  2, w]", "2:6: w is not defined"),
        ):
            with self.subTest(text):
                found = errors(text)
                self.assertEqual(len(found), len(wanted), found)
                for f, w in zip(found, wanted):
                    self.assertTrue(f.startswith(w), f"{f!r}\nis not {w!r}")

    def test_a_missing_hash_is_not_one(self):
        self.assertEqual(code(" lda 5"), bytes.fromhex("A505"))

    def test_a_call_from_python_names_its_line(self):
        program = rp6asm.Program()
        program.byte(300)
        program.asm(" .byte 300")
        program.asm(" nop\n .byte 300")
        with self.assertRaises(rp6asm.BuildError) as raised:
            program.build()
        (file, first, *_), *others = raised.exception.errors
        self.assertEqual(file, __file__)
        self.assertEqual([line - first for _, line, *_ in others], [1, 3])


class Python(unittest.TestCase):
    def test_statements_are_methods(self):
        program = rp6asm.Program()
        program.org(0x300)
        program.label("start")
        program.op("lda", "text,x")
        program.op("rts")
        program.label("text")
        program.byte("hi", [1, 2])
        program.asm(" .word start")
        self.assertEqual(program.build().pieces, [(0x300, bytes.fromhex("BD0403 60 6869 0102 0003"))])


class Start(unittest.TestCase):
    def reset(self, text):
        rom = build(text).rom()
        return rom.data.get(0xFFFC, 0) | rom.data.get(0xFFFD, 0) << 8

    def test_reset_vector(self):
        self.assertEqual(self.reset(" nop\nstart: nop"), 0x201)
        self.assertEqual(self.reset(" * = $20\nv: .res 2\n * = $300\n nop"), 0x300)
        self.assertEqual(self.reset(" nop\n * = $FFFC\n .word $1234"), 0x1234)

    def test_nothing_to_start(self):
        for text, want in (
            ("", "t.asm:1:1: error: there is nothing to run"),
            (".byte 1", "t.asm:1:1: error: there is nothing to run"),
            (" nop\nstart = 70000", "t.asm:2:9: error: start is where the program begins, and 70000"),
            (" nop\nstart = 'A' * 1.0", "t.asm:2:9: error: start is where"),
            (" nop\n * = $FFFD\n .byte 7", "t.asm:3:2: error: the reset vector is two bytes"),
        ):
            with self.subTest(text), self.assertRaises(rp6asm.BuildError) as raised:
                build(text).rom()
            self.assertTrue(str(raised.exception).startswith(want), raised.exception)
        with self.assertRaises(rp6asm.BuildError):
            build(" nop", start="x").rom()


class Command(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def run_command(self, source, *args):
        path = os.path.join(self.dir.name, "p.asm")
        with open(path, "w", encoding="utf-8") as f:
            f.write(source)
        run = subprocess.run(
            [sys.executable, os.path.join(TOOLS, "rp6asm.py"), "p.asm", *args],
            cwd=self.dir.name, capture_output=True, text=True)
        return run.returncode, run.stdout, run.stderr

    def test_files(self):
        status, out, err = self.run_command("\ufeffstart: lda #N\n", "-D", "N=$10", "-l", "-o", "q.rp6502")
        self.assertEqual((status, out, err), (0, "", ""))
        symbols = Symbols(os.path.join(self.dir.name, "q.sym"))
        self.assertEqual((symbols.address("start"), symbols.define("N")), (0x200, 16))
        with open(os.path.join(self.dir.name, "q.lst")) as f:
            self.assertEqual(f.read().split(), ["0200", "A9", "10", "start:", "lda", "#N"])

    def test_errors(self):
        status, _, err = self.run_command(" ldq\n lda w\n")
        self.assertEqual(status, 1)
        first, second = err.splitlines()
        self.assertTrue(first.startswith("p.asm:1:2: error: ldq is not an instruction"))
        self.assertEqual(second, "p.asm:2:6: error: w is not defined")
        self.assertFalse(os.path.exists(os.path.join(self.dir.name, "p.rp6502")))

    def test_the_source_is_not_overwritten(self):
        source = os.path.join(self.dir.name, "p.asm")
        with open(source, "w") as f:
            f.write(" nop")
        for outputs in ([source, "q.sym"], ["q.rp6502", os.path.join(self.dir.name, ".", "p.asm")]):
            self.assertIn("overwrite the source", rp6asm.clash(source, outputs))
        self.assertIn("two files", rp6asm.clash(source, ["q.sym", "q.sym"]))
        self.assertIsNone(rp6asm.clash(source, ["q.rp6502", "q.sym"]))

    def test_define_arguments(self):
        self.assertEqual(rp6asm.define_argument("N"), ("N", 1))
        self.assertEqual(rp6asm.define_argument('N=len("abc")'), ("N", 3))
        for text in ("a=5", "if=3", "N=", "N=v", "N=1//0"):
            with self.subTest(text), self.assertRaises(argparse.ArgumentTypeError):
                rp6asm.define_argument(text)

    @unittest.skipUnless(os.path.exists(EMU), "no emulator; set RP6502_EMU")
    def test_hello(self):
        with open(os.path.join(HERE, "hello.asm")) as f:
            text = f.read()
        # The bytes in zero page must not disturb the start.
        for source in (text, text.replace("* = $0200", "* = $20\nv: .res 2\n * = $0200")):
            self.assertEqual(self.run_command(source), (0, "", ""))
            run = subprocess.run(
                [EMU, "--headless", "--phi2", "0", "--frames", "600", "p.rp6502"],
                cwd=self.dir.name, stdin=subprocess.DEVNULL, capture_output=True)
            self.assertEqual((run.returncode, run.stdout), (0, b"Hello, world!\r\n"))


if __name__ == "__main__":
    # rp6502_test() gives every test a --save-file, which these don't use.
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--save-file")
    unittest.main(argv=sys.argv[:1] + parser.parse_known_args()[1])
