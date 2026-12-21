#! args -d4
OPEN "P.BAS" FOR OUTPUT AS 1
PRINT #1,"REM Picocomputer 6502 BASIC dialect 5";
CLOSE 1
LOAD "P.BAS"
#! dialect 5
print "now in five"
