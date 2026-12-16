#! args -d4
Q$=CHR$(34):OPEN "O",1,"P.BAS"
PRINT #1,"REM Picocomputer 6502 BASIC dialect 5"
PRINT #1,"10 print ";Q$;"Hello from five";Q$
CLOSE 1
LOAD "P.BAS"
#! dialect 5
LIST
print "Typed in five"
SAVE "Q.BAS"
900 OPEN "I",1,"Q.BAS":INPUT #1,A$:PRINT A$:CLOSE 1:END
RUN 900
