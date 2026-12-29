; Picocomputer BASIC, one dialect of it: 4 or 5 (DIALECT, defines.asm). First
; where everything goes in memory, then the source, file by file. The boot
; ROM (boot.asm) is a program of its own; CMakeLists.txt makes the ROM of it
; and both dialects.

; ----------------------------------------------------------------------------
; THE MEMORY, from $0000 up. At $0100 is the stack. The paging table FR2PG
; is the page at $0500, in four parts here: GAPBSS and LOWBSS are entries
; that no frame uses. From FRAMES ($0900, ram.asm) up to the image are the
; pager's frames. A graphics mode, the overlays' window, the sound code and
; the start-up code lie there too, each only while it is needed.
; ----------------------------------------------------------------------------
.segment ZEROPAGE, at=$0000, max=$E7, bss       ; the variables (ram.asm)
.region  zpcode, at=$E7, max=$0100              ; CHRGET (chrget.asm)
.segment LINEBUFS, at=$0200, size=$0200, bss    ; the line buffers (ram.asm)
.segment PAGETAB1, at=$0400, size=$0104, bss    ; PG2FR; FR2PG's first 4 bytes
.segment GAPBSS, at=$0504, size=$0005, bss      ; variables
.segment PAGETAB2, at=$0509, size=$0077, bss    ; FR2PG's entries for the frames
.segment LOWBSS, at=$0580, size=$0080, bss      ; variables
.segment PAGETAB3, at=$0600, size=$0300, bss    ; PGUSED, PGSTATE and SPFREE
.segment GVARS, at=GS_BASE, size=GS_VARS, bss   ; any mode's variables (defines.asm)
.region  modes, after=GVARS                     ; a mode's code (gset.inc)
.region  ovwin, end=SND.start                   ; the overlays' window
BELOW           = (IMAGE.start - SND.size) & $FF00 ; on a page, for the window's sake
.region  below, at=BELOW, size=IMAGE.start - BELOW ; the start-up code or the sound's
.region  main, end=SYS_LOADER                   ; BASIC
.segment LOADER, at=SYS_LOADER, max=$FF00, bss  ; the loader (loader.asm)
        .bss    $FF00 - SYS_LOADER

; All of BASIC is overlays, because the loader reads all of it from assets
; while the machine runs: the ROM itself loads only the boot program.
; An overlay begins where its region does, unless it has an end= of its
; own: the start-up code ends right under the image.

; BASIC itself. STARTUP is used once: the loader jumps to its first byte,
; and when it is done, the pager's frames take its pages (init.asm). BUFFERS
; comes last: it holds no data, so it is not in the file. The first two
; bytes of the asset are the address that the loader reads the rest to.
.overlay IMAGE, in=main, holds=(HEADER, VECTORS, CODE, EXTRA, KEYWORDS, BUFFERS)
.overlay STARTUP, in=below, end=below.end, holds=(INIT, INITFD)
.overlay CHRGETZP, in=zpcode, holds=CHRCODE     ; (its copy is in INITFD)
.segment BUFFERS, bss
.asset f"dialect-{DIALECT}", word(STARTUP.start), STARTUP, IMAGE

; The sound code (snd.asm), then its variables. It starts on a page, so the
; overlays' window, right under it, takes as few pages as it can. The first
; PLAY, SFX or INSTRUMENT reads it (sound.asm).
.overlay SND, in=below, holds=(SSZ, SVZ)
.segment SVZ, bss
.asset f"dialect-{DIALECT}z", word(SND.start), SND

; The overlays (overlay.asm): the cold statements' groups, each kept in XRAM,
; after BASIC's tables. The window is as big as the largest group.
.for c in "ABCDE"
.overlay GROUP{c}, in=ovwin, holds=OV{c}, public=()
.end

; The drawing code (gset.inc), one for each graphics mode, 1 to 12: the
; assets dialect-<label>a to l. SCREEN reads a mode's (gfx.asm). After the
; code come its other variables (GWA to GWL: gset.inc GB).
.for m in "ABCDEFGHIJKL"
.overlay MODE{m}, in=modes, holds=(DRAW{m}, GW{m})
.segment GW{m}, bss
.asset f"dialect-{DIALECT}{m.lower()}", word(MODE{m}.start), MODE{m}
.end
; SCREEN's rule: 8 frames at least left to the cache past the largest
; mode's, while an overlay runs too (a capped cache aside).
MODE_FRAMES     = (modes.end - GS_BASE + 255) // 256
CACHE_LEFT      = >ovwin.start - >FRAMES - MODE_FRAMES
.assert CACHE_FRAMES or CACHE_LEFT >= 8, "8 frames at least between the largest mode and the overlays' window"

; BASIC's tables: the messages (message.asm), the error words (error.asm), the
; maths' series and constants (fpconst.asm) and the overlays' bytes
; (overlay.asm). INIT reads them from their asset into extended RAM.
.overlay TABLES, in=XR_TAB, holds=(XMSG, XERR, FPX, XOV)
.asset f"dialect-{DIALECT}y", word(XR_TAB), TABLES

; The standard instruments (gm.asm), which the sound reads when it starts. One
; asset for both dialects, so only 5 makes it.
.if DIALECT == 5
.overlay INSTRUMENTS, in=XR_GM, holds=GM
.asset "dialect-gm", word(XR_GM), INSTRUMENTS
.end

; ----------------------------------------------------------------------------
; THE SOURCE
; An .asm file is in BASIC once. An .inc file is shared: it is assembled in
; more than one place, or holds constants.
; ----------------------------------------------------------------------------
.include "rp6asm.inc"
.include "fcntl.inc"
.include "system.inc"

.segment CODE
.include "defines.asm"
.include "xram.asm"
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
; New code goes low in CODE: the image is placed by its top, so code
; added here moves none of the busy code above it (header.asm).
; Where code sits is chosen for speed: a taken branch that crosses a
; 256-byte page costs a cycle, so any code moved or resized moves the
; busy loops above it. The order from here to the cold code is
; tools/pagefit.py's, fitted to the taken branches counted in
; tools/pagefit.weights: when code changes size, run it again.
.include "overlay.asm"
.include "chain.asm"
.include "rnd.asm"
.include "numout.asm"
.include "memory.asm"
.include "program.asm"
.include "typed.asm"
.include "loadsave.asm"
.include "flow2.asm"
.include "misc1.asm"
.include "dialect.asm"
.include "timer.asm"
.include "fp.asm"
.include "flow1.asm"
.include "poke.asm"
.include "file.asm"
.include "region.asm"
.include "print.asm"
.include "screen.asm"
.include "input.asm"
.include "eval.asm"
.include "string.asm"
.include "float.asm"
.include "misc2.asm"
.include "array.asm"
.include "var.asm"
.include "clock.asm"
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

; Each mode's drawing code (gset.inc): one source, assembled for each mode,
; 1 to 12, into a segment of its own, for the ROM's asset
; dialect-<label><letter>, which runs at GS_JT, between its variables
; (GV before it, and after it gset.inc GB), which are in no file.
; GS_FR_A to GS_FR_L: the frames it runs in, its variables too.
.for MODE, m in enumerate("ABCDEFGHIJKL", 1)
.segment DRAW{m}
.namespace gs{m}
.include "gset.inc"
.segment GW{m}
gb:     .bss    GB
.end
.assert gs{m}.gs_start == GS_JT, f"mode {MODE}'s code does not run at GS_JT"
GS_FR_{m} = (MODE{m}.end - GS_BASE + 255) // 256
.end

; SCREEN's table (gfx.asm), resident: each mode's pages and flags (gset.inc
; MFLAGS, bits 0-2, 6, 7), and in bits 3-5 its frames past GS_FR0, the
; fewest of any mode's.
GS_FR0 = min(GS_FR_A, GS_FR_B, GS_FR_C, GS_FR_D, GS_FR_E, GS_FR_F,
             GS_FR_G, GS_FR_H, GS_FR_I, GS_FR_J, GS_FR_K, GS_FR_L)
.segment HEADER
g_mtab:
.for m in "ABCDEFGHIJKL"
        .assert GS_FR_{m} - GS_FR0 < 8, "g_mtab: a mode's frames past GS_FR0 in 3 bits"
        .assert gs{m}.MFLAGS & $38 == 0, "g_mtab: bits 3-5 are the frames'"
        .byte   gs{m}.MFLAGS | ((GS_FR_{m} - GS_FR0) << 3)
.end

; The sound code (snd.asm): a segment of its own, SSZ, for the ROM's asset
; dialect-<label>z. snd.asm puts its variables in SVZ itself.
.segment SSZ
sn_start:
.include "snd.asm"

; The instruments.
.if DIALECT == 5
.include "gm.asm"
.end
