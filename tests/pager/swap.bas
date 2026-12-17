10 REM Pages through basic.tmp, in a sandbox of 4 frames: a fresh page
20 REM is zeros (no read); a stale page is written when it leaves, a clean
30 REM one is not; a page comes back as it left; the clock gives a used
40 REM page a second chance; a seek to where the file is is skipped.
50 DEF SEG=0:R={{pgt_res}}:S={{pgt_seeks}}
60 PGT 0,64,67
70 FOR P=200 TO 205:PGT 2,P:F=PEEK(R)*256:PRINT P;"IN";F/256
80 FOR I=0 TO 255 STEP 51:IF PEEK(F+I)<>0 THEN PRINT "NOT ZERO";P;I
90 NEXT:POKE F,P:POKE F+255,P-100:NEXT
100 PRINT "SEEKS";PEEK(S);"READS";PEEK(S+1);"WRITES";PEEK(S+2)
110 FOR P=200 TO 205:PGT 1,P:F=PEEK(R)*256:PRINT P;"IN";F/256
120 IF PEEK(F)<>P OR PEEK(F+255)<>P-100 THEN PRINT "LOST";P
130 NEXT
140 PRINT "SEEKS";PEEK(S);"READS";PEEK(S+1);"WRITES";PEEK(S+2)
RUN
