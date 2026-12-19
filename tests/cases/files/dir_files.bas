CHDIR "SAVE:/"
FILES
MKDIR "data"
FILES
OPEN "notes.txt" FOR OUTPUT AS 1:PRINT #1,"some text":CLOSE
OPEN "game.bas" FOR OUTPUT AS 1:CLOSE
OPEN "readme" FOR OUTPUT AS 1:CLOSE
OPEN "a-long-file-name.text" FOR OUTPUT AS 1:CLOSE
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
20 OPEN "data/f"+MID$(STR$(I),2)+".dat" FOR OUTPUT AS 1:CLOSE
30 NEXT
40 OPEN "data/a-very-long-name-that-takes-most-of-a-line-by-itself.txt" FOR OUTPUT AS 1:CLOSE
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
