A=2:CAPS A-2
print "Expr Off"
CAPS A/2+.5
print "Expr On"
10 CAPS 0:PRINT "In Prog"
20 CAPS 1
RUN
print "after run"
20
10 A=3:CAPS A
CAPS 0
RUN
print "Still Off"
CAPS 1
