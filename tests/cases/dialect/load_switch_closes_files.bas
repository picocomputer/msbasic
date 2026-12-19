#! args -d4
OPEN "KEEP1.TXT" FOR OUTPUT AS 1:OPEN "KEEP2.TXT" FOR OUTPUT AS 2:OPEN "KEEP3.TXT" FOR OUTPUT AS 3
Q$=CHR$(34):OPEN "P.BAS" FOR OUTPUT AS 4
PRINT #4,"REM Picocomputer 6502 BASIC dialect 5"
PRINT #4,"10 for i=1 to 7:open ";Q$;"f";Q$;"+chr$(48+i) for output as i:print i;:next"
CLOSE 4
RUN "P.BAS"
#! dialect 5
