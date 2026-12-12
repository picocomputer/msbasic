REM A product whose exact value lies just under the smallest number,
REM 2^-128, but rounds up to it is that number, not 0: the exponent is
REM tested after rounding. (1-2^-23)*(1+2^-23) is 1-2^-46.
A=(1-2^-23)*2^-64:B=(1+2^-23)*2^-64
PRINT A*B;B*A;-A*B;A*(-B);A*B=2^-128
REM Under the smallest number after rounding: 0. 2^-128*(1-2^-24) is a
REM single's 24 bits below 2^-128, and no quotient of two singles under 1
REM rounds up to 1.
PRINT 2.938736E-39*.99999994;2.938736E-39/(1+2^-23);2^-64*2^-65
PRINT 2^-64*2^-64;2^-127*.5;A*(B*.75)
