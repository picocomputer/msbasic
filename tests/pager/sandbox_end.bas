10 REM PGT 10 ends a sandbox: its frames hold their own pages again, as
20 REM they were before it (written out and read back), and the clock has
30 REM its own frames again.
40 R={{pgt_res}}:L=PEEK({{pg_lo}}):H=PEEK({{pg_hi}})
50 FOR F=64 TO 67:POKE F*256,F:POKE F*256+255,F+100:NEXT
60 PGT 0,64,67:PGT 5:B=PEEK(R):PGT 4,1,66
70 FOR P=200 TO 209:PGT 2,P:POKE PEEK(R)*256,P:NEXT
80 PGT 10
90 FOR F=64 TO 67:PRINT "FRAME";F;"HOLDS";PEEK(1280+F);
100 PRINT "PAGE IN";PEEK(1024+F);"KEPT";PEEK(F*256)=F AND PEEK(F*256+255)=F+100
110 NEXT
120 PRINT "CLOCK BACK";PEEK({{pg_lo}})=L;PEEK({{pg_hi}})=H;"PINS";PEEK({{PIN1}})
130 FOR P=200 TO 209:IF PEEK(1024+P)<>0 THEN PRINT "STILL IN";P
140 NEXT
RUN
