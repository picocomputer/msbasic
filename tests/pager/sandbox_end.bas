10 REM PGT 10 ends a sandbox: its lent frames come back, its pins go,
20 REM and the clock has its own frames again. The pages in its frames
30 REM stay there, and every page reads back as it was left.
40 DEF SEG=0:R={{pgt_res}}:L=PEEK({{pg_lo}}):H=PEEK({{pg_hi}})
60 PGT 0,64,67:PGT 5:B=PEEK(R):PGT 4,1,66
70 FOR P=200 TO 209:PGT 2,P:POKE PEEK(R)*256,P:NEXT
80 PGT 10
90 PRINT "LENT";B;"BACK";PEEK(1280+B)=0
100 PRINT "CLOCK BACK";PEEK({{pg_lo}})=L;PEEK({{pg_hi}})=H;"PINS";PEEK({{PIN1}})
110 FOR P=200 TO 209:F=PEEK(1024+P):IF F THEN PRINT P;"STAYS IN";F;PEEK(1280+F)=P
120 NEXT
130 FOR P=200 TO 209:PGT 1,P:IF PEEK(PEEK(R)*256)<>P THEN PRINT "LOST";P
140 NEXT:PRINT "200-209 READ BACK"
RUN
