10 REM The common loops, with the test build's check after every free:
20 REM D, the slides each made (gc.s). A join passes by its first string's
30 REM page, so S$=S$+X$ never slides the new S$; a temporary's lock sends
40 REM the string made from it to the other page (the two take turns), so
50 REM in the speed test's loop only T$'s 3 bytes slide, once a turn.
60 DEF SEG=0:S$="":GOSUB 800:FOR I=1 TO 200:S$=S$+"X":NEXT:E$=STRING$(200,"X"):P$="APPEND":GOSUB 900
70 S$="":GOSUB 800:FOR I=1 TO 120:S$=S$+CHR$(65+I MOD 26):T$=MID$(S$,I\2+1,3):NEXT
80 E$="":FOR I=1 TO 120:E$=E$+CHR$(65+I MOD 26):NEXT:P$="SPEED":GOSUB 900:PRINT T$
90 S$="":GOSUB 800:FOR I=1 TO 120:S$=S$+"Y":L$=LEFT$(S$,I):NEXT:E$=STRING$(120,"Y"):P$="LEFT":GOSUB 900:PRINT L$=E$
100 S$="":GOSUB 800:FOR I=1 TO 100:S$=CHR$(48+I MOD 10)+S$:NEXT:E$="":FOR I=100 TO 1 STEP -1:E$=E$+CHR$(48+I MOD 10):NEXT:P$="PREPEND":GOSUB 900
110 PRINT "FRE";FRE(0)=FRE("")
120 END
800 D=PEEK({{pgt_sd}})+256*PEEK({{pgt_sd}}+1):RETURN
900 PGT 19:PRINT P$;" D";PEEK({{pgt_sd}})+256*PEEK({{pgt_sd}}+1)-D;"CHECK";PEEK({{pgt_res}});"GOOD";-(S$=E$):RETURN
RUN
