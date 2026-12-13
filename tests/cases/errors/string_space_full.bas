#! timeout 10
REM Full string space: an error's " in N", PRINT of a number, LIST and SAVE
REM still print: numbers print from their buffer, using no string space (once,
REM the error's line number raised Out of string space again, forever). The -14
REM leaves 1-4 bytes after the DIM in dialect 5 whatever FRE(0) MOD 4 is.
5 N$="FULL.BAS"
10 DIM Q(INT((FRE(0)-14)/4)):A$="":A$=STRING$(20,"X")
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
