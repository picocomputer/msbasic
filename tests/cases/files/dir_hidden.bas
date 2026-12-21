MKDIR "h"
OPEN "h/.secret" FOR OUTPUT AS 1:PRINT #1,"hidden":CLOSE
OPEN "h/seen" FOR OUTPUT AS 1:CLOSE
KILL "h/*"
RMDIR "h"
KILL "h/.secret"
RMDIR "h"
MKDIR "h"
MKDIR "h"
RMDIR "h"
