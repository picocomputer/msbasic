PRINT "A"+("B"+"C")
PRINT "A"+("B"+("C"+"D"))
PRINT ((("A"+"B")+"C")+"D")
A$="X":PRINT A$+(A$+(A$+(A$+(A$+A$))))
PRINT LEFT$(MID$(RIGHT$("ABCDEFG",6),2),3)
PRINT LEFT$("AB",1)+(LEFT$("CD",1)+(LEFT$("EF",1)+"G"))
10 PRINT "A"+("B"+"C")
20 PRINT "A"+("B"+("C"+"D"))
RUN
