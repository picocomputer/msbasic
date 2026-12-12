A$=STR$(3.1415):PRINT "[";A$;"]";LEFT$(A$,5)
A$=STR$(5):PRINT 123:PRINT "AFTER PRINT[";A$;"]"
B$=STR$(77):C$=STR$(9):PRINT "B$ C$[";B$;"][";C$;"]"
PRINT "CONCAT[";STR$(400)+STR$(1);"]"
PRINT "EQUAL";STR$(1)=STR$(2)
D$=STR$(12)+"":E$=STR$(34)+"":PRINT "COPIED[";D$;"][";E$;"]"
