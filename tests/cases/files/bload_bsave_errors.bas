REM BLOAD and BSAVE: both numbers are needed, left out as any missing
REM argument; the name is a string; address+length may reach 65536 but
REM not pass it (Illegal function call, before the file is touched); an
REM OS error through the one table; a file that ends before length is
REM Input past end once what it holds is read, and the file is closed.
BSAVE "F"
BSAVE "F",100
BLOAD "F",100
BSAVE "F",,10
BLOAD "F",100,
BSAVE 123,0,1
BSAVE "F",65535,2
BSAVE "F",-1,2
BLOAD "F",&HFFFF,2
DEF SEG:POKE 65535,77:BSAVE "F",65535,1:POKE -1,0:BLOAD "F",-1,1:PRINT PEEK(65535)
BLOAD "NOPE",0,1
BLOAD "NOPE",0,0
10 DEF SEG=0:A={{INBUF}}+192
20 FOR I=0 TO 7:POKE A+I,I+1:NEXT
30 BSAVE "S",A,4:FOR I=0 TO 7:POKE A+I,0:NEXT
40 ON ERROR GOTO 100
50 BLOAD "S",A,8
60 PRINT "NOT HERE":END
100 PRINT "ERR";ERR;"LINE";ERL:FOR I=0 TO 7:PRINT PEEK(A+I);:NEXT:PRINT
110 KILL "S":PRINT "KILLED":RESUME 120
120 ON ERROR GOTO 0:BLOAD "NOPE",A,1
RUN
