#! file P2.BAS
10 PRINT "P2";A%(0);A%(1);A%(N-1);N>10000;FRE(0)>0;B$
20 PRINT LEN(S$(1));LEFT$(S$(2),3)
#! endfile
10 N=INT(FRE(0)/2.6):DIM A%(N-1)
20 A%(0)=1:A%(1)=2:A%(N-1)=-5
30 DIM S$(3):S$(1)=STRING$(200,"A"):S$(2)="ABCDEF":B$="LIT"
40 COMMON B$,S$(),A%(),N
50 CHAIN "P2.BAS"
RUN
