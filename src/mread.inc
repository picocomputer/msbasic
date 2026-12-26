; mread.inc — the macro reader's characters: GW-BASIC's MACLNG
; (MACLNG.ASM) as DRAW's strings (gset.s mc_go) and PLAY's, SFX's and
; INSTRUMENT's (snd.s) are read; mname.inc reads a name in them. One
; source, assembled in each mode's drawing code and in the sound code,
; which are read without each other, so neither can call the other's.
; The includer gives the string read: mr_ptr (a 64 KB address, 2 bytes)
; and mr_len (the bytes left). One that has mr_ptr in zero page says so
; (MR_ZP, defined before this is included: snd.s), and the byte is read
; through it; else through INDEX.

; mr_back — the character read goes back: one, not the end (snd.s
; sn_back takes either). C kept. mr_fetch — A = the next character,
; spaces passed over, a byte of 96 up 32 less (a lower case letter its
; capital); Z=1 (A = 0) at the string's end. mr_fetchz — the same,
; Illegal function call at the end (mr_fc, which the includer's code may
; branch to). Y changed, and INDEX but with MR_ZP; X kept.
mr_back:
        inc     mr_len
        lda     mr_ptr
        bne     :+
        dec     mr_ptr+1
:       dec     mr_ptr
        rts
mr_fetchz:
        jsr     mr_fetch
        bne     mr_rts
mr_fc:  jmp     IQERR
mr_fetch:
        lda     mr_len
        beq     mr_rts
        dec     mr_len
.ifdef MR_ZP
        phx
        ldx     #mr_ptr
        ldy     #0
        jsr     rd64            ; (string.s)
        plx
        inc     mr_ptr
        bne     :+
        inc     mr_ptr+1
:
.else
        lda     mr_ptr
        sta     INDEX
        lda     mr_ptr+1
        sta     INDEX+1
        inc     mr_ptr
        bne     :+
        inc     mr_ptr+1
:       ldy     #0
        jsr     idx_rd          ; (string.s)
.endif
        cmp     #' '
        beq     mr_fetch
        cmp     #96             ; (Z=0)
        bcc     mr_rts
        sbc     #32
mr_rts: rts
