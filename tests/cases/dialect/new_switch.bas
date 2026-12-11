#! args -d4S
10 PRINT "GONE"
NEW DIALECT 5S
LIST
print "now as typed"
SAVE "D.BAS"
900 OPEN "I",1,"D.BAS":INPUT #1,A$:PRINT A$:CLOSE 1:END
RUN 900
new dialect 4s
print "back in four"
