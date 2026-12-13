.segment "CODE"

; RND(X), and RND alone, which is RND(1) (BASIC-80 5.0; GW-BASIC's ISFUN
; and RNDMON, GWEVAL.ASM 902-913, MATH1.ASM 2583-2592; decision
; "Remaining questions settled by the split rule": both dialects).
; A: the character after the name.
;
; Dialect 4 keeps the Altair generator. Dialect 5 has GW-BASIC 3.23's,
; with RANDOMIZE (decision 151, item 14). Both are seeded from the OS
; at start-up (init.s), so a program that never seeds does not repeat.

.if DIALECT = 4

CONRND1:
        .byte   $98,$35,$44,$7A
CONRND2:
        .byte   $68,$28,$B1,$46

RND_FN:
        cmp     #'('
        beq     :+
        lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     LOAD_FAC_FROM_YA
        bra     RND
:       jsr     PARCHK
        jsr     CHKNUM
        jsr     FRCFLT          ; RND(X%): as a single
.if DOUBLES
        jsr     FRCSNG          ; RND(X#): the nearest single
.endif
RND:
        jsr     SIGN
        tax
        bmi     L3F01
        lda     #<RNDSEED
        ldy     #>RNDSEED
        jsr     LOAD_FAC_FROM_YA
        txa
        beq     rnd_below1      ; RND(0): the last number again
        ; The sequence is Altair BASIC's: the product is not rounded
        ; before the add, nor the sum before the bytes are moved, and the
        ; seed is rounded half up (fp_sticky set: a half bit always counts
        ; as more than half), not to even as arithmetic is.
        lda     #<CONRND1       ; (FLAGS: LOAD_ARG_FROM_YA ends with lda
        ldy     #>CONRND1       ; FAC, the Z that FMULX and FADDX test)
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
        jsr     STORE_FAC_AT_YX_ROUNDED
        ; The rounding can carry up to exactly 1 (decision "Maths audit
        ; fixes"): RND then gives the largest single below 1, and the
        ; seed stays 1, so the sequence is still Altair BASIC's.
rnd_below1:
        lda     FAC
        cmp     #$81
        bne     @rts            ; below 1 (a seed is never above)
        dec     FAC
        lda     #$FF
        sta     FAC+1
        sta     FAC+2
        sta     FAC+3
@rts:   rts

.else

; GW-BASIC 3.23's generator ($RND, MATH2.ASM 1654-1735): a 24-bit
; linear congruential one, X = (X*214013 + 2531011) mod 2^24, and the
; number is X/2^24. RNDSEED holds X, low byte first.
; - RND(X) for X > 0, and RND alone: the next number.
; - RND(0): the last number again.
; - RND(X) for X < 0: X becomes the 24-bit mantissa of the single X, its
;   top bit set (so RND(-1) and RND(-.5) are the same), then the next.
; Checked digit for digit against GW-BASIC 3.23.
;
; RANDOMIZE takes a 16-bit N. It keeps only X's low byte, steps once,
; then adds N*&H43FD00 (the model PC-BASIC worked out, which GW-BASIC
; 3.23 matches). So two RANDOMIZE 5 in a row give different numbers,
; as in GW-BASIC, and the numbers depend on X's low byte.
;
; GW-BASIC sets X back to its start value, &H4FC752, whenever the
; variables are cleared (CLEARC: RUN, CLEAR, NEW, LOAD, a line typed).
; So does CLEARC here (rnd_clear), but the start value's top two bytes
; come from the OS at start-up (init.s); its low byte is GW-BASIC's, so
; RANDOMIZE N after a RUN gives GW-BASIC's numbers.

RND_LOW         = $52                   ; the low byte of GW-BASIC's
                                        ; start value, &H4FC752
rnd_start:      .res 2                  ; the start value's top two
                                        ; bytes, from the OS (init.s)

; rnd_clear — X = the start value (CLEARC).
rnd_clear:
        lda     #RND_LOW
        sta     RNDSEED
        lda     rnd_start
        sta     RNDSEED+1
        lda     rnd_start+1
        sta     RNDSEED+2
        rts

RND_FN:
        cmp     #'('
        bne     @next                   ; RND alone: the next number
        jsr     PARCHK
        jsr     CHKNUM
        jsr     FRCFLT                  ; RND(X%): as a single
.if DOUBLES
        jsr     FRCSNG                  ; RND(X#): the nearest single, as
.endif                                  ; GW-BASIC 3.23 has it
        lda     FAC
        beq     @value                  ; RND(0): the last number again
        bit     FACSIGN
        bpl     @next
        jsr     ROUND_FAC               ; the single X's mantissa
        lda     FAC+3
        sta     RNDSEED
        lda     FAC+2
        sta     RNDSEED+1
        lda     FAC+1
        sta     RNDSEED+2
@next:  jsr     rnd_step
@value: lda     RNDSEED+2               ; X/2^24
        sta     FAC+1
        lda     RNDSEED+1
        sta     FAC+2
        lda     RNDSEED
        sta     FAC+3
        stz     FACEXTENSION
        stz     FACSIGN
        lda     #$80
        sta     FAC
        jmp     NORMALIZE_FAC2

; ----------------------------------------------------------------------------
; "RANDOMIZE" STATEMENT, as GW-BASIC 3.23:
;   RANDOMIZE n   n any number. GW-BASIC takes the bytes of n as it is
;                 stored, by its type (decision "Integers stay integers
;                 in expressions"): an integer (RANDOMIZE 5, B%) is N
;                 itself; a single (5!, 1.0, A, 2.5*2) gives N from its
;                 bytes (m3 m2 m1 exp, sign in m1): low (m1 xor m3), high
;                 (exp xor m2); 0 is 0. A string is Illegal function
;                 call. A double (5D) gives N from its first 4 bytes as
;                 a single's.
;   RANDOMIZE     prints "Random number seed (-32768 to 32767)", with no
;                 "?", and reads a line. A reply that is not one number
;                 (abc, 5,6, 12abc) asks again with no message; an empty
;                 one is 0. The number is rounded to an integer; one
;                 outside the range (40000) asks again with no message,
;                 as keyboard INPUT asks again (batch F).
;                 Ctrl-C is a Break, and CONT asks again.
; ----------------------------------------------------------------------------
RANDOMIZE:
        beq     @ask
        jsr     FRMTYP
        bit     VALTYP
        jmi     IQERR
        lda     VALTYP
        cmp     #VT_INT
        bne     :+
        lda     FAC_LAST        ; an integer: N
        ldy     FAC_LAST-1
        bra     @seed
:
.if DOUBLES
        cmp     #VT_DBL         ; a double: N from its first 4 bytes as
        beq     :+              ; they are, a single's bytes cut off, not
        jsr     ROUND_FAC       ; rounded (GW-BASIC 3.23)
:
.else
        jsr     ROUND_FAC
.endif
        stz     VALTYP
        lda     FAC
        tay                     ; 0: N is 0
        beq     @seed
        jsr     rnd_bytes
        bra     @seed
@ask:   lda     #<QT_RND_SEED
        ldy     #>QT_RND_SEED
        jsr     STROUT
        jsr     INLIN                   ; X/Y = INBUF-1
        cmp     #$03                    ; Ctrl-C
        bne     :+
        sec
        jmp     CONTROL_C_TYPED
:       lda     TXTPTR+1                ; read the reply as a number
        pha
        lda     TXTPTR
        pha
        stx     TXTPTR
        sty     TXTPTR+1
        jsr     CHRGET
        ldx     #FM_ODD                 ; to be rounded to an integer
        jsr     FIN
.if !DOUBLES
        ; FLAG: FITRND below reads VALTYP (VT_INT: FAC an integer). The S
        ; builds' FIN leaves VALTYP as it was (the D builds' sets it, 0
        ; here); this STROUT used to make it $FF (a string temporary),
        ; but STROUT takes none now, so a comparison's VT_INT before the
        ; prompt (IF N<3 THEN, back to RANDOMIZE) would reach FITRND.
        stz     VALTYP                  ; FIN made a single
.endif
        jsr     CHRGOT
        tax                             ; 0: the reply ended there
        pla
        sta     TXTPTR
        pla
        sta     TXTPTR+1
        txa
        bne     @ask
        jsr     FITRND                  ; out of range (40000): asked again
        bcs     @ask
        lda     FAC_LAST
        ldy     FAC_LAST-1
@seed:  pha                             ; N
        phy
        stz     RNDSEED+1               ; X's low byte, stepped
        stz     RNDSEED+2
        jsr     rnd_step
        ply
        pla
        sta     ARG+1
        sty     ARG+2
        ldx     #rnd_k_step - rnd_k
        jsr     rnd_mul                 ; + N*&H43FD00; its low byte is 0
        clc
        lda     FAC+2
        adc     RNDSEED+1
        sta     RNDSEED+1
        lda     FAC+3
        adc     RNDSEED+2
        sta     RNDSEED+2
        rts

QT_RND_SEED:
        .byte   "Random number seed (-32768 to 32767)",0

; rnd_bytes — RANDOMIZE n's N for the single (or double) in FAC, not 0:
; A low, Y high.
rnd_bytes:
        lda     FAC+1                   ; m1 with the sign in bit 7
        asl     a
        asl     FACSIGN
        ror     a
        eor     FAC+3                   ; low: m1 xor m3
        pha
        lda     FAC                     ; high: exp xor m2
        eor     FAC+2
        tay
        pla
        rts

; rnd_step — X = (X*214013 + 2531011) mod 2^24.
rnd_step:
        ldx     #2
:       lda     RNDSEED,x
        sta     ARG+1,x
        dex
        bpl     :-
        ldx     #rnd_k_mul - rnd_k
        jsr     rnd_mul
        clc
        lda     FAC+1
        adc     #<2531011
        sta     RNDSEED
        lda     FAC+2
        adc     #>2531011
        sta     RNDSEED+1
        lda     FAC+3
        adc     #^2531011
        sta     RNDSEED+2
        rts

; rnd_mul — FAC+1..FAC+3 = ARG+1..ARG+3 times the 3-byte constant at
; rnd_k+X, mod 2^24; all low byte first. FAC holds the constant's bits as
; they are shifted out. ARG is lost.
rnd_mul:
        stz     FAC+1
        stz     FAC+2
        stz     FAC+3
        ldy     #3
@byte:  lda     rnd_k,x
        sta     FAC
        inx
        phy
        ldy     #8
@bit:   lsr     FAC
        bcc     @shift
        clc
        lda     FAC+1
        adc     ARG+1
        sta     FAC+1
        lda     FAC+2
        adc     ARG+2
        sta     FAC+2
        lda     FAC+3
        adc     ARG+3
        sta     FAC+3
@shift: asl     ARG+1
        rol     ARG+2
        rol     ARG+3
        dey
        bne     @bit
        ply
        dey
        bne     @byte
        rts

rnd_k:
rnd_k_mul:
        .faraddr 214013
rnd_k_step:
        .faraddr $43FD00

.endif
