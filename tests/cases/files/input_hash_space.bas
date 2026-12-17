REM INPUT # : a space ends a number, and the next item starts after
REM it. The same program on GW-BASIC 3.23 gives the same, but for
REM case 11: GW reads 1<tab>2 as 12 and B as 5
10 DIM T$(12)
20 T$(1)="1 2":T$(2)="1 2,3":T$(3)="1 X,3":T$(4)=" 1 ,2":T$(5)="1   2":T$(6)="- 5,6"
30 T$(7)="1 .5,7":T$(8)="12 %,8":T$(9)="1 E2,9":T$(10)="&H1 0,4":T$(11)="1"+CHR$(9)+"2,5":T$(12)="1X2,3"
40 FOR K=1 TO 12
50 OPEN "D.TXT" FOR OUTPUT AS 1:PRINT #1,T$(K):CLOSE 1
60 OPEN "D.TXT" FOR INPUT AS 1:A=-99:B=-99:C$="?"
70 INPUT #1,A,B
80 IF NOT EOF(1) THEN LINE INPUT #1,C$
90 PRINT K;A;B;"rest[";C$;"]"
100 CLOSE 1
110 NEXT K
120 KILL "D.TXT"
RUN
