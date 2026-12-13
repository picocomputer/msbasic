REM Doubles (the D builds): + - * / as doubles when a side is one, as
REM GW-BASIC 3.23; the S builds have no # and no D exponent.
PRINT 1#/3;2#/3;-1#/3;1#/7;22#/7
PRINT .1#+.2#;.1#*3;1#/7*7;1D16-1;9999999999999999#
PRINT 12345678.9#*98765432.1#;123456789#*10;1D10/3
PRINT .1!+0#;1.5#*2;1/3#;2/3#;10#/3;100#/3
PRINT 1#/3>.3333333;1/3=1#/3;CSNG(1#/3)=1/3;1#=1;2#<1
PRINT 1D38*1.7;1.7*1D38;-4.5D+37*3
PRINT 5#\2;7# MOD 3;2.5# AND 7;NOT 1.5#;-(1#/3)
REM ^ and the functions work in doubles on a double, as GW-BASIC's /D
PRINT 2#^3;2#^.5;SQR(2#);SIN(1#);EXP(1#)
REM Halfway to the even double; too close to zero is 0, but from 2^-129
REM up to 2^-128 the nearest, 2^-128 (decision 191; 2.9D-39 too)
PRINT (1#+2^-56)-1;(1#+3*2^-56)-1;(1#-2^-57)-1
PRINT 1D-38*1D-38;1D-38/1D10;-1D-38/1D5;2.9D-39;3D-39;1D-38-1D-38
PRINT 1D38*10
PRINT 1#/0
