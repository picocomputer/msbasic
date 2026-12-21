# Usage: python3 tests/gen/name_cache.py tests/cases/arrays-vars/name_cache.bas
# Writes tests/cases/arrays-vars/name_cache.bas (see its REMs).
import sys
body = ('20 FOR I=1 TO 3:AB=AB+1:CD=CD+2:EF=EF+3:GH=GH+4:IJ=IJ+5:KL=KL+6:'
        'MN=MN+7:OP%=OP%+8:QR$=QR$+"Q":NEXT:PRINT AB;CD;EF;GH;IJ;KL;MN;OP%;QR$')
out = ['#! timeout 60']
out.append('1 REM Dialect 5 keeps the last name it reads across a page end')
out.append('2 REM (namecross.s nam_key), by its place in the text. Line 10 is typed')
out.append('3 REM again shorter each time, so the names of line 20 move down and')
out.append('4 REM another name comes to the place of one kept: each edit (and NEW)')
out.append('5 REM must drop the one kept, or the wrong variable is read.')
out.append(body)
n = 236
steps = [7, 7, 7, 7, 5, 5, 5, 12, 12, 1, 2, 3, 4, 6, 8, 9, 10, 11, 7, 7, 7, 7]
lens = [n]
for k in steps:
    n -= k
    lens.append(n)
for i, n in enumerate(lens):
    out.append('10 REM ' + 'X' * n)
    out.append('RUN')
    if i == len(lens) // 2:
        out.append('NEW')
        out.append(body)
out.append('DELETE 10')
out.append('RUN')
open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
