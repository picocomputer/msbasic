REM A double function and an integer variable of the same letter are
REM two things: DEF FNA# leaves A% alone, and A% leaves FNA# alone.
10 A%=7:DEF FNA#(X)=X*2
20 PRINT A%;FNA#(3)
30 A%=5:PRINT FNA#(4);A%
40 DEF FNB%(X)=X+1:DEF FNB$(X)=STR$(X):B%=9:B$="S"
50 PRINT FNB%(1);FNB$(2);B%;B$;FNA#(1);A%
RUN
