10 REM A merge whose moves find no page with room (PGT 18): every string
20 REM stays where it is, its page is kept, and none is given up; no
30 REM string is lost. Then, without PGT 18, the pages empty. (One string
35 REM in nine is kept: about one a page, so no page empties as they die.)
40 DEF SEG=0:R={{pgt_res}}:DIM S$(300):FOR I=0 TO 300:S$(I)=STRING$(25,65+I MOD 26):NEXT
50 FOR I=0 TO 300:IF I MOD 9 THEN S$(I)=""
60 NEXT:PGT 18,128:P=PEEK({{sp_lo}}):X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);"SAME LO";PEEK({{sp_lo}})=P
70 GOSUB 900:X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);"SAME LO";PEEK({{sp_lo}})=P
80 GOSUB 900:PGT 18,0:X=FRE(""):PGT 19:PRINT "CHECK";PEEK(R);"PAGES GIVEN UP";PEEK({{sp_lo}})-P>20
90 GOSUB 900:END
900 G=1:FOR I=0 TO 300:L=0:IF I MOD 9=0 THEN L=25
910 IF S$(I)<>STRING$(L,65+I MOD 26) THEN G=0:PRINT "BAD";I
920 NEXT:PRINT "GOOD";G:RETURN
RUN
