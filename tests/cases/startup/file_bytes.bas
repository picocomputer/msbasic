#! args PROG.BAS
#! startup
#! file PROG.BAS cr noend escapes
10 PRINT "CR ONLY, \x41 BYTE, \\ BACKSLASH"
20 PRINT "NO LINE END AFTER THIS"
#! endfile
LIST
