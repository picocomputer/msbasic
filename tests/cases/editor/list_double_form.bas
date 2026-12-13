REM A number with a double's "#" lists in GW-BASIC 3.23's form in every
REM build: no leading zeros, no zeros ending the fraction, no point at
REM the end (decision 188; the S builds keep it as typed digits).
10 A=0.5#:B=2.50#:C=100#:D=1.#:E=3.14159265358979#
20 F=0.0001#:G=0.00000001#:H=1.000#:I=0#:J=0.0#:K=00.50#:L=100.#:M=.#
30 N=00#:S=1.50#:T=007#:U=0.10#:X=12345678#:Y=32768#:Z=0 #:Q=0. #
40 PRINT 0.50#:PRINT 00#:IF A=0.0# THEN PRINT 1.#ELSE PRINT .#
50 PRINT  0.50#:PRINT 1.0#
LIST
