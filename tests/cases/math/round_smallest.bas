REM A result from half the smallest number, 2^-128, up to it is that
REM number, the nearest, not 0; half or below it is 0. Sign kept.
A=(1-2^-23)*2^-64:B=(1+2^-23)*2^-64
PRINT A*B;B*A;-A*B;A*(-B);A*B=2^-128
REM 2^-128*(1-2^-24) and 2^-128/(1+2^-23) lie just under 2^-128.
PRINT 2.938736E-39*.99999994!;2.938736E-39/(1+2^-23);-2.938736E-39/(1+2^-23)
REM 2^-129, exactly half, and under it: 0.
PRINT 2^-64*2^-65;2.938736E-39/2;2^-127*.25;2.938736E-39*.49999997
PRINT 2^-64*2^-64;2^-127*.5;A*(B*.75);A*(B*.5)
REM A sum or difference does the same.
C=2.938736E-39:PRINT 1.5*C-C;1.75*C-C;1.25*C-C
