#! args -d4S
#! file P.BAS
REM dialect 5S
10 print "In 5S"
20 print #1,"x"
#! endfile
OPEN "O",1,"KEEP.TXT"
LOAD "P.BAS",R
