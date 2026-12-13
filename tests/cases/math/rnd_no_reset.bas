REM RND is seeded once, at start-up, and nothing sets it back: after
REM RND(-1), RUN, CLEAR, NEW, LOAD and a line typed go on with the
REM sequence (the first line prints its first six numbers)
X=RND(-1):PRINT RND;RND;RND:PRINT RND;RND;RND
X=RND(-1):PRINT "FIRST";RND
10 PRINT "RUN";RND
RUN
CLEAR:PRINT "CLEAR";RND
SAVE "R.BAS"
NEW
PRINT "NEW";RND
LOAD "R.BAS"
PRINT "LOAD";RND
20 REM
PRINT "LINE";RND
