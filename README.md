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

In dialect 5, as in GW-BASIC, division by zero and overflow are trapped
when `ON ERROR` is set; otherwise BASIC prints the message, uses the
largest number of the right sign and goes on. In dialect 4 they are
ordinary errors.

## File I/O

Up to sixteen files may be open at once. Logical file numbers (lfn) are integers in the range `0..15`.

```basic
OPEN <lfn>, <name$> [, <mode$>]
CLOSE <lfn>
```

`<mode$>` is a Unix-style string. If omitted, the default is `"r"`.

| Mode      | Flags                          |
| --------- | ------------------------------ |
| `"r"`     | read-only (default)            |
| `"w"`     | write, create, truncate        |
| `"a"`     | write, create, append          |
| `"rw"` / `"r+"` | read/write                |
| `"w+"`    | read/write, create, truncate   |
| `"a+"`    | read/write, create, append     |

Once a file is open, the lfn drives I/O redirection on CBM-style statements:

```basic
PRINT# <lfn>, <expr-list>      : write to the file
INPUT# <lfn>, <var-list>       : read from the file (newline-delimited)
GET#   <lfn>, <var>            : read one byte from the file
CMD    <lfn> [, <expr-list>]   : redirect subsequent PRINT output
```

Reads return EOF when the OS returns fewer bytes than requested. `INPUT#` then bails cleanly to the caller; `GET#` simply returns an empty value, so polling a pipe in BASIC is a normal `GET#` loop.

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

 - `CTRL-C` interrupts a running program or `LIST`.
 - Type a line number then press `TAB` to recall that line into the editor for in-place editing.
 - Keywords and variable names may be entered in lower case; they are normalized for tokenization and listing.
 - `RND()` is seeded with hardware entropy at cold start, so `RND` produces a different sequence on each boot without needing a manual seed.
 - `CTRL-ALT-DEL` (or `BREAK`) drops to the RP6502 monitor — useful for listing/changing directories or managing files. Type `RESET` at the monitor prompt to warm-start the interpreter while preserving program memory.
