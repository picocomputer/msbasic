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
