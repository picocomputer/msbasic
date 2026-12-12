10 REM An integer with a double is exactly the same number; an integer
20 REM result too big is a single, and / of integers a single
30 A%=7:X%=-32768
40 Y#=32767*32767:PRINT Y#
50 Y#=X%*X%:PRINT Y#
60 Y#=A%/3:PRINT Y#
70 PRINT A%+1#/3;A%*.1#;A%-12345678
RUN
