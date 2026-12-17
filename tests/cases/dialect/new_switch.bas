#! args -d4
10 PRINT "GONE"
NEW DIALECT 5
LIST
print "now as typed"
SAVE "D.BAS"
900 OPEN "D.BAS" FOR INPUT AS 1:INPUT #1,A$:PRINT A$:CLOSE 1:END
RUN 900
new dialect 4
print "back in four"
