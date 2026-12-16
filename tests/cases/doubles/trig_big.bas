REM Double SIN, COS and TAN from 2^64 up to 1D38. Each line: X, SIN,
REM COS, TAN. The circle is taken off with a double's mantissa and the
REM guard byte, so a number this big has none of it left: SIN and TAN are
REM 0 and COS is 1, with no error.
REM (SIN, COS and TAN lose accuracy as X grows: README.)
10 READ X#:IF X#=0 THEN END
20 PRINT X#:PRINT SIN(X#);COS(X#);TAN(X#):GOTO 10
30 DATA 18446744073709551616,1D20,1.234567890123457D25,1D30,-1D34
40 DATA 1.34D38,1.7D38,0
RUN
