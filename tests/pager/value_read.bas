10 REM A number's value is read in the frame PTRGET looked up last (eval.s
20 REM FRM_VARIABLE): array elements on and off their header's page, FN
30 REM parameters, an array made in an expression, a simple variable. GOSUB
40 REM 900 sends every variable and array page out of RAM first (PGT 13),
50 REM so each read comes after its page's lookup into the sandbox; the
60 REM test build stops ("value frame") if the frame is not the page's.
65 REM Line 130 makes its arrays in a 2-frame sandbox, so ARRAY must look
66 REM the new array's page up again after making it (array.s).
70 DEF SEG=0:PGT 0,64,71
100 DIM A(300),B%(300):FOR I=0 TO 300:A(I)=I*2:B%(I)=I*3:NEXT
110 GOSUB 900:S=0:FOR I=0 TO 300 STEP 7:GOSUB 900:S=S+A(I)+B%(I):NEXT:PRINT S
120 DEF FNF(X,Y%)=X*Y%+A(Y%):GOSUB 900:PRINT FNF(2,5);FNF(A(10),B%(20))
130 PGT 0,64,65:GOSUB 900:PRINT C(3)+D%(4,5);C(3);E%(2):PGT 0,64,71
140 V=7:W%=9:GOSUB 900:PRINT V;V*2;W%;W%+V
150 GOSUB 900:PRINT A(300);B%(299);A(150)+B%(1)
160 PGT 10:PRINT "PINS";PEEK({{PIN1}});PEEK({{PIN2}})
170 END
900 FOR P=PEEK({{VARPG}}) TO PEEK({{STREND}}+1):PGT 13,P:NEXT:RETURN
RUN
