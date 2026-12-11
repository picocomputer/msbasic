PRINT "lower typed with caps on"
PRINT ASC("a")
CAPS 0
PRINT "abc";ASC("a");ASC("z")
PRINT "a">"Z";"abc"="ABC";"abc">"ABC";"Abc"<"abc"
A$="Mixed Case":PRINT A$;LEN(A$);ASC(MID$(A$,2))
PRINT CHR$(97)+CHR$(66)
CAPS 1
PRINT A$
PRINT "back on"
