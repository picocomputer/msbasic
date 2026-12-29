# Picocomputer BASIC

Run it in your browser, try the samples, and read the manual, all in the
[Picocomputer documentation](https://picocomputer.github.io/basic.html).

## Launch arguments

```
basic [-d<label>] [<filename>]
```

| Flag         | Effect                                                    |
| ------------ | --------------------------------------------------------- |
| `-d<label>`  | Start in dialect `<label>`: `5` (default) or `4`          |
| `<name>`     | Auto-`LOAD` the file, then `RUN` it                       |

## Credits

Dialect 4 is the language of Microsoft's
[6502 BASIC](https://github.com/microsoft/BASIC-M6502), written by Ric Weiland
and Bill Gates. Dialect 5 is the language of
[GW-BASIC](https://github.com/microsoft/GW-BASIC), Microsoft's BASIC for the
PCs of the 1980s, which grew out of the original Altair BASIC by Bill Gates and
Paul Allen.

This BASIC started from Microsoft's 6502 source, by way of mist64's
[msbasic](https://github.com/mist64/msbasic), which converted it to cc65.
Nearly all of the code has been rewritten since, including the floating-point
math, so any bugs are ours and not theirs.

## License

MIT: see [LICENSE](LICENSE). Microsoft released 6502 BASIC and GW-BASIC under
the same license.
