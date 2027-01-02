#!/usr/bin/env python3
"""Makes fpconst.asm, the maths functions' series and constants, for singles
(4 mantissa bytes, the last a guard byte) and doubles (8).

    python3 src/fpconst.py OUT
"""

import math
import sys
from decimal import Decimal, getcontext
from fractions import Fraction

getcontext().prec = 45

GRID = 1500                     # steps in the search for a series' worst errors


def power_series(coefficients):
    """The function of u with these coefficients, the constant term first."""
    backwards = coefficients[::-1]

    def value(u):
        total = Decimal(0)
        for c in backwards:
            total = total * u + c
        return total
    return value


# Each function is even or odd in x, but for EXP, so its series is in u = x*x.
# An odd one is divided by x (TAN's is multiplied by it), which leaves an even one.

atn = power_series([Decimal((-1) ** k) / (2 * k + 1) for k in range(60)])


def arctan(x):
    half = x / (1 + (1 + x * x).sqrt())     # the tangent of half the angle
    return 2 * half * atn(half * half)


PI = 4 * arctan(Decimal(1))
LN2 = Decimal(2).ln()
QUARTER = (PI / 2) ** 2         # SIN COS TAN: x is in quarter turns

sin = power_series([PI / 2 * (-QUARTER) ** k / math.factorial(2 * k + 1)
                    for k in range(25)])
cos = power_series([(-QUARTER) ** k / math.factorial(2 * k)
                    for k in range(25)])
log = power_series([2 / LN2 / (2 * k + 1) for k in range(40)])
exp = power_series([LN2 ** (k + 1) / math.factorial(k + 1)     # (2^u - 1) / u
                    for k in range(30)])


def tan(u):
    return cos(u) / sin(u)


# The terms: in a single, in a double, and how many of a double's, the highest
# powers, are kept and summed as singles.
SERIES = [
    # name  function  lowest and highest u                    terms
    ("sin", sin, Decimal(0),         Decimal("0.25"),         4, 8, 3),
    ("cos", cos, Decimal(0),         Decimal("0.25"),         5, 8, 3),
    ("tan", tan, Decimal(0),         Decimal("0.25"),         5, 11, 4),
    ("atn", atn, Decimal(0),         Decimal("0.1251") ** 2,  3, 7, 3),
    ("log", log, Decimal(0),         Decimal("0.17165") ** 2, 4, 9, 3),
    ("exp", exp, Decimal("-0.0625"), Decimal("0.0625"),       4, 8, 4),
]

CONSTANTS = (
    [(f"ex{i}", Decimal(2) ** (Decimal(i) / 8)) for i in range(8)]
    + [(f"at{i}", arctan(Decimal(i) / 4)) for i in range(1, 5)]
    + [("2pi", 2 / PI), ("ln2", LN2), ("l2e", 1 / LN2)]
    + [(f"e{1 << i}", Decimal(10) ** (1 << i)) for i in range(6)])


def solve(rows):
    """Solves linear equations, each a list of factors and then the result."""
    size = len(rows)
    for col in range(size):
        best = max(range(col, size), key=lambda r: abs(rows[r][col]))
        rows[col], rows[best] = rows[best], rows[col]
        pivot = rows[col]
        for r in range(size):
            if r != col:
                m = rows[r][col] / pivot[col]
                rows[r] = [a - m * b for a, b in zip(rows[r], pivot)]
    return [rows[i][size] / rows[i][i] for i in range(size)]


def chebyshev(low, high, steps):
    """Points from low to high, closest together at the ends."""
    return [(low + high) / 2
            - (high - low) / 2 * Decimal(math.cos(math.pi * i / steps))
            for i in range(steps + 1)]


def remez(grid, nodes, terms):
    """The polynomial with the smallest worst error, and that error. grid and
    nodes list (u, the function there, the weight its error is divided by)."""
    while True:
        # the polynomial whose error at the nodes is one size, by turns + and -
        *poly, level = solve(
            [[u ** j if j else Decimal(1) for j in range(terms)]
             + [(-1) ** i * scale, f]
             for i, (u, f, scale) in enumerate(nodes)])
        # the worst point of each run of errors with one sign: the next nodes
        value = power_series(poly)
        peaks = []
        for point in grid:
            u, f, scale = point
            error = (value(u) - f) / scale
            if not peaks or (error > 0) != (peaks[-1][0] > 0):
                peaks.append((error, point))
            elif abs(error) > abs(peaks[-1][0]):
                peaks[-1] = (error, point)
        worst = max(abs(error) for error, _ in peaks)
        while len(peaks) > terms + 1:
            del peaks[0 if abs(peaks[0][0]) < abs(peaks[-1][0]) else -1]
        if len(peaks) <= terms or worst < abs(level) * Decimal("1.001"):
            return poly, worst
        nodes = [point for _, point in peaks]


def number(x, size):
    """The .byte line of x with size mantissa bytes."""
    bits = int(Fraction(abs(x)) * 2 ** 200)
    length = bits.bit_length()
    mantissa = ((bits >> (length - 8 * size - 1)) + 1) >> 1
    data = bytearray(mantissa.to_bytes(size, "big"))
    data[0] = data[0] & 127 | (128 if x < 0 else 0)
    return "        .byte " + ",".join(
        f"${b:02X}" for b in [length - 200 + 128, *data])


def series_lines(name, function, low, high, single, double, short, size):
    if size == 4:
        label, terms, short = f"ps_{name}", single, 0
    else:
        label, terms = f"pd_{name}", double

    def points(steps):
        # SIN's error is kept small relative to its value
        return [(u, f, f if name == "sin" else Decimal(1))
                for u in chebyshev(low, high, steps) for f in [function(u)]]

    poly, error = remez(points(GRID), points(terms), terms)
    if name == "log":
        # every cut on the way makes LOG2 a little small: 2 more in the guard byte
        poly[0] += Decimal(2) ** (3 - 8 * size)
    poly.reverse()
    if name == "cos":
        poly.pop()              # it is 1, and so is the first constant: shared
    lines = [f"{label}: .byte {(short or terms) - 1} ; error 2^{math.log2(error):.1f}"]
    if short:
        lines += [number(c, 4) for c in poly[:short]]
        lines.append(f"        .byte {terms - short}")
    return lines + [number(c, size) for c in poly[short:]]


def constant_lines(size):
    return ["k_s:" if size == 4 else "k_d:"] + [number(x, size) for _, x in CONSTANTS]


def main():
    out = ["""\
; Made by src/fpconst.py; not edited by hand.
; A number: the exponent, then the mantissa with the sign for its top bit. A series:
; the count of terms less one, then its coefficients, the highest power first; a
; double's is two, the first in singles (fparith.inc poly).
k_one = 0"""]
    out += [f"k_{name} = {i}" for i, (name, _) in enumerate(CONSTANTS)]
    names = [s[0] for s in SERIES]
    out.append("ktl:")
    out += [f"p_{n}: .byte <ps_{n},<pd_{n}" for n in names]
    out.append("kth:")
    out += [f" .byte >ps_{n},>pd_{n}" for n in names]
    out.append("""\
; The series and the constants are in XRAM, the asset dialect-<label>y (fparith.inc
; ldb reads them through portal 1).
.in tables.MATHTABLES""")
    cos_series = [s for s in SERIES if s[0] == "cos"]
    others = [s for s in SERIES if s[0] != "cos"]
    for s in others + cos_series:
        out += series_lines(*s, 4)
    out += constant_lines(4)        # after COS, whose last term is k_one
    for s in cos_series:
        out += series_lines(*s, 8)
    out += constant_lines(8)
    for s in others:
        out += series_lines(*s, 8)
    out.append(".end")
    with open(sys.argv[1], "w", newline="\n") as f:
        f.write("\n".join(out) + "\n")


main()
