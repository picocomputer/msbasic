10 REM Each way a string dies, with the test build's check after every
20 REM free (gc.s; it stops BASIC on a fault) and PGT 19 after each step:
30 REM D, the slides it made (an older string of the page died, so the
40 REM newer ones slid up and their descriptors were put right through
50 REM their headers); M, the merges; then every string is checked
60 REM against E$, which holds what each one must be.
70 DEF SEG=0:R={{pgt_res}}:DIM A$(9),E$(9):FOR I=0 TO 9:A$(I)=STRING$(8+I,65+I):E$(I)=A$(I)+"":NEXT
80 S$="MIDDLE":GOSUB 800:A$(4)="":E$(4)="":GOSUB 900
90 S$="OLDEST":GOSUB 800:A$(0)="":E$(0)="":GOSUB 900
100 S$="NEWEST":GOSUB 800:A$(9)="":E$(9)="":GOSUB 900
110 S$="SWAP":GOSUB 800:SWAP A$(1),A$(8):SWAP E$(1),E$(8):A$(2)="":E$(2)="":GOSUB 900
120 S$="LONGER":GOSUB 800:A$(5)=A$(5)+A$(5):E$(5)=STRING$(26,70):A$(3)="":E$(3)="":GOSUB 900
130 S$="LSET":GOSUB 800:A$(4)="ABCDEFGH":LSET A$(4)="LS":A$(6)="":E$(4)="LS      ":E$(6)="":GOSUB 900
140 S$="MID$":GOSUB 800:A$(0)="ABCDEFGH":MID$(A$(0),3)="MI":A$(7)="":E$(0)="ABMIEFGH":E$(7)="":GOSUB 900
150 S$="READ":GOSUB 800:FOR I=1 TO 5:RESTORE:READ A$(1),A$(8):NEXT:E$(1)="DATA":E$(8)="ITEM":GOSUB 900
160 S$="FN":GOSUB 800:DEF FNA$(X$,Y$)=X$+FNB$(Y$):DEF FNB$(Z$)=Z$+STR$(LEN(Z$)):A$(6)=FNA$(A$(5),A$(1)+A$(5)):E$(6)=E$(5)+E$(1)+E$(5)+STR$(LEN(E$(1)+E$(5))):GOSUB 900
170 S$="ERASE":GOSUB 800:DIM P$(5),Q$(5):FOR I=0 TO 5:P$(I)=STRING$(9,48+I):Q$(I)=STRING$(7,97+I):NEXT:ERASE P$:GOSUB 900
180 FOR I=0 TO 5:PRINT Q$(I);:NEXT:PRINT
190 S$="MERGE":GOSUB 800:FOR I=0 TO 9:A$(I)=STRING$(100,48+I):E$(I)=STRING$(100,48+I):NEXT:FOR I=0 TO 9 STEP 3:A$(I)="":E$(I)="":NEXT:X=FRE(""):GOSUB 900
200 PRINT "FRE";FRE(0)=FRE("")
210 END
220 DATA DATA,ITEM
800 D=PEEK({{pgt_sd}})+256*PEEK({{pgt_sd}}+1):M=PEEK({{pgt_mg}})+256*PEEK({{pgt_mg}}+1):RETURN
900 G=1:FOR I=0 TO 9:IF A$(I)<>E$(I) THEN G=0:PRINT "BAD";I
910 NEXT:PGT 19:PRINT S$;" D";PEEK({{pgt_sd}})+256*PEEK({{pgt_sd}}+1)-D;"M";PEEK({{pgt_mg}})+256*PEEK({{pgt_mg}}+1)-M;"CHECK";PEEK(R);"GOOD";G
920 RETURN
RUN
