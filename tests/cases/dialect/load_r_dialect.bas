#! file P5.BAS
REM Picocomputer 6502 BASIC dialect 5S
10 PRINT "IN 5S"
#! endfile
#! file P4.BAS
REM Picocomputer 6502 BASIC dialect 4S
10 PRINT "IN 4S"
#! endfile
#! file PZ.BAS
REM Picocomputer 6502 BASIC dialect ZZ
10 PRINT 1
#! endfile
#! file D.TXT
ONE
TWO
THREE
#! endfile
#! file R.BAS
10 RUN "P4.BAS",R
#! endfile
#! file RR.BAS
10 RUN "P5.BAS",R
#! endfile
10 PRINT "KEPT"
OPEN "I",1,"D.TXT"
LOAD "P5.BAS",R
LOAD "P4.BAS",R
LOAD "PZ.BAS",R
INPUT #1,A$:PRINT A$
LIST
RUN "R.BAS",R
RUN "RR.BAS",R
INPUT #1,A$:PRINT A$
