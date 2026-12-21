#! file GW crlf noend escapes
10 PRINT "GW 10"
20 PRINT "GW 20"
\x1a
#! endfile
#! file AFTER escapes
10 PRINT "A 10"
\x1a20 PRINT "NOT READ"\x07
30 garbage\x00\x1a\x01
#! endfile
#! file MID escapes
10 PRINT "M 10"
20 PRINT "M 20"\x1a30 PRINT "NOT READ"
#! endfile
#! file ONLY escapes
\x1a10 PRINT "NOT READ"
#! endfile
#! file MRG escapes
15 PRINT "MRG 15"
\x1a99 PRINT "NOT READ"
#! endfile
REM A Ctrl-Z ends a loaded file: the rest is ignored, with no error.
LOAD "GW"
LIST
LOAD "AFTER"
LIST
LOAD "MID"
LIST
MERGE "MRG"
LIST
LOAD "ONLY"
LIST
RUN "GW"
SAVE "S"
OPEN "S" FOR INPUT AS #1
PRINT LOF(1)
CLOSE
