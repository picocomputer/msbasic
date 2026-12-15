REM BSAVE "file",address,length and BLOAD "file",address,length: a raw
REM copy of memory, no header (decision "BLOAD and BSAVE"). DEF SEG picks
REM RAM or XRAM; files are moved 255 bytes at a time, so 1000 bytes take
REM four steps. RAM: the end of INBUF, which a running program leaves
REM alone, and BASIC's own code (read only); XRAM: anywhere.
10 A={{INBUF}}+192
20 FOR I=0 TO 15:POKE A+I,I*17:NEXT
30 BSAVE "R.BIN",A,16
40 FOR I=0 TO 15:POKE A+I,0:NEXT
50 BLOAD "R.BIN",A,16
60 FOR I=0 TO 15:PRINT PEEK(A+I);:NEXT:PRINT
70 OPEN "I",1,"R.BIN":PRINT "LOF";LOF(1):CLOSE
REM Only length bytes are read from a longer file.
80 FOR I=0 TO 15:POKE A+I,0:NEXT:BLOAD "R.BIN",A,8
90 FOR I=0 TO 15:PRINT PEEK(A+I);:NEXT:PRINT
REM XRAM to a file and back, somewhere else.
100 DEF SEG="X":FOR I=0 TO 999:POKE 30000+I,(I*7) AND 255:NEXT
110 BSAVE "X.BIN",30000,1000
120 BLOAD "X.BIN",40000,1000
130 S=0:FOR I=0 TO 999:IF PEEK(40000+I)<>((I*7) AND 255) THEN S=S+1
140 NEXT:PRINT "XRAM DIFFER";S
150 DEF SEG:OPEN "I",1,"X.BIN":PRINT "LOF";LOF(1):CLOSE
REM RAM's file into XRAM; 1000 bytes of BASIC's code into XRAM, alike.
160 DEF SEG="X":BLOAD "R.BIN",100,16:FOR I=0 TO 15:PRINT PEEK(100+I);:NEXT:PRINT
170 DEF SEG:BSAVE "C.BIN",&HA000,1000:DEF SEG="X":BLOAD "C.BIN",0,1000
180 S=0:FOR I=0 TO 999:DEF SEG:B=PEEK(&HA000+I):DEF SEG="X":IF PEEK(I)<>B THEN S=S+1
190 NEXT:PRINT "CODE DIFFER";S
REM Length 0: an empty file, and nothing read.
200 DEF SEG:BSAVE "Z.BIN",A,0:OPEN "I",1,"Z.BIN":PRINT "LOF";LOF(1):CLOSE
210 POKE A,99:BLOAD "Z.BIN",A,0:PRINT PEEK(A)
RUN
LIST 30-50
