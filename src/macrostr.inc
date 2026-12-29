; macrostr.inc — the macro reader's characters: GW-BASIC's MACLNG
; (MACLNG.ASM) as DRAW's strings (gset.inc mc_go) and PLAY's, SFX's and
; INSTRUMENT's (snd.asm) are read; macroname.inc reads a name in them. One
; source, assembled in each mode's drawing code and in the sound code,
; which are read without each other, so neither can call the other's.
; The includer gives the string read: mr_ptr (a 64 KB address, 2 bytes,
; in zero page: the byte is read through it) and mr_len (the bytes
; left).

; mr_back — the character read goes back: one, not the end (snd.asm
; sn_back takes either). C kept. mr_fetch — A = the next character,
; spaces passed over, a byte of 96 up 32 less (a lower case letter its
; capital); Z=1 (A = 0) at the string's end. mr_fetchz — the same,
; Illegal function call at the end (mr_fc, which the includer's code may
; branch to). Y changed; X kept.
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
        phx
        ldx     #mr_ptr
        ldy     #0
        jsr     rd64            ; (string.asm)
        plx
        inc     mr_ptr
        bne     :+
        inc     mr_ptr+1
:
        cmp     #' '
        beq     mr_fetch
        cmp     #96             ; (Z=0)
        bcc     mr_rts
        sbc     #32
mr_rts: rts
