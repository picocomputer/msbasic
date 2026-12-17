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

- `NEW DIALECT <label>`, typed at the prompt, clears the program and
  switches. Naming the running dialect is a plain `NEW`.
- `SAVE` writes `REM Picocomputer 6502 BASIC dialect <label>` as the
  first line of the file, with no line number. `LOAD`, `RUN "file"` and a
  file named on the command line switch to that dialect when it is not the
  running one, then go on reading the file. A file without the line loads
  in the running dialect.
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
largest number of the right sign and goes on. In a program the message
names the line (`Division by zero in 20`), and it always starts on a
new line; GW-BASIC does neither. In dialect 4 they are ordinary errors,
except in a reply to `INPUT` (see Printing). One `^` prints one message,
however often its multiplying overflows.

An error while `LOAD`, `MERGE`, `RUN "file"` or `CHAIN` reads a file names
the last line that went in (`Syntax error after 100`), or none when the
first line is the bad one. GW-BASIC names no line.

A formula can hold 10 strings that are not yet used, as in GW-BASIC, in
both dialects (the older BASICs: 3); one more is "String formula too
complex". `"A"+"B"+"C"` needs few, however long; parentheses and functions
need more (`"A"+("B"+("C"+"D"))` needs 4).

## Numbers to integers

Where BASIC needs an integer (an integer variable, `CINT`, a subscript,
`ON`, an integer `FOR` variable's limit and step, `CHR$`, `MID$` and the like,
file numbers, `POKE`, `PEEK` and `WAIT`), dialect 4 drops the fraction downwards, as
`INT` does (Altair BASIC: `CINT(X)=INT(X)`), and dialect 5 rounds half
away from zero, as GW-BASIC does (`A%=2.5` is 3). Outside -32768 to
32767 is "Overflow" in both dialects, everywhere. `MKI$` and an `OPEN` record length round in
both dialects, as file I/O is the same in both. The operators `AND` `OR`
`NOT` `XOR` `EQV` `IMP` `\` and `MOD` make their numbers whole in the same
way, but take them past 32767 (see Whole numbers past 16 bits). An address (`POKE`,
`PEEK`, `WAIT`, `BLOAD` and `BSAVE`) is -32768
to 65535, a negative one taken as 65536 plus it; outside that is
"Overflow".

## Language

Both dialects have the Altair BASIC 4.x Extended language: the `!` and
`%` suffixes, `DEFINT`/`DEFSNG`/`DEFSTR` with letter ranges (`RUN`,
`CLEAR`, `NEW` and editing the program set them back), `&H`, `&O` and
`&` constants (16 bits: `&HFFFF` is -1; more digits make a bigger number,
see Whole numbers past 16 bits), the operators `\` `MOD` `XOR`
`EQV` `IMP` with the Altair precedence, `IF ... THEN ... ELSE` (each
`ELSE` belongs to the nearest `THEN` before it that has none; a comma may
stand before `THEN`), integer `FOR` variables, brackets around array
subscripts (`A[2]` is `A(2)`), `SWAP`, `ERASE`, `TRON`
and `TROFF`, `DEF FN` with any number of parameters (none, too) of any
type, and `RESTORE <line>`. `CLEAR` takes no arguments: the sizes
GW-BASIC's `CLEAR [n][,[m][,k]]` and the older BASICs' `CLEAR n` set
(string space, memory top, stack) do not exist here, so any argument is
a Syntax error, and a program that gives one must be changed (`CLEAR
3000` to `CLEAR`). `E` or `e` is an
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

Both dialects have `WHILE`/`WEND` and `OPTION BASE`, as GW-BASIC 3.23
has them. `WHILE c` ... `WEND` runs what is between while `c` is not 0 (a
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

Numbers in a program line are kept in binary from the moment the line
goes in (typed or loaded), in GW-BASIC's forms: integers 0 to 32767,
`&H` and `&O` constants (16 bits), singles and doubles,
so a program runs without reading its digits again. `LIST` and `SAVE`
show them in GW-BASIC's tidy form, in the base they were typed in:
`&h0ff` lists as `&HFF`, `&17` as `&O17`, `1.50` as `1.5`, `007` as `7`,
`12%` as `12`. A single or a double lists with the fewest digits that read
back as exactly the same number, at most 9 for a single and 18 for a double,
so `SAVE` then `LOAD` never changes one. That can be more digits than `PRINT`
shows: `3.1415927!` lists as `3.1415927!` and prints as 3.141593. Where that
is more than 7 digits (16 for a double), and the number kept is itself no
longer than 9 (18), the listing shows that number: `123456789!` lists as
`123456792!`, which is what a single holds. A number is listed in plain
decimal up to 7 places (16 for a double), or when that takes no more places
than it has digits, or when it is a whole number up to 2^24 (2^56); otherwise
with an exponent, `E` for a single and `D` for a double: `9E9` lists as
`9E+09`.

A single gets a `!` when it is listed with no point and no exponent, or with
more than 7 digits and no exponent: `1E2` lists as `100!`, `32768` as
`32768!`, `1.0` as `1!`. A double gets a `#` unless it shows a `D` (`1.5#`,
`12345678#`, `1D+17`). A single also keeps its `!`, and an integer its `%`,
when the number and what follows would read as one number: another number
(`5%2`), or a name that would be its exponent (`1.5!E3`, `5%E3`, `5%E+3`).
Otherwise the mark goes: `5%EX` lists as `5EX`. A number that lists with an
exponent takes no mark, so a space goes between it and another number:
`100000000000!5` lists as `1E+11 5`; so too after `&H` and `&O`.
Since numbers can list longer than they were typed, a line whose listing
would pass 254 characters is refused (see Line length).

A number too big for its type (`1E39`) prints "Overflow" when its line goes
in, and the largest number of that type is kept and listed
(`1.7014117E+38`). Read from a file by `LOAD`, `MERGE`, `RUN` or `CHAIN`, it
is `Overflow in 10`, once for a line, and the reading goes on. `&O8` ("Syntax
error") and an `&H` or `&O` number past 16 bits are not kept in binary: they
stay and list as typed, and are read, or give their error, when the line runs. After an
exponent a `#` is not part of the number, so `1E6#` lists as
`1000000!#`, as in GW-BASIC. `DATA`'s items, strings and remarks are
kept as typed; dialect 5 keeps the case of `DATA`'s items too, as
GW-BASIC does (`DATA abc` reads `abc`).

In a program line a space ends a name or a number (GW-BASIC's name
reader takes its letters straight from the text): `NEXT T U` is `NEXT
T` and then a stray `U`, a Syntax error; `A=1 0` is a Syntax error;
`PRINT 1 0` prints 1 and then 0, as `PRINT 1;0` does; and `1 0 PRINT`
is line 1, with the text `0 PRINT`, a Syntax error when it runs.

Keywords and names are read differently in the two dialects:

- Dialect 4 reads as the Altair releases do: a keyword is found wherever
  it starts, so keywords need no spaces around them (`FORI=1TO9`), and a
  name is known by its first two characters (`COUNT` and `COUNTER` are
  one variable; a name may not hold a keyword: `TOTAL=5` is a Syntax
  error, `TO` being inside it).
- Dialect 5 reads as GW-BASIC 3.23 does: a keyword counts only when no
  letter, digit or `.` follows it (`FN`, `TAB(` and `SPC(` excepted, and
  the operators such as `+` and `=`); otherwise the whole run of
  letters, digits and `.` is one name. So `FORI=1TO9`, `GOTO100` and
  `NEXTI` hold the names `FORI`, `TO9`, `GOTO100` and `NEXTI` and are
  Syntax errors when they run, and `TOTAL`, `FORMAT` and `PRINT1` are
  names. `GO TO` and `GO SUB` become `GOTO` and `GOSUB`, and list so,
  as in GW-BASIC (`GO SUB1000` works; `GO TO100` is a Syntax error, as
  `TO100` is a name), and `GO` alone is a name. A name is a letter, then letters,
  digits and `.`, and all of it counts up to 40 characters: `COUNT` and
  `COUNTER` are two variables, `B`, `B.`, `B.1` and `B1` four. One of 41
  characters or more is a Syntax error when the line runs. The suffix
  (`$`, `%`, `!`, `#`) is not part of the name: `TOTAL` and `TOTAL$` are
  two variables. A clause word that is no keyword (`AS` in `OPEN`,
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
  takes less memory. Two or more spaces are all kept. Old listings
  typed without spaces run in dialect 4.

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

Two integers in `\`, `MOD`, `AND`, `OR`, `XOR`, `EQV` or `IMP` are worked
out as integers. When either number does not fit in one, GW-BASIC stops with
"Overflow"; here the answer is worked out exactly, in both dialects, and is
an integer when it fits and a double when it does not: `TIMER MOD 60`,
`FRE(0)\1024`, and `4000000000\7` is 571428571. The logic operators work on
the whole number, two's complement: `40000 AND 255` is 64, `40000 OR 1` is
40001, `NOT X` is always `-X-1`, and `-1 AND 65535` is 65535.

`&H` with up to four digits is an integer, so `&HFFFF` is -1. With more digits
it is a number that is never negative, a single up to 24 bits and a double to
56: `&H10000` is 65536, `&H0FFFF` is 65535, and `&HFFFFFFFF` is 4294967295.
`&O` is the same, an integer up to `&O177777`. GW-BASIC stops with "Overflow".
A program line keeps these as typed. `HEX$` and `OCT$` of an integer show its
16 bits (`HEX$(-1)` is FFFF), and of any other whole number, all of its bits
(`HEX$(70000)` is 11170). A negative one under -32768 is shown in 32 bits when
it fits, else in 64 (`HEX$(-40000)` is FFFF63C0); GW-BASIC takes -32768 to
65535.

With the sign, the whole numbers are two's complement of 16, 25 and 57 bits:
an integer's -32768 to 32767, a single's -16777216 to 16777215, a double's
-72057594037927936 to 72057594037927935. The logic operators, `&H` and `HEX$`
stop with "Overflow" outside a double's, but `\` and
`MOD` take any number.

`+`, `-` and `*` of two whole numbers below 2^25 (integers, or singles
that hold them exactly) whose answer is from 2^24 to 2^56 give that exact
answer as a double, so `32767*32767` is 1073676289 and `HI*65536+LO` keeps
every bit; any other answer is the nearest single, as before (GW-BASIC
gives the single: 1.073676E+09). A whole-number answer of `\`, `MOD` and
the logic operators, and `LOC`, `LOF` and `TIMER`, is in the smallest type
that holds it exactly: an integer, a single under 2^24, else a double.

A single variable takes a whole number only when it holds it exactly: a
whole number from 2^24 to 2^56 that it can't (`A=123456789`, `READ` of
123456789, a single `DEF FN`'s parameter or answer, a `FOR` start) is
"Overflow", and `INPUT` asks again (GW-BASIC rounds it). Fractions, numbers
typed with `!` or an `E`, and `CSNG` round as before.
`PRINT`, `STR$`, `WRITE` and `PRINT USING` show a whole number in its
type's exact range with all its digits (a single's to 16777216, a
double's to 72057594037927936): `16777215!` prints as 16777215, not
1.677722E+07; any other number prints as GW-BASIC prints it.

A single `FOR` variable whose `STEP` no longer changes it (past 2^24) is
"Overflow" in the `NEXT`'s line, as an integer's past 32767, instead of a
loop that never ends; `STEP 0` still loops.

`\` and `MOD` by zero are like `/`: an error
in dialect 4; in dialect 5, "Division by zero" and the largest number,
as GW-BASIC's.

Integers stay integers in a formula, as in GW-BASIC 3.23, in both
dialects, which makes them much faster than singles. An integer is a
constant 0 to 32767, an `&H` or `&O` constant, a `%` variable, or what
gives one: the relations, `AND` `OR` `XOR` `EQV` `IMP` `NOT` `\` and
`MOD`, `CINT`, `SGN`, `ASC`, `LEN`, `INSTR`, `PEEK`, `POS`, `CVI`,
`EOF`, `LOC`, `ERR`, `INT`, `FIX` and `ABS` of an integer, and a `DEF
FN` whose name has a `%`. `+`, `-`, `*` and unary minus of integers give
an integer; when the result is outside -32768 to 32767 it is worked out
as singles instead, so `32767+1` is 32768 and `300*300` is 90000, and
`-(-32768)`, `ABS(-32768)` and `-32768\-1` are 32768 (GW-BASIC 3.23
stops `0-(-32768)` with "Overflow"; here it is 32768 as well). `/` and
`^` always work on floats (`7/2` is 3.5). An integer with a single is
worked out as singles, and with a double as doubles, the integer being
exactly the same number; so `A#=32767*32767` is
1073676288, the single nearest the product, and `A#=7%/3` is a single's
2.333333253860474. `FRE` and `ERL` give singles, `LOC` and `LOF` whole numbers (`VAL` a double). An integer `FOR` variable counts in integers:
its limit and step are made integers at `FOR` (see Numbers to integers),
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

A single is worked out as a single and a double as a double, so singles
are the fast ones, four to five times as fast in the functions, and
doubles the accurate ones. A single's mantissa is 24 bits and a double's
56, so epsilon, the step from 1 to the next number, is 2^-23 and 2^-55.
The format is Microsoft's, not IEEE 754's: a double has 3 bits more than
IEEE's and a shorter range, the same as a single's, and there are no
infinities, NaNs or denormals.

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
can now and then be one step off. With no exponent, `!` makes a single and `#` a double; with
neither, up to 7 digits is a single and 8 or more a double. With an
exponent the letter decides, however many digits there are: `E` is a single
and `D` a double (GW-BASIC 3.23 makes a double of `1.2345678E5`). A number
may be any length; a digit past those kept still counts toward the size
before the point (`123456789012345678901234567890` is about 1.23D+29).
A number from half the smallest (2^-129, about 1.47E-39) up to
the smallest (2^-128, about 2.9E-39) is the smallest, that being the
nearest (`1.5E-39` and `2.9E-39` are 2.938736E-39), and one of half the
smallest or below is 0, as for a result. A number read for an integer
variable is a single first, so `INPUT A%` with 2.4999999999 is 2.5 and
then, in dialect 5, 3.

`FOR` and `NEXT` follow the dialect. Dialect 4 works as the Microsoft
releases before 5.0 did: the variable takes its start value, the body
runs at least once (the limit is tested at `NEXT`), and a `NEXT` closes
the loop of its variable wherever it stands. Dialect 5 works as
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

Both dialects have `RETURN line` of GW-BASIC 3.23: it ends the
`GOSUB` as `RETURN` does, then goes to the line (in the `RETURN`'s
line, "Undefined line number" if there is none, and the `GOSUB` stays
ended). In both dialects `GOTO` or `GOSUB` with no line number after it,
or an `ON ... GOTO`/`GOSUB` whose chosen place has none (`ON 2 GOTO
10,`), is a Syntax error (line 0 is a line like any other), and so is
`IF c GOTO` followed by anything but a line number (`IF A GOTO PRINT
"YES"`; GW-BASIC 3.23 takes that `GOTO` as `THEN`, which nobody means).

`RND` and `RANDOMIZE` are GW-BASIC 3.23's, in both dialects, and give
its numbers bit for bit: `RND(n)` for `n` above 0, and `RND` alone, is the
next number; `RND(0)` is the last one again; `RND(-n)` starts the
sequence that `n` picks. `RANDOMIZE n` starts a new sequence (a string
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
`RND(-n)` and `RANDOMIZE n` set the whole seed from `n` alone, so each
starts the same sequence every time, whatever came before:
`RANDOMIZE n` gives GW-BASIC 3.23's numbers for `n` as they come after
a `RUN` there (GW-BASIC keeps part of the seed as `RND` has moved it,
so there two `RANDOMIZE 5` in a row differ; here they do not).

The functions `FIX`, `CSNG`, `INSTR([I,]X$,Y$)`, `STRING$(I,J)` and
`STRING$(I,X$)`, `SPACE$`, `HEX$` and `OCT$` are as the Altair manual
describes them, and `RND` alone is `RND(1)` in both dialects. `INSTR`'s
`I` of 0 is "Illegal function call" in both dialects, as in GW-BASIC:
strings count from 1. `HEX$` and `OCT$` take
any whole number (see Whole numbers past 16 bits). `VAL` reads `&H`, `&O` and `&` constants; it skips tabs
and line feeds before the number as it skips spaces, and like a space
they end it (`VAL("1"+CHR$(9)+"2")` is 1); a number ended by `CHR$(28)`,
`CHR$(29)` or `CHR$(31)` is 0, as GW-BASIC 3.23's. `ABS`, `INT`
and unary minus of a string are "Type mismatch" in both dialects
(GW-BASIC 3.23 passes the string through: `-"A"+"B"` is `"AB"` there).
The statement
`MID$(A$,I[,J])=B$` puts `B$` over `A$` from character `I`, `A$` keeping
its length; a string that still lives in the program text (`A$="HELLO"`)
is copied first, so the program is never changed.

`PEEK(I)`, `POKE I,J`, `WAIT I,J[,K]`, `BLOAD` and `BSAVE` (see File
I/O) reach the memory `DEF SEG` selects. `DEF SEG` and `DEF SEG=0` select the 6502's memory, the RIA's
registers too; `DEF SEG="X"` selects XRAM, all of its 64 KB (0 to
65535). Any other number or string is "Illegal function call". `RUN`,
`CLEAR`, `NEW`, `LOAD`, `CHAIN`, a program edit and a dialect switch
select the 6502's memory again. XRAM is reached through the RIA's
portal 0, which BASIC points at each byte it reads or writes, so a
program that uses portal 0 itself finds `ADDR0` moved. The program, its
variables and its strings are not in the 6502's memory: they are in
BASIC's working memory (below), and the RAM that holds their pages for
the moment is BASIC's own, so a `POKE` into it can spoil the program.
`WAIT` waits until the byte at `I`, XORed with `K` (0 if not given),
has a bit of `J` set; `CTRL-C` breaks it.

`TIMER` is the seconds since midnight, local time, as in GW-BASIC, in
whole seconds: the OS gives no fraction. `TIMER(X)` times a program: for
`X` of `.001`, `.01`, `.1` or `1` it is the milliseconds, hundredths,
tenths or seconds since the program was started by `RUN`, `RUN n` or
`RUN "file"` (`CLEAR`, `NEW`, `LOAD` and typed lines leave the clocks
alone; before the first `RUN` in a dialect they count from the 6502's
start). Any other `X` is "Illegal function call". Both dialects have
`TIMER`, in every build. It is a whole number in the smallest type that
holds it (an integer, a single, past 2^24 a double), so timing code runs
the same everywhere. Each clock counts to 2147483647 (2^31-1) and then
from 0 again (`TIMER(.001)` after about 24.8 days), and `TIMER(X)` is right
across that, exactly. In dialect 4 `TIMER` is a keyword even inside a name,
as every keyword is: `ATIMER=5` is a Syntax error; in dialect 5 `ATIMER`
is a name.

`DATE$` and `TIME$` are the local date and time, as in GW-BASIC, in
both dialects: `DATE$` is `mm-dd-yyyy` (`12-25-2026`) and `TIME$` is
`hh:mm:ss` (`09:05:00`, 24 hours). `DATE$=s$` and `TIME$=s$` set the
clock, keeping the rest of the local time, and read `s$` as GW-BASIC
3.23 does: `DATE$` takes the month, the day and the year, each separated
by `/` or `-` (`12/25/26`, `12-25-2026`); a year below 100 is 19yy from
78 up, else 20yy, and the date must be a real one from 1980 to 2099.
`TIME$` takes the hours, then as far as `s$` goes the minutes, the
seconds and hundredths, each after `:` or `.` (`TIME$="9"` is
09:00:00); the hundredths are not used. Anything that is not exactly
such a date or time is "Illegal function call": text after it
(`DATE$="1-1-80XYZ"`, which GW-BASIC takes), a missing number
(`DATE$="1-1-"`, `TIME$="12:"`) and an empty string too; a number is
"Type mismatch". Only a
Picocomputer can set its clock: elsewhere, the emulator included, the
OS refuses with "Path/File Access Error", through the one table of OS
errors.

### Event trapping

Both dialects trap events as GW-BASIC 3.23 does. The one event so far
is the timer:

```basic
ON TIMER(n) GOSUB line  : every n seconds, GOSUB line
TIMER ON                : start watching, and start the count again
TIMER STOP              : remember an event, but don't GOSUB yet
TIMER OFF               : stop watching; forget an event not yet run
```

`n` is in seconds, more than 0 and up to 86400 (a day), and may have a
fraction (`ON TIMER(.25)`; GW-BASIC takes whole seconds only). It is
counted to the millisecond, so the first event comes `n` after the
count starts, as in GW-BASIC. Under half a millisecond, 0, negative or over 86400
is "Illegal function call"; a line that does not exist is "Undefined
line number", and then nothing changes. `GOSUB 0` gives no subroutine:
the event is remembered, and runs once a line is given. `ON TIMER`
starts the count again, as `TIMER ON` does; `TIMER STOP` lets it go on.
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

Both dialects have GW-BASIC's double precision: 8-byte numbers
with the single's exponent range (about 2.9D-39 to 1.7D+38) and 16
digits. A double is a variable with `#` (`A#`) or a letter of `DEFDBL`,
a constant of more than 7 digits and no exponent, or with a `D` exponent or
a `#` after it (`12345678`, `1.5D3`, `2#`), and what `CDBL`, `CVD` and `VAL`
give (`VAL` makes a double of anything with no `!`, as GW-BASIC's does).
`+`, `-`, `*`, `/` and the relations work in doubles when either side
is one, with the singles' rules: the nearest double, halfway to the
even one, too close to zero is 0, too big is Overflow. A single used
with a double is exactly the same number (`.1!+0#` is
.1000000014901161). `^` works in doubles when either side is one, and
`SQR`, `LOG`, `EXP`, `SIN`, `COS`, `TAN` and `ATN` work in doubles on a
double and give a double, as GW-BASIC's do with its `/D` switch, by the
same methods as for singles (a single still gets a single; see Language for
how close they are). `INT`, `FIX`
and `ABS` keep a double, `CSNG` makes the nearest
single, and anything that wants a whole number (`CINT`, a subscript,
`AND`, `MOD`, `CHR$`, an integer variable, ...) takes the double's own
value (`CINT(2.4999999999#)` is 2). `MKD$` and `CVD` are 8 bytes of
Microsoft Binary Format, as GW-BASIC's. A double prints as a single
does (see Printing), with 16 digits and a `D` in place of `E` (`1#/3` is
.3333333333333333, `1D16` is 1D+16, `1D-16` is .0000000000000001,
`1D-17` is 1D-17). `PRINT USING` has 16 digits for a double and a `D`
in its E form. A `FOR` variable can't be a double ("Type mismatch", as in
GW-BASIC 3.23); a double limit or step is made a single.

## Printing

`PRINT` follows the release in each dialect. A number is printed with a
space after it (a sign or space before it), also when a comma follows.
Both dialects print numbers the same way, as GW-BASIC lays them out: a
single with 7 digits (a double with 16), the next digit rounding the
last, half up (`1/3` is .3333333 and `1/7` is .1428571, where GW-BASIC
3.23 prints .3333334 and .1428572). The number is multiplied or divided
by a power of ten to a whole number, and its digits taken from that; a
whole number up to 65535 is printed from its bits. It is a plain decimal when the point
comes after at most 7 digits (`1234567`, then `1.234568E+07`), or before
them with at most 7 places after it in all (`.0000001` and `.0000123`,
then `1E-08` and `1.234567E-04`); else E form. `STR$` gives the same
text. Commas move to zones 14 columns wide; past the last zone that fits
the line, a comma starts a new line.

`PRINT` wraps between items, never inside one, in both dialects, as
GW-BASIC does. Before it prints a string, or a number with the space
after it, that will not fit on the rest of the line, it starts a new
line, unless the line is still empty. Nothing is split: a string longer
than the line is printed whole and the terminal wraps it. The spaces of
`TAB` and `SPC` run on to the next line as the terminal wraps them, as
GW-BASIC's do. When a line is filled exactly to the width, the column
goes back to the start (`POS` is 1 in dialect 5, 0 in dialect 4), as the
terminal goes on to the next line at the next character. The width is
the terminal's, read when BASIC starts (80, or 40 in the 320-wide
modes). `PRINT #` and `WRITE #` to a file never wrap: a file has no
width.

Dialect 4's `TAB` counts from 0 and does nothing once the line is past
it, and `POS` counts from 0; dialect 5's `TAB` and `POS` count from 1 as
GW-BASIC's do, a `TAB` to a column already passed goes there on the next
line, and `TAB` and `SPC` take their argument modulo the width. `FRE` is
never negative. A string's bytes are free the moment it is replaced, so
there is no garbage: `FRE(0)` counts them at once. Strings are kept in
256-byte pages, each string with 2 bytes more of its own, and a string
never crosses a page, so `FRE(0)` counts the free bytes in every page: a
long string may not fit in a page's few free bytes, and then takes a new
page. `FRE` of a string first merges the partly filled pages and gives
the pages that empty back for arrays and variables; `FRE(0)` does not. A
string is 254 characters at most.

`PRINT USING f$;list` (and `PRINT #n, USING`) has the Altair 4.x
fields in both dialects: `!` and `\ \` for strings; `#`, `.`, a leading
`+` or a trailing `+` or `-`, `**`, `$$`, `**$`, `,` and `^^^^` for
numbers; `%` before a number too wide for its field; and BASIC-80 5.0's
`&` (the whole string) and `_` (the next character as it is). A field shows at most
the digits `PRINT` shows, 7 for a single and 16 for a double, rounded
once where the field ends (or at the 7th or 16th digit), from the
digits `PRINT` works out; places past them are 0. Numbers are laid
out as GW-BASIC 3.23 lays them out: where the digits fill a `^^^^`
field (or a `$` field) up to 7 digits, a leading `+` or `$` with no
place left is not printed (`PRINT USING "+.#######^^^^";5` prints
`0.5000000E+01`, `"+$$#.##";12345.` prints `%$12345.00`). A minus sign is never dropped, where GW-BASIC drops it: the
number keeps it and, too wide, gets the `%` (`".######^^^^";-5` prints
`%-.500000E+01`, `"$$#.##";-12345` prints `%-$12345.00`, and
`"#";-1E16` prints `%-1E+16`). A number that does not fit gets the `%`.

The column that `POS`, `TAB` and the commas count goes back to 0 at a
carriage return, on to the next multiple of 8 at a tab, `CHR$(9)`, and
back one at a backspace, `CHR$(8)`, but not past 0. Other control
characters do not move it, and escape sequences are not read: the
escape character does not move it, but the characters after it do, each
by one. The check for whether an item fits counts the same way. So put
an escape sequence and the text it goes with in one string (join them
with `+` first), never in separate items, and `PRINT` will never move
the text to a new line without its escape sequence. A string that ends
in a carriage return, `CHR$(13)`, leaves the column at 0.

`INPUT` and `LINE INPUT` work typed at the prompt as well as in a
program. Keyboard `INPUT` reads a reply as GW-BASIC does, in both
dialects: the whole reply is checked before anything is assigned, and a
reply with too few or too many items, a bad number, or text after a
quoted string is "?Redo from start" (dialect 4: `?REDO FROM START`) with
nothing assigned. An empty item (`1,` for two numbers) is 0 or `""`, and
so is an empty reply, which is one empty item: for `INPUT A,B`, Enter
and `1` are asked for again, `1,` is 1 and 0. An unquoted string runs to
a comma or the end of the reply, so a `:` is part of it. Unquoted
strings in a reply or in `DATA` lose their leading and trailing spaces.
A bad reply never stops the program; it is asked for again. A number
too big for a float in a reply, or one outside -32768 to 32767 for an
integer variable (40000 for `A%`, where GW-BASIC stops), is "Overflow"
(dialect 4: `OVERFLOW`) then "?Redo from start", or is trapped when `ON
ERROR` is set, again with nothing assigned. An `&H` or `&O` reply over
56 bits is "Overflow" and asked for again even with `ON ERROR` set, as
GW-BASIC 3.23 has it; a bad `&H` or `&O` constant (`&H1G`, `&O9`) is
"?Redo from start". A number in a reply is read as in `DATA`, with `D`
exponents too: `12%` is 12, `40000%` for `A%` is "Overflow", and `1E2%`
is asked for again. A fraction for an integer variable is converted as
the dialect's `CINT` does: 2.7 is 2 in dialect 4 and 3 in dialect 5.
`INPUT [;]["prompt"{;|,}] variables` has BASIC-80 5.0's forms in both
dialects: a `;` after the prompt prints `? ` after it, a `,` prints
nothing, and a `;` straight after `INPUT` leaves the cursor on the line
after Enter. `LINE INPUT [;]["prompt"{;|,}] v$` has the same forms in
both dialects (BASIC-80 5.0, GW-BASIC), and prints no `? ` after
either.

## File I/O

Files work as in GW-BASIC 3.23, the same in both dialects. File numbers
are 1 to 15 and the `#` is optional. Names go to the OS unchanged, so devices such as `TTY:`
(raw keys, no echo) and `CON:` (the line editor) open like files, and
paths such as `MSC0:/dir/name` work.

```basic
OPEN mode$, [#]n, name$ [, reclen]      : mode O, I, A (append) or R
OPEN name$ [FOR INPUT|OUTPUT|APPEND|RANDOM] AS [#]n [LEN=reclen]
                                        : no FOR is RANDOM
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
true when nothing is waiting, and `EOF(0)` is 0. `LOC` works as in
GW-BASIC, counting 128-byte blocks since the open, but it is the whole
number, an integer when it fits (GW-BASIC's wraps past 32767 to negative
numbers). Opening for input reads the first
block, so `LOC` is 1 at once, even for an empty file, and a block is
read when BASIC first looks at a byte in it (`EOF` looks at the next
byte). For output and append `LOC` is the bytes written since the open
divided by 128 (1 at the 128th byte), whatever the file's length was.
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
OPEN "R", 1, "TTY:", 1 : FIELD 1, 1 AS K$ : GET 1 : PRINT ASC(K$)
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

`LOAD` and `SAVE` operate on plain ASCII — the same byte stream `LIST` emits — so program files are interchangeable with anything that produces text:

```basic
SAVE "prog.bas"
LOAD "prog.bas"
```

`SAVE` always overwrites; `LOAD` replaces the program in memory.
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
`PEEK`): the 6502's, or XRAM with `DEF SEG="X"`; each byte is read and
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
   the last increment, 10 before any `AUTO`. Each
   number is offered in the line editor, followed by a space, or by the
   line itself when it exists, as TAB recalls it (GW-BASIC shows a `*`
   there). The number can be edited; AUTO goes on from the line entered.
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
   Those line numbers are kept in the program as 2-byte numbers, as
   GW-BASIC keeps them, so `RENUM` changes them where they are: no line
   changes length and nothing moves. `LIST` and `SAVE` write them in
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
 - `LIST n` lists line n alone, line 0 too.
 - `LIST` goes back to the prompt when it is done, as GW-BASIC and the
   6502 releases do: the rest of its line does not run, and from a
   program the program ends and `CONT` can't continue. In both dialects
   `LIST [range],file$` writes the listing to a file, as `SAVE` writes
   it (`LIST ,"all.txt"`); a comma with nothing after it is "Missing
   operand".

`DELETE` and `MERGE` clear the variables, as entering a line does.
`RENUM` keeps them, and open files, `FOR` and `GOSUB`, the `READ` place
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
   A long `LIST` stops
   at `--MORE--` each screenful; any key goes on, `Q` or `CTRL-C` stops.
 - At the prompt, type a line number then press `TAB` to recall that line
   into the editor for in-place editing.
 - Keywords and variable names may be entered in lower case; they are normalized for tokenization and listing.
 - Line numbers run from 0 to 65529, as in Altair BASIC 4.x and GW-BASIC.
   A larger number is a Syntax error, after `GOTO`, `GOSUB`, `THEN` and
   the others that take one (see `RENUM`) too, when it runs (GW-BASIC
   3.23 reads `GOTO 70000` as `GOTO 7000`, a mistake).
 - One space after a line number is dropped and any more are kept, as
   GW-BASIC does, so an indented listing lists back as it was typed.
 - `'` starts a remark at the end of a statement (`10 PRINT A 'TOTAL`), as `REM` does.
 - `GO TO` and `GO SUB` may be written with any number of spaces between
   the words (GW-BASIC 3.23 takes only one in `GO SUB`). Dialect 5 keeps
   them as `GOTO` and `GOSUB`, as GW-BASIC does.
 - `RND` is seeded with hardware entropy once, at start-up, so it produces a different sequence on each boot without needing a manual seed; nothing sets it back after that (not `RUN`, `CLEAR`, `NEW`, `LOAD` or a typed line). `RND(-n)` and `RANDOMIZE n` start a repeatable sequence.
 - `CTRL-ALT-DEL` (or `BREAK`) drops to the RP6502 monitor — useful for listing/changing directories or managing files. Typing `RESET` at the monitor prompt ends BASIC, with no message, and leaves you at the monitor: BASIC's working memory, `SAVE:basic.tmp`, is on `SAVE:`, which the OS mounts only when a program is launched, not on a reset. The program and its variables are gone; launch BASIC again to go on.
 - BASIC keeps a working file, `SAVE:basic.tmp`, open while it runs, 64 KB, hidden and system so that `FILES` and `KILL` pass it by. It is BASIC's working memory: the program, its variables, its arrays, its strings and the random files' record buffers are there, in 256-byte pages, and the pages in use are kept in the 6502's free RAM. So a program has nearly 64 KB (`FRE(0)` is 64764 at the start), whatever the size of the dialect. Without the file BASIC can't run: when it can't be made, or reading or writing it fails, BASIC prints why and exits.
