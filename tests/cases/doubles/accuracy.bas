REM Decision "Double maths functions to about one step": double LOG, EXP
REM and ^ are worked out unrounded and rounded once. A whole Y multiplies
REM only while every product is exact (10#^23 is exact), else EXP(LOG(X)*Y)
REM with LOG good to 2^-66. Results as MKD$ bytes, the exponent first;
REM all are the nearest double but 10#^25 and 10#^-25, a step off (the
REM nearest end in 85 and C5).
10 DEF FNB$(B)=RIGHT$("0"+HEX$(B),2)
20 READ A$:IF A$="END" THEN 100
30 READ X#,Y#:PRINT A$;
40 IF A$="LOG" THEN Z#=LOG(X#)
50 IF A$="EXP" THEN Z#=EXP(X#)
60 IF A$="PWR" THEN Z#=X#^Y#
70 R$=MKD$(Z#):FOR I=8 TO 1 STEP -1:PRINT " ";FNB$(ASC(MID$(R$,I,1)));:NEXT:PRINT:GOTO 20
80 REM .99964#^16181 was 4874 steps off; 10#^25 and 10#^-25 take EXP(LOG)
90 DATA PWR,.99964,16181,PWR,10,23,PWR,10,25,PWR,10,-25,PWR,2,.5,PWR,1.0001,-7000.5
95 DATA LOG,3,0,LOG,1.0000001,0,EXP,10,0,EXP,-50,0,EXP,.0005,0,END
100 REM A product that rounds up to the smallest number is that number.
110 A#=(1-2#^-55)*2#^-64:B#=(1+2#^-55)*2#^-64
120 PRINT A#*B#;-A#*B#;A#*B#=2#^-128;2#^-64*2#^-65
RUN
