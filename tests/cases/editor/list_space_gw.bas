REM DIALECT 5'S LIST SPACES KEYWORDS AS GW-BASIC 3.23 (BOTH SIDES; LINES
REM 10-2170 LIST AS ON GW), AND A SINGLE SPACE TYPED WHERE LIST PUTS ONE IS
REM NOT STORED: TYPED, LISTED, SAVED AND LOADED, THE TEXT IS THE SAME (THE
REM HIDDEN ":" BEFORE ELSE DOES NOT COUNT AS AN ITEM)
10 ?a:?1:?.5:?"x":?x$:?a$;b:?(1)
20 if x>1goto 30
30 if x then?b else?c
40 if x=1then 70else 80
50 if (x)then 10
60 if x$="a"then 10
70 if x$then 10
80 a=1:print a:?fna(1):?tab(5);spc(2);a
90 ?not x:?x mod 3:?x and y or z
100 ?1and 2:?a.b and 3:?x%and 3
110 ?a(1)and 3:?"a"and 3
120 data abc,1:?1:rem x
130 ?asc("a"):?len(a$)
140 goto 10:gosub 10:go to 10
150 for i=1to 9step 2:next i
160 '?a
170 ?a'b
180 ?&h10and 3:?1e3:?1#:?1!
190 print#1,a:? #1,a
1010 ?&h10or 3:?&o7or 3:?&h1f:x=&h10
1020 ?not not x:?-a:?a mod-3:?a mod(3)
1030 x=fn a(1):?1;tab(2):?a;spc(2)
1040 on x goto 10,20:on x gosub 10
1050 line input a$:print using"#";1
1060 if erl=10then 10
1070 ?a"b":?"a"b:?a$+b$:?a$"b"
1080 ?1.5:?1e20or 2:?.5and 1
1090 a=1:b=a=1:c=not(a)
1100 swap a,b:erase z:while a:wend
1110 open "f" for output as 1:close
1120 ?a else 3
1130 ?a:'x
1140 ?1 'x
2010 X=&HDEF:Y=&HEND:Z=&HFOR
2040 X=&HGOTO 10
2050 X=&OEND:Y=&END
2100 PRINT 1EQV 1;0EQV 1;VAL("7ELSE");VAL("1E2")
2110 IFA(3)=9THEN?"NINE":GOTO70
2120 rem hello:REM Hello: REM  X
2130 data 1, 2:DATA Abc:data  q
2140 a=1 :b=2  :c=3 : d=4
2150 if x then 10 else 20
2160 X=FN  A(1)+fn a(2)
2170 ?tab( 3);"x"
3000 PRINT  A:IF  A  THEN  10
3010 FOR I = 1 TO 10 STEP 2 : NEXT I
3020 IF A AND B OR NOT C THEN PRINT A MOD 3 ELSE GOSUB 10
3030 REM HELLO
3040 DATA 1, 2, Q
3050 ?else ?5:?1 else ?2:?1  else ?3:?x else ?x$ else ?"a" else ?(1)else
3060 if x then 70 else 80
3070 if x then 70  else 80:b=5else stop:else:data a else:else
LIST -190
LIST 1010-1140
LIST 2010-
SAVE "K.BAS"
NEW
LOAD "K.BAS"
LIST -190
LIST 1010-1140
LIST 2010-
