# Usage: python3 tests/gen/name_long_cross.py tests/cases/arrays-vars/name_long_cross.bas
# Writes tests/cases/arrays-vars/name_long_cross.bas (see its REMs).
import sys
n40 = ('QWX' * 14)[:40]
n41 = n40 + 'Z'
body = f'20 {n40}=7:PRINT {n40};:{n41}=1:PRINT "NO"'
out = ['1 REM Names of 40 characters, and one of 41, across a page end at',
       '2 REM each place: line 10 is typed again shorter each time, so line',
       '3 REM 20 moves down past the end of the program\'s first page. In',
       '4 REM dialect 5 the 41-character name is a Syntax error wherever it',
       '5 REM lies (var.s nam_long, nam_more); dialect 4 reads two.',
       body]
for n in range(250, 98, -1):
    out.append('10 REM ' + 'X' * n)
    out.append('RUN')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
