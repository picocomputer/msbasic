#!/usr/bin/env python3
# Usage: python3 tests/gen/line_pointers.py
"""Writes the line pointer cases whose lines are long: control/
line_pointer_page_end, and the pager's line_pointer_reads and
line_pointer_bytes. Run from the repository's top."""

X = lambda n: "X" * n
Y = "Y" * 246


def write(path, lines):
    open(path, "w").write("\n".join(lines) + "\n")


# Line 10 grows a byte a run, so line 20's number crosses the page's end
# in both dialects (dialect 5 drops the spaces after REM and GOTO: its
# number sits 2 bytes earlier, so 2 more X's put it at the same place).
out = ["REM A JUMP'S LINE NUMBER WHOSE BYTES CROSS A PAGE'S END: LINE 10 GROWS",
       "REM A BYTE BEFORE EACH RUN, SO LINE 20'S NUMBER MOVES OVER THE PAGE'S END",
       "20 GOTO 40", '30 PRINT "WRONG 30"', "40 K=K+1:IF K<3 THEN 20",
       '50 PRINT "K";K']
for n in range(238, 246):
    out += ["10 REM " + X(n), "RUN", "LIST 20-40"]
write("tests/cases/control/line_pointer_page_end.bas", out)

out = ["10 REM A JUMP THAT HAS RUN ONCE GOES THROUGH ITS POINTER: THE PAGES OF",
       "20 REM THE REM LINES BEFORE ITS LINE LEAVE THEIR FRAMES (PGT 13), IN A",
       "30 REM SANDBOX OF 4 FRAMES, SO A SEARCH FROM THE START READS THEM, AND",
       "40 REM THE SECOND GOTO AND GOSUB READ NO PAGE",
       "50 S={{pgt_seeks}}:PGT 0,64,67",
       "60 FOR K=1 TO 2:GOTO 2000"]
out += ["%d REM %s" % (100 + 10 * i, X(246)) for i in range(10)]
out += ["1010 RETURN",
        "1030 B=PEEK(S+1):GOSUB 1010:C=PEEK(S+1)",
        '1040 PRINT "PASS";K;"GOTO READS";(B-A) AND 255;"GOSUB READS";(C-B) AND 255',
        "1050 NEXT K:PGT 10:END",
        "2000 DEF SEG=0:FOR P=2 TO 7:PGT 13,P:NEXT P:A=PEEK(S+1):GOTO 1030",
        "RUN"]
write("tests/pager/line_pointer_reads.bas", out)

out = ["REM A POINTER WHOSE BYTES CROSS A PAGE'S END (LINE 10'S LENGTH PUTS",
       "REM LINE 20'S CODE AT 766, THEN 767): ITS PAGES LEAVE THEIR FRAMES BEFORE",
       "REM AND AFTER EACH CHANGE (PGT 13), SO WHAT IS READ BACK WAS WRITTEN TO",
       "REM BASIC.TMP: CODE 13 AND LINE 1000'S ADDRESS LESS 1 AFTER A RUN, 14",
       "REM AND 1000 ONCE A LINE IS ENTERED (THE SAME LINE 50: NOTHING MOVES).",
       "REM NO OTHER JUMP IS ON PAGES 2 AND 3. DIALECT 5 DROPS THE SPACE AFTER",
       "REM GOTO",
       "20 GOTO 1000", '30 PRINT "WRONG 30"', "40 REM " + Y, "50 REM " + Y,
       "1000 K=K+1:IF K<2 THEN 20",
       '1010 DEF SEG=0:PRINT "K";K;"BYTES";:PGT 13,2:PGT 13,3:PGT 1,2:PGT 1,3:FOR Q=766 TO 769',
       "1020 PRINT PEEK(PEEK({{PG2FR}}+INT(Q/256))*256+Q-INT(Q/256)*256);:NEXT:PRINT"]
for n4, n5 in ((240, 242), (241, 243)):
    out += ["#! only 4 10 REM " + X(n4), "#! only 5 10 REM " + X(n5),
            "PGT 13,2:PGT 13,3", "RUN", "RUN", "LIST 20", "PGT 13,2:PGT 13,3",
            "50 REM " + Y, "GOTO 1010"]
write("tests/pager/line_pointer_bytes.bas", out)
