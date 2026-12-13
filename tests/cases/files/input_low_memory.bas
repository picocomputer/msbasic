#! timeout 10
REM INPUT # and LINE INPUT # with little memory free: an item is read
REM whole, and a string that does not fit is Out of string space; it is
REM never cut short with the rest read as the next item. A number takes
REM no string space at all.
A$=STRING$(100,"A")+STRING$(100,"B"):OPEN "O",1,"L.TXT":PRINT #1,A$:PRINT #1,"NEXT LINE":CLOSE:A$=""
OPEN "O",1,"N.TXT":PRINT #1,"123456,7":PRINT #1,STRING$(40,"C"):CLOSE
10 X$="":N=0:M=0:Y$="":DIM Q(INT((FRE(0)-80)/4))
20 PRINT "LOW";FRE(0)<90
30 OPEN "I",1,"L.TXT"
40 ON ERROR GOTO 100
50 LINE INPUT #1,X$
60 PRINT "NOT REACHED";LEN(X$):END
100 PRINT "ERROR";ERR;"IN";ERL:RESUME 110
110 ON ERROR GOTO 0:ERASE Q:LINE INPUT #1,X$:PRINT LEN(X$);LEFT$(X$,3):CLOSE
120 DIM Q(INT((FRE(0)-16)/4)):PRINT "LOW";FRE(0)<20
130 OPEN "I",1,"N.TXT":INPUT #1,N:INPUT #1,M:PRINT N;M
140 INPUT #1,Y$
RUN
CLOSE:CLEAR
