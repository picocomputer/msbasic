#! only 4 1 REM yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
#! only 5 1 REM yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
2 DEF SEG=0:QWXQWXQWXQWX=7:REM xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
3 A$=STRING$(252,"A"):Z=PEEK(1024+PEEK({{TXTPG}})):PGT 0,Z+1,Z+1:PGT 13,255:PRINT ASC(A$);65QWXQWXQWXQWX
4 PGT 10:PRINT "END"
5 END
9000 REM A name that reaches its page's end, read on into a next RAM frame
9010 REM that holds name characters (a string of 252 A's, page 255): in
9020 REM dialect 5 line 3's NAMPFX is at $F9 of page 3, the name runs onto
9030 REM page 4, and the byte before NAMPFX is "A" (65's constant). The
9040 REM fast reader (var.s name_scan) must not let Y wrap past 255 and
9050 REM stop at Y=1 (NAMPFX) as if the name were 1 long. Lines 1-3 must
9060 REM keep their lengths. PGT 0 makes frame Z+1, the one after line 3's
9070 REM page's, the only frame the clock takes; PGT 13 sends page 255 out,
9080 REM so ASC(A$) brings it into frame Z+1.
RUN
