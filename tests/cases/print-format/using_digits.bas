10 REM PRINT USING rounds PRINT's digits, 7 at most, where the field ends
20 READ A$:IF A$="X" THEN END
30 A=VAL(A$):PRINT A;:PRINT USING "##.#####^^^^ #.######^^^^ #.#########^^^^ #.#####^^^^";A;A;A;A:GOTO 20
40 DATA 9.99949E-12,804025E-35,696752E-30,958795E-38,-9.627E-15,-5E-8
50 DATA 123456,.000123456,1.5E-38,-987654E20,X
RUN
