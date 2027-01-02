# Usage: python3 tests/gen/chain_common_cross.py tests/cases/files/chain_common_cross.bas
# Writes tests/cases/files/chain_common_cross.bas (see its REMs).
import sys
body = 'COMMON A,BC%,HJKLMN,Z(),S$'
out = ['#! file P2.BAS',
       '10 PRINT "P2";A;BC%;HJKLMN;Z(1);S$;Q',
       '#! endfile',
       '#! file P1.BAS',
       '1 REM COMMON names at every offset in a page: lines 1000-1255 hold',
       '2 REM the same COMMON, odd in length in dialect 5, so each name falls',
       '3 REM once at each place in a page (CHAIN reads them, chain.s chn_name).',
       '10 DIM Z(2):A=1:BC%=2:HJKLMN=3:Z(1)=4:S$="S"+"5":Q=6:GOTO 2000']
for n in range(1000, 1256):
    out.append(f'{n} {body}')
out.append('2000 CHAIN "P2.BAS"')
out.append('#! endfile')
out.append('RUN "P1.BAS"')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
