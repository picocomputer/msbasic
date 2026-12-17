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

## Language

Both dialects have the Altair BASIC 4.x Extended language: brackets around
array subscripts (`A[2]` is `A(2)`).

`DATE$` and `TIME$` only read the clock: `DATE$=s$`
and `TIME$=s$` are Syntax errors.

### Doubles

A `FOR` variable can't be a double ("Type mismatch", as in
GW-BASIC 3.23); a double limit or step is made a single.

## File I/O

Files are written with LF line ends; LF, CR or CR LF end a line when
reading.

`BSAVE` and `BLOAD` copy memory to a file and back. The file is a plain
copy of the bytes, with no header, so any program can make or read one.

## Line length

`LOAD` is all or nothing: any error part-way through it (a line too
long, a bad line number, a direct statement, out of memory, a bad read)
leaves no program at all, never half of one.

## Editor and runtime conveniences

 - When a program ends (at its last line, `END`, `STOP`, `CTRL-C`, an
   error, or a statement that ends it, such as `LIST`, `DELETE` or
   `LOAD`), the keys
   typed while it ran and not read by it are dropped, so they never turn
   into lines at the prompt. Lines typed at the prompt drop nothing, so a
   program pasted in goes in whole, and so do lines typed while a typed
   line (not a program) runs. But a `RUN` inside the paste (or in text
   piped in) is a program that ends: the lines after it are dropped.
 - `GO TO` and `GO SUB` may be written with any number of spaces between
   the words. Dialect 5 keeps
   them as `GOTO` and `GOSUB`, as GW-BASIC does.
