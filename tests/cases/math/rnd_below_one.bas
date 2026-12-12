10 REM dialect 4: a seed that rounds up to 1 gives the largest single
20 REM below 1, not 1, and the sequence goes on as Altair BASIC's
30 X=CVS(CHR$(255)+CHR$(255)+CHR$(255)+CHR$(128))
40 R=RND(X):PRINT R;R<1;RND(0);RND(0)<1
50 PRINT RND(1);RND(1)
RUN
