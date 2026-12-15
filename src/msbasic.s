.debuginfo +
.macpack longbranch

; --- cc65 library includes ---
.include "rp6502.inc"
.include "fcntl.inc"
.include "system.inc"

; --- our application code ---
.include "defines.s"
.include "macros.s"
.include "chrget.s"
.include "ram.s"
.include "header.s"
.include "extra.s"
.include "console.s"
.include "pager.s"
.include "tabcomp.s"
.include "token.s"
.include "error.s"
.include "paging.s"
.include "text.s"
.include "gc.s"
.include "namecross.s"
; New code goes low in CODE: the image is placed by its top, so code
; added here moves none of the busy code above it (header.s).
; Where code sits is chosen for speed: a taken branch that crosses a
; 256-byte page costs a cycle, so any code moved or resized moves the
; busy loops above it. The layout was last chosen in batch M by counting,
; from profiles of the speed tests, the taken branches that cross a page
; in each build, and checked with the speed tests; when code changes,
; measure again.
.include "clock.s"
.include "chain.s"
.include "timer.s"
.include "memory.s"
.include "program.s"
.include "flow1.s"
.include "typed.s"
.include "loadsave.s"
.include "dialect.s"
.include "file.s"
.include "flow2.s"
.include "misc1.s"
.include "print.s"
.include "input.s"
.include "eval.s"
.include "var.s"
.include "array.s"
.include "region.s"
.include "misc2.s"
.include "string.s"
.include "poke.s"
.include "float.s"
.if DOUBLES
.include "double.s"
.endif
.include "numout.s"
.include "mathfn.s"
.include "rnd.s"
.include "events.s"
.include "trig.s"
; Settled, cold code, after the busy code for speed: placed here, it
; moves the busy code to where fewer of its taken branches cross a page.
.include "inputs.s"
.include "message.s"
.include "using.s"
.if PAGER_TEST
.include "pgtest.s"
.endif
.include "init.s"
