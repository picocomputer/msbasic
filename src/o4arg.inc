; o4arg.inc — o4_linx, o4_incarg and o4_put: AUTO's and RENUM's line
; numbers, put in the words at o4_words (resident data, typed.asm; so is
; o4_fndx, which auto_prompt uses). Assembled once in each overlay group
; that uses it (overlay.asm): OVB (AUTO: at global scope, typed.asm) and OVC
; (RENUM: .namespace ovc, typed.asm). Each copy needs LINSPC (linspc.inc)
; in the same scope.

; o4_linx — LINSPC, with LINNUM also put in the word at o4_words+X
; (RENUM's line numbers, and AUTO's). Returns A and the flags from CHRGOT.
o4_linx:
        phx
        jsr     LINSPC
        bra     o4_put

; o4_incarg — RENUM's increment (and AUTO's), after the ",": a line number,
; then the end of the statement, and not 0 (Illegal function call), put
; in the word at o4_words+X as o4_linx puts its own. Entered with A and C
; from CHRGET, as LINGET is: the caller's CHKCOM leaves them, and the LDX
; and JSR here keep them.
o4_incarg:
        phx
        jsr     LINGET
        jsr     CHKEND
        lda     LINNUM
        ora     LINNUM+1
        jeq     IQERR
o4_put: plx
        scr_drop SC_LC, lc_tok, 3       ; (no jump: LINGET's lc_ are dead)
        lda     LINNUM
        sta     o4_words,x
        lda     LINNUM+1
        sta     o4_words+1,x
        jmp     CHRGOT

