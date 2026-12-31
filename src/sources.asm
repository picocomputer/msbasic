; Picocomputer BASIC: its source files, and the assets of its ROM.
; An .asm file is in BASIC once, or once in each dialect. An .inc file is
; shared: it is assembled in more than one place, or holds constants.
.include "rp6asm.inc"
.include "fcntl.inc"
.include "system.inc"

; An asset that the loader reads to the address in its first two bytes.
.macro loads name, what
.asset f"dialect-{name}", word(what.start), what
.end

; What the banner says: a release has its number here, any other build
; the time it was made.
import time as clock
.weak
BASIC_VERSION = clock.strftime("%b %d %Y %H:%M:%S %Z")
.end

; The loader, and the boot code, which starts a dialect with it.
.include "loader.asm"
.include "boot.asm"

; What both dialects share: extended RAM, and the instruments in it.
.include "xram.asm"
.include "gm.asm"
        loads "gm", instruments

; Each dialect, 5 then 4: the same sources, with DIALECT set (msbasic.asm).
.for d in (5, 4)
.overlay dialect{d}
.include "defines.asm"
.include "macros.asm"
.include "chrget.asm"
.include "ram.asm"
.include "header.asm"
.include "extra.asm"
.include "console.asm"
.include "pager.asm"
.include "tabcomp.asm"
.include "token.asm"
.include "error.asm"
.include "paging.asm"
.include "text.asm"
.include "gc.asm"
.include "namecross.asm"
; New code goes low in CODE: the interpreter is placed by its top, so code
; added here moves none of the busy code above it (header.asm).
; Where code sits is chosen for speed: a taken branch that crosses a
; 256-byte page costs a cycle, so any code moved or resized moves the
; busy loops above it. The order from here to the cold code is
; tools/pagefit.py's, fitted to the taken branches counted in
; tools/pagefit.weights: when code changes size, run it again.
.include "overlay.asm"
.include "chain.asm"
.include "screen.asm"
.include "clock.asm"
.include "program.asm"
.include "numout.asm"
.include "typed.asm"
.include "flow1.asm"
.include "misc2.asm"
.include "input.asm"
.include "eval.asm"
.include "rnd.asm"
.include "string.asm"
.include "loadsave.asm"
.include "region.asm"
.include "fp.asm"
.include "dialect.asm"
.include "flow2.asm"
.include "misc1.asm"
.include "array.asm"
.include "timer.asm"
.include "poke.asm"
.include "file.asm"
.include "var.asm"
.include "memory.asm"
.include "print.asm"
.include "float.asm"
.include "events.asm"
.include "tick.asm"
.include "gfx.asm"
.include "sound.asm"
; Settled, cold code, after the busy code for speed: placed here, it
; moves the busy code to where fewer of its taken branches cross a page.
.include "inputs.asm"
.include "message.asm"
.include "using.asm"
.if PAGER_TEST
.include "pgtest.asm"
.end
.if SCRATCH_CHECK
.include "scheck.asm"
.end
.include "init.asm"
.include "modes.asm"                    ; the drawing code, once for each mode
.include "snd.asm"                      ; the sound

; The dialect's assets: the interpreter, with its start-up code first,
; and what it reads with the loader.
        loads f"{d}", dialect{d}
        loads f"{d}y", tables
        loads f"{d}z", sound
.for m in "ABCDEFGHIJKL"
        loads f"{d}{m.lower()}", mode{m}
.end
.end
.end
