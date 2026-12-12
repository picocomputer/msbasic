10 REM + - * / round to the nearest, exactly halfway to the even one
20 DEF FNB$(X)=STR$(ASC(MKS$(X)))+STR$(ASC(MID$(MKS$(X),2)))
30 H=2^-24:U=2^-23:O=1+U
40 PRINT "ADD";1+H=1;O+H=1+2*U;1+H*O=O;2+H*2=2
50 PRINT "SUB";O-H/2=O;(1+3*U)-H=1+2*U;2-H=2;2-H*1.5=2-U
60 PRINT "MUL";(1+2^-12)^2=1+2^-11;(1+2^-12)*(1+2^-12)=1+2^-11;(1+3*2^-12)*(1+2^-12)=1+2^-10+2*U
70 PRINT "DIV";1/3*3;(1/3)*3=1;10/4;2/3;FNB$(2/3)
80 X=1+2^-16:Y!=32767:PRINT "POW";X^Y!
90 S2=.1:PRINT "INT";INT(1/S2);INT(3/S2);INT(.1*30)
RUN
