#! args -d4
Q$=CHR$(34):OPEN "P.BAS" FOR OUTPUT AS 1
PRINT #1,"rem PICOCOMPUTER 6502 basic DIALECT   5  "
PRINT #1,"10 print ";Q$;"Running in five";Q$
PRINT #1,"20 print ";Q$;"Line 20";Q$
CLOSE 1
RUN "P.BAS"
#! dialect 5
print "Prompt in five"
