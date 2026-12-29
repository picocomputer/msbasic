; listrange.inc — list_scan, LIST's range, and the rest of LIST's
; argument helpers (list_all, list_tail). Assembled once in
; each overlay group that uses it (overlay.asm): OVB (LIST, SAVE: at
; global scope, program.asm) and OVA (DELETE's dl_range, CHAIN's DELETE:
; inside .namespace ova, typed.asm). Each copy needs LINSPC (linenum.inc)
; and LS_ALL in the same scope: 1 with list_all, 0 without (dl_range takes
; no range that starts with a "," or has nothing in it).

; list_scan — LIST's range: LOWTR the first line to list, LINNUM the
; last number. Returns A and Z as CHRGOT at its end (Z=1: the end of
; the statement); after the range there may be nothing else, but a ","
; (Z=0). X changed.
list_scan:
.if LS_ALL
        beq     list_all
.end
        cmp     #LINCON
        beq     ls_range
        cmp     #'.'                    ; the current line
        beq     ls_range
        cmp     #TOKEN_MINUS
        beq     ls_range
.if LS_ALL
        cmp     #','
        beq     list_all
.end
ls_syn:
        jmp     SYNERR
ls_range:
        jsr     LINSPC
        scr_drop SC_LC, lc_tok, 3       ; (no jump: LINGET's lc_ are dead)
        jsr     FNDLIN
        lda     (TXTPTR)
        cmp     #TOKEN_MINUS
        bne     ls_end                  ; one line
        jsr     CHRGET
        beq     list_tail               ; n-: to the end
        cmp     #','
        beq     list_tail
        jsr     LINSPC
        scr_drop SC_LC, lc_tok, 3
ls_end:
        jsr     CHRGOT
        beq     ls_rts
        cmp     #','
        bne     ls_syn
        tax                             ; Z=0
ls_rts:
        rts
.if LS_ALL
list_all:
        stz     LINNUM
        stz     LINNUM+1
        jsr     FNDLIN
.end
list_tail:
        lda     #$FF
        sta     LINNUM
        sta     LINNUM+1
        bra     ls_end
