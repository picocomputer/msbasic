#! args -d4S
Q$=CHR$(34):OPEN "O",1,"P.BAS"
PRINT #1,"rem PICOCOMPUTER 6502 basic DIALECT   5s  "
PRINT #1,"10 print ";Q$;"Running in five";Q$
PRINT #1,"20 print ";Q$;"Line 20";Q$
CLOSE 1
RUN "P.BAS"
print "Prompt in five"
