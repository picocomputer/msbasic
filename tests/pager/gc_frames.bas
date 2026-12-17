#! timeout 120
10 REM Merges with few frames: in a sandbox of 3 (the fewest a merge
20 REM runs with: two pinned for a copy, one for a descriptor), a DIM that
30 REM merges while its array is half made, string functions that merge
40 REM as they hold their arguments, and a value read after. In a
50 REM sandbox of 2 none runs (the pages merged first, so none is empty):
52 REM Out of string space, and nothing is lost
55 REM (checked once the sandbox ends: 2 frames are too few to compare).
60 DEF SEG=0:R={{pgt_res}}:ON ERROR GOTO 800:DIM S$(200),Z%(10)
70 FOR I=0 TO 200:S$(I)=STRING$(100,65+I MOD 26):NEXT:V=12.5
80 FOR I=0 TO 200:S$(I)=LEFT$(S$(I),5):NEXT:PGT 0,64,66
90 DIM Y%(8000):PRINT "DIM FITS";V
100 GOSUB 700:A$=STR$(V)+HEX$(255)+MID$(S$(1),2,2)+RIGHT$(S$(2),1)+STRING$(3,"X")
110 GOSUB 700:B$=A$+CHR$(33)+SPACE$(2)+MKI$(7):PRINT A$;"|";LEN(B$);CVI(RIGHT$(B$,2))
120 PGT 19:PRINT "CHECK";PEEK(R):GOSUB 600:PGT 10
130 X=FRE(""):DIM W%((PEEK({{sp_lo}})-PEEK({{ARYEND}}))*128-10):PGT 0,64,65
135 GOSUB 700:C$=STRING$(250,"C"):PGT 10
140 ERASE W%:GOSUB 600:PRINT "DONE"
150 END
600 G=1:FOR I=0 TO 200 STEP 2:IF S$(I)<>STRING$(5,65+I MOD 26) THEN G=0
610 NEXT:PRINT "GOOD";G;V:RETURN
700 FOR I=1 TO 200 STEP 2:S$(I)=STRING$(5,65+I MOD 26):NEXT:RETURN
800 PRINT "ERROR";ERR;"IN";ERL:RESUME NEXT
RUN
