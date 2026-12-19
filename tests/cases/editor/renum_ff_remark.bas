#! file R.BAS escapes
10 REM \xff
300 GOTO 400
310 PRINT "A\xff":GOTO 400
400 END
#! endfile
REM A remark or string that ends in byte 255 does not run RENUM past
REM the end of its line.
LOAD "R.BAS"
RENUM 1000
LIST 1010-
