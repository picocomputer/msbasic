10 REM A collection whose moves find no page with room (PGT 18): every
20 REM string stays where it is, its page is kept, and none is given up;
30 REM no string is lost. Then, without PGT 18, the pages empty.
40 R={{pgt_res}}:DIM S$(300):FOR I=0 TO 300:S$(I)=STRING$(25,65+I MOD 26):NEXT
50 FOR I=0 TO 300:IF I MOD 10 THEN S$(I)=""
60 NEXT:PGT 18,128:P=PEEK({{sp_lo}}):X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);"SAME LO";PEEK({{sp_lo}})=P
70 GOSUB 900:X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);"SAME LO";PEEK({{sp_lo}})=P
80 GOSUB 900:PGT 18,0:X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);"PAGES GIVEN UP";PEEK({{sp_lo}})-P>20
90 GOSUB 900:END
900 G=1:FOR I=0 TO 300:L=0:IF I MOD 10=0 THEN L=25
910 IF S$(I)<>STRING$(L,65+I MOD 26) THEN G=0:PRINT "BAD";I
920 NEXT:PRINT "GOOD";G:RETURN
RUN
