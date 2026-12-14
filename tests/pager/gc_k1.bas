10 REM Collections squeezed a window of 4 pages at a time (PGT 17: one map
20 REM frame, as in the 4-frame build), over many pages: every string is
30 REM right after, and the check (PGT 19) passes.
40 R={{pgt_res}}:PGT 17,128:DIM S$(400)
50 FOR I=0 TO 400:S$(I)=STRING$(30+I MOD 40,33+I MOD 90):NEXT
60 FOR I=0 TO 400 STEP 3:S$(I)="":NEXT:P=PEEK({{sp_lo}}):X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);PEEK({{sp_lo}})>P
70 FOR K=1 TO 3:FOR I=1 TO 400 STEP 3:S$(I)=MID$(S$(I),2)+"!":NEXT:NEXT
80 X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R)
90 G=1:FOR I=0 TO 400:C$=CHR$(33+I MOD 90):L=30+I MOD 40
100 IF I MOD 3=0 THEN E$="" ELSE E$=STRING$(L,C$)
110 IF I MOD 3=1 THEN E$=STRING$(L-3,C$)+"!!!"
120 IF S$(I)<>E$ THEN G=0:PRINT "BAD";I
130 NEXT:PRINT "GOOD";G:PGT 17,0
RUN
