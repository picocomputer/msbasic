#! file P.BAS
REM Picocomputer 6502 BASIC dialect ZZ
10 PRINT 1
#! endfile
#! file D.TXT
HELLO
#! endfile
OPEN "I",1,"D.TXT"
LOAD "P.BAS",R
INPUT #1,A$
LIST
