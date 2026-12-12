REM A drive or device that isn't there: the OS says no such device,
REM which is Device Unavailable through the one OS error table, for
REM OPEN and NAME alike, whatever the name looks like.
10 ON ERROR GOTO 900
20 OPEN "O",3,"TTY:"
30 OPEN "O",1,"F1":CLOSE 1
40 PRINT #3,"I Q";:OPEN "I",1,"Q:X"
50 PRINT #3,"O Q";:OPEN "O",1,"q:\X"
60 PRINT #3,"A Q";:OPEN "A",1,"Q:X"
70 PRINT #3,"R Q";:OPEN "R",1,"Q:X"
80 PRINT #3,"R Q L0";:OPEN "R",1,"Q:X",0
90 PRINT #3,"I 9";:OPEN "I",1,"9:X"
100 PRINT #3,"I MSC9";:OPEN "I",1,"msc9:X"
110 PRINT #3,"I NOPE";:OPEN "I",1,"NOPE:X"
120 PRINT #3,"I QQ";:OPEN "I",1,"QQ:X"
130 PRINT #3,"I MSCX";:OPEN "I",1,"MSCX:X"
140 PRINT #3,"NAME TO Q";:NAME "F1" AS "Q:G"
150 PRINT #3,"NAME TO NOPE";:NAME "F1" AS "NOPE:G"
160 PRINT #3,"NAME FROM Q";:NAME "Q:F1" AS "G"
170 PRINT #3,"NAME Q TO NOPE";:NAME "Q:F1" AS "NOPE:G"
180 PRINT #3,"NAME NOPE TO Q";:NAME "NOPE:F1" AS "Q:G"
190 PRINT #3,"NAME TO SAVE";:NAME "F1" AS "SAVE:/G"
200 KILL "F1"
210 END
900 PRINT #3," ERR";ERR;"ERL";ERL:RESUME NEXT
RUN
