10 REM A fraction near the ends of the integer range: dialect 4
20 REM rounds down as INT does, dialect 5 rounds as CINT does, and
30 REM INPUT asks again when the result is out of range, as for LET.
40 INPUT A%:PRINT "A%=";A%
50 INPUT A%:PRINT "A%=";A%
60 IF A%=32767 THEN INPUT B:PRINT "B=";B
70 A%=-7:INPUT A%:PRINT "A%=";A%
RUN
#! reply 5
-32768.5
-32767.5
32767.5
32765.5
-32767.9
