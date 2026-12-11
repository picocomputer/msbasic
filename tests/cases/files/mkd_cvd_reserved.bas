REM MKD$ and CVD come with double precision. Until then they are
REM reserved words and a Syntax error, not array elements.
PRINT MKD$(1)
PRINT CVD("12345678")
X$=MKD$(2):PRINT LEN(X$)
10 A=CVD(B$):B$=MKD$(A)
LIST
RUN
DIM MKD$(2)
