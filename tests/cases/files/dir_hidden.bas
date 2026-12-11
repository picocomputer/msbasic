MKDIR "h"
OPEN "O",1,"h/.secret":PRINT #1,"hidden":CLOSE
OPEN "O",1,"h/seen":CLOSE
KILL "h/*"
RMDIR "h"
KILL "h/.secret"
RMDIR "h"
MKDIR "h"
MKDIR "h"
RMDIR "h"
