10 LINE INPUT;"SEMI> ";C$:PRINT "<POS";POS(0);">"
20 PRINT "[";C$;"]"
RUN
#! ahead 5
xyz
10 LINE INPUT "COMMA",D$:PRINT "[";D$;"]"
RUN
#! ahead 5
d
10 LINE INPUT "SEMI";D$:PRINT "[";D$;"]"
RUN
#! ahead
e
LINE INPUT;A$
#! ahead 5
f
PRINT "[";A$;"]"
LIST
