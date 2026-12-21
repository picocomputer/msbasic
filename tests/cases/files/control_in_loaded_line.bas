#! file BEL escapes
10 PRINT "BEFORE"
20 A$="X\x07Y"
30 PRINT "AFTER"
#! endfile
#! file NUL escapes
10 PRINT "A\x00B"
#! endfile
#! file DEL escapes
10 PRINT "A"
20 REM \x7f
#! endfile
#! file ESC escapes
10 PRINT 1:\x1b
#! endfile
#! file LAST escapes
10 PRINT "A"
20 PRINT "B"\x1f
#! endfile
#! file TAB escapes
10\x09PRINT "A\x09B";LEN("\x09\x09")
20 \x09PRINT 2:REM\x09X
#! endfile
#! file M escapes
5 PRINT "M5"
15 PRINT "\x01"
25 PRINT "M25"
#! endfile
REM A control character in a loaded line is a Syntax error, in a string
REM or remark too, and LOAD leaves no program. A tab becomes a space.
10 PRINT "OLD"
LOAD "BEL"
LIST
10 PRINT "OLD"
LOAD "NUL"
LIST
LOAD "DEL"
LIST
LOAD "ESC"
LIST
LOAD "LAST"
LIST
LOAD "TAB"
LIST
RUN
NEW
10 PRINT "OLD"
MERGE "M"
LIST
RUN "BEL"
LIST
