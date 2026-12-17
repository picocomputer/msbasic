#! file D.TXT
"1"
"1",2
"12"3,4
  "5"
"1.5E2"
#! endfile
REM INPUT # of a quoted item into a number gives 0, as GW-BASIC 3.23
REM (checked there): "1" is 0, and the item ends at the closing quote.
10 OPEN "D.TXT" FOR INPUT AS #1
20 INPUT #1,A:PRINT "A=";A
30 INPUT #1,A,B:PRINT "A=";A;"B=";B
40 INPUT #1,A,B:PRINT "A=";A;"B=";B
50 INPUT #1,A:PRINT "A=";A
60 INPUT #1,A%:PRINT "A%=";A%
70 CLOSE #1
RUN
