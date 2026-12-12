#! args -d5s
print "lower label ok"
SAVE "S.BAS"
900 OPEN "I",1,"S.BAS":INPUT #1,A$:PRINT A$:CLOSE 1:END
RUN 900
