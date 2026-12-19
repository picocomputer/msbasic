1 REM When a program ends, the keys typed while it ran are dropped before
2 REM the next line is read: at its last line, END, STOP, an
3 REM error, and the statements that end one: LIST, DELETE, LOAD (AUTO's
4 REM is in the script editor/auto-in-program). Each program waits for a key (EOF of a
5 REM random TTY: file looks ahead one byte, which CLOSE drops), so the
6 REM line typed ahead is waiting when it ends. A typed line drops nothing,
7 REM so a program pasted in goes in whole.
10 OPEN "TTY:" FOR RANDOM AS 1 LEN=1
20 IF EOF(1) THEN 20
30 CLOSE:PRINT "RAN OFF THE END"
RUN
#! ahead
PRINT "DROPPED AT THE END"
PRINT "TYPED AT THE PROMPT"
30 CLOSE:PRINT "END":END
RUN
#! ahead
PRINT "DROPPED AT END"
30 CLOSE:PRINT "STOP":STOP
RUN
#! ahead
PRINT "DROPPED AT STOP"
30 CLOSE:PRINT "ERROR":ERROR 5
RUN
#! ahead
PRINT "DROPPED AT AN ERROR"
30 CLOSE:LIST 30
RUN
#! ahead
PRINT "DROPPED AT LIST"
30 CLOSE:PRINT "DELETE":DELETE 40
40 REM
RUN
#! ahead
PRINT "DROPPED AT DELETE"
30 CLOSE:PRINT "LOAD":LOAD "KD"
SAVE "KD"
RUN
#! ahead
PRINT "DROPPED AT LOAD"
KILL "KD"
OPEN "TTY:" FOR RANDOM AS 1 LEN=1:FOR I=1 TO 1:I=I+EOF(1):NEXT:CLOSE:PRINT "A TYPED LINE"
#! ahead
 PRINT "KEPT AFTER A TYPED LINE"
#! prompt
