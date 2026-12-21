10 REM A pinned frame keeps its page: with 2 of the 3 frames pinned
20 REM (PIN1, PIN2; PIN0 is CHRGET's), every other page goes through the
25 REM one left. Nothing is printed while the pins are held: a string
26 REM printed takes PIN1 and PIN2 for itself (string.s str_map).
30 DEF SEG=0:R={{pgt_res}}:DIM Q(20)
40 PGT 0,64,66
50 FOR P=200 TO 201:PGT 2,P:F=PEEK(R):POKE F*256,P:PGT 4,P-199,F:NEXT
60 A=PEEK({{PIN1}}):B=PEEK({{PIN2}})
70 FOR P=203 TO 208:PGT 1,P:Q(P-200)=PEEK(R):NEXT
80 FOR P=200 TO 201:Q(P-190)=PEEK(1024+P):Q(P-185)=PEEK(PEEK(1024+P)*256)=P:NEXT
90 PGT 4,1,0:PGT 1,209:Q(19)=PEEK(R)
100 PRINT "PINNED";A;B
110 FOR P=203 TO 208:PRINT P;"IN";Q(P-200):NEXT
120 FOR P=200 TO 201:PRINT P;"STILL IN";Q(P-190);Q(P-185):NEXT
130 PRINT "UNPINNED, 209 IN";Q(19)
RUN
