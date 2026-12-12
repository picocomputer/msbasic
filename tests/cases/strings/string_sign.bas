10 ON ERROR GOTO 900
20 A$=ABS("X"):PRINT "[";A$;"]"
30 A$=-"Z":PRINT "[";A$;"]"
40 A$=+"W":PRINT "[";A$;"]"
50 Z$="ZZ":A$=-Z$:PRINT "[";A$;"]"
60 PRINT "[";ABS("X");-"Z";"]"
70 A$=-"A"+"B":PRINT "[";A$;"]"
80 A=ABS("X")
90 A$=FIX("V")
100 A$=SGN("U")
110 A$=CINT("Y")
120 A$=NOT "Z"
130 A$=INT("Y"):PRINT "[";A$;"]"
140 PRINT -1;ABS(-2);INT(-2.5);-(3)
150 END
900 PRINT "ERR";ERR;"ERL";ERL:RESUME NEXT
RUN
