#! args -d4
OPEN "O",1,"KEEP1.TXT":OPEN "O",2,"KEEP2.TXT":OPEN "O",3,"KEEP3.TXT"
Q$=CHR$(34):OPEN "O",4,"P.BAS"
PRINT #4,"REM Picocomputer 6502 BASIC dialect 5"
PRINT #4,"10 for i=1 to 7:open ";Q$;"o";Q$;",i,";Q$;"f";Q$;"+chr$(48+i):print i;:next"
CLOSE 4
RUN "P.BAS"
#! dialect 5
