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

BLACKBOX, CONCENTRATION, CUP, INKBLOT, LISSAJOUS, MAGIC-SQUARE, TWO-TO-TEN,
WORD-SEARCH-PUZZLE

BOUNCE, BLACKBOX, CONCENTRATION and CUP turn fractions into whole numbers
(TAB, ON...GOTO, subscripts), so dialect 4 and dialect 5 print different
results. WORD-SEARCH-PUZZLE is loaded from a file rather than typed: its
string literals hold lower case, which typing in dialect 4 would force to
upper case.

Written for this suite, not from a book: CRUNCHED (a Commodore-style listing
typed with no spaces and `?` for PRINT), LOWERCASE (a listing typed in lower
case with caps mode on), TYPO-FIX (a listing with typing mistakes found by RUN
and fixed by retyping, inserting and deleting lines) and SAVE-RELOAD (a typed
program saved, cleared with NEW, loaded back and run).
