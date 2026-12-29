; lscan.inc — list_scan, LIST's range, and the rest of LIST's
; argument helpers (list_all, list_tail, hop_CHRGOT). Assembled once in
; each overlay group that uses it (overlay.asm): OVB (LIST, SAVE: at
; global scope, program.asm) and OVA (DELETE's dl_range, CHAIN's DELETE:
; inside .namespace ova, typed.asm). Each copy needs LINSPC (linspc.inc)
; in the same scope.

; list_scan — LIST's range: LOWTR the first line to list, LINNUM the
; last number. Returns A and Z from CHRGOT at its end (Z=1: the end of
; the statement); after the range there may be nothing else, but a ","
; (Z=0).
list_scan:
        bcc     @range
        beq     list_all
        cmp     #LINCON
        beq     @range
        cmp     #'.'                    ; the current line
        beq     @range
        cmp     #TOKEN_MINUS
        beq     @range
        cmp     #','
        beq     list_all
        jmp     SYNERR
@range: jsr     LINSPC
        scr_drop SC_LC, lc_tok, 3       ; (no jump: LINGET's lc_ are dead)
        jsr     FNDLIN
        jsr     CHRGOT
        cmp     #TOKEN_MINUS
        bne     @end                    ; one line
        jsr     CHRGET
        beq     list_tail               ; n-: to the end
        cmp     #','
        beq     list_tail
        jsr     LINSPC
        scr_drop SC_LC, lc_tok, 3
@end:   jsr     CHRGOT
        beq     @rts
        cmp     #','
        beq     hop_CHRGOT              ; Z=0
        jmp     SYNERR
@rts:   rts
list_all:
        stz     LINNUM
        stz     LINNUM+1
        jsr     FNDLIN
list_tail:
        lda     #$FF
        sta     LINNUM
        sta     LINNUM+1
hop_CHRGOT:
        jmp     CHRGOT
