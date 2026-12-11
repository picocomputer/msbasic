#! args -d4S
Q$=CHR$(34):OPEN "O",1,"P.BAS"
PRINT #1,"10 print ";Q$;"plain file";Q$
CLOSE 1
LOAD "P.BAS"
LIST
