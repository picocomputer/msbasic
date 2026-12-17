#! args -d5
print "lower label ok"
SAVE "S.BAS"
900 OPEN "S.BAS" FOR INPUT AS 1:INPUT #1,A$:PRINT A$:CLOSE 1:END
RUN 900
