# Usage: python3 tests/gen/input_offsets.py tests/cases/data-input/input_offsets.bas
# Writes tests/cases/data-input/input_offsets.bas (see its REMs).
import sys
out = ["REM INPUT'S NAMES ACROSS A PAGE'S END (INP_CHECK, THEN PTRGET): THE TEXT",
       "REM STARTS AT A PAGE (TXTTAB), AND LINE 2 GROWS A BYTE BEFORE EACH RUN, SO",
       "REM THE PAGE'S END PASSES OVER EVERY BYTE OF LINE 3'S LIST",
       '1 REM' + '-' * 100,
       '3 INPUT HJKLMN,BC%,S$:PRINT HJKLMN;BC%;S$']
for i in range(30):
    out += ['2 REM' + '-' * (115 + i), 'RUN', '#! reply', f'{i},{i % 7},{chr(65 + i % 26)}']
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
