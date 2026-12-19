REM A number right before ELSE or EQV ends before the E, as no digit comes
REM after it: 5ELSE is 5 then ELSE, not an exponent.
80 IF 1 THEN B=5ELSE B=6
85 PRINT B
90 IF 0 THEN B=5ELSE B=6
95 PRINT B
100 PRINT 1EQV 1;0EQV 1;VAL("7ELSE");VAL("1E2")
110 IF 0 THEN PRINT 5ELSE PRINT 6
LIST
RUN
