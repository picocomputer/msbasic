REM MKD$ and CVD are a Syntax error in the S builds, which have no
REM doubles, and never array elements; the D builds have them.
PRINT MKD$(1)
PRINT CVD("12345678")
X$=MKD$(2):PRINT LEN(X$)
10 A=CVD(B$):B$=MKD$(A)
LIST
RUN
DIM MKD$(2)
