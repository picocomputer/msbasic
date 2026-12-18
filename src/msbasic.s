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
.include "screen.s"
.include "input.s"
.include "eval.s"
.include "var.s"
.include "array.s"
.include "region.s"
.include "misc2.s"
.include "string.s"
.include "poke.s"
.include "float.s"
.include "fp.s"
.include "numout.s"
.include "rnd.s"
.include "events.s"
.if GRAPHICS
.include "tick.s"
.include "gfx.s"
.endif
; Settled, cold code, after the busy code for speed: placed here, it
; moves the busy code to where fewer of its taken branches cross a page.
.include "inputs.s"
.include "message.s"
.include "using.s"
.if PAGER_TEST
.include "pgtest.s"
.endif
.include "init.s"
.if GRAPHICS
; The drawing sets (gset.s): one source, assembled for each depth into a
; segment of its own, which travels in INIT's pages (dialect.cfg) and runs
; at GS_BASE. INIT puts them in XRAM one after the other, from XR_SETS.
.import __GSET1_LOAD__
.segment "GSV1"                ; its variables, not in the image
        .res    GS_VARS
.segment "GSET1"
.scope gs1
BPP = 1
.include "gset.s"
.endscope
.segment "GSV2"                ; its variables, not in the image
        .res    GS_VARS
.segment "GSET2"
.scope gs2
BPP = 2
.include "gset.s"
.endscope
.segment "GSV4"                ; its variables, not in the image
        .res    GS_VARS
.segment "GSET4"
.scope gs4
BPP = 4
.include "gset.s"
.endscope
GS1_SIZE = gs1::gs_end - gs1::gs_start
GS2_SIZE = gs2::gs_end - gs2::gs_start
GS4_SIZE = gs4::gs_end - gs4::gs_start
; What each runs in: its code, then the variables past its end (gset.s
; GB), which are not in its image.
GS1_RUN = GS_VARS + GS1_SIZE + .sizeof(gs1::GB)
GS2_RUN = GS_VARS + GS2_SIZE + .sizeof(gs2::GB)
GS4_RUN = GS_VARS + GS4_SIZE + .sizeof(gs4::GB)
XR_SET1 = XR_SETS
XR_SET2 = XR_SET1 + GS1_SIZE
XR_SET4 = XR_SET2 + GS2_SIZE
.assert XR_SETS + (GS1_SIZE + GS2_SIZE + GS4_SIZE + 255) / 256 * 256 <= $10000, lderror, "the drawing sets (INIT writes whole pages) leave XRAM"

.assert gs1::gs_start = GS_JT .and gs2::gs_start = GS_JT .and gs4::gs_start = GS_JT, lderror, "a drawing set's code does not run at GS_JT"
.endif
