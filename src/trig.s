.segment "CODE"

SIN_COS_TAN_ATN:
; ----------------------------------------------------------------------------
; SIN, COS AND TAN, AS GW-BASIC'S (MATH1.ASM, $SIN, $COS, $TAN AND RR):
; the angle is reduced as a fraction of a circle, X * 1/(2*PI). A single
; is multiplied by GW-BASIC's 56-bit constant $IN2PI, the product rounded
; to 56 bits, as GW-BASIC's double product, so SIN(1E5) is the sine of
; 100000 itself, COS of the single nearest PI/2 is not 0, and an X so big
; that no fraction is left (1E18) gives SIN 0 and COS 1. A double (the D
; builds, decision "Maths functions in double precision") is multiplied
; by 128 bits of 1/(2*PI), the product kept whole. The fraction's quarter
; of the circle sets the sign and folds it to 0 to 1/4, which is then
; rounded to the precision in use for the series (Hart 3341, POLY_SIN;
; a double's minimax POLY_SIN_D); below 2^-12 (a double's 2^-30) it is
; just times 2*PI. SIN of X below 2^-10 (a double's 2^-27) is X. The
; numbers are in mathfn.s's g_ primitives (see there).
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; "COS" FUNCTION
; ----------------------------------------------------------------------------
COS:
        lda     #$40            ; a quarter circle on
        bra     trig_reduce

; ----------------------------------------------------------------------------
; "SIN" FUNCTION
; ----------------------------------------------------------------------------
SIN:
        lda     #$77            ; X below 2^-10 (2^-27; or 0): X
.if DOUBLES
        bit     VALTYP
        bvc     :+
        lda     #$66
:
.endif
        cmp     FAC
        beq     :+
        bcs     @rts
:       lda     FACSIGN
        pha
        lda     #$00
        jsr     trig_reduce
        pla
        bpl     @rts
        jmp     NEGOP           ; SIN(-X) = -SIN(X)
@rts:   rts

; ----------------------------------------------------------------------------
; "TAN" FUNCTION: SIN(X) / COS(X)
; ----------------------------------------------------------------------------
TAN:
        ldx     #<trig_x
        ldy     #>trig_x
        jsr     g_st
        jsr     SIN
        ldx     #<trig_s
        ldy     #>trig_s
        jsr     g_st
        lda     #<trig_x
        ldy     #>trig_x
        jsr     g_ldf
        jsr     COS
        lda     #<trig_s
        ldy     #>trig_s
        jsr     g_lda
        jsr     g_div
        jmp     g_round

; ----------------------------------------------------------------------------
; trig_reduce — FAC = SIN(2*PI*(F + A/256)), F the fraction of |FAC| /
; (2*PI): A = 0 for SIN, $40 (a quarter) for COS. trig_p holds the
; product of the mantissa (N bytes) and the constant (trig_cc, C bytes),
; P bytes, the binary point before trig_p. Its numbers are in mathfn.s.
; ----------------------------------------------------------------------------
trig_reduce:
        sta     trig_add
        jsr     g_round
        ldx     #MANTISSA_BYTES ; a single: 3 bytes by GW-BASIC's 7
        ldy     #7
.if DOUBLES
        bit     VALTYP
        bvc     :+
        ldx     #DMB            ; a double: 7 by 16
        ldy     #16
:
.endif
        stx     trig_n
        sty     trig_lc
        txa
        clc
        adc     trig_lc
        sta     trig_lp
        dey                     ; the constant into trig_cc
@const: lda     trig_c,y
.if DOUBLES
        cpx     #DMB
        bne     :+
        lda     trig_cd,y
:
.endif
        sta     trig_cc,y
        dey
        bpl     @const
        ldx     #TRIG_P-1
:       stz     trig_p,x
        dex
        bpl     :-
        lda     FAC
        sta     trig_e
        jeq     @frac           ; 0: the fraction is 0
        lda     trig_n          ; P = m * C, 8N by 8C bits
        asl     a
        asl     a
        asl     a
        sta     trig_t
@mbit:  jsr     trig_shl
        ldx     trig_n          ; the mantissa's next bit
        asl     FAC,x
:       dex
        beq     :+
        rol     FAC,x
        bra     :-
:       bcc     @next
        ldy     trig_lc         ; C added at P's end
        dey
        ldx     trig_lp
        dex
        clc
:       lda     trig_p,x
        adc     trig_cc,y
        sta     trig_p,x
        dex
        dey
        bpl     :-
        bcc     @next
:       inc     trig_p,x        ; carried on up
        bne     @next
        dex
        bpl     :-
@next:  dec     trig_t
        bne     @mbit
.if DOUBLES
        bit     VALTYP
        bvs     @shift          ; a double's product is kept whole
.endif
        ; A single's is rounded to 56 bits, as the double product: drop
        ; the low 24 bits (the top bit set) or 23.
        lda     #$80            ; the half to add, the bits to keep
        ldx     #$00
        bit     trig_p
        bmi     :+
        lsr     a
        ldx     #$80
:       clc
        adc     trig_p+7
        sta     trig_p+7
        bcc     @mask
        ldy     #6
:       lda     trig_p,y
        inc     a
        sta     trig_p,y
        bne     @mask
        dey
        bpl     :-
@mask:  txa
        and     trig_p+7
        sta     trig_p+7
        stz     trig_p+8
        stz     trig_p+9
@shift: ; X * 1/(2*PI) = P * 2^(e-$82-8P): the fraction is P moved
        ; e-$82 places to the left (the whole part dropped), or right.
        lda     trig_lp
        asl     a
        asl     a
        asl     a
        sta     trig_t          ; P's bits
        lda     trig_e
        sec
        sbc     #$82
        beq     @frac
        bcc     @right
        cmp     trig_t
        bcs     @zero
        tay
@left:  jsr     trig_shl
        dey
        bne     @left
        bra     @frac
@right: eor     #$FF            ; -(e-$82) places
        inc     a
        cmp     trig_t
        bcs     @zero
        tay
@rshift:
        ldx     #0
        lda     trig_lp
        sta     trig_t
        clc
:       ror     trig_p,x
        inx
        dec     trig_t
        bne     :-
        dey
        bne     @rshift
        bra     @frac
@zero:  ldx     #TRIG_P-1
:       stz     trig_p,x
        dex
        bpl     :-
@frac:  lda     trig_p          ; F + A/256, its quarter (bits 7 and 6)
        clc
        adc     trig_add
        sta     trig_q
        and     #$3F
        sta     trig_p
        bit     trig_q
        bvc     @fold
        ldx     trig_lp         ; quarter 1 or 3: 1/4 - the rest
        dex
        sec
:       lda     #$00
        sbc     trig_p,x
        sta     trig_p,x
        dex
        bpl     :-
        lda     trig_p
        clc
        adc     #$40
        sta     trig_p
@fold:  ; FAC = the fraction, 0 to 1/4, rounded to the precision in use
        lda     #$80
        sta     FAC
        lda     trig_lp
        asl     a
        asl     a
        asl     a
        tay
@norm:  bit     trig_p
        bmi     @round
        jsr     trig_shl
        dec     FAC
        dey
        bne     @norm
        jmp     ZERO_FAC        ; 0: SIN 0
@round: ldx     trig_n          ; the mantissa, FACEXTENSION, and
:       lda     trig_p-1,x      ; anything below: fp_sticky
        sta     FAC,x
        dex
        bne     :-
        ldx     trig_n
        lda     trig_p,x
        sta     FACEXTENSION
        lda     #$00
:       inx
        cpx     trig_lp
        bcs     :+
        ora     trig_p,x
        bra     :-
:       sta     fp_sticky
        stz     FACSIGN
        jsr     g_round
        lda     #$74            ; small: times 2*PI
.if DOUBLES
        bit     VALTYP
        bvc     :+
        lda     #$63
:
.endif
        cmp     FAC
        beq     @poly
        bcc     @poly
        ldk     KS_PI_DOUB
        jsr     g_mulk
        jsr     g_round
        bra     @sign
@poly:  ldpoly  POLY_SIN, POLY_SIN_D
        jsr     g_polyodd
@sign:  bit     trig_q          ; quarters 2 and 3: negative
        bpl     :+
        jmp     NEGOP
:       rts

; trig_shl — P one bit left.
trig_shl:
        ldx     trig_lp
        dex
        asl     trig_p,x
:       dex
        bmi     @rts
        rol     trig_p,x
        bra     :-
@rts:   rts

; GW-BASIC's $IN2PI, 1/(2*PI), its 56 bits of mantissa, top first.
trig_c:
        .byte   $A2,$F9,$83,$6E,$4E,$44,$0B
.if DOUBLES
; 1/(2*PI) to 128 bits, top first, for doubles.
trig_cd:
        .byte   $A2,$F9,$83,$6E,$4E,$44,$15,$29
        .byte   $FC,$27,$57,$D1,$F5,$34,$DD,$C1
.endif

; ----------------------------------------------------------------------------
POLY_SIN:
        .byte   $04,$86,$1E,$D7,$FB,$87,$99,$26
        .byte   $65,$87,$23,$34,$58,$86,$A5,$5D
        .byte   $E1,$83,$49,$0F,$DB
.if DOUBLES
; SIN(2*PI*F)/F = P(F^2), F from 0 to 1/4: minimax, the error with the
; coefficients rounded under 2^-57.
POLY_SIN_D:
        .byte   $08
        .byte   $7D,$4E,$8D,$C3,$E0,$CE,$96,$9F
        .byte   $80,$B7,$BC,$BB,$8B,$EE,$0F,$54
        .byte   $82,$74,$79,$AF,$4E,$D9,$C9,$C7
        .byte   $84,$F1,$83,$A6,$EE,$8F,$6B,$93
        .byte   $86,$28,$3C,$1A,$42,$8C,$87,$E1
        .byte   $87,$99,$69,$66,$73,$13,$AA,$18
        .byte   $87,$23,$35,$E3,$3B,$AD,$53,$6F
        .byte   $86,$A5,$5D,$E7,$31,$2D,$F2,$91
        .byte   $83,$49,$0F,$DA,$A2,$21,$68,$C2
.endif

; ----------------------------------------------------------------------------
; "ATN" FUNCTION, as GW-BASIC's $ATAN (MATH1.ASM): ATN(-X) = -ATN(X);
; above 1, ATN(X) = PI/2 - ATN(1/X); above TAN(PI/12), ATN(X) = PI/6 +
; ATN((X*SQR(3)-1)/(X+SQR(3))); then, X up to TAN(PI/12), Hart #4940's
; odd polynomial, X*P(X^2) (a double's minimax ATN_D2).
; ----------------------------------------------------------------------------
ATN:
        lda     FACSIGN
        pha
        stz     FACSIGN
        lda     FAC
        pha
        cmp     #$81
        bcc     @le1            ; below 1
        ldk     KS_ONE          ; 1/X
        jsr     g_ldak
        jsr     g_div
        jsr     g_round
@le1:   ldk     KS_TAN_PI12
        jsr     g_cmpk
        pha                     ; $FF: X below TAN(PI/12)
        bmi     @poly
        ldx     #<trig_x
        ldy     #>trig_x
        jsr     g_st
        ldk     KS_SQR3         ; X*SQR(3)-1
        jsr     g_mulk
        ldk     KS_MONE
        jsr     g_addk
        jsr     g_round
        ldx     #<trig_s
        ldy     #>trig_s
        jsr     g_st
        lda     #<trig_x        ; X+SQR(3)
        ldy     #>trig_x
        jsr     g_ldf
        ldk     KS_SQR3
        jsr     g_addk
        jsr     g_round
        lda     #<trig_s
        ldy     #>trig_s
        jsr     g_lda
        jsr     g_div
        jsr     g_round
@poly:  ldpoly  ATN_C2, ATN_D2
        jsr     g_polyodd
        pla
        bmi     :+
        ldk     KS_PI_SIXTH     ; + PI/6
        jsr     g_addk
        jsr     g_round
:       pla
        cmp     #$81
        bcc     :+
        ldk     KS_PI_HALF      ; PI/2 - it
        jsr     g_ldak
        jsr     g_sub
        jsr     g_round
:       pla
        bpl     :+
        jmp     NEGOP
:       rts

; GW-BASIC's $ATNC2 (MATH1.ASM), Hart #4940.
ATN_C2:
        .byte   $03
        .byte   $7E,$83,$35,$62         ; -.1281333
        .byte   $7E,$4C,$24,$50         ; .1993573
        .byte   $7F,$AA,$A9,$79         ; -.3333324
        .byte   $81,$00,$00,$00         ; 1
.if DOUBLES
; ATN(X)/X = P(X^2), X up to TAN(PI/12): minimax, the error under 2^-60.
ATN_D2:
        .byte   $09
        .byte   $7C,$9D,$1C,$FE,$B9,$AA,$6D,$7A
        .byte   $7C,$68,$91,$B0,$50,$5A,$3F,$32
        .byte   $7D,$88,$30,$DC,$8F,$95,$57,$A6
        .byte   $7D,$1D,$85,$74,$CA,$43,$91,$34
        .byte   $7D,$BA,$2E,$68,$96,$57,$04,$A6
        .byte   $7D,$63,$8E,$38,$38,$97,$7E,$5A
        .byte   $7E,$92,$49,$24,$91,$59,$20,$8A
        .byte   $7E,$4C,$CC,$CC,$CC,$CB,$76,$18
        .byte   $7F,$AA,$AA,$AA,$AA,$AA,$AA,$4C
        .byte   $81,$00,$00,$00,$00,$00,$00,$00
.endif
