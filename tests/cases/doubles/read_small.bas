REM Short doubles near the bottom of the range read as the nearest
REM (decision "Numbers in and out by float arithmetic"): FIN divides N
REM at the top of the range, so no step's quotient, nor that of its
REM extension byte, comes near the smallest number and loses bits. Each
REM is printed as its packed bytes, the exponent first (from MKD$).
10 READ N
20 FOR I=1 TO N: READ X#: S$=MKD$(X#)
30 FOR K=LEN(S$) TO 1 STEP -1: PRINT ASC(MID$(S$,K,1));: NEXT: PRINT: NEXT
40 DATA 6, 5D-37, 1D-36, 5D-36, 1D-35, 2D-35, 1D-32
RUN
