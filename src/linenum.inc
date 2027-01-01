; linenum.inc — LINSPC, LINGET with "." for the current line. Assembled
; once in each overlay group that uses it (overlay.asm): program (list_scan,
; AUTO's ln_first: typed.asm), chaining (DELETE's list_scan: typed.asm) and
; renumber (RENUM's ln_first: typed.asm).

; ------------------------------------------------------------
; LINSPC — LINGET that also takes "." for the current line (GW-BASIC's
; LINSPC, GWMAIN.ASM 1944-1955). Entered as LINGET is, with A and C from
; CHRGET. Returns LINNUM; with ".", A and the flags from CHRGET.
; ------------------------------------------------------------
LINSPC:
        cmp     #'.'
        bne     @get
        lda     dot
        sta     LINNUM
        lda     dot+1
        sta     LINNUM+1
        jmp     CHRGET
@get:   jsr     CHRGOT
        jmp     LINGET

