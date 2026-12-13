5 REM RANDOMIZE asking for its seed: the seed each reply gives was
6 REM checked against GW-BASIC 3.23 (as after a RUN there)
10 ON ERROR GOTO 100
20 RANDOMIZE: PRINT "X";INT(RND*4096);RND(0)*16777216-INT(RND(0)*4096)*4096: N=N+1: IF N<20 THEN 20
30 END
100 PRINT "ERR";ERR: E=E+1: IF E>8 THEN END
110 RESUME
RUN
5
abc
7
#! prompt 4
40000
#! prompt 4
1.5
2.5

-32768
1e3
 12
#! prompt 4
12abc
3
#! prompt 4
-32769
&H10
"x"
6
5,6
4
#! prompt 4
5 6
56
#! prompt 4
.5
1e39
&H10000
&O8
32767.5
	7
#! prompt 4
&HFFFF
5%
1e2%
4
#! prompt 4
1e2
-.5
NEW
10 RANDOMIZE:PRINT "DONE"
RUN
1e39
-7
RUN
40000
#! prompt 4
-32769
7
#! prompt 4
RUN
1d2
7
#! prompt 4
#! prompt 5D
