CHDIR "SAVE:/"
MKDIR "k"
10 FOR I=1 TO 5
20 OPEN "O",1,"k/f"+MID$(STR$(I),2)+".dat":CLOSE
30 NEXT
40 OPEN "O",1,"k/keep.txt":CLOSE
50 OPEN "O",1,"k/f9.txt":CLOSE
60 MKDIR "k/f.dat"
RUN
FILES "k/"
KILL "k/f1.dat"
FILES "k/"
KILL "k/f1.dat"
KILL "k/f?.dat"
FILES "k/"
KILL "k/f*"
FILES "k/"
KILL "k/*.dat"
KILL "k/f.dat"
KILL "k/F9.TXT"
KILL "k/keep.txt"
KILL "k/*"
FILES "k/"
RMDIR "k/f.dat"
KILL "k/*"
RMDIR "k"
FILES
KILL "nothing"
KILL "nodir/x"
KILL ""
KILL "a|b"
KILL "NOPE:x"
OPEN "O",1,"open.txt"
KILL "open.txt"
KILL "op*"
CLOSE
KILL "op*"
FILES "op*"
KILL
KILL 5
NEW
10 ON ERROR GOTO 100
20 FOR I=1 TO 4:READ N$:E=0:OPEN "I",1,"FS:m/"+N$:IF E=0 THEN PRINT N$;" ";:CLOSE
30 NEXT:PRINT "LEFT":RESTORE:END
40 DATA "p.q","pq","r.","s.t.u"
50 FOR I=1 TO 4:READ N$:OPEN "O",1,"FS:m/"+N$:CLOSE:NEXT:RESTORE:RETURN
100 E=1:RESUME NEXT
MKDIR "FS:m"
GOSUB 50
KILL "FS:m/*."
RUN
KILL "FS:m/*.*"
RUN
GOSUB 50
KILL "FS:m/*"
RUN
KILL "FS:m/*"
RMDIR "FS:m"
