#! args -d5S
10 A=-1:B=-1:INPUT A,B:PRINT A;B
RUN
1,2,3
1
1,
RUN
,
RUN

1,2
10 A$="-":B=-1:INPUT A$,B:PRINT A$;B
RUN
"x,y" 2
"x,y" , 2,
abc:def,1E99
"x,y" , 2
10 A=-1:B=-1:INPUT "N";A,B:PRINT A;B
RUN
5,X
7,8
10 DIM A(3):INPUT A(1+(2)),B$:PRINT A(3);B$
RUN
4,"q"
