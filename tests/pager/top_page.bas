10 REM Page 255's miss: the read-ahead's next page would be page 0 (255+1
20 REM wraps), which is never read that way. Here the next entries, read
30 REM past the tables' ends, are made to say it may: SPFREE's entry for
40 REM page 0 is 0, and the byte past PGSLOT in XRAM is page 255's slot+1.
45 REM It read 2 pages from slot 255, past basic.tmp's end: Device I/O.
50 DEF SEG=0:R={{pgt_res}}
60 PGT 0,64,67
70 PGT 2,255:POKE PEEK(R)*256,77:PGT 13,255
80 V=PEEK({{SPFREE}}):POKE {{SPFREE}},0
90 DEF SEG:B=PEEK({{XR_TAB}}):POKE {{XR_TAB}},(PEEK({{XR_SLOT}}+255)+1) AND 255:DEF SEG=0
100 PGT 1,255:F=PEEK(R):PRINT "HOLDS";PEEK(F*256)
110 DEF SEG:POKE {{XR_TAB}},B:DEF SEG=0:POKE {{SPFREE}},V
140 PRINT "PAGE 0 IN FRAME";PEEK(1024)
150 PGT 10:PGT 19:PRINT "CHECK";PEEK(R)
RUN
