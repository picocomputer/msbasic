REM DIALECT 5'S LIST PUTS A SPACE AFTER A KEYWORD BEFORE A NAME, NUMBER OR
REM KEYWORD (GW-BASIC 3.23), SO SAVE AND LOAD READ IT BACK THE SAME
10 ?LEN(A$):?TAB(5);:?SPC(2);:?FNA(1):?ERL:?a$:?CHR$(65)
20 IF A THEN?B ELSE?C
30 ?-1:?(2):?&H10:?1E3:?A.B
50 PRINTUSING"#";1:?USING"#";1
70 total = 1 : TotAl=2:print total,"MiXed":rem Lower Case
80 def fn cube(x)=x^3: data abc,Def
90 if x then100 else goto200
100 fnord=1:x=fnlen$("a")
120 ?a:?1:?.5:?"x":?x$
140 x=1:?not x:?x mod 3
LIST
SAVE "K.BAS"
NEW
LOAD "K.BAS"
LIST
