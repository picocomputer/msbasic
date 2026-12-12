REM X^Y near the largest single does not overflow early, and X^-Y
REM that fits is not 0 (as GW-BASIC 3.23).
PRINT 2^126;3^80;2^62*2^64;8.6E37*1;4.3E37*2
PRINT 2^-126;3^-80;2^-200
PRINT 2^127
PRINT 1.7E38*1.1
