#!/usr/bin/env python3
"""Checks one of the maths' routines (src/fp.asm), in singles and in doubles.

  tests/float.py basic.rp6502 ROUTINE

Dialect 4 is taken from the build, with tests/float.asm in place of the rest
of BASIC. That calls the routine for each of thousands of numbers in the
emulator, and the answers are checked here. What has one right answer, such as
+ or INT, must give it. The functions are compared with Python's, whose own
last bit is worth 4 of a double's here: a number has 56 bits, and Python's 53.
"""

import argparse
import math
import os
import random
import re
import subprocess
import sys
import tempfile
from decimal import Context
from fractions import Fraction

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import rp6asm
from rp6502 import ROM

HERE = os.path.dirname(os.path.abspath(__file__))
RECORD = 46
MIN = Fraction(1, 2**128)
R = random.Random(77)


def power(base, n):
    return Fraction(base) ** n


def nearest(x, bits):
    """The number of so many bits that is nearest to x, a tie the even one."""
    x = Fraction(x)
    if not x:
        return x
    shift = bits - x.numerator.bit_length() + x.denominator.bit_length()
    if abs(x) * power(2, shift) >= 2**bits:
        shift -= 1
    return round(x * power(2, shift)) / power(2, shift)


class Size:
    def __init__(self, double):
        self.double = double
        self.name = "double" if double else "single"
        self.bits = 56 if double else 24
        self.count = self.bits // 8 + 1  # the mantissa's bytes, the guard byte too
        self.max = (1 - power(2, -self.bits)) * 2**127
        self.epsilon = 2.0 ** (1 - self.bits)

    def round(self, x):
        return nearest(x, self.bits)

    def fit(self, x):
        """What a routine must give for x, and the error."""
        y = self.round(x)
        if abs(y) > self.max:
            return self.max if x > 0 else -self.max, "ERR_OVERFLOW"
        if abs(x) >= MIN:
            return y, None
        return (MIN if x > 0 else -MIN) if abs(x) > MIN / 2 else Fraction(0), None

    def unpacked(self, x):
        """A number as FAC has it, from the sign on, with junk where BASIC has none."""
        x = Fraction(x)
        junk = R.randbytes(10)
        if not x:
            return junk[:1] + b"\0" + junk[2:]
        n, d = abs(x.numerator), x.denominator.bit_length() - 1
        length = n.bit_length()
        mantissa = n << 8 * self.count - length if 8 * self.count >= length else n >> length - 8 * self.count
        data = bytes([(x < 0) << 7 | junk[0] & 127, length - d + 128]) + mantissa.to_bytes(self.count, "big")
        return data + junk[len(data):]

    def value(self, fac):
        if not fac[1]:
            return Fraction(0)
        x = int.from_bytes(fac[2:2 + self.count], "big") * power(2, fac[1] - 128 - 8 * self.count)
        return -x if fac[0] & 128 else x

    def packed(self, x):
        """A number as a variable has it."""
        if not x:
            return bytes(self.count)
        fac = self.unpacked(x)
        return bytes([fac[1], fac[2] & 127 | fac[0] & 128]) + fac[3:self.count + 1]

    def nasty(self, exponent):
        """A number whose mantissa is random, or all ones, or a few bits."""
        top = 1 << self.bits - 1
        m = R.choice((0, top * 2 - 1, R.getrandbits(self.bits), R.getrandbits(self.bits) >> R.randrange(self.bits) << R.randrange(self.bits)))
        return R.choice((1, -1)) * (m % top | top) * power(2, exponent - self.bits)

    def any(self):
        return self.nasty(R.randrange(-127, 128))


class Result:
    def __init__(self, data):
        self.fac, self.a, self.carry, self.error, self.stack, self.shown = (
            data[:10], data[10], data[11], data[12], data[13], data[14:])


class Test:
    def __init__(self, rom):
        folder = os.path.join(os.path.dirname(rom), "asm")
        dialect = ROM()
        dialect.add_rom_file(os.path.join(folder, "msbasic-DIALECT-4.rp6502"))
        self.assets = dict(dialect.assets)
        self.names = {line.split()[0]: int(line.split()[2], 0)
                      for line in open(os.path.join(folder, "msbasic-DIALECT-4.sym"))}
        self.tried = self.wrong = 0

    def run(self, size, call, cases, shown="buf"):
        """The Results of calls: each case is the numbers for FAC and ARG, or
        FAC's bytes, and then A, X and Y."""
        at = self.names
        records = bytearray()
        for case in cases:
            fac, arg, a, x, y = (*case, *(0, 0, 0, 0, 0)[len(case):])
            records += fac if isinstance(fac, bytes) else size.unpacked(fac)
            records += size.unpacked(arg) + bytes([a & 255, x & 255, y & 255])
        junk = [(at["fp_stk"], at["fp_cn"] - at["fp_stk"] + 1), (at["fp_r"], 16),
                (at["fp_u"], at["fp_sg"] - at["fp_u"] + 1), (at["fp_t0"], 40)]
        with open(os.path.join(HERE, "float.asm")) as f:
            source = f.read()
        text = f".macro CALL\n{call}\n.end\nSHOWN = {shown}\n"
        used = {name: at[name] for name in re.findall(r"\w+", source + text)
                if name in at and not name.startswith(("RIA_", "O_"))}
        program = rp6asm.Program(os.path.join(HERE, "..", "src"), **used, DOUBLE=size.double, JUNK=junk,
                                 NOISE=R.randbytes(256))
        program.source(text + source, os.path.join(HERE, "float.asm"))
        made = program.rom()
        image = bytearray(self.assets["dialect-4"])
        start = int.from_bytes(image[:2], "little")
        jump = at["ERROR"] + 2 - start + 2  # past its lda, whose value BASIC can change
        image[jump:jump + 3] = b"\x4C" + program.value("error").to_bytes(2, "little")
        made.add_binary_data(image[2:], start)
        tables = self.assets["dialect-4y"]
        made.add_binary_data(tables[2:], 0x10000 + int.from_bytes(tables[:2], "little"))
        made.add_asset("cases", bytes(records))
        with tempfile.TemporaryDirectory() as folder:
            made.write(os.path.join(folder, "float.rp6502"))
            run = subprocess.run(
                [os.environ["RP6502_EMU"], "--phi2", "0", "--memseed", "1", "--script", "-", "float.rp6502"], cwd=folder,
                input="wait exit 20000\nexpect exit 0\n", capture_output=True, text=True)
            if run.returncode:
                sys.exit(run.stdout + run.stderr)
            with open(os.path.join(folder, "out"), "rb") as f:
                data = f.read()
        assert len(data) == RECORD * len(cases), "the run stopped early"
        return [Result(data[i:i + RECORD]) for i in range(0, len(data), RECORD)]

    def check(self, ok, what, got, want):
        self.tried += 1
        if not ok:
            self.wrong += 1
            if self.wrong <= 5:
                print(f"{what}: got {got}, want {want}")

    def exact(self, size, routine, cases, answer, to=None):
        """Each answer must be the one that answer() gives: a number, or the
        name of the error. to is the size of the answers, if it is another."""
        to = to or size
        for case, got in zip(cases, self.run(size, "jsr " + routine, cases)):
            want, error = answer(*case)
            ok = got.stack == 255 and got.error == (self.names[error] if error else 0)
            ok = ok and (bool(error) or to.value(got.fac) == want)
            self.check(ok, f"{size.name} {routine} {show(*case)}", f"{show(to.value(got.fac))} error {got.error}",
                       error or show(want))

    def close(self, size, routine, function, cases, most, absolute=False):
        """Each answer must be within so many epsilons of Python's, and the
        ends of the range must give the right errors."""
        cases = [case for case in cases if all(abs(x) <= size.max for x in case)]
        if size.double:
            most += 4
        else:
            cases = [tuple(float(size.round(x)) for x in case) for case in cases]
        # X is in ARG and Y in FAC for X^Y.
        order = [case[::-1] for case in cases]
        worst = 0
        top, bottom = float(size.max), float(MIN)
        for case, got in zip(cases, self.run(size, "jsr " + routine, order)):
            try:
                want = function(*case)
            except OverflowError:
                want = math.inf
            value = float(size.value(got.fac))
            if abs(want) >= top * (1 - 4e-7):
                ok = got.error == self.names["ERR_OVERFLOW"] or (
                    abs(want) < top * (1 + 4e-7) and not got.error and abs(value / want - 1) < 1e-6)
            elif not absolute and abs(want) < bottom * (1 + 1e-6):
                ok = not got.error and abs(value) <= bottom * (1 + 1e-6) and not (
                    abs(want) > bottom * .51 and not value) and not (abs(want) < bottom * .49 and value)
            else:
                off = abs(float(size.value(got.fac) - Fraction(want))) / (1 if absolute else abs(want)) / size.epsilon
                worst = max(worst, off)
                ok = not got.error and off <= most
            self.check(ok and got.stack == 255, f"{size.name} {routine} {show(*case)}",
                       f"{value!r} error {got.error}", repr(want))
        print(f"  {size.name} {routine}: worst {worst:.3f} epsilons, limit {most:.2f}")


def show(*numbers):
    return ", ".join(repr(float(x)) for x in numbers if not isinstance(x, bytes))


def spread(low, high, signs=(1, -1)):
    """A number between two, as likely in one power of ten as in another."""
    return R.choice(signs) * math.exp(R.uniform(math.log(low), math.log(high)))


def many(count, *makers):
    return [tuple(make() for make in makers) for _ in range(count)]


# ---- The arithmetic. FAC is the right-hand number, ARG the left-hand one.

def pairs(size, count, near):
    """Two numbers whose exponents are near each other, or near the ends of
    the range once multiplied or divided: near is 0, or the sign."""
    for i in range(count):
        e = R.choice((R.randrange(-127, -121), R.randrange(122, 128), R.randrange(-127, 128), R.randrange(-127, 128)))
        if R.random() < .25:
            f = R.randrange(-127, 128)
        elif near:
            f = R.choice((127, -128)) + near * e + R.randrange(-2, 3)
        else:
            f = e - R.randrange(-2, 70)
        a, b = size.nasty(e), size.nasty(max(-127, min(127, f)))
        if not near and i % 3 == 0:  # nearly the same, so that the first bits go
            b = -a + R.choice((1, -1)) * power(2, e - R.randrange(1, size.bits + 1))
            b = size.round(b) if MIN <= abs(b) <= size.max else a
        if i % 50 == 2:  # the answer is a hair past the middle between two numbers
            last, hair = power(2, 1 - size.bits), power(2, -R.randrange(9, size.bits))
            e = R.randrange(-30, 30)
            a = size.round(R.uniform(1, 1.9)) * power(2, e) if not near else (1 + last) * power(2, e)
            b = (last / 2 * (1 + hair) if not near else Fraction(3, 2) + hair) * power(2, e)
        if i % 300 == 0:
            a = Fraction(0)
        if i % 300 == 1:
            b = Fraction(0)
        yield a, b


def add(test, size):
    test.exact(size, "FADDT", list(pairs(size, 5000, 0)), lambda a, b: size.fit(b + a))


def sub(test, size):
    test.exact(size, "FSUBT", [(a, -b) for a, b in pairs(size, 5000, 0)], lambda a, b: size.fit(b - a))


def mul(test, size):
    test.exact(size, "FMULTT", list(pairs(size, 5000, -1)), lambda a, b: size.fit(a * b))


def div(test, size):
    test.exact(size, "FDIVT", list(pairs(size, 5000, 1)) + [(Fraction(0), Fraction(0))] * 40,
               lambda a, b: size.fit(b / a) if a else (None, "ERR_ZERODIV"))


def sqr(test, size):
    def root(x):
        if x < 0:
            return None, "ERR_ILLQTY"
        if not x:
            return x, None
        # The root with many more bits, and its last bit 1 when there are more.
        shift = 2 * size.bits + 130
        n = x * power(4, shift)
        r = math.isqrt(int(n))
        return size.round((2 * r + (r * r != n)) * power(2, -shift - 1)), None

    cases = [(abs(size.any()),) for _ in range(5000)] + [(Fraction(i * i),) for i in range(2000)] + [(Fraction(-1),)]
    test.exact(size, "SQR", cases, root)


# ---- The functions

def sin(test, size, name="SIN", function=math.sin, zero=0):
    tiny = lambda: float(size.nasty(R.randrange(-127, -7)))
    test.close(size, name, function, many(1500, lambda: spread(1e-4, 1.5)), .7)
    test.close(size, name, function, many(800, tiny), .6)
    test.close(size, name, function, many(1500, lambda: spread(1.5, 1000)), 1.3, absolute=True)
    test.exact(size, name, [(0,)], lambda x: (zero, None))


def cos(test, size):
    sin(test, size, "COS", math.cos, 1)


def tan(test, size):
    tiny = lambda: float(size.nasty(R.randrange(-127, -7)))
    past = [case for case in many(1500, lambda: R.uniform(1.7, 4.6)) if .1 <= abs(math.tan(*case)) <= 10]
    test.close(size, "TAN", math.tan, many(1500, lambda: spread(1e-4, 1.5)), .75)
    test.close(size, "TAN", math.tan, many(800, tiny), .6)
    test.close(size, "TAN", math.tan, past, 2)
    test.exact(size, "TAN", [(0,)], lambda x: (0, None))


def atn(test, size):
    test.close(size, "ATN", math.atan, many(1500, lambda: spread(1e-6, 1e6)), .7)
    test.close(size, "ATN", math.atan, many(800, lambda: float(size.any())), .7)
    test.exact(size, "ATN", [(0,)], lambda x: (0, None))


def log(test, size):
    test.close(size, "LOG", math.log, many(1500, lambda: spread(1e-38, 1e38, (1,))), .6)
    test.close(size, "LOG", math.log, many(1500, lambda: R.uniform(.75, 1.25)), .6)
    test.exact(size, "LOG", [(1,), (0,), (-2,)], lambda x: (0, None if x > 0 else "ERR_ILLQTY"))


def exp(test, size):
    test.close(size, "EXP", math.exp, many(1500, lambda: spread(1e-3, 87)), .65)
    test.close(size, "EXP", math.exp, many(800, lambda: R.uniform(-95, 95)), .65)
    test.close(size, "EXP", math.exp, many(800, lambda: float(size.any())), .65)
    test.exact(size, "EXP", [(0,)], lambda x: (1, None))


def pow(test, size):
    def positive():
        return abs(float(size.any()))

    def near_one():
        return 1 + math.ldexp(R.uniform(-1, 1), -R.randrange(size.bits - 5))

    def big():
        """The ends of LOG's range, and a big result."""
        x = R.choice((1, -1)) * (.34657359 + R.uniform(-5e-5, 5e-5))
        return math.exp(x), R.choice((1, -1)) * R.uniform(75, 87.5) / x

    most = 1.1 if size.double else 1.4
    cases = many(500, lambda: spread(.05, 50, (1,)), lambda: spread(.1, 20))
    cases += many(500, positive, lambda: R.uniform(-40, 40)) + many(500, positive, lambda: float(size.any()))
    cases += many(500, lambda: float(size.any()), lambda: float(R.randrange(-70, 71)))
    cases += many(500, lambda: float(size.any()), lambda: float(R.randrange(-50000, 50001)))
    cases += many(500, lambda: R.uniform(.98, 1.02), lambda: R.uniform(-4000, 4000))
    cases += many(500, near_one, lambda: math.ldexp(R.uniform(-1, 1), R.randrange(70)))
    cases += [big() for _ in range(1500)]
    test.close(size, "FPWRT", math.pow, cases, most)
    whole = [(y, x) for x in range(1, 60) for y in range(1, 12) if x**y < 2**size.bits]
    test.exact(size, "FPWRT", whole, lambda y, x: (x**y, None))
    odd = {(2, 0): (0, None), (0, 5): (1, None), (0, 0): (1, None), (-2, 10): (size.round(Fraction(1, 100)), None),
           (3, -2): (-8, None), (-2, 10**20): (0, None), (-3, 0): (None, "ERR_ZERODIV"),
           (Fraction(1, 2), -2): (None, "ERR_ILLQTY")}
    test.exact(size, "FPWRT", [(y, size.round(x)) for y, x in odd], lambda y, x: next(
        v for (a, b), v in odd.items() if (a, size.round(b)) == (y, x)))


# ---- Whole numbers, and in and out of FAC

def int_(test, size):
    cases = [(size.round(spread(1e-2, 1e17 if size.double else 1e8)),) for _ in range(5000)]
    cases = [(Fraction(math.floor(x)),) if i % 2 else (x,) for i, (x,) in enumerate(cases)]
    cases += [(Fraction(n, 2),) for n in (-1, -5, 1, -6, 0)]
    test.exact(size, "INT", cases, lambda x: (math.floor(x), None))


def cmp(test, size):
    cases = []
    for i in range(5000):
        a, b = size.any(), size.any()
        if i % 2:
            b = a
        if i % 3 == 0:
            b = size.round(b * (1 + power(2, -R.randrange(1, size.bits))))
            b = b if abs(b) <= size.max else a
        cases.append((a * (i % 50 != 0), b * (i % 50 != 1)))
    for (x, y), got in zip(cases, test.run(size, "jsr fp_cmp", cases)):
        want = (x > y) - (x < y)
        test.check(got.a == want & 255 and got.stack == 255, f"{size.name} fp_cmp {show(x, y)}", got.a, want & 255)


def toint(test, size):
    edges = [Fraction(n, 8) for n in (262140, -262148, 262139, -262147, -262144, 262144, 524284, -524284)]
    cases = [(Fraction(n, 8),) for n in range(-560000, 560000, 211)] + [(x,) for x in edges * 20]
    for routine, rounded in ("FITINT", math.floor), ("FITRND", lambda x: int(math.copysign(math.floor(abs(x) + Fraction(1, 2)), x))):
        for (x,), got in zip(cases, test.run(size, "jsr " + routine, cases)):
            want = rounded(x)
            out = not -32768 <= want <= 32767
            value = int.from_bytes(got.fac[3:5], "big", signed=True)
            test.check(got.stack == 255 and got.carry == out and (out or value == want),
                       f"{size.name} {routine} {show(x)}", value, want)


def fromint(test, size):
    cases = [(0, 0, i >> 8, 0, i) for i in range(-32768, 32768, 11)]
    test.exact(size, "GIVAYF", cases, lambda *case: ((case[2] << 8) + (case[4] & 255), None), to=Size(False))
    test.exact(size, "uint_flt", cases, lambda *case: (((case[2] & 255) << 8) + (case[4] & 255), None), to=Size(False))


def pack(test, size):
    store, load = ("dstore", "dload_fac") if size.double else ("STORE_FAC_AT_YX", "LOAD_FAC_FROM_YA")
    call = f"""
        lda #$A5
        ldx #15
:       sta buf,x
        dex
        bpl :-
        ldx #<(buf+2)
        ldy #>(buf+2)
        jsr {store}
        ldx #9
:       lda noise,x
        sta FAC-1,x
        dex
        bpl :-
        lda #<(buf+2)
        ldy #>(buf+2)
        jsr {load}"""
    cases = [(size.any() * (i % 9 != 0),) for i in range(3000)]
    for (x,), got in zip(cases, test.run(size, call, cases, "buf")):
        kept = got.shown[:16] == (b"\xA5\xA5" + size.packed(x)).ljust(16, b"\xA5")
        test.check(kept and size.value(got.fac) == x and got.stack == 255 and not (x and got.fac[size.count + 1]),
                   f"{size.name} stored and loaded {show(x)}", got.shown[:16].hex(), size.packed(x).hex())


def convert(test, size):
    if not size.double:
        return
    single = Size(False)
    cases = []
    for i in range(5000):
        x = size.nasty(R.choice((127, R.randrange(-127, 128))))
        if i % 2:  # at or near half of a single's last bit
            m, e = R.getrandbits(23) | 1 << 23, R.randrange(-127, 128)
            x = ((m << 32) + (1 << 31) + R.choice((0, 0, 1 << R.randrange(31), -1))) * power(2, e - 56)
        cases.append((x * (i % 200 != 0),))
    test.exact(size, "FRCSNG", cases, single.fit, to=single)
    cases = [(single.any(),) for _ in range(5000)]
    test.exact(single, "CDBLF", cases, lambda x: (x, None), to=size)


# ---- Numbers from text and to text

def read(test, size):
    """ten_num: a whole number times a power of ten."""
    cases, wants = [], []
    while len(cases) < 5000:
        n = R.getrandbits(64) % 10 ** R.randrange(1, 20) or 1
        digits = len(str(n))
        e = R.randrange(27) - 13 - digits // 2 if len(cases) % 3 else R.randrange(76) - 38 - digits + 1
        x = n * power(10, e)
        if MIN * Fraction(101, 100) <= x <= size.max * Fraction(999, 1000):
            cases.append((b"\0" + bytes(1) + n.to_bytes(8, "big"), 0, e))
            wants.append((n, e, size.round(x)))
    off = 0
    for (n, e, want), got in zip(wants, test.run(size, "jsr ten_num", cases)):
        value = size.value(got.fac)
        ok = value == want
        if size.double and abs(e) > 27 and not ok:  # the number next to the nearest will do
            ok = abs(value - want) < want * power(2, -55) * Fraction(101, 100)
            off += ok
        test.check(ok and got.stack == 255 and not got.error, f"{size.name} read {n}E{e}", show(value), show(want))
    print(f"  {size.name} read: {off} are the number next to the nearest")


def printed(size, count):
    for i in range(count):
        yield abs(size.nasty(R.randrange(-30, 30) if i % 3 else R.randrange(-127, 128)))


def digits(test, size):
    """no_digits: the first 9 or 18 digits, and whether to round up."""
    width = 18 if size.double else 9
    cases = [(x,) for x in printed(size, 5000)]
    call = "jsr no_digits\n lda dfo_k"
    off = 0
    for (x,), got in zip(cases, test.run(size, call, cases, "dfo_d")):
        k = got.a - 256 * (got.a > 127)
        y = x * power(10, width - k)
        value, half = int("".join(map(str, got.shown[:width]))), got.shown[width] == 5
        ok = max(got.shown[:width]) <= 9 and got.shown[0] and got.stack == 255
        good = ok and value == math.floor(y) and half == (y - value >= Fraction(1, 2))
        near = abs(y - value - Fraction(1, 2)) < Fraction(1, 10**10) or abs(y - value - 1) < Fraction(1, 10**12)
        if ok and not good and (near and abs(y - value) <= 1 or size.double and abs(width - k) > 27 and abs(value + half / 2 - y) < 2):
            off += 1
            good = True
        test.check(good, f"{size.name} digits of {show(x)}", f"{value} {half} E{k}", float(y))
    print(f"  {size.name} digits: {off} are off in the last one")


def list_(test, size):
    """num_list: the fewest digits that read as the same number."""
    cases = [(x,) for x in printed(size, 4000)]
    for _ in range(1000):
        x = size.round((R.randrange(10**16 if size.double else 10**7) + 1) * power(10, R.randrange(30) - 20))
        cases.append((x,))
    call = "stz num_nx\n lda #$A5\n sta FOUTBUF_END\n sta FOUTBUF_END+1\n jsr num_list"
    end = test.names["FOUTBUF_END"] - test.names["FOUTBUF"] - 1
    off = 0
    for (x,), got in zip(cases, test.run(size, call, cases, "FOUTBUF+1")):
        text = got.shown.split(b"\0")[0].decode("latin-1")
        match = re.fullmatch(r"(\d*)\.?(\d*)(?:[ED]([+-]?\d+))?[!#]?", text)
        if not match or got.stack != 255 or got.shown[end:end + 2] != b"\xA5\xA5":
            test.check(False, f"{size.name} list {show(x)}", text, "a number")
            continue
        whole, part, e = match[1], match[2], int(match[3] or 0)
        shown = (whole + part).strip("0")
        y = int(whole + part) * power(10, e - len(part))
        last = len((whole + part).rstrip("0")) - len(whole) - e  # the last digit is worth 10^-last
        ok = len(shown) <= (18 if size.double else 9)
        same = size.round(y) == x
        exact = not size.double or abs(last) <= 27
        if exact and len(shown) > 1 and y != x:  # one digit less must be another number
            short = Fraction(Context(prec=len(shown) - 1).divide(x.numerator, x.denominator))
            ok = ok and size.round(short) != x
        if not exact and not same:
            same = abs(size.round(y) - x) < x * power(2, -55) * Fraction(101, 100)
            off += same
        test.check(ok and same, f"{size.name} list {show(x)}", text, show(x))
    print(f"  {size.name} list: {off} read as the number next to the nearest")


ROUTINES = dict(add=add, sub=sub, mul=mul, div=div, sqr=sqr, sin=sin, cos=cos, tan=tan, atn=atn, log=log, exp=exp,
                pow=pow, int=int_, cmp=cmp, toint=toint, fromint=fromint, pack=pack, convert=convert, read=read,
                digits=digits, list=list_)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("rom")
    parser.add_argument("routine", choices=ROUTINES)
    parser.add_argument("--save-file", help=argparse.SUPPRESS)  # rp6502_test() gives one
    args = parser.parse_args()
    test = Test(os.path.abspath(args.rom))
    for double in False, True:
        ROUTINES[args.routine](test, Size(double))
    print(f"{args.routine}: {test.tried} tried, {test.wrong} wrong")
    sys.exit(test.wrong != 0)


if __name__ == "__main__":
    main()
