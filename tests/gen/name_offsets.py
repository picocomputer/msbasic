# Usage: python3 tests/gen/name_offsets.py tests/cases/arrays-vars/name_offsets.bas
# Writes tests/cases/arrays-vars/name_offsets.bas (see its REMs).
import sys
body = ('A=A+1:BC%=BC%+2:HJKLMN=HJKLMN+A:S$="Q":DEF FNQ(X)=X+A:'
        'F=F+FNQ(BC%):DIM Z(2):Z(1)=A:G=G+Z(1):ERASE Z:T=T+Y(3)+1:'
        'ERASE Y:SWAP P,W:FOR K=1 TO 2:NEXT K:READ R:RESTORE:E2=E2+R')
out = []
# These REMs have no line numbers: a program line would move line 20.
out.append('REM Names across a page end: line 10 gets a byte shorter before each RUN,')
out.append('REM so a page end falls on every byte of line 20 in turn, from before its')
out.append('REM first name to past its last (name_scan and namecross.asm).')
out.append('7 P=1:W=2')
out.append(f'20 {body}')
out.append('30 PRINT A;BC%;HJKLMN;F;G;T;P;W;K;E2;S$')
out.append('40 END')
out.append('50 DATA 5')
for n in range(236, 24, -1):
    out.append('10 REM ' + 'X' * n)
    out.append('RUN')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
