10 REM A write of basic.tmp that fails ends BASIC with the OS's error.
20 REM The first eviction writes slot 200 and leaves the file at slot
30 REM 201, so the second writes there with no seek.
40 DEF SEG=0:S={{pgt_seeks}}
50 PGT 0,64,67:FOR P=200 TO 203:PGT 2,P:NEXT:PGT 1,204
60 PRINT "WRITES";PEEK(S+2);"SEEKS";PEEK(S):PGT 11
70 PGT 1,205
80 PRINT "NOT HERE"
RUN
#! exit
