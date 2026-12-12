A$=STR$(77):PRINT "[";A$;"]"
PRINT 5
PRINT "[";A$;"]"
B$=STR$(-3.5):C$=B$+"":PRINT 123:PRINT "[";B$;"][";C$;"]"
10 D$=STR$(42)
20 PRINT 1/0
RUN
PRINT "[";D$;"]"
