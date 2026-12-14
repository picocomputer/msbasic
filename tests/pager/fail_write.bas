#! nosentinel
10 REM A write of basic.tmp that fails ends BASIC with the OS's error.
20 REM The first eviction writes slot 65 and leaves the file at slot 66,
30 REM so the second writes there with no seek.
40 S={{pgt_seeks}}
50 PGT 0,64,67:PGT 1,200
60 PRINT "WRITES";PEEK(S+2);"SEEKS";PEEK(S):PGT 11
70 PGT 1,201
80 PRINT "NOT HERE"
RUN
