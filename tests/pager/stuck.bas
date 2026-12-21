10 REM With every frame pinned or lent, the clock finds none: BASIC says
20 REM so and ends (a bug, never a program's error). ALL TAKEN is printed
25 REM first (a string printed takes PIN1 and PIN2), and the rest is one
26 REM line, so PIN0 (CHRGET's) stays on its frame.
30 DEF SEG=0:R={{pgt_res}}:PRINT "ALL TAKEN"
40 PGT 0,64,67:PGT 5:FOR P=200 TO 202:PGT 1,P:PGT 4,P-200,PEEK(R):NEXT:PGT 1,203
80 PRINT "NOT HERE"
RUN
#! exit
