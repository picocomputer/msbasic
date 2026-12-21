# Usage: python3 tests/gen/input_offsets.py tests/cases/data-input/input_offsets.bas
# Writes tests/cases/data-input/input_offsets.bas (see its REMs).
import sys
body = 'INPUT HJKLMN,BC%,S$:T=T+HJKLMN+BC%:U=U+ASC(S$)'
out = ['1 REM INPUT\'s names at every offset in a page: lines 1000-1255 hold the',
       '2 REM same INPUT, odd in length in dialect 5, so each of its names (input.s',
       '3 REM inp_check, then PTRGET) falls once at each place in a page.',
       '10 GOTO 1000']
for n in range(1000, 1256):
    out.append(f'{n} {body}')
out.append('2000 PRINT:PRINT T;U;S$')
out.append('RUN')
for i in range(256):
    out.append(f'{i},{i % 7},{chr(65 + i % 26)}')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
