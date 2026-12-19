10 REM A page given up (pg_free) loses its frame unwritten and is fresh
20 REM again: zeros, with no read.
30 DEF SEG=0:R={{pgt_res}}:S={{pgt_seeks}}
40 PGT 0,64,67
50 PGT 2,200:F=PEEK(R):POKE F*256,123
60 W=PEEK(S+2):PGT 9,200:PRINT "WRITES";PEEK(S+2)-W
70 PRINT "FRAME";PEEK(1024+200);"FRAME EMPTY";PEEK(1280+F);"FRESH";PEEK({{PGSTATE}}+200)<>0
80 D=PEEK(S+1):PGT 1,200:PRINT "200 READS AS";PEEK(PEEK(R)*256);"READS";PEEK(S+1)-D
RUN
