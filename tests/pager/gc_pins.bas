10 REM A collection that would start with PIN1 or PIN2 held (a primitive's
20 REM pins: the collector's copies use them) stops the test build: a bug,
30 REM never a program's error. The release build does not collect then.
40 PRINT "PINNED":DIM S$(10):FOR I=0 TO 10:S$(I)=STRING$(9,"S"):NEXT
50 DEF SEG=0:PGT 4,1,PEEK({{PIN0}}):X=FRE(""):PRINT "NOT HERE"
RUN
#! exit
