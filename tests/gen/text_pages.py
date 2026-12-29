#!/usr/bin/env python3
# Usage: python3 tests/gen/text_pages.py tests/cases/control/text_pages.bas
#        python3 tests/gen/text_pages.py tests/pager/text_pages.bas pager
"""Writes tests/cases/control/text_pages.bas (and the pager variant)."""
import sys
pager = len(sys.argv) > 2 and sys.argv[2] == "pager"
prog = r'''20 C=0:K=0:RESTORE
30 GOSUB 500:GOSUB 500 :C=C+1
40 ON 2 GOSUB 500,510,500:ON 3 GOSUB 500,510,520
50 IF 1 THEN GOSUB 510 ELSE PRINT "NO"
60 GOTO 200
70 C=C+1000
80 C=C+1000
90 C=C+1000
100 C=C+1000
110 C=C+1000
120 C=C+1000
130 C=C+1000
140 C=C+1000
150 C=C+1000
160 C=C+1000
200 IF C=99 THEN C=12345.67:C=C+1.5E+10:C=C+255:C=C+32767
210 IF C=98 THEN C=1 ELSE C=C+3
220 READ A,B$:C=C+A+LEN(B$)
230 FOR I=1 TO 3
240 C=C+I
250 NEXT I
260 W=0:WHILE W<3
270 W=W+1:C=C+W
280 WEND
290 ABC=5:C=C+ABC*2
300 K=K+1:IF K<4 THEN 60
310 PRINT "SUM";C:END
500 C=C+1:RETURN
510 C=C+2:RETURN
520 C=C+3:RETURN
600 DATA 7,"XY",7,"XY",7,"XY",7,"XY"'''
if not pager:
    # Two rounds of each loop take every way through it.
    for old, new in (("FOR I=1 TO 3", "FOR I=1 TO 2"), ("WHILE W<3", "WHILE W<2"), ("K<4", "K<2"),
                     ('DATA 7,"XY",7,"XY",7,"XY",7,"XY"', 'DATA 7,"XY",7,"XY"')):
        prog = prog.replace(old, new)
prog = prog.split("\n")
out = []
out.append("REM FLOW STATEMENTS WITH THEIR BYTES AT EVERY PAGE OFFSET: LINES 10")
out.append("REM AND 11 GROW A BYTE BEFORE EACH RUN, 256 RUNS (OVER %d S: A SWEEP)" % (1 if pager else 2))
if pager:
    out.append("REM THE TEXT'S PAGES LEAVE THEIR FRAMES BEFORE EACH RUN (PGT 13) AND")
    out.append("REM COME BACK IN REVERSE, SO PAGE P+1'S FRAME DOES NOT FOLLOW P'S;")
    out.append("REM A SANDBOX OF 6 FRAMES MAKES THE RUN PAGE TOO")
out.extend(prog)
if pager:
    out.append("PGT 0,64,69")
for k in range(256):
    a = min(k, 200)
    b = k - a
    # A line that did not grow is not typed again.
    if pager or k <= 200:
        out.append("10 REM" + "-" * a)
    if pager or k == 0 or k > 200:
        out.append("11 REM" + "+" * b)
    if pager:
        out.append("PGT 13,2:PGT 13,3:PGT 13,4:PGT 13,5:PGT 13,6")
        out.append("PGT 1,6:PGT 1,5:PGT 1,4:PGT 1,3:PGT 1,2")
    out.append("RUN")
if pager:
    out.append("PGT 10")
open(sys.argv[1], "w").write("\n".join(out) + "\n")
