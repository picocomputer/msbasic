REM Double SIN, COS and TAN from 2^64 up to 1D38 (the D builds reduce a
REM double with 192 bits of 1/(2*PI)). Each line: X, SIN, COS, TAN; the
REM values were checked against exact ones (SIN(1.34D38) is
REM .1645347996294098); all print the exact value's 16 digits but
REM TAN(1D20), .68 of a step off. The S builds have no #.
10 READ X#:IF X#=0 THEN END
20 PRINT X#:PRINT SIN(X#);COS(X#);TAN(X#):GOTO 10
30 DATA 18446744073709551616,1D20,1.234567890123457D25,1D30,-1D34
40 DATA 1.34D38,1.7D38,0
RUN
