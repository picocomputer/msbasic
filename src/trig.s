.segment "CODE"

SIN_COS_TAN_ATN:
; ----------------------------------------------------------------------------
; SIN, COS AND TAN, by GW-BASIC's method (MATH1.ASM, $SIN, $COS, $TAN
; AND RR), but correct (decisions "Maths audit fixes", "Single SIN/COS/TAN
; to about one step"): the angle is reduced as a fraction of a circle,
; X * 1/(2*PI), the product kept whole. A single is multiplied by 96
; bits of 1/(2*PI), so the fraction is good for every single below 2^56;
; from 2^56 up no fraction is kept, so SIN is 0 and COS 1. A double (the
; D builds, decision "Maths functions in double precision") is
; multiplied by 192 bits, so the reduction stays good up to the largest
; double (2^127). The fraction's quarter of the circle sets the sign and
; folds it to F, 0 to 1/4.
;
; S builds: SIN(2*PI*F) = F*P(F^2) is worked out in fixed point, 40 bits,
; nothing rounded on the way (P minimax, 6 terms, its error under
; 2^-35), and rounded once at the end; TAN divides the two in fixed
; point too, so all three are within about half a step. D builds: a
; single is worked out as a double and rounded once to a single
; (trig_dbl); a double rounds F and each step of the series (a minimax
; POLY_SIN_D; below 2^-30 F is just times 2*PI). SIN of X below 2^-12 (a
; double's 2^-27) is X, as is TAN of X below 2^-12 in the S builds. The
; doubles' numbers are in mathfn.s's g_ primitives (see there).
; ----------------------------------------------------------------------------

.if DOUBLES
; trig_dbl — a single made a double, the rest of the caller run, and its
; result made the nearest single (FRCSNG, on the stack under the
; caller's return). A double: nothing. A single from 2^56 up keeps no
; fraction of a circle, as in the S builds: it is taken as 0 (SIN 0,
; COS 1, TAN 0).
trig_dbl:
        bit     VALTYP
        bvs     @rts
        lda     FAC
        cmp     #$B9
        bcc     :+
        stz     FAC
        stz     FACSIGN
:       jsr     CDBLF
        ply                     ; the caller's return
        plx
        lda     #>(FRCSNG-1)
        pha
        lda     #<(FRCSNG-1)
        pha
        phx
        phy
@rts:   rts
.endif

; ----------------------------------------------------------------------------
; "COS" FUNCTION
; ----------------------------------------------------------------------------
COS:
.if DOUBLES
        jsr     trig_dbl
.endif
        lda     #$40            ; a quarter circle on
        bra     trig_sc

; ----------------------------------------------------------------------------
; "SIN" FUNCTION
; ----------------------------------------------------------------------------
SIN:
.if DOUBLES
        jsr     trig_dbl
        lda     #$66            ; X below 2^-27 (or 0): X
.else
        lda     #$75            ; X below 2^-12 (or 0): X
.endif
        cmp     FAC
        beq     :+
        bcs     @rts
:       lda     FACSIGN
        pha
        lda     #$00
        jsr     trig_sc
        pla
        bpl     @rts
        jmp     NEGOP           ; SIN(-X) = -SIN(X)
@rts:   rts

.if .not DOUBLES
; trig_sc — FAC = SIN(2*PI*(F + A/256)), rounded, F the fraction of |FAC|
; / (2*PI): A = 0 for SIN, $40 (a quarter) for COS.
trig_sc:
        jsr     trig_reduce
        jcs     ZERO_FAC
        jsr     trig_fac
        bit     trig_q          ; quarters 2 and 3: negative
        bpl     :+
        jmp     NEGOP
:       rts

; ----------------------------------------------------------------------------
; "TAN" FUNCTION: SIN(X) / COS(X), the two unrounded (trig_reduce),
; divided in fixed point, and rounded once.
; ----------------------------------------------------------------------------
TAN:
        lda     #$75            ; X below 2^-12 (or 0): X
        cmp     FAC
        beq     :+
        jcs     @rts
:       lda     FACSIGN
        pha
        ldx     #trig_x-o2_base
        jsr     o2_st
        lda     #$00            ; SIN: N, its exponent, its quarter
        jsr     trig_reduce
        jcs     @zero
        ldx     #4
:       lda     trig_p,x
        sta     trig_s,x
        dex
        bpl     :-
        lda     FAC
        sta     trig_s+5
        lda     trig_q
        sta     trig_s+6
        ldx     #trig_x-o2_base ; COS: D (never 0)
        jsr     o2_ldf
        lda     #$40
        jsr     trig_reduce
        stz     trig_cc         ; R = N, 6 bytes; Q = N / D just after
        ldx     #4              ; it (o2_q), 40 bits, by long division
:       lda     trig_s,x
        sta     trig_cc+1,x
        stz     o2_q,x
        dex
        bpl     :-
        lda     #40
        sta     trig_t
@div:   ldx     #4              ; R - D into trig_f and A
        sec
:       lda     trig_cc+1,x
        sbc     trig_p,x
        sta     trig_f,x
        dex
        bpl     :-
        lda     trig_cc
        sbc     #$00
        bcc     :++             ; R < D: the bit is 0 (C)
        sta     trig_cc         ; else R = R - D and it is 1 (C=1 from
        ldx     #4              ; the sbc, kept by the copy)
:       lda     trig_f,x
        sta     trig_cc+1,x
        dex
        bpl     :-
:       ldx     #10             ; Q = 2Q + the bit (C), then R = 2R, in
:       rol     trig_cc,x       ; one: Q's top bit, which goes into R, is
        dex                     ; 0 for all 40 steps (Q started 0)
        bpl     :-
        dec     trig_t
        bne     @div
        ldx     #4              ; N/D = Q/2^40 * 2^(Es-Ec+1)
:       lda     o2_q,x
        sta     trig_p,x
        dex
        bpl     :-
        lda     #5
        sta     trig_lp
        lda     trig_s+5
        sec
        sbc     FAC
        clc
        adc     #$81
        sta     FAC
        jsr     trig_norm
        jsr     trig_fac
        pla                     ; TAN(-X) = -TAN(X); and the quarters'
        eor     trig_s+6        ; signs
        eor     trig_q
        bpl     @rts
        jmp     NEGOP
@zero:  pla
        jmp     ZERO_FAC
@rts:   rts
o2_q    = trig_cc+6                 ; TAN's quotient, after R in trig_cc
.assert TRIG_C >= 11, error, "o2_q: R and Q in trig_cc"
.else
; ----------------------------------------------------------------------------
; "TAN" FUNCTION: SIN(X) / COS(X)
; ----------------------------------------------------------------------------
TAN:
        jsr     trig_dbl
        ldx     #trig_x-o2_base
        jsr     o2_st
        jsr     SIN
        ldx     #trig_s-o2_base
        jsr     o2_st
        ldx     #trig_x-o2_base
        jsr     o2_ldf
        jsr     COS
        ldx     #trig_s-o2_base
        jsr     o2_ldiv
        jmp     g_round

; trig_sc — FAC = SIN(2*PI*(F + A/256)), F the fraction of |FAC| / (2*PI):
; A = 0 for SIN, $40 (a quarter) for COS.
trig_sc:
        jsr     trig_reduce
        lda     #$80            ; F made FAC, rounded
        sta     FAC
        jsr     trig_norm
        jcs     ZERO_FAC        ; 0: SIN 0
        jsr     trig_fac
        lda     #$63            ; below 2^-30: times 2*PI
        cmp     FAC
        beq     @poly
        bcc     @poly
        lda     #<o2_2pi        ; (a double here: trig_dbl)
        ldy     #>o2_2pi
        jsr     g_lda
        jsr     g_mul
        jsr     g_round
        bra     @sign
@poly:  lda     #<POLY_SIN_D
        ldy     #>POLY_SIN_D
        jsr     g_polyodd
@sign:  bit     trig_q          ; quarters 2 and 3: negative
        bpl     :+
        jmp     NEGOP
:       rts
.endif

; ----------------------------------------------------------------------------
; trig_reduce — F, the fraction of |FAC| / (2*PI), + A/256, folded: its
; quarter in trig_q (bits 7 and 6), the rest folded to 0 to 1/4 in
; trig_p (binary point before it). The product of the mantissa (trig_m,
; TRIG_N bytes) and the constant (trig_cc, TRIG_C bytes) is TRIG_P bytes,
; the binary point before trig_p. Its numbers are in mathfn.s. S builds:
; then the series too: C=1, SIN 0; C=0, trig_p (10 bytes) is the result
; unrounded, its top bit set, FAC its exponent.
; ----------------------------------------------------------------------------
trig_reduce:
        sta     trig_add
        lda     #TRIG_N
        sta     trig_n
        lda     #TRIG_C
        sta     trig_lc
        lda     #TRIG_P
        sta     trig_lp
        ldx     #TRIG_C-1       ; the constant into trig_cc
:       lda     trig_c,x
        sta     trig_cc,x
        dex
        bpl     :-
        ldx     #TRIG_N-1       ; the mantissa into trig_m
:       lda     FAC+1,x
        sta     trig_m,x
        dex
        bpl     :-
        lda     FAC
        jeq     @zero           ; 0: the fraction is 0
        jsr     trig_mul
        ; X * 1/(2*PI) = P * 2^(e-$82-8P): the fraction is P moved
        ; e-$82 places to the left (the whole part dropped), or right.
        lda     FAC
        sec
        sbc     #$82
        beq     @frac
        bcc     @right
.if DOUBLES
        cmp     #TRIG_P*8       ; none past the product's end
.else
        cmp     #$B9-$82        ; from 2^56 up: no fraction
.endif
        bcs     @zero
        tay
@left:  jsr     trig_shl
        dey
        bne     @left
        bra     @frac
@right: eor     #$FF            ; -(e-$82) places
        inc     a
        cmp     #TRIG_P*8
        bcs     @zero
        tay
@rshift:
        ldx     #256-TRIG_P     ; trig_p one bit right: X counts up to
        clc                     ; 0 (inx keeps C)
:       ror     trig_p+TRIG_P-256,x
        inx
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
        ldx     #TRIG_P-1       ; quarter 1 or 3: 1/4 - the rest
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
@fold:
.if DOUBLES
        rts
.else
        ; F*P(F^2) in fixed point: F^2 from F's top 40 bits (W, 0.40);
        ; F made 40 bits, top bit set, FAC its exponent; P's Horner sums
        ; S = |c| - W*S (all positive), 8.32; then F*P.
        ldx     #4
:       lda     trig_p,x
        sta     trig_m,x
        sta     trig_cc,x
        dex
        bpl     :-
        lda     #$80
        sta     FAC
        jsr     trig_norm
        bcs     @rts            ; 0: SIN 0
        ldx     #4
:       lda     trig_p,x
        sta     trig_f,x
        dex
        bpl     :-
        lda     #5              ; 40 bits by 40 from here
        sta     trig_n
        sta     trig_lc
        sta     trig_add        ; (the next coefficient)
        asl     a
        sta     trig_lp
        jsr     trig_mul        ; W = F^2
        ldx     #4
:       lda     trig_p,x
        sta     trig_m,x
        lda     trig_k,x        ; S = the first coefficient
        sta     trig_cc,x
        dex
        bpl     :-
@horner:
        jsr     trig_mul        ; S = |c| - W*S
        lda     trig_add
        clc
        adc     #5
        sta     trig_add
        tay
        ldx     #4
        sec
:       lda     trig_k-1,y
        sbc     trig_p,x
        sta     trig_cc,x
        dey
        dex
        bpl     :-
        lda     trig_add
        cmp     #6*5
        bcc     @horner
        ldx     #4              ; F*P: 2^8 above the product's point
:       lda     trig_f,x
        sta     trig_m,x
        dex
        bpl     :-
        jsr     trig_mul
        lda     FAC
        clc
        adc     #8
        sta     FAC
        jmp     trig_norm       ; C=0
@rts:   rts

; |c|, P's coefficients, 8.32, the highest power first: SIN(2*PI*F)/F =
; P(F^2), F from 0 to 1/4, minimax (relative), the error under 2^-35.
trig_k:
        .byte   $0E,$61,$A2,$D2,$DB     ; -14.381390741854
        .byte   $2A,$01,$FE,$FE,$3D     ; 42.007797136302
        .byte   $4C,$B4,$44,$80,$6C     ; -76.704170252247
        .byte   $51,$9A,$EF,$F0,$94     ; 81.605223690130
        .byte   $29,$57,$79,$C9,$E3     ; -41.341702096926
        .byte   $06,$48,$7E,$D5,$10     ; 6.283185307047
.endif

; trig_mul — trig_p (trig_lp bytes, trig_n + trig_lc) = trig_m (trig_n
; bytes, kept) * trig_cc (trig_lc bytes).
trig_mul:
        ldx     #TRIG_P-1
:       stz     trig_p,x
        dex
        bpl     :-
        lda     trig_n
        asl     a
        asl     a
        asl     a
        sta     trig_t
@mbit:  jsr     trig_shl
        lda     trig_m          ; the multiplier's next bit, the
        asl     a               ; multiplier turned round one bit
        ldx     trig_n
:       rol     trig_m-1,x
        dex
        bne     :-
        bcc     @next
        ldy     trig_lc         ; trig_cc added at the product's end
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
        rts

; trig_norm — trig_p (trig_lp bytes) moved up until its top bit is set,
; FAC one less for each place. C=1: it is 0.
trig_norm:
        lda     trig_lp
        asl     a
        asl     a
        asl     a
        tay
@norm:  bit     trig_p
        bmi     @rts            ; C=0 (asl of a length under 32)
        jsr     trig_shl
        dec     FAC
        dey
        bne     @norm
        sec
@rts:   rts

; trig_fac — FAC's mantissa the top of trig_p, FACEXTENSION the next
; byte, fp_sticky the rest (to trig_lp); rounded; FACSIGN positive.
trig_fac:
        ldx     #TRIG_N
:       lda     trig_p-1,x
        sta     FAC,x
        dex
        bne     :-
        lda     trig_p+TRIG_N
        sta     FACEXTENSION
        ldx     #TRIG_N
        lda     #$00
:       inx
        cpx     trig_lp
        bcs     :+
        ora     trig_p,x
        bra     :-
:       sta     fp_sticky
        stz     FACSIGN
        jmp     g_round

; trig_shl — trig_p (trig_lp bytes) one bit left.
trig_shl:
        ldx     trig_lp
        clc
:       rol     trig_p-1,x
        dex                     ; (dex keeps C)
        bne     :-
        rts

; 1/(2*PI) to 96 bits, top first, for singles (GW-BASIC's $IN2PI is its
; first 56, with a wrong last byte, $0B for $15); and to 192 bits for
; doubles, the last byte rounded.
trig_c:
        .byte   $A2,$F9,$83,$6E,$4E,$44,$15,$29
        .byte   $FC,$27,$57,$D1
.if DOUBLES
        .byte   $F5,$34,$DD,$C0,$DB,$62
        .byte   $95,$99,$3C,$43,$90,$42

; ----------------------------------------------------------------------------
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
o2_2pi: .byte   $83,$49,$0F,$DA,$A2,$21,$68,$C2 ; 2*PI (trig_sc)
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
        ldx     #trig_x-o2_base
        jsr     o2_st
        ldk     KS_SQR3         ; X*SQR(3)-1
        jsr     g_mulk
        ldk     KS_MONE
        jsr     g_addk
        jsr     g_round
        ldx     #trig_s-o2_base
        jsr     o2_st
        ldx     #trig_x-o2_base ; X+SQR(3)
        jsr     o2_ldf
        ldk     KS_SQR3
        jsr     g_addk
        jsr     g_round
        ldx     #trig_s-o2_base
        jsr     o2_ldiv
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
