10 REM String space's state (gc.s) after each step: PGT 16 gives sp_lo,
20 REM sp_hint and sp_bound (and SPG), SPFREE each page's free bytes (RAM
30 REM at 2304), PGT 19 the check every free and merge ends with (0: right).
40 DEF SEG=0:R={{pgt_res}}:DIM A$(3),B$(20)
50 GOSUB 900:FOR I=0 TO 3:A$(I)=STRING$(200,65+I):NEXT:GOSUB 900
60 FOR I=0 TO 9:B$(I)=STRING$(20,97+I):NEXT:GOSUB 900
70 X=LEN(STRING$(30,"T")):GOSUB 900
80 X=LEN(STRING$(240,"U")):GOSUB 900
90 A$(1)="":A$(2)="":B$(3)="":X=FRE(""):GOSUB 900
100 FOR I=0 TO 3:PRINT LEN(A$(I));LEFT$(A$(I),1);:NEXT:FOR I=0 TO 9:PRINT LEFT$(B$(I),1);:NEXT:PRINT
110 END
900 PGT 16,0:L=PEEK(R):PGT 16,1:H=PEEK(R):PGT 16,2:B=PEEK(R):PGT 16,18:G=PEEK(R)
910 PGT 19:PRINT "LO";L;"HINT";H;"BOUND";B;"SPG";G;"CHECK";PEEK(R):PRINT "F";
920 FOR P=255 TO L STEP -1:PRINT PEEK(2304+P);:NEXT:PRINT:RETURN
RUN
