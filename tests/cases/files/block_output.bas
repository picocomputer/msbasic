REM Output goes out a string at a time (print.asm wr_to): long strings to a
REM file, the screen and a random file's record, and the columns after
REM them. Strings with line ends and tabs inside keep the column right.
10 DEFINT A-Z:A$=STRING$(254,"A"):B$="BC"+CHR$(13)+"D"+CHR$(9)+"E"
20 OPEN "T" FOR OUTPUT AS 1:PRINT #1,A$;B$;-12;"X",POS(0);1.5
30 WRITE #1,A$,"Q",3:PRINT #1,USING "####.##^^^^ & **$#,###.##-";1234.5,A$,-77.25
40 CLOSE:OPEN "T" FOR INPUT AS 1:PRINT LOF(1)
50 LINE INPUT #1,C$:PRINT LEN(C$);C$=A$+"":LINE INPUT #1,C$:PRINT LEN(C$);C$
60 CLOSE:OPEN "T" FOR INPUT AS 1:C$=INPUT$(254,1):PRINT C$=A$;EOF(1);
70 C$=INPUT$(1,1):D$=INPUT$(10,1):PRINT C$;ASC(MID$(D$,2));D$=MID$(B$,2)+"-12 X":CLOSE
80 PRINT A$;"|";POS(0):PRINT B$;POS(0)
90 PRINT USING "ab####.##^^^^ ! **$#,###.##-cd";1234.5,A$,-77.25;:PRINT POS(0)
100 PRINT USING "#.#";123456;:PRINT USING "+###########,.#########";1234567;:PRINT POS(0)
110 OPEN "U" FOR RANDOM AS 1 LEN=200:PRINT #1,LEFT$(A$,190);"END":PUT 1,1:GET 1,1:C$=INPUT$(195,1)
120 PRINT MID$(C$,188,7):CLOSE
RUN
