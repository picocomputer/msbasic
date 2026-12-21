#! timeout 10
REM Full string space: an error's " in N", PRINT of a number, LIST and SAVE
REM still print: numbers print from their buffer, using no string space (once,
REM the error's line number raised Out of string space again, forever).
REM Arrays take whole pages: P$ puts the strings' start on one, and R$
REM leaves 4 bytes after the DIM.
5 N$="FULL.BAS"
10 P$=SPACE$(FRE(0)-INT(FRE(0)/256)*256):DIM Q(INT((FRE(0)-300)/4)):R$=SPACE$(FRE(0)-4):A$="":A$=STRING$(20,"X")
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
