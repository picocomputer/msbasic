REM The Commodore forms are gone: CMD, GET A$ from the keyboard, GET#,
REM the three-argument OPEN with a mode string, and PRINT# or INPUT#
REM with no comma after the number.
CMD 1
CMD 1,"X"
GET A$
GET #1,A$
OPEN 1,"X.TXT","W"
OPEN 1,0,"X.TXT"
OPEN "W",1,"X.TXT"
OPEN "O",1,"X.TXT":PRINT #1 "A"
PRINT #1
CLOSE:OPEN "I",1,"X.TXT"
INPUT #1 A$
INPUT#1 A$
CLOSE:OPEN "R",1,"X.TXT",1
GET #1,A$
GET#1 A$
CLOSE
10 CMD 1:PRINT "NOT REACHED"
LIST
RUN
