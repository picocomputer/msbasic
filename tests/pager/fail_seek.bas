#! nosentinel
10 REM A seek of basic.tmp that fails ends BASIC with the OS's error.
20 PGT 0,64,67:PGT 11
30 PRINT "CLOSED"
40 PGT 1,200
50 PRINT "NOT HERE"
RUN
