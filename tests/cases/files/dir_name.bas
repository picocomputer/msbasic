CHDIR "SAVE:/"
OPEN "old.txt" FOR OUTPUT AS 1:PRINT #1,"the text":CLOSE
NAME "old.txt" AS "new.txt"
FILES
OPEN "new.txt" FOR INPUT AS 1:LINE INPUT #1,A$:CLOSE:PRINT A$
NAME "old.txt" AS "other.txt"
OPEN "other.txt" FOR OUTPUT AS 1:CLOSE
NAME "new.txt" AS "other.txt"
FILES
MKDIR "dir"
NAME "other.txt" AS "dir/moved.txt"
OPEN "other.txt" FOR OUTPUT AS 1:CLOSE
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
OPEN "other.txt" FOR INPUT AS 1
NAME "other.txt" AS "x"
CLOSE
NAME "other.txt"AS"x"
A$="x":B$="y":NAME A$ AS B$:FILES
