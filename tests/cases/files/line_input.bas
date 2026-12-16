10 LINE INPUT A$:PRINT "[";A$;"]"
20 LINE INPUT "PROMPT> ";B$:PRINT "[";B$;"]"
50 LINE INPUT X:PRINT "NOT REACHED"
RUN
#! reply 2
  leading, "quoted", trailing  
a,b,c
LINE INPUT A$:PRINT "{";A$;"}"
#! reply
typed, direct
LINE A$
LINE
LINE INPUT
10 LINE INPUT "X";
RUN
10 LINE INPUT "X" A$
RUN
