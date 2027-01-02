; Each mode's drawing code (gset.inc): one source, assembled for each mode,
; 1 to 12, in an overlay of its own (msbasic.asm), where MODE is its number,
; for the ROM's asset dialect-<label><letter>, which runs at GS_JT, between
; its variables (GV before it, and after it gset.inc GB), which are in no
; file. GS_FR_1 to GS_FR_12: the frames it runs in, its variables too.
.for n in range(1, 13)
.overlay mode{n}
MODE = n
.segment DRAW
.include "gset.inc"
.segment MODEVARS
gb:     GB
.end overlay mode{n}
.assert mode{n}.gs_start == GS_JT, f"mode {n}'s code does not run at GS_JT"
GS_FR_{n} = (mode{n} + sizeof(mode{n}) - GS_BASE + 255) // 256
; SCREEN's rule: 8 frames at least left to the pager past the mode's, while
; a group of statements runs too (a capped cache aside).
.assert CACHE_FRAMES or OV_LO - FR_FIRST - GS_FR_{n} >= 8, f"8 frames at least between mode {n} and the groups of statements"
.end for n

; SCREEN's table (gfx.asm), resident: each mode's pages and flags (gset.inc
; MFLAGS, bits 0-2, 6, 7), and in bits 3-5 its frames past GS_FR0, the
; fewest of any mode's.
GS_FR0 = min(GS_FR_1, GS_FR_2, GS_FR_3, GS_FR_4, GS_FR_5, GS_FR_6,
             GS_FR_7, GS_FR_8, GS_FR_9, GS_FR_10, GS_FR_11, GS_FR_12)
.segment HEADER
g_mtab:
.for n in range(1, 13)
        .assert GS_FR_{n} - GS_FR0 < 8, "g_mtab: a mode's frames past GS_FR0 in 3 bits"
        .assert mode{n}.MFLAGS & $38 == 0, "g_mtab: bits 3-5 are the frames'"
        .byte   mode{n}.MFLAGS | ((GS_FR_{n} - GS_FR0) << 3)
.end
