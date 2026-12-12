PRINT "MORE THAN FREE":DIM A(15000)
PRINT "OVER 64K":DIM B(200,200)
10 N=N+1
20 GOSUB 10
RUN
PRINT N>10
10 FOR I=1 TO 2
20 FOR J=1 TO 2:GOSUB 10
30 NEXT J,I
RUN
PRINT "NESTED PARENS":PRINT ((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((1))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))
