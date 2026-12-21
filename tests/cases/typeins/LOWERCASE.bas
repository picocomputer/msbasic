10 rem typed in lower case with caps mode on
20 input "your name";n$
30 for i=1 to 3:print i;n$:next i
40 if n$="bob" then print "bob in lower":goto 60
50 print "upper: ";n$
60 a$="mixed Case"
70 print a$;len(a$)
RUN
#! reply
bob
LIST
