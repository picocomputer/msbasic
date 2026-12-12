REM Decision "Maths functions: correct to about one step". SQR is the
REM exact root, rounded: a perfect square gives its root exactly.
PRINT INT(SQR(26569));INT(SQR(60025));SQR(16777216);SQR(2.25);SQR(1E-36)
10 C=0:FOR N=1 TO 4095:IF SQR(N*N)<>N THEN C=C+1
20 NEXT:PRINT "SQUARES WRONG";C
RUN
REM LOG works out (m-1)/(m+1) directly: nothing is lost near 1.
PRINT LOG(1.001);LOG(1)
REM Results as MKS$ bytes, the exponent first, each the nearest single
REM to the true value or one step from it.
10 DEF FNB$(B)=RIGHT$("0"+HEX$(B),2)
20 READ A$,X:PRINT A$;
30 IF A$="SQR" THEN Z=SQR(X)
40 IF A$="LOG" THEN Z=LOG(X)
50 IF A$="EXP" THEN Z=EXP(X)
60 IF A$="END" THEN END
70 R$=MKS$(Z):FOR I=4 TO 1 STEP -1:PRINT " ";FNB$(ASC(MID$(R$,I,1)));:NEXT:PRINT:GOTO 20
80 DATA SQR,2,SQR,3,SQR,10,SQR,1E30,SQR,.5
90 DATA LOG,1.0123,LOG,1.001,LOG,.999,LOG,2,LOG,10,LOG,1E30,LOG,1E-30,LOG,.75
100 DATA EXP,1,EXP,10,EXP,80,EXP,-80,EXP,.001,EXP,-.00001,EXP,-50.5,EXP,88
110 DATA END,0
RUN
REM MKS$ of any zero is four zero bytes, also a zero from arithmetic.
10 A=1.5:Z=A-A:GOSUB 100:Z=1E-30*1E-30:GOSUB 100:Z=-A+A:GOSUB 100
20 Z=0:GOSUB 100:END
100 R$=MKS$(Z):FOR I=1 TO 4:PRINT ASC(MID$(R$,I,1));:NEXT:PRINT:RETURN
RUN
