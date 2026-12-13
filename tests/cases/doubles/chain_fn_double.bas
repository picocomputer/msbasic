#! file Q2.BAS
10 PRINT "Q2";A%
20 PRINT FNA#(3)
30 PRINT "AFTER"
#! endfile
REM CHAIN ...,ALL keeps A% but not FNA#, whose text has gone, in every
REM build (a double function's name is not an integer variable's).
10 A%=7
20 DEF FNA#(X)=X*2
30 PRINT A%;FNA#(1)
40 CHAIN "Q2.BAS",,ALL
RUN
