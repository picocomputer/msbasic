CHDIR "SAVE:/"
OPEN "O",1,"old.txt":PRINT #1,"the text":CLOSE
NAME "old.txt" AS "new.txt"
FILES
OPEN "I",1,"new.txt":LINE INPUT #1,A$:CLOSE:PRINT A$
NAME "old.txt" AS "other.txt"
OPEN "O",1,"other.txt":CLOSE
NAME "new.txt" AS "other.txt"
FILES
MKDIR "dir"
NAME "other.txt" AS "dir/moved.txt"
OPEN "O",1,"other.txt":CLOSE
FILES "dir/"
NAME "dir" AS "folder"
FILES
NAME "folder/moved.txt" AS "FS:moved.txt"
NAME "folder/moved.txt" AS "NOPE:moved.txt"
NAME "folder/moved.txt" AS "a*b"
NAME "" AS "x"
NAME "other.txt" AS ""
NAME "other.txt" "x"
NAME "other.txt" TO "x"
NAME "other.txt" AS "x" Y
OPEN "I",1,"other.txt"
NAME "other.txt" AS "x"
CLOSE
NAME "other.txt"AS"x"
A$="x":B$="y":NAME A$ AS B$:FILES
