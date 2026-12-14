# Usage: python3 tests/gen/name_offsets.py tests/cases/arrays-vars/name_offsets.bas
# Writes tests/cases/arrays-vars/name_offsets.bas (see its REMs).
import sys
body = ('A=A+1:BC%=BC%+2:HJKLMN=HJKLMN+A:S$="Q":DEF FNQ(X)=X+A:'
        'F=F+FNQ(BC%):DIM Z(2):Z(1)=A:G=G+Z(1):ERASE Z:T=T+Y(3)+1:'
        'ERASE Y:SWAP P,W:FOR K=1 TO 2:NEXT K:READ R:RESTORE:E2=E2+R')
out = ['#! timeout 90']  # about 12 s here, over 20 s on CI's runners
out.append('1 REM Names at every offset in a page: lines 1000-1255 hold the same')
out.append('2 REM text, an odd number of bytes long once crunched, so each name')
out.append('3 REM (and its suffix, and the byte after it) falls once at each place')
out.append('4 REM in a page, and across each page end (var.s name_scan, nam_slow).')
out.append('10 P=1:W=2:GOTO 1000')
for n in range(1000, 1256):
    out.append(f'{n} {body}')
out.append('8000 PRINT A;BC%;HJKLMN;F;G;T;P;W;K;E2;S$')
out.append('8010 END')
out.append('9000 DATA 5')
out.append('RUN')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
