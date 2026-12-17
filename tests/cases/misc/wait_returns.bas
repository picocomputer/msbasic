REM THE BYTES ARE TIMER_BASE'S (TIMER'S CLOCKS AT RUN, WHICH NOTHING HERE
REM READS). RUN SETS THEM, SO THE PROGRAM POKES AFTER ITS RUN.
DEF SEG=0:POKE {{timer_base}},1:WAIT {{timer_base}},1:PRINT "BIT SET"
POKE {{timer_base}},128:WAIT {{timer_base}},192:PRINT "ANY BIT"
POKE {{timer_base}},0:WAIT {{timer_base}},1,1:PRINT "XOR CLEAR"
POKE {{timer_base}},254:WAIT {{timer_base}},255,255:PRINT "XOR ONE ZERO"
POKE {{timer_base}},3:POKE {{timer_base+1}},3:WAIT {{timer_base}}.9,2.5,0:PRINT "TRUNC"
10 DEF SEG=0:POKE {{timer_base+4}},16
20 WAIT {{timer_base+4}},16
30 WAIT {{timer_base+4}},1,1
40 PRINT "PROGRAM WAITED"
RUN
