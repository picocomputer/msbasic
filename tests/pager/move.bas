10 REM A region move turns a run of pages in the tables, with nothing
20 REM copied: PGT 7 moves pages up by k and wraps the top k to the
30 REM bottom, PGT 8 the other way. A page's data, slot and frame go
40 REM with it, in RAM or not.
50 DEF SEG=0:R={{pgt_res}}
60 PGT 0,64,67
70 FOR P=200 TO 205:PGT 2,P:POKE PEEK(R)*256,P:NEXT
80 GOSUB 200:PGT 7,200,206,1:PRINT "UP 1":GOSUB 200
90 PGT 8,200,206,1:PRINT "DOWN 1":GOSUB 200
100 PGT 7,200,206,3:PRINT "UP 3":GOSUB 200
110 PGT 8,200,206,3:PRINT "DOWN 3":GOSUB 200
120 END
200 FOR P=200 TO 206:F=PEEK(1024+P):PRINT P;"SLOT";PEEK(1792+P);
210 IF F THEN PRINT "FRAME";F;"FR2PG";PEEK(1280+F);
220 PGT 1,P:PRINT "HOLDS";PEEK(PEEK(R)*256)
230 NEXT:RETURN
RUN
