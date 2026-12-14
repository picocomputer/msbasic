#! nosentinel
10 REM With every frame pinned or lent, the clock finds none: BASIC says
20 REM so and ends (a bug, never a program's error).
30 R={{pgt_res}}
40 PGT 0,64,67:PGT 5
50 FOR P=200 TO 202:PGT 1,P:PGT 4,P-200,PEEK(R):NEXT
60 PRINT "ALL TAKEN"
70 PGT 1,203
80 PRINT "NOT HERE"
RUN
