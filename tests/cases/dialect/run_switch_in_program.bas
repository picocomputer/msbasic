#! args -d4S
Q$=CHR$(34):OPEN 1,"P.BAS","w"
PRINT#1,"REM Picocomputer 6502 BASIC dialect 5S"
PRINT#1,"10 print ";Q$;"Chained";Q$
CLOSE 1
10 PRINT "BEFORE"
20 RUN "P.BAS"
RUN
