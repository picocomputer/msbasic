10 PRINT "NONE";GAMEPAD(1,0);GAMEPAD(4,9)
20 PRINT "READY"
30 IF GAMEPAD(1,0)=0 THEN 30
40 PRINT "CONNECTED";GAMEPAD(1,0);GAMEPAD(2,0)
50 PRINT "PRESS"
60 IF (GAMEPAD(1,2) AND 1)=0 THEN 60
70 PRINT "A";GAMEPAD(1,2);"UP";GAMEPAD(1,0) AND 15
80 PRINT "MOVE"
90 IF GAMEPAD(1,4)=0 THEN 90 ELSE A=VSYNC
95 IF VSYNC=A THEN 95
100 FOR O=0 TO 9:PRINT GAMEPAD(1,O);:NEXT:PRINT
110 PRINT "PLAYER 4"
120 IF GAMEPAD(4,3)=0 THEN 120
130 PRINT "START";GAMEPAD(4,3);GAMEPAD(4,0);GAMEPAD(1.4,2);GAMEPAD(4.4,3)
140 ON ERROR GOTO 300
150 PRINT GAMEPAD(0,0)
160 PRINT GAMEPAD(5,0)
170 PRINT GAMEPAD(1,10)
180 PRINT GAMEPAD(1,-1)
190 PRINT GAMEPAD(1)
200 PRINT GAMEPAD
210 PRINT GAMEPAD("A",0)
220 END
300 PRINT "ERROR";ERR:RESUME NEXT
RUN
#! wait READY
#! script gamepad[0].connected = 1
#! script gamepad[0].type = "western"
#! script gamepad[0].sticks = 1
#! wait PRESS
#! script gamepad[0].a = 1
#! script gamepad[0].up = 1
#! wait MOVE
#! script gamepad[0].lt = 10
#! script gamepad[0].rt = 255
#! script gamepad[0].lx = -100
#! script gamepad[0].ly = 50
#! script gamepad[0].rx = -128
#! script gamepad[0].ry = 127
#! wait PLAYER 4
#! script gamepad[3].connected = 1
#! script gamepad[3].type = "playstation"
#! script gamepad[3].start = 1
#! prompt
