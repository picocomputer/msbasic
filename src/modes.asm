; Each mode's drawing code (gset.inc): one source, assembled for each mode,
; 1 to 12, in an overlay of its own, where MODE is its number (msbasic.asm),
; for the ROM's asset dialect-<label><letter>, which runs at GS_JT, between
; its variables (GV before it, and after it gset.inc GB), which are in no
; file. GS_FR_A to GS_FR_L: the frames it runs in, its variables too.
.for m in "ABCDEFGHIJKL"
.overlay mode{m}
.segment DRAW
.include "gset.inc"
.segment GW
gb:     .bss    GB
.end
.assert mode{m}.gs_start == GS_JT, f"mode {m}'s code does not run at GS_JT"
GS_FR_{m} = (mode{m}.end - GS_BASE + 255) // 256
; SCREEN's rule: 8 frames at least left to the pager past the mode's, while
; a group of statements runs too (a capped cache aside).
.assert CACHE_FRAMES or OV_LO - FR_FIRST - GS_FR_{m} >= 8, f"8 frames at least between mode {m} and the groups of statements"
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
        .assert mode{m}.MFLAGS & $38 == 0, "g_mtab: bits 3-5 are the frames'"
        .byte   mode{m}.MFLAGS | ((GS_FR_{m} - GS_FR0) << 3)
.end
