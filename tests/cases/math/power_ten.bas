REM Decision "10^N comes out as the nearest single": every 10^N from N =
REM -38 to 38 is the same single as the constant 1EN, the nearest one,
REM but for 1E-22: a constant is read in float arithmetic, and 10^-22
REM lies within a three-hundredth of a step of a halfway point, so the
REM constant reads one step under it. Each prints as 1E+N or 1E-N, but
REM for 10^28: the nearest single to 1E28 prints as 9.999999E+27, as 1E28
REM itself does.
10 FOR N=-38 TO 38:READ X
20 IF 10^N<>X THEN PRINT "10^N IS NOT 1EN AT";N
30 NEXT
40 RESTORE:FOR N=-38 TO 38:READ X:PRINT X;:NEXT:PRINT
50 PRINT 10^16;1E28;3^-20;7^30;(-3)^41;1.0001^-7000
60 END
100 DATA 1E-38,1E-37,1E-36,1E-35,1E-34,1E-33,1E-32,1E-31,1E-30,1E-29,1E-28
110 DATA 1E-27,1E-26,1E-25,1E-24,1E-23,1E-22,1E-21,1E-20,1E-19,1E-18,1E-17
120 DATA 1E-16,1E-15,1E-14,1E-13,1E-12,1E-11,1E-10,1E-9,1E-8,1E-7,1E-6
130 DATA 1E-5,1E-4,1E-3,1E-2,1E-1,1E0,1E1,1E2,1E3,1E4,1E5
140 DATA 1E6,1E7,1E8,1E9,1E10,1E11,1E12,1E13,1E14,1E15,1E16
150 DATA 1E17,1E18,1E19,1E20,1E21,1E22,1E23,1E24,1E25,1E26,1E27
160 DATA 1E28,1E29,1E30,1E31,1E32,1E33,1E34,1E35,1E36,1E37,1E38
RUN
