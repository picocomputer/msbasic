#! nosentinel
10 REM A seek of basic.tmp that fails ends BASIC with the OS's error:
20 REM the sandbox's 4 frames hold stale pages, and the fifth page wants
30 REM one of them written, at a place the pager does not know yet.
40 PGT 0,64,67:FOR P=200 TO 203:PGT 2,P:NEXT:PGT 11
50 PRINT "CLOSED"
60 PGT 1,204
70 PRINT "NOT HERE"
RUN
