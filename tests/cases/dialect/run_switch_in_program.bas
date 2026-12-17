#! args -d4
Q$=CHR$(34):OPEN "P.BAS" FOR OUTPUT AS 1
PRINT #1,"REM Picocomputer 6502 BASIC dialect 5"
PRINT #1,"10 print ";Q$;"Chained";Q$
CLOSE 1
10 PRINT "BEFORE"
20 RUN "P.BAS"
RUN
#! dialect 5
