.segment "CODE"

SIN_COS_TAN_ATN:
; ----------------------------------------------------------------------------
; SIN, COS AND TAN, AS GW-BASIC'S (MATH1.ASM, $SIN, $COS, $TAN AND RR):
; the angle is reduced as a fraction of a circle in double precision,
; X * 1/(2*PI) with GW-BASIC's 56-bit constant $IN2PI, the product
; rounded to 56 bits, so SIN(1E5) is the sine of 100000 itself, COS of
; the single nearest PI/2 is not 0, and an X so big that no fraction is
; left (1E18) gives SIN 0 and COS 1. The fraction's quarter of the circle
; sets the sign and folds it to 0 to 1/4, which is then rounded to single
; for the series (Hart 3341, POLY_SIN); below 2^-12 it is just times
; 2*PI. SIN of X below 2^-10 is X.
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
        lda     FAC
        cmp     #$77
        bcc     @rts            ; X below 2^-10 (or 0): X
        lda     FACSIGN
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
        jsr     STORE_FAC_AT_YX_ROUNDED
        jsr     SIN
        ldx     #<trig_s
        ldy     #>trig_s
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #<trig_x
        ldy     #>trig_x
        jsr     LOAD_FAC_FROM_YA
        jsr     COS
        lda     #<trig_s
        ldy     #>trig_s
        jmp     FDIV

; ----------------------------------------------------------------------------
; trig_reduce — FAC = SIN(2*PI*(F + A/256)), F the fraction of |FAC| /
; (2*PI): A = 0 for SIN, $40 (a quarter) for COS. trig_p holds the 80
; bits of the fraction, the binary point before trig_p.
; ----------------------------------------------------------------------------
trig_reduce:
        sta     trig_add
        jsr     ROUND_FAC
        ldx     #9
:       stz     trig_p,x
        dex
        bpl     :-
        lda     FAC
        sta     trig_e
        jeq     @frac           ; 0: the fraction is 0
        ldy     #24             ; P = m * C, 24 by 56 bits
@mbit:  ldx     #9
        clc
:       rol     trig_p,x
        dex
        bpl     :-
        asl     FAC+3
        rol     FAC+2
        rol     FAC+1
        bcc     @next
        ldx     #6
        clc
:       lda     trig_p+3,x
        adc     trig_c,x
        sta     trig_p+3,x
        dex
        bpl     :-
        bcc     @next
        ldx     #2
:       inc     trig_p,x
        bne     @next
        dex
        bpl     :-
@next:  dey
        bne     @mbit
        ; Rounded to 56 bits, as the double product: drop the low 24 bits
        ; (the top bit set) or 23.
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
        ; X * 1/(2*PI) = P * 2^(e-$82-80): the fraction is P moved
        ; e-$82 places to the left (the whole part dropped), or right.
        lda     trig_e
        sec
        sbc     #$82
        beq     @frac
        bcc     @right
        cmp     #80
        bcs     @zero
        tay
@left:  ldx     #9
        clc
:       rol     trig_p,x
        dex
        bpl     :-
        dey
        bne     @left
        bra     @frac
@right: eor     #$FF            ; -(e-$82) places
        inc     a
        cmp     #80
        bcs     @zero
        tay
@rshift:
        ldx     #<-10
        clc
:       ror     trig_p+10-256,x
        inx
        bne     :-
        dey
        bne     @rshift
        bra     @frac
@zero:  ldx     #9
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
        ldx     #9              ; quarter 1 or 3: 1/4 - the rest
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
@fold:  ; FAC = the fraction, 0 to 1/4, rounded to single
        lda     #$80
        sta     FAC
        ldy     #80
@norm:  bit     trig_p
        bmi     @single
        ldx     #9
        clc
:       rol     trig_p,x
        dex
        bpl     :-
        dec     FAC
        dey
        bne     @norm
        jmp     ZERO_FAC        ; 0: SIN 0
@single:
        lda     trig_p
        sta     FAC+1
        lda     trig_p+1
        sta     FAC+2
        lda     trig_p+2
        sta     FAC+3
        lda     trig_p+3
        sta     FACEXTENSION
        lda     #$00            ; anything below: fp_sticky
        ldx     #5
:       ora     trig_p+4,x
        dex
        bpl     :-
        sta     fp_sticky
        stz     FACSIGN
        jsr     ROUND_FAC
        lda     FAC
        cmp     #$74
        bcs     @poly
        lda     #<CON_PI_DOUB   ; small: times 2*PI
        ldy     #>CON_PI_DOUB
        jsr     FMULT
        bra     @sign
@poly:  lda     #<POLY_SIN
        ldy     #>POLY_SIN
        jsr     POLYNOMIAL_ODD
@sign:  bit     trig_q          ; quarters 2 and 3: negative
        bpl     :+
        jmp     NEGOP
:       rts

; GW-BASIC's $IN2PI, 1/(2*PI), its 56 bits of mantissa, top first.
trig_c:
        .byte   $A2,$F9,$83,$6E,$4E,$44,$0B
trig_p:         .res    10
trig_e:         .byte   0
trig_add:       .byte   0
trig_q:         .byte   0
trig_x:         .res    BYTES_FP        ; TAN's and ATN's numbers (they
trig_s:         .res    BYTES_FP        ; never run at once)

; ----------------------------------------------------------------------------
CON_PI_HALF:
        .byte   $81,$49,$0F,$DB
CON_PI_DOUB:
        .byte   $83,$49,$0F,$DB
POLY_SIN:
        .byte   $04,$86,$1E,$D7,$FB,$87,$99,$26
        .byte   $65,$87,$23,$34,$58,$86,$A5,$5D
        .byte   $E1,$83,$49,$0F,$DB

; ----------------------------------------------------------------------------
; "ATN" FUNCTION, as GW-BASIC's $ATAN (MATH1.ASM): ATN(-X) = -ATN(X);
; above 1, ATN(X) = PI/2 - ATN(1/X); above TAN(PI/12), ATN(X) = PI/6 +
; ATN((X*SQR(3)-1)/(X+SQR(3))); then, X up to TAN(PI/12), Hart #4940's
; odd polynomial, X*P(X^2).
; ----------------------------------------------------------------------------
ATN:
        lda     FACSIGN
        pha
        stz     FACSIGN
        lda     FAC
        pha
        cmp     #$81
        bcc     @le1            ; below 1
        lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     FDIV            ; 1/X
@le1:   lda     #<CON_TAN_PI12
        ldy     #>CON_TAN_PI12
        jsr     FCOMP
        pha                     ; $FF: X below TAN(PI/12)
        bmi     @poly
        ldx     #<trig_x
        ldy     #>trig_x
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #<ATN_C1        ; X*SQR(3)-1
        ldy     #>ATN_C1
        jsr     POLYNOMIAL
        ldx     #<trig_s
        ldy     #>trig_s
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #<trig_x        ; X+SQR(3)
        ldy     #>trig_x
        jsr     LOAD_FAC_FROM_YA
        lda     #<CON_SQR3
        ldy     #>CON_SQR3
        jsr     FADD
        lda     #<trig_s
        ldy     #>trig_s
        jsr     FDIV
@poly:  lda     #<ATN_C2
        ldy     #>ATN_C2
        jsr     POLYNOMIAL_ODD
        pla
        bmi     :+
        lda     #<CON_PI_SIXTH  ; + PI/6
        ldy     #>CON_PI_SIXTH
        jsr     FADD
:       pla
        cmp     #$81
        bcc     :+
        lda     #<CON_PI_HALF   ; PI/2 - it
        ldy     #>CON_PI_HALF
        jsr     FSUB
:       pla
        bpl     :+
        jmp     NEGOP
:       rts

; GW-BASIC's constants, MATH1.ASM: $ATNC1 (SQR(3), -1), $ATNC2 (Hart #4940).
CON_TAN_PI12:
        .byte   $7F,$09,$30,$A2         ; TAN(PI/12)
CON_PI_SIXTH:
        .byte   $80,$06,$0A,$92         ; PI/6
ATN_C1:
        .byte   $01
CON_SQR3:
        .byte   $81,$5D,$B3,$D7         ; SQR(3)
        .byte   $81,$80,$00,$00         ; -1
ATN_C2:
        .byte   $03
        .byte   $7E,$83,$35,$62         ; -.1281333
        .byte   $7E,$4C,$24,$50         ; .1993573
        .byte   $7F,$AA,$A9,$79         ; -.3333324
        .byte   $81,$00,$00,$00         ; 1
