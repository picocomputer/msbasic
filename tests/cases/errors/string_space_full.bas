#! timeout 10
REM With string space full, an error's " in N", PRINT of a number, LIST
REM and SAVE still print: numbers print straight from their buffer and
REM take no string space (once, a full string space made the error's
REM line number raise Out of string space again, forever).
5 N$="FULL.BAS"
10 DIM Q(INT((FRE(0)-12)/4)):A$="":A$=STRING$(20,"X")
RUN
PRINT 5;-1.5;FRE(0)<20
LIST
SAVE N$
PRINT "NO ROOM"
CLEAR
PRINT "ROOM AGAIN"
NEW
LOAD "FULL.BAS"
LIST
