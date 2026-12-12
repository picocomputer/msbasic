.segment "CODE"

CONRND1:
        .byte   $98,$35,$44,$7A
CONRND2:
        .byte   $68,$28,$B1,$46

; RND(X), and RND alone, which is RND(1) (BASIC-80 5.0; GW-BASIC's ISFUN
; and RNDMON, GWEVAL.ASM 902-913, MATH1.ASM 2583-2592; decision
; "Remaining questions settled by the split rule": both dialects).
; A: the character after the name.
RND_FN:
        cmp     #'('
        beq     :+
        lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     LOAD_FAC_FROM_YA
        bra     RND
:       jsr     PARCHK
        jsr     CHKNUM
RND:
        jsr     SIGN
        tax
        bmi     L3F01
        lda     #<RNDSEED
        ldy     #>RNDSEED
        jsr     LOAD_FAC_FROM_YA
        txa
        bne     :+
        rts                     ; RND(0): the last number again
:
        ; The sequence is Altair BASIC's: the product is not rounded
        ; before the add, nor the sum before the bytes are moved, and the
        ; seed is rounded half up (fp_sticky set: a half bit always counts
        ; as more than half), not to even as arithmetic is.
        lda     #<CONRND1
        ldy     #>CONRND1
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULX
        lda     #<CONRND2
        ldy     #>CONRND2
        jsr     LOAD_ARG_FROM_YA
        jsr     FADDX
L3F01:
        ldx     FAC_LAST
        lda     FAC+1
        sta     FAC_LAST
        stx     FAC+1
        stz     FACSIGN
        lda     FAC
        sta     FACEXTENSION
        lda     #$80
        sta     FAC
        jsr     NORMALIZE_FAC2
        lda     #$01            ; round half up
        sta     fp_sticky
        ldx     #<RNDSEED
        ldy     #>RNDSEED
GOMOVMF:
        jmp     STORE_FAC_AT_YX_ROUNDED
