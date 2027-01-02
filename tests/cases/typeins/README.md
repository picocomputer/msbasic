# Type-in programs

These are individual program listings from David H. Ahl's books, kept only to
test the interpreter. Each case types `X=RND(-1)` first so random play repeats,
then the listing exactly as printed, then `RUN` and the answers that drive it.

From *BASIC Computer Games*, microcomputer edition (Creative Computing, 1978),
transcribed in https://github.com/coding-horror/basic-computer-games:

23MATCHES, 3DPLOT, ACEYDUCEY, AMAZING, ANIMAL, BAGELS, BANNER, BOUNCE, BUNNY,
BUZZWORD, CALENDAR, CHANGE, DIAMOND, DICE, HAMMURABI, HANGMAN, HURKLE, KINEMA,
LIFE, LOVE, LUNAR, NICOMACHUS, SINEWAVE, STARS, TICTACTOE2, TOWER, WEEKDAY

From *More BASIC Computer Games* (Creative Computing, 1979), transcribed in
https://www.roug.org/retrocomputing/languages/basic/morebasicgames/:

BLACKBOX, CONCENTRATION, INKBLOT, LISSAJOUS, MAGIC-SQUARE, TWO-TO-TEN,
WORD-SEARCH-PUZZLE

BOUNCE, BLACKBOX and CONCENTRATION turn fractions into whole numbers (TAB,
ON...GOTO, subscripts), so dialect 4 and dialect 5 print different results.
INKBLOT has one line changed, to print fewer rows: line 410 is `STEP -8`, not
`STEP -1.6`. WORD-SEARCH-PUZZLE is loaded from a file rather than typed: its
string literals hold lower case, which typing in dialect 4 would force to upper
case. Its line 280 `CLEAR 3000` is made a plain `CLEAR`: the 3000 sized the
string space of the BASICs it was written for, which this BASIC does not have,
so `CLEAR` with a number is a Syntax error here.

SUPERSTARTREK is Super Star Trek from *BASIC Computer Games*, with ten lines
given the spaces GW-BASIC's reader needs (a keyword run into a name, such as
`TOQ1`) and line 260's `REM CLEAR 600` made a plain `CLEAR`. It is loaded from
a file rather than typed, to save time. It plays every command and every
library-computer option, resigns, answers AYE so the game restarts through line
260's CLEAR, and plays a second game. It types its own seed, `X=RND(-3)`,
chosen so the first quadrant holds Klingons; both dialects have the same RND,
but dialect 4 drops fractions where dialect 5 rounds, so the games part at the
first torpedo and one torpedo course is typed per dialect. The dialect 5 run
matches real GW-BASIC 3.23 given the same seed and replies, apart from one
number GW prints as .8499999 where we print .85 (the same single; ours rounds
to 7 digits). GW's CLEAR also sets RND back to its start, which ours never
does, so the GW check seeds the second game to the point our sequence has
reached.

Written for this suite, not from a book: CRUNCHED (a Commodore-style listing
typed with no spaces and `?` for PRINT), LOWERCASE (a listing typed in lower
case with caps mode on), TYPO-FIX (a listing with typing mistakes found by RUN
and fixed by retyping, inserting and deleting lines) and SAVE-RELOAD (a typed
program saved, cleared with NEW, loaded back and run).
