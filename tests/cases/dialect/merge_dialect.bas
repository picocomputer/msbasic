#! file D4.BAS
REM Picocomputer 6502 BASIC dialect 4S
10 PRINT "FROM 4S"
#! endfile
#! file D5.BAS
rem dialect 5s
20 PRINT "FROM 5S"
#! endfile
#! file LATE.BAS
30 PRINT "LATE"
REM dialect 4S
#! endfile
#! file BLANK.BAS

REM dialect 4S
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
