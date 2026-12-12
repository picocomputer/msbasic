#! args -d5S
PRINT "lower typed in dialect 5"
PRINT ASC("a")
PRINT "abc";ASC("a");ASC("z")
PRINT "a">"Z";"abc"="ABC";"abc">"ABC";"Abc"<"abc"
A$="Mixed Case":PRINT A$;LEN(A$);ASC(MID$(A$,2))
PRINT CHR$(97)+CHR$(66)
PRINT A$
PRINT "back on"
