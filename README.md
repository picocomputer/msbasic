# Microsoft BASIC for the Picocomputer 6502

 - `INSTALL basic.rp6502` then `HELP basic` for usage.
 - `INFO basic.rp6502` for usage without installing.

<!-- rp6502
preset: cc65/Release
publish: basic.zip
-->
[![Microsoft BASIC](https://picocomputer.github.io/msbasic/basic/screenshot.png)](https://picocomputer.github.io/msbasic/basic/)

[Run it in your browser](https://picocomputer.github.io/msbasic/basic/).

Original source: https://github.com/microsoft/BASIC-M6502
<br/>
Ported to cc65: https://github.com/mist64/msbasic

## Launch arguments

```
basic [-d<label>] [<filename>]
```

| Flag         | Effect                                                    |
| ------------ | --------------------------------------------------------- |
| `-d<label>`  | Start in dialect `<label>`: `5S` (default), `5D`, `4S`, `4D` |
| `<name>`     | Auto-`LOAD` the file, then `RUN` it                       |

## Dialects

The ROM holds four builds of BASIC, each a named asset
`dialect-<label>.bin`. Dialect 4 reads typed letters as upper case;
dialect 5 takes them as typed.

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
  between (`rem dialect 4s`, `REM I am a teapot dialect 4S`). The label is
  the one word after the last `DIALECT` that is a whole word; spaces and
  tabs both separate words. Any other line without a number,
  a blank line before the dialect line included, is "Direct statement in
  file"; blank lines between numbered lines are skipped.
- When a dialect can't be loaded, BASIC says `Unable to load dialect
  <label>` and carries on in the one it was running.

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
other number prints "Unprintable error".

In dialect 5, as in GW-BASIC, division by zero and overflow are trapped
when `ON ERROR` is set; otherwise BASIC prints the message, uses the
largest number of the right sign and goes on. In dialect 4 they are
ordinary errors.

## Numbers to integers

Where BASIC needs an integer (an integer variable, `CINT`, a subscript,
`ON`, the operators `AND` `OR` `NOT`, `CHR$`, `MID$` and the like, file
numbers, `POKE` and `PEEK`), dialect 4 drops the fraction downwards, as
`INT` does (Altair BASIC: `CINT(X)=INT(X)`), and dialect 5 rounds half
away from zero, as GW-BASIC does (`A%=2.5` is 3). Outside -32768 to
32767 an assignment or `CINT` is "Overflow" in both; dialect 5 gives
"Overflow" there everywhere, dialect 4 "Illegal function call" where the
Altair manual says so. `POKE` and `PEEK` take a negative address as
65536 plus it.

## Printing

`PRINT` follows the release in each dialect. Commas move to zones 14
columns wide; past the last zone that fits the line, a comma starts a
new line. An item that would run past the right edge starts a new line
first. The width comes from the screen mode (80, or 40 in the 320-wide
modes); output to a file has no width. Dialect 4's `TAB` counts from 0
and does nothing once the line is past it, and `POS` counts from 0;
dialect 5's `TAB` and `POS` count from 1 as GW-BASIC's do, a `TAB` to a
column already passed goes there on the next line, and `TAB` and `SPC`
take their argument modulo the width. `FRE` is never negative; `FRE` of a
string collects the garbage first, `FRE(0)` does not.

`INPUT` and `LINE INPUT` work typed at the prompt as well as in a
program. In dialect 5, as in GW-BASIC, a reply with too few or too many
items, or a bad number, is "?Redo from start" and nothing is assigned;
dialect 4 asks `??` for more and says `?EXTRA IGNORED` for too many. An
empty item (`1,` for two numbers) is 0 or `""` in both. An empty reply
leaves the variables as they were and goes on to the next statement in
dialect 4, as the Altair manual says; in dialect 5 it is an empty item,
as in GW-BASIC. Unquoted strings in a reply or in `DATA` lose their
leading and trailing spaces. A number too big for a float in a reply is
"Overflow" then "?Redo from start" in dialect 5, as in GW-BASIC, and
`?OVERFLOW ERROR` in dialect 4, where overflow always stops the program.

## File I/O

Files work as in Microsoft's disk BASICs: Altair Disk BASIC 4.x in
dialect 4, GW-BASIC in dialect 5. File numbers are 1 to 15 and the `#`
is optional. Names go to the OS unchanged, so devices such as `TTY:`
(raw keys, no echo) and `CON:` (the line editor) open like files, and
paths such as `MSC0:/dir/name` work.

```basic
OPEN mode$, [#]n, name$ [, reclen]      : mode O, I, A (append) or R
OPEN name$ [FOR INPUT|OUTPUT|APPEND|RANDOM] AS [#]n [LEN=reclen]
                                        : dialect 5 only; no FOR is RANDOM
CLOSE [[#]n [, [#]n ...]]               : no number closes every file
RESET                                   : closes every file
PRINT #n, list                          : as PRINT, with the file's own column
WRITE [#n,] list                        : dialect 5: commas, strings in quotes
INPUT #n, variables                     : items as GW-BASIC reads them
LINE INPUT [;]["prompt";] v$            : a whole line from the keyboard
LINE INPUT #n, v$                       : a whole line from a file
EOF(n)  LOC(n)  LOF(n)
FIELD [#]n, width AS v$ [, width AS v$ ...]
LSET v$ = x$    RSET v$ = x$            : into v$'s own bytes, space filled
GET [#]n [, record]  PUT [#]n [, record]: no record: the one after the last
MKI$(n)  MKS$(n)  CVI(s$)  CVS(s$)      : numbers as 2 or 4 bytes
```

Files are written with LF line ends; LF, CR or CR LF end a line when
reading. Reading past the end is "Input past end". In dialect 5, as in
GW-BASIC, `INPUT #` reads a blank line, or a line end straight after a
comma, as an empty item (0 or ""); dialect 4 skips line ends before an
item, as the Altair manual says.
`MKD$` and `CVD` are reserved for double precision and are a Syntax
error until it comes. `EOF` on a device is
true when nothing is waiting. `LOC` counts 128-byte blocks read
(rounded up, at least 1) or written since the open, and `LOF` is the
length in bytes; on a device `LOC` is 1 when a byte is waiting and `LOF`
is 0. A read from a device waits for data, and Ctrl-C there is a Break.
`END`, `NEW`, `RUN`, `CLEAR`, `LOAD`, entering a program line and a
dialect switch close every file; `STOP` and errors leave them open. OS
errors are reported with GW-BASIC's numbers (53 File not found, 75
Path/File access error, 68 Device Unavailable and so on), and `ON ERROR`
traps them.

Random files work as in GW-BASIC. Each one open has a record buffer of
its record length (default 128, 1 to 255), taken from the top of string
space when it opens and given back when it closes, so `FRE` drops by
that much while it is open. `FIELD` points string variables into the buffer, `LSET` and
`RSET` fill them in place, and `GET` and `PUT` move a record between the
buffer and the file. Records are numbered from 1 to 16,777,215. A `GET`
past the end of the file reads zeros where there is nothing; `PUT` past
the end fills the gap with zeros. `EOF` follows GW-BASIC's 128-byte
sectors: after a `GET` it is true when the sector that holds the
record's last byte starts at or past the end of the file, and after a
`PUT` it is true. `LOC` is the record last read or written; it moves
even when the `GET` or `PUT` then fails, as in GW-BASIC. A `LET` or `INPUT` into a fielded
variable moves it out of the buffer, and closing the file empties the
variables fielded into it. `MKI$` and `CVI` use two bytes, low byte
first; `MKS$` and `CVS` use the 4-byte Microsoft Binary Format that
GW-BASIC files hold. `MKI$` rounds in dialect 5 (GW-BASIC's `CINT`,
"Overflow" outside -32768 to 32767) and drops the fraction downwards in
dialect 4 ("Illegal function call" outside). `PRINT #`, `INPUT #`, `LINE INPUT #`
and `WRITE #` on a random file are "Bad file mode".

On a device, `GET` waits for a record's worth of bytes and ignores the
record number, so this reads one key as typed, with no echo, and Ctrl-C
breaks the wait:

```basic
OPEN "R", 1, "TTY:", 1 : FIELD 1, 1 AS K$ : GET 1 : PRINT ASC(K$)
```

`EOF(1)` on it is true while no key is waiting.

Directories work as in GW-BASIC, in both dialects:

```basic
FILES [spec$]           : list the entries that match, then the bytes free
KILL spec$              : remove files (never a directory)
NAME old$ AS new$       : rename or move on the same drive
CHDIR path$             : change directory; a drive name changes drive
MKDIR path$   RMDIR path$
```

A spec is a directory part, up to the last `/`, `\` or `:`, then a
pattern: `*` matches any run of characters and `?` any one, ignoring
case, and as in MS-DOS `*.*` matches every name and `*.` the names with
no dot. `KILL` with a pattern removes every file that matches. `FILES`
prints the current directory, then each entry padded to 12 characters
and followed by `<DIR>` for a directory, as many to a line as fit, then
the bytes free on the drive. Hidden entries (on the emulator's own
drive, names that start with `.`) are left out. No match is "File not
found"; `NAME` onto a name that exists is "File already exists", and to
another drive "Rename across disks"; `MKDIR` of a name that exists,
`RMDIR` of a file, of a directory that is not empty, of the current
directory or of `.` or `..`, and `KILL` of a directory are "Path/File
access error".

`LOAD` and `SAVE` operate on plain ASCII — the same byte stream `LIST` emits — so program files are interchangeable with anything that produces text:

```basic
SAVE "prog.bas"
LOAD "prog.bas"
```

`SAVE` always overwrites; `LOAD` replaces the program in memory.
`RUN "prog.bas"` loads the file and runs it, so one program can start
another.

## Time functions

```basic
CLOCK(<expr>)
TIME$(<format$>)
```

`CLOCK(0)` returns seconds since reset as a float with 0.001s resolution. The argument is evaluated and discarded.

`TIME$(f$)` returns the local time formatted by the OS's `strftime`, e.g. `TIME$("%"+CHR$(99))` for `"%c"`. The format string is passed to `strftime` unchanged, and its specifiers are case-sensitive.

## Editor and runtime conveniences

 - `CTRL-C` interrupts a running program or `LIST`. Keys typed before it
   while the program ran are dropped, as GW-BASIC does; keys typed after it
   are kept. A long `LIST` stops
   at `--MORE--` each screenful; any key goes on, `Q` or `CTRL-C` stops.
 - Type a line number then press `TAB` to recall that line into the editor for in-place editing.
 - Keywords and variable names may be entered in lower case; they are normalized for tokenization and listing.
 - `RND()` is seeded with hardware entropy at cold start, so `RND` produces a different sequence on each boot without needing a manual seed.
 - `CTRL-ALT-DEL` (or `BREAK`) drops to the RP6502 monitor — useful for listing/changing directories or managing files. Type `RESET` at the monitor prompt to warm-start the interpreter while preserving program memory.
