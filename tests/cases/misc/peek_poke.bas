REM THE BYTES POKED ARE TIMER_BASE'S (TIMER'S CLOCKS AT RUN, WHICH NOTHING
REM HERE READS): RAM THAT BASIC OWNS, OUTSIDE THE CACHE AND THE IMAGE.
REM RUN SETS THEM, SO THE PROGRAM POKES AFTER ITS RUN.
REM (.6, NOT .5: DIALECT 5 ROUNDS AN ADDRESS, AND .5 GOES TO THE EVEN ONE.)
POKE {{timer_base}},123:PRINT "PUT";PEEK({{timer_base}})
POKE {{timer_base}},0:PRINT "MIN";PEEK({{timer_base}})
POKE {{timer_base}},255:PRINT "MAX";PEEK({{timer_base}})
POKE {{timer_base}},2.9:PRINT "TRUNC VAL";PEEK({{timer_base}})
POKE {{timer_base+1}},240:POKE {{timer_base+2}},240:POKE {{timer_base+1}}.9,77:PRINT "TRUNC ADDR";PEEK({{timer_base+1}});PEEK({{timer_base+1}}.6)
A={{timer_base+2}}:V=9:POKE A+1,V*2:PRINT "EXPR";PEEK(A+1)
10 FOR I=0 TO 7:POKE {{timer_base+8}}+I,2^I:NEXT
20 S=0:FOR I=0 TO 7:S=S+PEEK({{timer_base+8}}+I):NEXT
30 PRINT "SUM";S
RUN
