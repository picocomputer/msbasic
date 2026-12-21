REM / at the ends of the range: a quotient in the top binade is no
REM overflow, and a tiny quotient keeps its sign.
PRINT 1E38/.75;-1E38/.75;1.7E38/1;1.6E38/.9999999
PRINT -4E-39/1;-5E-39/1.5;4E-39/-1;-1E-38/2.5
X=-4E-39:PRINT SGN(X/1);X/1<0;MKS$(X/1)=MKS$(X)
PRINT 1E-38/1E10;-3E-39/2;-6E-39/2
PRINT 1.7E38/.5
PRINT "END"
