A$="MOS":B$="KIM COMPUTER"
C$=A$+" "+B$:PRINT C$
PRINT A$+B$;LEN(A$+B$)
PRINT ""+""+"X"
PRINT "<"+""+">"
D$=LEFT$(C$,3)+"-"+MID$(C$,5,3)+"-"+RIGHT$(C$,8):PRINT D$
E$="":FOR I=1 TO 10:E$=E$+CHR$(64+I):NEXT:PRINT E$
PRINT ("A"+"B")+("C"+"D")
