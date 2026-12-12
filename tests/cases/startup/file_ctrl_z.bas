#! args PROG.BAS
#! startup
#! file PROG.BAS crlf escapes
10 PRINT "LINE 10"
\x1a20 PRINT "NOT READ"\x07
#! endfile
LIST
