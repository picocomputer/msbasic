# Microsoft BASIC for the Picocomputer 6502

<!-- rp6502
preset: cc65/Release
publish: basic.zip
-->
[![Microsoft BASIC](https://picocomputer.github.io/msbasic/basic/screenshot.png)](https://picocomputer.github.io/msbasic/basic/)

[Run it in your browser](https://picocomputer.github.io/msbasic/basic/).

## Documentation

BASIC is documented in the
[Picocomputer documentation](https://picocomputer.github.io/basic.html).

## Launch arguments

```
basic [-d<label>] [<filename>]
```

| Flag         | Effect                                                    |
| ------------ | --------------------------------------------------------- |
| `-d<label>`  | Start in dialect `<label>`: `5` (default) or `4`          |
| `<name>`     | Auto-`LOAD` the file, then `RUN` it                       |

The ROM holds the two dialects of BASIC, 4 and 5, as named assets,
`dialect-<label>`.

## License

MIT: see [LICENSE](LICENSE). BASIC started from Microsoft's
[6502 BASIC](https://github.com/microsoft/BASIC-M6502) and learned the rest
from [GW-BASIC](https://github.com/microsoft/GW-BASIC), both released by
Microsoft under the MIT license; the rest is Rumbledethumps', under the same
license.

Thanks to mist64 for [msbasic](https://github.com/mist64/msbasic), the
conversion of Microsoft's 6502 BASIC to cc65 that this BASIC started from.

## Not yet moved

Everything below this line is moving to the
[documentation](https://picocomputer.github.io/basic.html). Each part is
deleted here once the documentation covers it. This section must be gone
before the branch is merged.

## Dialects

- `SAVE` writes `REM Picocomputer 6502 BASIC dialect <label>` as the
  first line of the file, with no line number. `LOAD`, `RUN "file"` and a
  file named on the command line switch to that dialect when it is not the
  running one, then go on reading the file.
- When reading, the dialect line works like a shebang: only the very
  first line of the file may be one, and it is any line that starts with
  `REM` and ends with `DIALECT <label>`, in either case, whatever stands
  between (`rem dialect 4`, `REM I am a teapot dialect 4`). The label is
  the one word after the last `DIALECT` that is a whole word; spaces and
  tabs both separate words. Any other line without a number,
  a blank line before the dialect line included, is "Direct statement in
  file"; blank lines between numbered lines are skipped.
- When a dialect can't be loaded, BASIC says `Unable to load dialect
  <label>` and carries on in the one it was running. This comes after
  what the command has already done, as for any command that fails:
  `NEW DIALECT` has cleared the program and closed the files, and `LOAD`
  or `RUN "file"` has cleared the program, closed the files and closes
  its file. At start-up, a `-d<label>` that can't be loaded ends BASIC
  with the message. A dialect that is found but then fails to read in
  leaves nothing to go back to: BASIC prints `?` and exits with code 1.

### The system area

The top of RAM is shared by every dialect:

| Address                | What                                              |
| ---------------------- | ------------------------------------------------- |
| `&HFEFD`-`&HFEFF`      | the loader's entry, a `JMP`: the one fixed address |
| below `&HFEFD`         | the loader, which reads a dialect's image from the ROM and starts it |
| below the loader       | the running dialect's image, its buffers at the top |

The loader's code sits directly below its entry, so its lowest address,
which is the top of each image, moves when the loader changes; each
dialect is built to end there. `PEEK(&HFEFE)+256*PEEK(&HFEFF)` is that
address. A switch reads the new image over the old one, so nothing but
the loader is kept.

## Errors

Errors carry GW-BASIC's numbers and words. Dialect 5 prints them as
GW-BASIC does (`Division by zero in 20`, prompt `Ok`); dialect 4 prints
them the old way (`?DIVISION BY ZERO ERROR IN 20`, prompt `OK`).

```basic
ON ERROR GOTO <line>    : trap errors; ON ERROR GOTO 0 stops trapping
RESUME [0 | NEXT | <line>]
ERROR <n>               : raise error n, 1 to 255
ERR, ERL                : the last error's number and line (65535: typed)
```

A message, `Break` and the prompt start a new line only when the
cursor is not at the start of one, so there is never a blank line before
them. An error in a typed program line, such as a line number that is
too big, is trapped too, with `ERL` 65535; `RESUME` then ends at the
prompt. Typing the number of a line that does not exist is "Undefined
line number". Only errors BASIC can raise have words; `ERROR n` for any
other number prints "Unprintable error". `RESUME` outside a handler
first turns the trap off, as GW-BASIC 3.23 does, so its "RESUME without
error" is never trapped and later errors are not either.

In dialect 5, as in GW-BASIC, division by zero and overflow are trapped
when `ON ERROR` is set; otherwise BASIC prints the message, uses the
largest number of the right sign and goes on. One `^` prints one message,
however often its multiplying overflows.

A formula can hold 10 strings that are not yet used, as in GW-BASIC, in
both dialects (the older BASICs: 3); one more is "String formula too
complex". `"A"+"B"+"C"` needs few, however long; parentheses and functions
need more (`"A"+("B"+("C"+"D"))` needs 4).

An error while `LOAD`, `MERGE`, `RUN "file"` or `CHAIN` reads a file
names no line when the first line is the bad one.

## Numbers to integers

`MKI$` and an `OPEN` record length round in
both dialects, as file I/O is the same in both. An address (`POKE`,
`PEEK`, `WAIT`, `BLOAD` and `BSAVE`) is -32768
to 65535, a negative one taken as 65536 plus it; outside that is
"Overflow".

## Language

Both dialects have the Altair BASIC 4.x Extended language:
`&` constants, `IF ... THEN ... ELSE` (a comma may
stand before `THEN`), and brackets around array
subscripts (`A[2]` is `A(2)`). `E` or `e` is an
exponent wherever a number is read, and so is `D` or `d`, as a double
(see Doubles; `VAL("2d2")` is 200), but only when a digit comes next, or
a sign and then a digit. Otherwise the number ends before the letter:
`PRINT 5E` prints 5 and the variable `E`, `5E+X` is 5 and then `E+X`,
`5ELSE` is 5 and then `ELSE`, `X=5E` is a Syntax error, `5E` in a reply
to `INPUT` is asked for again, and `VAL("5E")` is 5. A `%` or `!` after a number with no
exponent is stepped over and changes nothing but making a `!` number a
single, as GW-BASIC does: `12%` is 12, `12.5%` is the single 12.5, and
`40000%` is 40000, not an Overflow; a `#` there makes it
a double. After an exponent it ends the number: `1E2%` is 100 and then
a Syntax error in the program and in `DATA`, where `VAL` and `INPUT #`
read 100.

`WHILE c` ... `WEND` runs what is between while `c` is not 0 (a
string is "Type mismatch"). `WHILE` first looks ahead for its `WEND`,
counting the pairs inside and passing over strings, remarks and `DATA`;
none is "WHILE without WEND" in the `WHILE`'s line, even when `c` is
false. A `WEND` with no loop of its own open is "WEND without WHILE",
and nothing may follow `WEND` but `:`. `NEXT` and `RETURN` end the
loops opened after their `FOR` or `GOSUB`, and a `GOTO` back to a
running `WHILE` starts it again without using more stack.
`OPTION BASE 1` makes arrays start at 1: a subscript of 0 is "Subscript
out of range", and an array used without `DIM` has 10 elements. It
takes 0 or 1 only (`OPTION BASE1` works too); once an `OPTION BASE` has
run, another base is "Duplicate Definition", as is a new base while any
array exists. `RUN`, `CLEAR`, `NEW`, `LOAD` and editing the program set
it back to 0.

A number too big for its type (`1E39`) prints "Overflow" when its line goes
in, and the largest number of that type is kept and listed
(`1.7014117E+38`). Read from a file by `LOAD`, `MERGE`, `RUN` or `CHAIN`, it
is `Overflow in 10`, once for a line, and the reading goes on. `&O8` ("Syntax
error") and an `&H` or `&O` number past 16 bits are not kept in binary: they
stay and list as typed, and are read, or give their error, when the line runs. After an
exponent a `#` is not part of the number, so `1E6#` lists as
`1000000!#`, as in GW-BASIC.

In a program line a space ends a name or a number (GW-BASIC's name
reader takes its letters straight from the text): `NEXT T U` is `NEXT
T` and then a stray `U`, a Syntax error; `A=1 0` is a Syntax error;
`PRINT 1 0` prints 1 and then 0, as `PRINT 1;0` does; and `1 0 PRINT`
is line 1, with the text `0 PRINT`, a Syntax error when it runs.

Keywords and names are read differently in the two dialects:

- Dialect 5 reads as GW-BASIC 3.23 does: a keyword counts only when no
  letter, digit or `.` follows it (`FN`, `TAB(` and `SPC(` excepted, and
  the operators such as `+` and `=`); otherwise the whole run of
  letters, digits and `.` is one name. So `FORI=1TO9`, `GOTO100` and
  `NEXTI` hold the names `FORI`, `TO9`, `GOTO100` and `NEXTI` and are
  Syntax errors when they run, and `TOTAL`, `FORMAT` and `PRINT1` are
  names. `GO TO` and `GO SUB` become `GOTO` and `GOSUB`, and list so,
  as in GW-BASIC (`GO SUB1000` works; `GO TO100` is a Syntax error, as
  `TO100` is a name), and `GO` alone is a name. One of 41
  characters or more is a Syntax error when the line runs. A clause word that is no keyword (`AS` in `OPEN`,
  `FIELD` and `NAME`; `OUTPUT`, `APPEND` and `RANDOM` in `OPEN`) may run
  into what follows it, as in GW-BASIC: `OPEN "F" FOR OUTPUTAS2`,
  `FIELD #1,10 ASA$` and `NAME A$ ASB$` work. Where an expression may
  start, a name is a name: `NAME "A" AS ASX$` renames to `ASX$`. In a
  program line each name takes 2 bytes more than its letters (a 1-letter
  name 3), and the variables take 64 bytes for their table besides
  themselves. `LIST` spaces keywords as GW-BASIC does: a space goes
  between a keyword and a name, a number or another keyword beside it,
  so what it shows reads back the same: `?A` lists as `PRINT A`, `IF A
  THEN?B` as `IF A THEN PRINT B`, `IF X>1GOTO 30` as `IF X>1 GOTO 30`;
  `A$THEN`, `(A)THEN` and `"A"AND` stay as they are. A single space
  typed in such a place is not kept in memory, since `LIST` puts it
  back: a line typed with ordinary spacing lists exactly as typed, and
  takes less memory. Two or more spaces are all kept.

A space ends a number in data too, so `1 2` is never 12: a keyboard
`INPUT` reply of `1 2` for a number is "?Redo from start", `READ` of
`DATA 1 2` is a Syntax error in the `DATA` line, `VAL("1 2")` is 1 (VAL
stops where the number stops), and a reply of `5 6` to `RANDOMIZE`'s
prompt is "?Redo from start". `INPUT #` ends the number at the space and reads the
next item after it, as GW-BASIC 3.23 does (`1 2` is two items). A sign
is part of the number, so `- 5` is a minus alone, 0, and then a 5.
Spaces before a number and after it, before the comma or the end, are
allowed as before.

### Whole numbers past 16 bits

The logic operators, `&H` and `HEX$` stop with "Overflow" outside a
double's whole numbers, but `\` and `MOD` take any number.

`-(-32768)`, `ABS(-32768)` and `-32768\-1` are 32768 (GW-BASIC 3.23 stops
`0-(-32768)` with "Overflow"; here it is 32768 as well).

A single `FOR` variable whose `STEP` no longer changes it (past 2^24) is
"Overflow" in the `NEXT`'s line, as an integer's past 32767, instead of a
loop that never ends; `STEP 0` still loops.

`FRE` and `ERL` give singles, `LOC` and `LOF` whole numbers (`VAL` a double). An integer `FOR` variable counts in integers:
its limit and step are made integers at `FOR` (the manual's Converting Between Types),
and a step that would take it past 32767 or -32768 is "Overflow" in the
`NEXT`'s line, the variable keeping its value.

Arithmetic follows GW-BASIC 3.23 in both dialects. Each `+`, `-`, `*`
and `/` gives the single nearest the exact result, and a result exactly
halfway between two singles the even one, as IEEE 754 has it (so
`1/.1` is 10 and `INT(3/.1)` is 30), right to the ends of the range
(`1E38/.75` is 1.333333E+38 and `-4E-39/1` is -4E-39). A result too
close to zero for a single is 0, with no message or error. One over
half the smallest number is the smallest, that being the nearest
(`2.938736E-39*.99999994` is 2.938736E-39; `2.938736E-39/2` is 0), and
the same for doubles and `+` and `-`.

`SQR` gives the nearest number, as `+ - * /` do. The other functions work
with 8 bits more and round once at the end, to within about .5 to .8 of an
epsilon of the true value. A perfect square gives its root exactly
(`SQR(26569)` is 163), `LOG(1)` is 0 and `EXP(0)` is 1. `SIN`, `COS` and
`TAN` are right to about one epsilon of 1 for a single up to about 1000;
past that they lose about 8 bits each time `X` grows 256 times (`SIN(1E5)`
is 3.576004E-02, where the true value is .0357488), and a single from about
3.4E9 up, or a double from about 1.4D19 up, has nothing of the circle left, so
`SIN` is 0 and `COS` 1. `EXP` goes down to the smallest number
(`EXP(-88.5)` is 3.672302E-39; from about `EXP(-88.72)` to `EXP(-89.41)`
the result is the smallest, 2.938736E-39, as for any result).

`X^Y` with a whole `Y` from -63 to 63 is worked out by multiplying, so a
power that is a number exactly comes out exactly (`N^2` is `N*N`, `2^-127`
is 5.877472E-39, `10^10` is 1E+10; `10^28` prints as 9.999999E+27, that
being the single nearest it). Any other is 2^(Y*LOG2(X)), good to about an
epsilon (`1.0001^10000` is 2.718597). A negative `X` with a `Y` that is not
whole is "Illegal function call"; a whole `Y` too big to be odd is even
(`(-1)^1E10` is 1). As for any arithmetic, a result too close to zero is 0
(`2^-200`, `10^-39`, where GW-BASIC 3.23 says "Overflow") and one too
big is "Overflow" (`.7375644^-287`, about 8.7381E+37, fits).

A number read anywhere (a program line, `DATA`, `VAL`, `INPUT`, `INPUT
#`) comes out the nearest there is, halfway going to the even one:
`16777217!` is 16777216 and `16777219!` is 16777220. Only a double with an
exponent past 27 either way, or a number typed with more than 19 digits,
can now and then be one step off. With an exponent the letter decides,
however many digits there are: `E` is a single and `D` a double (GW-BASIC
3.23 makes a double of `1.2345678E5`). A number
may be any length; a digit past those kept still counts toward the size
before the point (`123456789012345678901234567890` is about 1.23D+29).
A number from half the smallest (2^-129, about 1.47E-39) up to
the smallest (2^-128, about 2.9E-39) is the smallest, that being the
nearest (`1.5E-39` and `2.9E-39` are 2.938736E-39), and one of half the
smallest or below is 0, as for a result. A number read for an integer
variable is a single first, so `INPUT A%` with 2.4999999999 is 2.5 and
then, in dialect 5, 3.

Dialect 5 works as
GW-BASIC 3.23 (and BASIC-80 5.0): `FOR` first looks ahead in the program
text, from the `FOR` to the end of the program, for its `NEXT`, counting
the `FOR`s and `NEXT`s on the way (each name of `NEXT A,B` counts) and
passing over strings, `REM`, `'` and `DATA`; a `NEXT` after `THEN` or
`ELSE` counts. With none it is "FOR Without NEXT" (error 26) in the
`FOR`'s line; when the `NEXT` found names another variable, it is "NEXT
without FOR" in the `NEXT`'s line; either way the variable is not
changed. A start past the limit skips the body and goes on after that
`NEXT`, the variable keeping its start value (`FOR I=5 TO 1` leaves `I`
5). Only that `NEXT` runs the loop: any other, even of the same
variable, is "NEXT without FOR", and a `NEXT` before the `FOR`, reached
by `GOTO`, does not count. A `FOR` run again replaces only its own open
loop, so a `FOR I` inside a `FOR I` loop is a loop of its own. `STEP 0`
loops for ever, even from past the limit. `NEXT A,` with no name after
the comma is "NEXT without FOR".

In both dialects `GOTO` or `GOSUB` with no line number after it,
or an `ON ... GOTO`/`GOSUB` whose chosen place has none (`ON 2 GOTO
10,`), is a Syntax error (line 0 is a line like any other), and so is
`IF c GOTO` followed by anything but a line number (`IF A GOTO PRINT
"YES"`; GW-BASIC 3.23 takes that `GOTO` as `THEN`, which nobody means).

`RANDOMIZE n` starts a new sequence (a string
is "Illegal function call"), from `n` as it is held, as GW-BASIC 3.23
takes it: an integer from its value, a single (or a double) from its
bytes, so `RANDOMIZE 5` and `B%=5:RANDOMIZE B%` seed alike, and
`RANDOMIZE 5!`, `RANDOMIZE 2.5*2` and `A=5:RANDOMIZE A` alike, but not as `RANDOMIZE 5`. `RANDOMIZE` alone prints `Random number
seed (-32768 to 32767)` (dialect 4: in upper case) and reads a number, rounded to a whole number
(half away from zero in both dialects): a reply that is not one number
or is out of range (`40000`) is "?Redo from start" (dialect 4: `?REDO
FROM START`) and is asked again, an empty one is 0, and Ctrl-C is a
Break that `CONT` asks again after. A number too big for a single
(`1E39`) is "Overflow", then "?Redo from start", and is asked again,
as a reply to `INPUT` is (see Printing). `RND` is seeded from the hardware once, at
start-up, and nothing sets it back: `RUN`, `CLEAR`, `NEW`, `LOAD` and
entering a program line leave the sequence where it is (GW-BASIC sets it
back to one start value there). So a program that never seeds differs
from one start-up to the next, and `RUN` twice gives two different runs.

`INSTR`'s
`I` of 0 is "Illegal function call" in both dialects, as in GW-BASIC:
strings count from 1. `VAL` reads `&H`, `&O` and `&` constants; it skips tabs
and line feeds before the number as it skips spaces, and like a space
they end it (`VAL("1"+CHR$(9)+"2")` is 1); a number ended by `CHR$(28)`,
`CHR$(29)` or `CHR$(31)` is 0, as GW-BASIC 3.23's. `ABS`, `INT`
and unary minus of a string are "Type mismatch" in both dialects
(GW-BASIC 3.23 passes the string through: `-"A"+"B"` is `"AB"` there).

`PEEK(I)`, `POKE I,J`, `WAIT I,J[,K]`, `BLOAD` and `BSAVE` (see File
I/O) reach the memory `DEF SEG` selects. `DEF SEG` selects XRAM, all
of its 64 KB (0 to 65535), and is how BASIC and every program start;
`DEF SEG=0` selects the 6502's memory, the RIA's registers too. Any
other number is "Illegal function call", and a string "Type mismatch".
`RUN`, `CLEAR`, `NEW`, `LOAD`, `CHAIN`, a program edit and a dialect
switch select XRAM again. XRAM is reached through the RIA's
portal 0, which BASIC points at each byte it reads or writes, so a
program that uses portal 0 itself finds `ADDR0` moved. The program, its
variables and its strings are not in the 6502's memory: they are in
BASIC's working memory (below), and the RAM that holds their pages for
the moment is BASIC's own, so a `POKE` into it can spoil the program.
`WAIT` waits until the byte at `I`, XORed with `K` (0 if not given),
has a bit of `J` set; `CTRL-C` breaks it.

`TIMER(X)` times a program: for
`X` of `.001`, `.01`, `.1` or `1` it is the milliseconds, hundredths,
tenths or seconds since the program was started by `RUN`, `RUN n` or
`RUN "file"` (`CLEAR`, `NEW`, `LOAD` and typed lines leave the clocks
alone; before the first `RUN` in a dialect they count from the 6502's
start). Any other `X` is "Illegal function call".

`DATE$` and `TIME$` only read the clock: `DATE$=s$`
and `TIME$=s$` are Syntax errors.

### Event trapping

`TIMER OFF` forgets an event not yet run; `TIMER STOP` remembers it.

Under half a millisecond, 0, negative or over 86400
is "Illegal function call"; a line that does not exist is "Undefined
line number", and then nothing changes. `GOSUB 0` gives no subroutine:
the event is remembered, and runs once a line is given.
Each event is due `n` after the one before, so the timer does not
drift. The count goes on while BASIC waits (`INPUT`, `INPUT$`, a device
with nothing to read or no room to write, `WAIT`, the `LIST` pager), and
the event's `GOSUB` comes at the next statement: an `INPUT` is not cut
off, as in GW-BASIC. After a long statement the event comes once, and
the next ones are back on time.

The event's `GOSUB` comes before the next statement, not only the next
line: `FOR I=1 TO 9999:NEXT` on one line is trapped inside the loop. It
waits while an `ON ERROR` handler runs (until its `RESUME`) and while
the timer is stopped. While the event's own subroutine runs, the timer
is stopped, and its `RETURN` starts it again (even after a `TIMER STOP`
in the subroutine), so an event that came meanwhile runs at once: a
subroutine that takes longer than `n` leaves no time for the rest of
the program, as in GW-BASIC. Events that come while one waits are one
event. In a line typed at the prompt no event runs and none is
remembered, but the count goes on; `CONT` goes on with the timer as it
was. `RUN`, `CLEAR`, `NEW`, `LOAD`, `MERGE`, `DELETE`, `CHAIN` and
entering a program line turn the timer off and forget its line.
`RETURN line` works from the event's subroutine too.

Nothing is checked while the timer is off. While it is on or stopped,
BASIC reads the clock before each statement, which takes about 25
microseconds a statement. `OFF` is a keyword, in dialect 4 even inside
a name, as every keyword is.

### Doubles

A double is a variable with `#` (`A#`) or a letter of `DEFDBL`,
a constant of more than 7 digits and no exponent, or with a `D` exponent or
a `#` after it (`12345678`, `1.5D3`, `2#`), and what `CDBL`, `CVD` and `VAL`
give (`VAL` makes a double of anything with no `!`, as GW-BASIC's does).
`INT`, `FIX`
and `ABS` keep a double, `CSNG` makes the nearest
single, and anything that wants a whole number (`CINT`, a subscript,
`AND`, `MOD`, `CHR$`, an integer variable, ...) takes the double's own
value (`CINT(2.4999999999#)` is 2). `MKD$` and `CVD` are 8 bytes of
Microsoft Binary Format, as GW-BASIC's. `PRINT USING` has 16 digits for a double and a `D`
in its E form. A `FOR` variable can't be a double ("Type mismatch", as in
GW-BASIC 3.23); a double limit or step is made a single.

## FRE and INPUT

`FRE` is never negative. A string's bytes are free the moment it is replaced, so
there is no garbage: `FRE(0)` counts them at once. Strings are kept in
256-byte pages, each string with 2 bytes more of its own, and a string
never crosses a page, so `FRE(0)` counts the free bytes in every page: a
long string may not fit in a page's few free bytes, and then takes a new
page. `FRE` of a string first merges the partly filled pages and gives
the pages that empty back for arrays and variables; `FRE(0)` does not. A
string is 254 characters at most.

`INPUT` and `LINE INPUT` work typed at the prompt as well as in a
program. Keyboard `INPUT` reads a reply as GW-BASIC does, in both
dialects: the whole reply is checked before anything is assigned, and a
reply with too few or too many items, a bad number, or text after a
quoted string is "?Redo from start" (dialect 4: `?REDO FROM START`) with
nothing assigned. An empty item (`1,` for two numbers) is 0 or `""`, and
so is an empty reply, which is one empty item: for `INPUT A,B`, Enter
and `1` are asked for again, `1,` is 1 and 0. A number
too big for a float in a reply, or one outside -32768 to 32767 for an
integer variable (40000 for `A%`, where GW-BASIC stops), is "Overflow"
(dialect 4: `OVERFLOW`) then "?Redo from start", or is trapped when `ON
ERROR` is set, again with nothing assigned. An `&H` or `&O` reply over
56 bits is "Overflow" and asked for again even with `ON ERROR` set, as
GW-BASIC 3.23 has it; a bad `&H` or `&O` constant (`&H1G`, `&O9`) is
"?Redo from start". A number in a reply is read as in `DATA`, with `D`
exponents too: `12%` is 12, `40000%` for `A%` is "Overflow", and `1E2%`
is asked for again. `LINE INPUT [;]["prompt"{;|,}] v$` has the same forms in
both dialects (BASIC-80 5.0, GW-BASIC), and prints no `? ` after
either.

## File I/O

Files work as in GW-BASIC 3.23, the same in both dialects. File numbers
are 1 to 15 and the `#` is optional. Names go to the OS unchanged, so devices such as `TTY:`
(raw keys, no echo) and `CON:` (the line editor) open like files, and
paths such as `MSC0:/dir/name` work.

```basic
OPEN name$ [FOR INPUT|OUTPUT|APPEND|RANDOM] AS [#]n [LEN=reclen]
                                        : no FOR is RANDOM; LEN only
                                          for RANDOM
CLOSE [[#]n [, [#]n ...]]               : no number closes every file
RESET                                   : closes every file
PRINT #n, list                          : as PRINT, with the file's own column
WRITE [#n,] list                        : commas, strings in quotes
INPUT #n, variables                     : items as GW-BASIC reads them
LINE INPUT [;]["prompt"{;|,}] v$        : a whole line from the keyboard
LINE INPUT #n, v$                       : a whole line from a file
INPUT$(n [, [#]f])                      : n characters, 1 to 254, as they
                                          come, from file f or the keyboard
EOF(n)  LOC(n)  LOF(n)
FIELD [#]n, width AS v$ [, width AS v$ ...]
LSET v$ = x$    RSET v$ = x$            : into v$'s own bytes, space filled
GET [#]n [, record]  PUT [#]n [, record]: no record: the one after the last
MKI$(n)  MKS$(n)  CVI(s$)  CVS(s$)      : numbers as 2 or 4 bytes
```

Files are written with LF line ends; LF, CR or CR LF end a line when
reading. Reading past the end is "Input past end". As in GW-BASIC,
`INPUT #` reads a blank line, or a line end straight after a comma, as
an empty item (0 or ""). `INPUT #` and `LINE INPUT #` read each item
whole before storing it: a string too long for the string space left
is "Out of string space", and the file goes on after that item.
`INPUT$(n,f)` reads n bytes as they are, line ends too, and running out
of them is "Input past end". `INPUT$(n)` reads n keys from the
keyboard, with no echo and no line editing, waiting for each:
`A$=INPUT$(1)` is "press any key". Ctrl-C while it waits is a Break,
and `CONT` asks again; the keys read before it are lost, as in
GW-BASIC. As in GW-BASIC, INPUT$ is the `INPUT` keyword and a `$`.
`EOF` on a device is
true when nothing is waiting, and `EOF(0)` is 0. On a file opened for
input, output or append, `LOC` is the position in the file: how many
bytes come before the next one read or written, as the OS's tell gives
it (append starts at the file's length). A byte BASIC has looked at but
not yet taken, as `EOF` does, is not counted. `LEN=` is for random files
only, and on any other
`OPEN` it is "Syntax error". `LOC` is the whole number, an integer when
it fits (GW-BASIC's wraps past 32767 to negative numbers).
`LOF` is the length in bytes, a whole number of any size in the smallest
type that holds it: an integer, a single under 2^24, else a double (always
a double in GW-BASIC).
On a device `LOC` is 1 when a byte is waiting and `LOF` is 0. A read
from a device waits for data, and Ctrl-C there is a Break.
A write the OS takes nothing of, to a file or a device, is tried
again, and Ctrl-C there is a Break; a full disk is "Disk full".
`END`, `NEW`, `RUN`, `CLEAR`, `LOAD`, entering a program line and a
dialect switch close every file; `STOP` and errors leave them open. A
close the OS fails is reported as `CLOSE` reports it, after the rest
are closed. OS
errors are reported with GW-BASIC's numbers (53 File not found, 75
Path/File Access Error, 76 Path not found and so on), and `ON ERROR`
traps them. `OPEN` checks, in GW-BASIC 3.23's order: file number 0
("Bad file number"), a record length below 1 ("Illegal function call"),
a file number above 15 ("Bad file number"), a record length above 255
("Illegal function call"), then the file open already. BASIC never
checks a name itself: every name, an empty one too, goes to the OS
(which answers 53 "File not found" for an empty one). What the OS
refuses is reported as the OS
reports it, through one table of OS errors used by every command with
no exceptions: not found is 53 "File not found", no such device 68
"Device Unavailable", access denied 75 "Path/File Access Error",
already exists 58 "File already exists", busy 55 "File already open",
a bad name 64 "Bad file name", no space 61 "Disk full", too many open
67 "Too many files", out of memory 7, a bad file handle 52, and any
other 57 "Device I/O Error".

Random files work as in GW-BASIC. Each one open has a record buffer for
its record length (default 128, 1 to 255): a 256-byte page of the
working memory, taken when it opens and given back when it closes, so
`FRE(0)` drops by 256 while it is open. `FIELD` points string variables into the buffer, `LSET` and
`RSET` fill them in place, and `GET` and `PUT` move a record between the
buffer and the file. Records are numbered from 1 to 4,294,967,295, as GW-BASIC 3.23 takes
them. Where the file can reach is the OS's to say: a `PUT` that starts
past 2 GB is refused by the OS's seek, through the one table (a record that would start at 4 GB or more, which no seek can be
given, is "Bad record number"); a
record number's fraction is dropped, as GW-BASIC does (`GET 1,.9` is
"Bad record number"). `GET` or `PUT` with a file number that is not an
open random file is "Bad file mode" (0 is "Bad file number"). A `GET`
past the end of the file reads zeros where there is nothing; `PUT` past
the end fills the gap with zeros. `EOF` is true when the last `GET`
read a record that is not wholly inside the file, a part of a record at
the end too; a `PUT` leaves it as it was. `LOC` is the record last read or written (0
before any), a whole number (GW-BASIC's wraps: record 40000 gives -25536); it moves
even when the `GET` or `PUT` then fails, as in GW-BASIC. A `LET` or `INPUT` into a fielded
variable moves it out of the buffer, and closing the file empties the
variables fielded into it. `MKI$` and `CVI` use two bytes, low byte
first; `MKS$` and `CVS` use the 4-byte Microsoft Binary Format that
GW-BASIC files hold. `MKS$` (and `MKD$`) of any 0, also one that
arithmetic gives, is all zero bytes. `MKI$` rounds, as GW-BASIC's `CINT` does
("Overflow" outside -32768 to 32767). `PRINT #` and `WRITE #` on a
random file write into its record buffer, and `INPUT #` and `LINE INPUT
#` read from it, at one position that `OPEN`, `GET` and `PUT` set to the
buffer's start; going past the record is "FIELD overflow". `WRITE #`
there adds spaces so its line end is the record's last byte, as
GW-BASIC's does (when only the line end's byte is left, GW-BASIC's
spaces run on and it is "FIELD overflow").

On a device, `GET` waits for a record's worth of bytes and ignores the
record number, so this reads one key as typed, with no echo, and Ctrl-C
breaks the wait:

```basic
OPEN "TTY:" FOR RANDOM AS 1 LEN=1 : FIELD 1, 1 AS K$ : GET 1 : PRINT ASC(K$)
```

`EOF(1)` on it is true while no key is waiting.

Directories work as in GW-BASIC, in both dialects:

```basic
FILES [spec$]           : list the entries that match
KILL spec$              : remove files (never a directory)
NAME old$ AS new$       : rename or move on the same drive
CHDIR path$             : change directory; a drive name changes drive
MKDIR path$   RMDIR path$
```

A spec is a directory part, up to the last `/`, `\` or `:`, then a
pattern: `*` matches any run of characters and `?` any one, ignoring
case. A `.` is a character like any other, as in a Linux shell: `*`
matches every name, `*.*` the names with a dot and `*.` the names that
end in one. A spec with no pattern (`FILES ""`, `FILES "data/"`)
lists every entry, as `FILES` alone does. `KILL` with a pattern removes
every file that matches.
`FILES` prints as the monitor's `DIR` does: the directory's absolute
path, then one entry to a line, `<DIR>` or the size (in bytes up to
999999, else in K, M or G to a tenth) before the name. A name too long
for the terminal's width ends in `...`. The listing pages at `--More--`
as `LIST` does. Hidden and system entries (on the emulator's own drive,
names that start with `.`) are left out. No match is "File not
found". The OS has one call that removes files and directories, so
`KILL` of a directory is "File not found" and `RMDIR` of a file "Path
not found" before it is called, as in GW-BASIC 3.23. Otherwise `KILL`,
`NAME`, `CHDIR`, `MKDIR` and `RMDIR` report what the OS reports, through
the same table of OS errors as every other command, with no
exceptions: a directory that isn't there is "File not found", as the OS
says not found for both.

`RUN "prog.bas"` loads the file and runs it, so one program can start
another. `LOAD` and `RUN "file"` close every open file; with `,R`
(`LOAD "prog.bas",R` or `RUN "prog.bas",R`) the program runs and the
files stay open, so it can go on reading or writing them. `SAVE
"prog.bas",A` is accepted and writes the same text; in dialect 5 it then
goes back to the prompt, as `LIST` does, so in a program nothing after
it runs (GW-BASIC 3.23 saves `,A` with `LIST`), while a plain `SAVE`
goes on. Anything else after
the name, `,P` included, is a Syntax error, and `SAVE` then makes no
file. A file whose first line names another dialect can't be loaded
with `,R`, nor merged: switching dialect starts a whole new BASIC, which
can't keep files open, so `LOAD "prog.bas",R` and `RUN "prog.bas",R` give
Bad file mode and leave the files open.

`MERGE "sub.bas"` reads a file's lines in as if they were typed: a
line replaces the line with its number, others are added; in a program,
the program ends first. A first line naming this dialect is skipped; one naming another
dialect is "Bad file mode"; any other line without a number is "Direct
statement in file".

`BSAVE` and `BLOAD` copy memory to a file and back, in both dialects
and every build:

```basic
BSAVE file$, address, length : length bytes from address to a new file
BLOAD file$, address, length : length bytes of the file to address on
```

The file is a plain copy of the bytes, with no header, so any program
can make or read one. The memory is the one `DEF SEG` selects (see
`PEEK`): XRAM, or the 6502's with `DEF SEG=0`; each byte is read and
written as `PEEK` and `POKE` reach it, so a program may save and load
anywhere, the RIA's registers and BASIC's own memory too (and spoil
them). Both numbers are needed: leaving one out is the error a missing
argument gives anywhere (`BSAVE "f",100` is a Syntax error). Each is
taken as an address is, 0 to 65535 or a negative one counted back from
65536; the bytes must end by 65535 (`BSAVE "f",65535,1` is the last
byte, `BSAVE "f",65535,2` is "Illegal function call"), which is checked
before the file is opened. A length of 0 makes an empty file, or reads
nothing from one that must still exist. `BLOAD` reads only `length`
bytes, from the file's start; a file that ends sooner has what it holds
read and then gives "Input past end". Errors from the OS come through
the same table as every other command's, and a file is never left
open.

`CHAIN` runs another program and passes it variables, as in GW-BASIC
3.23, in both dialects:

```basic
CHAIN [MERGE] file$ [,[line] [,ALL] [,DELETE range]]
COMMON name [, name ...]     : a variable, or an array as name() or name(n)
```

`CHAIN` reads the file as `LOAD` does (with `MERGE`, as `MERGE` does,
into the program there, after `DELETE` has removed its range, as the
`DELETE` statement does), then runs it from `line`, an expression (none,
or 0: the first line); the files stay open. The variables passed are
those that the `COMMON` statements in the program name (CHAIN looks for
them all, wherever they are, before it changes anything), or with `ALL`
every one; the others are gone. A `COMMON` name with no variable yet
passes 0 or "", an array that does not exist is passed over, and `(n)`
after an array's name must be a number. `COMMON` does nothing when it
runs, and its errors are reported by `CHAIN`, in the `COMMON`'s line.
`ALL` right after the name is the line, a variable, as in GW-BASIC
(`CHAIN "next",ALL` starts at line `ALL`); `CHAIN "next",,ALL` passes
everything. Without `MERGE` the `DEFINT` letters go back to
single, as after `NEW`; with `MERGE` they stay. `OPTION BASE` stays in
both, as in GW-BASIC 3.23. `ON ERROR` is off afterwards, `READ` starts
from the first `DATA`, `FOR` and `GOSUB` are gone and `CONT` can't
continue. A `DEF FN` survives only where its text does: with `MERGE`,
one in the lines before the first line the merge or `DELETE` changes;
any other is "Undefined user function" until its `DEF` runs again
(GW-BASIC 3.23 runs whatever text is there by then). A `line` that is
not in the new program is "Illegal function call", as in GW-BASIC 3.23,
once the program is in. A file whose first line names another dialect
is "Bad file mode". An error once the file is being read (that one, or
a bad line in the file, or memory running out) loses the variables
passed and, without `MERGE`, the program too, as `LOAD` does.

## Program commands

`AUTO`, `RENUM`, `DELETE`, `CONT` and `MERGE` are statements, as in
GW-BASIC 3.23: they can follow other statements on a typed line, and a
program can use them. In a program, `AUTO`, `RENUM`, `DELETE` and
`MERGE` end it, and `CONT` can't continue after them; `CONT` goes on
where the last `STOP`, `END`, `CTRL-C` or error left off ("Can't
continue" when nothing stopped since `RUN`). Their names are keywords, so
`RENUMBER=5` is `RENUM` and `BER=5`.

 - `AUTO [line][,[increment]]` numbers the lines as they are typed, from
   10 by 10 unless given (`AUTO ,20` starts at 10); `AUTO 100,` keeps
   the last increment, 10 before any `AUTO`. The number can be edited; AUTO goes on from the line entered.
   `CTRL-C` ends it, and AUTO stops by itself past 65529.
 - `RENUM [new][,[old][,increment]]` renumbers the lines from `old` (the
   first line if not given) as `new` (10), `new`+`increment` (10), and so
   on. The line numbers after `GOTO`, `GOSUB`, `THEN`, `ELSE`,
   `RESTORE`, `RESUME`, `RUN`, `LIST`, `RETURN`, `AUTO`, `RENUM` and
   `DELETE` and in `ON ... GOTO`/`GOSUB` lists change with them, and so
   does every number 0 to 65529 after `ERL` up to the next name, keyword
   or `:`, through operators, brackets, commas and strings, as GW-BASIC
   3.23 does (`ERL=100`, `ERL+10`, both numbers of `ERL=100+1`, but not
   `100=ERL`, and not `ERL+1.5`, a number with a fraction). Line 0 is a
   line like any other (`GOTO 0`), but the 0 of `ON ERROR GOTO 0` (or `GO
   TO 0`), trapping off, and of `RESUME 0`, the failed statement again,
   is left alone. A number that names no line is left as it is, with
   `Undefined line n in m`. Renumbering that would change the order of the lines or
   go past 65529 is an Illegal function call, before anything changes.
   `LIST` and `SAVE` write them in
   plain decimal, so `GOTO 0010` lists as `GOTO 10`; a number with a
   fraction (`GOTO 10.5`) or past 65529 (`GOTO 70000`) is no line
   number: it stays as it was typed, and is a Syntax error when the
   statement runs. A line that would list
   longer than 254 characters once its line numbers gain digits is "Line
   buffer overflow", before anything changes (see Line length).
 - `DELETE n`, `DELETE n-m`, `DELETE -n` and `DELETE n-` remove lines. As
   in `LIST`, the lines named need not exist (GW-BASIC 3.23 wants the last
   one); no line in the range is Illegal function call. `DELETE`
   alone is Illegal function call, as the GW-BASIC manual says; `DELETE
   -` removes every line.
 - `.` is the current line in `LIST`, `DELETE`, `AUTO` and `RENUM`: the
   last line typed or listed, or where an error stopped the program.
 - `CONT` goes on after `STOP`, `END` or `CTRL-C`. An error in a direct
   statement during the break does not stop it, and `FOR` and `GOSUB`
   survive any error. After an error in a program line, `CONT` runs the
   failed statement again (GW-BASIC).
 - `LIST` goes back to the prompt when it is done, as GW-BASIC and the
   6502 releases do: the rest of its line does not run, and from a
   program the program ends and `CONT` can't continue. In both dialects
   `LIST [range],file$` writes the listing to a file, as `SAVE` writes
   it (`LIST ,"all.txt"`); a comma with nothing after it is "Missing
   operand".

`RENUM` keeps the variables, and open files, `FOR` and `GOSUB`, the `READ` place
and `ON ERROR`, as GW-BASIC's does. After a typed `RENUM`, `CONT` goes
on (GW-BASIC), though the line number it keeps for messages is the old
one.

## Line length

No program line ever lists longer than 254 characters, as the line
editor and `LOAD` read no longer line, so whatever `SAVE` writes can be
read back. A line typed or loaded whose listing would be longer (`?`
lists as `PRINT`) is refused with "Line buffer overflow", and so is one
too long to crunch (more than 250 bytes). A line typed at the prompt
that is refused this way comes back in the line editor at the next
prompt, with its number, to be shortened and entered; `CTRL-C` drops
it. In `MERGE` the error ends the reading, with the lines before it in.
`LOAD` is all or nothing: any error part-way through it (a line too
long, a bad line number, a direct statement, out of memory, a bad read)
leaves no program at all, never half of one.

A control character (bytes 0 to 31 and 127) can't be typed, so in a
program file it is corrupt: a line holding one, in a string or a remark
too, is a Syntax error. `LOAD`, `RUN "file"` and the file named when
BASIC starts then leave no program; `MERGE` stops there, with the lines
before it in. The one exception is a tab, which becomes a space wherever
it is, inside strings too. A carriage return or a line feed ends a line.
A `CTRL-Z` (byte 26), as GW-BASIC's `SAVE ,A` writes at the end, is the
end of the file: reading stops there and anything after it is ignored.
`SAVE` never writes one.

## Editor and runtime conveniences

 - When a program ends (at its last line, `END`, `STOP`, `CTRL-C`, an
   error, or a statement that ends it, such as `LIST`, `DELETE` or
   `LOAD`), the keys
   typed while it ran and not read by it are dropped, so they never turn
   into lines at the prompt. Lines typed at the prompt drop nothing, so a
   program pasted in goes in whole, and so do lines typed while a typed
   line (not a program) runs. But a `RUN` inside the paste (or in text
   piped in) is a program that ends: the lines after it are dropped.
 - `CTRL-C` interrupts a running program or `LIST`. A program it stops
   drops its keys as above, those typed after the `CTRL-C` too. At the
   prompt, `CTRL-C` gives a fresh line and keeps what is typed after it.
 - A line number larger than 65529 is a Syntax error, after `GOTO`, `GOSUB`, `THEN` and
   the others that take one (see `RENUM`) too, when it runs (GW-BASIC
   3.23 reads `GOTO 70000` as `GOTO 7000`, a mistake).
 - `GO TO` and `GO SUB` may be written with any number of spaces between
   the words (GW-BASIC 3.23 takes only one in `GO SUB`). Dialect 5 keeps
   them as `GOTO` and `GOSUB`, as GW-BASIC does.
 - `CTRL-ALT-DEL` (or `BREAK`) drops to the RP6502 monitor — useful for listing/changing directories or managing files. Typing `RESET` at the monitor prompt ends BASIC, with no message, and leaves you at the monitor: BASIC's working memory, `SAVE:basic.tmp`, is on `SAVE:`, which the OS mounts only when a program is launched, not on a reset. The program and its variables are gone; launch BASIC again to go on.
 - BASIC keeps a working file, `SAVE:basic.tmp`, open while it runs, 64 KB, hidden and system so that `FILES` and `KILL` pass it by. `FRE(0)` is 64764 at the start, whatever the size of the dialect. Without the file BASIC can't run: when it can't be made, or reading or writing it fails, BASIC prints why and exits.
