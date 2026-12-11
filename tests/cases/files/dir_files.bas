CHDIR "SAVE:/"
FILES
MKDIR "data"
FILES
OPEN "O",1,"notes.txt":PRINT #1,"some text":CLOSE
OPEN "O",1,"game.bas":CLOSE
OPEN "O",1,"readme":CLOSE
OPEN "O",1,"a-long-file-name.text":CLOSE
FILES
FILES "*.*"
FILES "*"
FILES "*.TXT"
FILES "*.txt"
FILES "*."
FILES "????.*"
FILES "g*"
FILES "*e*"
FILES "readme.*"
FILES "r?adm?"
FILES "*.t*t"
FILES "data"
FILES "data/"
FILES "nothing*"
FILES "SAVE:"
FILES "SAVE:/"
FILES "/"
FILES "\"
10 FOR I=1 TO 11
20 OPEN "O",1,"data/f"+MID$(STR$(I),2)+".dat":CLOSE
30 NEXT
40 OPEN "O",1,"data/a-very-long-name-that-takes-most-of-a-line-by-itself.txt":CLOSE
50 MKDIR "data/sub"
60 FILES "data/"
RUN
FILES "data/f1*"
FILES "data/sub/"
CHDIR "data"
FILES
FILES "../*.bas"
CHDIR "/"
FILES ""
FILES 1
FILES "*" X
FILES "nope/"
FILES "NOPE:"
FILES "a*b/*"
