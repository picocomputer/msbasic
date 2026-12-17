#! args -d4
Q$=CHR$(34):OPEN "P.BAS" FOR OUTPUT AS 1
PRINT #1,"10 print ";Q$;"plain file";Q$
CLOSE 1
LOAD "P.BAS"
LIST
