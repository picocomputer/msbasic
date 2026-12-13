REM Decision "Maths functions in double precision": in the D builds SQR,
REM LOG, EXP, SIN, COS, TAN, ATN and ^ work in doubles on a double and
REM give a double; a single still gets a single. The S builds have no #.
PRINT SQR(2#);SQR(1D30);SQR(26569#);LOG(2#);LOG(10#);LOG(1#)
PRINT EXP(1#);EXP(10#);EXP(0#);EXP(-1#)
REM EXP from 2^-129 up to 2^-128 is 2^-128 (decision 191)
PRINT EXP(-89#);EXP(-88.73#);EXP(-89.416#);EXP(-88.72#)
PRINT SIN(1#);COS(1#);TAN(1#);ATN(1#)*4;ATN(10#)
PRINT SIN(1D5);COS(1D10);SIN(-2#);COS(3#)
PRINT 2#^.5;1.5#^2.5;10#^-2;(-2#)^3;2^.5#;2#^10;(-2#)^-3
PRINT SQR(2);LOG(2);EXP(1);SIN(1);ATN(1);2^.5
REM A double can tell odd from even up to 2^56: (-1)^16777217# is -1.
PRINT (-1)^16777217#;(-1)^16777216#
PRINT (-1)^1D17
REM Results as MKD$ bytes, the exponent first.
10 DEF FNB$(B)=RIGHT$("0"+HEX$(B),2)
20 READ A$,X#:PRINT A$;
30 IF A$="SQR" THEN Z#=SQR(X#)
40 IF A$="LOG" THEN Z#=LOG(X#)
50 IF A$="EXP" THEN Z#=EXP(X#)
60 IF A$="SIN" THEN Z#=SIN(X#)
70 IF A$="ATN" THEN Z#=ATN(X#)
80 IF A$="END" THEN END
90 R$=MKD$(Z#):FOR I=8 TO 1 STEP -1:PRINT " ";FNB$(ASC(MID$(R$,I,1)));:NEXT:PRINT:GOTO 20
100 DATA SQR,2,SQR,1D30,LOG,1.001,LOG,.75,LOG,1D30,EXP,50,EXP,-.001
110 DATA SIN,100000,SIN,.5,ATN,.1,ATN,3,END,0
RUN
