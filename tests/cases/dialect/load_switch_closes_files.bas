#! args -d4S
OPEN 1,"KEEP1.TXT","w":OPEN 2,"KEEP2.TXT","w":OPEN 3,"KEEP3.TXT","w"
Q$=CHR$(34):OPEN 4,"P.BAS","w"
PRINT#4,"REM Picocomputer 6502 BASIC dialect 5S"
PRINT#4,"10 for i=1 to 8:open i,";Q$;"f";Q$;"+chr$(48+i),";Q$;"w";Q$;":print i;:next"
CLOSE 4
RUN "P.BAS"
