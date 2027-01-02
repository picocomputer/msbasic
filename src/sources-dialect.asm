; Picocomputer BASIC: a dialect's source files, and its assets in the ROM.
; msbasic.asm includes this list in each dialect, 5 then 4, where DIALECT
; is its number and d its label; what is in BASIC once is in
; sources-shared.asm. (ram.asm is in msbasic.asm, at its place in memory.)
.include "defines.asm"
.include "macros.asm"
.include "chrget.asm"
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
.include "rnd.asm"
.include "numout.asm"
.include "typed.asm"
.include "flow1.asm"
.include "misc2.asm"
.include "input.asm"
.include "eval.asm"
.include "string.asm"
.include "loadsave.asm"
.include "region.asm"
.include "fp.asm"
.include "dialect.asm"
.include "flow2.asm"
.include "misc1.asm"
.include "file.asm"
.include "timer.asm"
.include "var.asm"
.include "memory.asm"
.include "print.asm"
.include "array.asm"
.include "poke.asm"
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
; and what it reads with the loader. A mode's asset has a letter, a for
; mode 1 (gfx.asm SCREEN).
.asset f"dialect-{d}"
        .word   startup
        .byte   bytes(startup), bytes(dialect{d})
.end
        loads f"{d}y", tables
        loads f"{d}z", sound
.for n, letter in enumerate("abcdefghijkl", 1)
        loads f"{d}{letter}", mode{n}
.end
