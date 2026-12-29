; autonum.inc — ln_first, ln_step and ln_store: AUTO's and RENUM's line
; numbers, put in the words at ln_words (resident data, typed.asm; so is
; ln_word_find, which auto_prompt uses). Assembled once in each overlay group
; that uses it (overlay.asm): OVB (AUTO: at global scope, typed.asm) and OVC
; (RENUM: .namespace ovc, typed.asm). Each copy needs LINSPC (linenum.inc)
; in the same scope.

; ln_first — LINSPC, with LINNUM also put in the word at ln_words+X
; (RENUM's line numbers, and AUTO's). Returns A and the flags from CHRGOT.
ln_first:
        phx
        jsr     LINSPC
        bra     ln_store

; ln_step — RENUM's increment (and AUTO's), after the ",": a line number,
; then the end of the statement, and not 0 (Illegal function call), put
; in the word at ln_words+X as ln_first puts its own. Entered with A and C
; from CHRGET, as LINGET is: the caller's CHKCOM leaves them, and the LDX
; and JSR here keep them.
ln_step:
        phx
        jsr     LINGET
        jsr     CHKEND
        lda     LINNUM
        ora     LINNUM+1
        jeq     IQERR
ln_store: plx
        scr_drop SC_LC, lc_tok, 3       ; (no jump: LINGET's lc_ are dead)
        lda     LINNUM
        sta     ln_words,x
        lda     LINNUM+1
        sta     ln_words+1,x
        jmp     CHRGOT

