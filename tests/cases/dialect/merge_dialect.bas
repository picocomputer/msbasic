#! file D4.BAS
REM Picocomputer 6502 BASIC dialect 4
10 PRINT "FROM 4"
#! endfile
#! file D5.BAS
rem dialect 5
20 PRINT "FROM 5"
#! endfile
#! file LATE.BAS
30 PRINT "LATE"
REM dialect 4
#! endfile
#! file BLANK.BAS

REM dialect 4
40 PRINT "AFTER A BLANK LINE"
#! endfile
MERGE "D4.BAS"
PRINT ERR
ERROR 5
MERGE "D5.BAS"
PRINT ERR
MERGE "LATE.BAS"
MERGE "BLANK.BAS"
LIST
