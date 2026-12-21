# Usage: python3 tests/gen/names.py tests/pager/names.bas
# Writes tests/pager/names.bas (see its REMs).
import sys
body = ('PGT 13,PEEK({{TXTPG}})+1:A=A+1:BC%=BC%+2:HJKLMN=HJKLMN+A:'
        'DEF FNQ(X)=X+A:F=F+FNQ(BC%):DIM Z(2):Z(1)=A:G=G+Z(1):ERASE Z:'
        'T=T+Y(3)+1:ERASE Y:SWAP P,W:FOR K=1 TO 2:NEXT K:E2=E2+K:')
out = []
out.append('1 REM Names across a page end whose next page is not in the next frame:')
out.append('2 REM lines 1000-1255 hold the same text, an odd number of bytes long,')
out.append('3 REM so each name falls once at each place in a page. Each line first')
out.append('4 REM sends its next page out of RAM (PGT 13: its frame gets')
out.append('5 REM filled with $EE), so a name read on past its frame without a')
# DEF SEG=0: on line 10 takes 8 bytes in dialect 4 and 9 in dialect 5;
# lines 4 and 6 are that much shorter, so lines 1000-1255 stay put.
out.append('#! only 4 6 REM lookup reads $EE or another page (name_scan and namecross.s).')
out.append('#! only 5 6 REM lookup reads $EE or another page (name_scan and namecross.s)')
out.append('10 DEF SEG=0:PGT 0,64,71:P=1:W=2:GOTO 1000')
for n in range(1000, 1256):
    out.append(f'{n} {body}')
out.append('8000 PRINT A;BC%;HJKLMN;F;G;T;P;W;K;E2')
out.append('8010 PGT 10:PRINT "PINS";PEEK({{PIN1}});PEEK({{PIN2}})')
out.append('RUN')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
