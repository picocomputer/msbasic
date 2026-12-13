#! extras
REM TIMER(x) is the clock less its value at RUN, modulo 2^31 (the OS
REM clocks wrap at 31 bits). A value at RUN past the clock stands in
REM for a clock that has wrapped since: here ms at RUN = &H7FFFFF00.
POKE {{timer_base}},0:POKE {{timer_base+4}},255:POKE {{timer_base+8}},255:POKE {{timer_base+12}},127
A=TIMER(.001):B=TIMER(.01):D=A-256-B*10:PRINT D>=0 AND D<20
REM s at RUN = &H7FFFFFFF: one second before the clock wrapped
POKE {{timer_base+3}},255:POKE {{timer_base+7}},255:POKE {{timer_base+11}},255:POKE {{timer_base+15}},127
PRINT TIMER(1)-TIMER(.1)\10
REM s at RUN = 1 past the clock now: the largest value, 2^31-1
POKE {{timer_base+7}},0:POKE {{timer_base+11}},0:POKE {{timer_base+15}},0:POKE {{timer_base+3}},0
POKE {{timer_base+3}},TIMER(1)+1
PRINT TIMER(1)
REM RUN starts the clocks again
RUN
PRINT TIMER(1)
