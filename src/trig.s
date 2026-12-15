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
; Then SIN(2*PI*F). S builds (decision "Maths libraries", batch G: the
; S builds are for speed, within about 2 steps): a single's series at
; single size (trig_sc), TAN with a series of its own. D builds
; (decision "S dialect for speed, D dialect for accuracy": no D result
; less accurate than at 94fcc9f): a single is worked out as a double
; and rounded once to a single (trig_dbl); a double rounds F and each
; step of the series (a minimax POLY_SIN_D; below 2^-30 F is just times
; 2*PI), TAN = SIN/COS.
; SIN of X below 2^-12 (a double's 2^-27) is X. The numbers are in
; mathfn.s's g_ primitives (see there).
; ----------------------------------------------------------------------------

.if DOUBLES
; trig_dbl — a single made a double, the rest of the caller run, and its
; result made the nearest single (sng_go). A double: nothing. A single
; from 2^56 up keeps no fraction of a circle, as in the S builds: it is
; taken as 0 (SIN 0, COS 1, TAN 0).
trig_dbl:
        bit     VALTYP
        bvs     sng_rts
        lda     FAC
        cmp     #$B9
        bcc     sng_go
        stz     FAC
        stz     FACSIGN
; sng_go — FAC (a single) made a double, the rest of the caller run as a
; double, and its result made the nearest single: FRCSNG put on the
; stack under the caller's return. Also FPWRT's single X^Y (mathfn.s),
; ARG made a double first.
sng_go: jsr     CDBLF
        ply                     ; the caller's return
        plx
        lda     #>(FRCSNG-1)
        pha
        lda     #<(FRCSNG-1)
        pha
        phx
        phy
sng_rts:
        rts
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

.if .not DOUBLES
; ----------------------------------------------------------------------------
; "TAN" FUNCTION (S builds): SIN's way in with A = $80 for trig_sc, half
; a circle on, TAN's period, so the same TAN (trig_sc tells TAN by it).
; X below 2^-12 is X, as SIN: TAN(X)-X is under X^3/3, a third of a step.
; ----------------------------------------------------------------------------
TAN:    ldx     #$80
        bra     sin_go
.endif

; ----------------------------------------------------------------------------
; "SIN" FUNCTION
; ----------------------------------------------------------------------------
SIN:
.if DOUBLES
        jsr     trig_dbl
        lda     #$66            ; X below 2^-27 (or 0): X
.else
        ldx     #$00            ; trig_sc's A (kept in X to the txa)
sin_go: lda     #$75            ; X below 2^-12 (or 0): X
.endif
        cmp     FAC
        beq     :+
        bcs     @rts
:       lda     FACSIGN
        pha
.if DOUBLES
        lda     #$00
.else
        txa                     ; 0 SIN, $80 TAN
.endif
        jsr     trig_sc
        pla
        bpl     @rts
        jmp     NEGOP           ; SIN(-X) = -SIN(X)
@rts:   rts

.if DOUBLES
; ----------------------------------------------------------------------------
; "TAN" FUNCTION (D builds): SIN(X) / COS(X)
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
.endif

; trig_sc — FAC = SIN(2*PI*(F + A/256)), F the fraction of |FAC| / (2*PI):
; A = 0 for SIN, $40 (a quarter) for COS; in the S builds $80 for TAN,
; FAC = TAN(2*PI*(F + 1/2)).
.if .not DOUBLES
; A single (the S builds): folded again at 1/8, so the series run only
; to PI/4: F under 1/8, x = 2*PI*F and SIN(x) = x + x*u*Q(u); from 1/8,
; x = 2*PI*(1/4-F) and SIN = COS(x) = 1 + u*R(u); u = x^2. x is kept to
; 32 bits in FAC (2*PI in two parts) and only the small part is worked
; out from it rounded, so the big part is never rounded: SIN and COS
; within about 1.2 steps. TAN (decision "Faster TAN in the S builds"):
; the same x, TAN(x) = x + x*u*P(u)/Q(u) (POLY_TANP, POLY_TANQ), the
; small part from x rounded as SIN's; from 1/8 (TAN(PI/2-x) =
; 1/TAN(x)) one divide, made good to TAN(x)'s 32 bits by a Newton step:
; TAN within about 1.2 steps. Quarters 1 and 3 negative. The fold leaves
; 1/4-F 0 only for F = 0, never from a flip (the fraction is that of a
; 120-bit product whose low bits are never all 0), so TAN never divides
; by 0 here.
trig_sc:
        jsr     trig_reduce     ; (trig_add = A, kept: bit 7, TAN)
        lda     trig_p          ; from F = 1/8: COS's series on 1/4-F,
        and     #$60            ; TAN's 1/TAN (1/4 itself is $40). Kept
        sta     trig_t          ; in trig_t, trig_mul's count till now
        beq     :+              ; (not 0: COS's series, or 1/TAN)
        jsr     trig_flip
:       lda     #$80            ; F made FAC
        sta     FAC
        jsr     trig_norm
        bcc     :+
        lda     trig_t          ; F is 0 (COS(0), or X from 2^56 up):
        jeq     ZERO_FAC        ; SIN and TAN 0 (trig_t is non-zero
        lda     #<KS_ONE        ; only for COS here), COS 1, without
        ldy     #>KS_ONE        ; running a series on 0 (as at 037dc55)
        jsr     g_ldf
        bra     @round
:       jsr     trig_fac        ; F made FAC
        jsr     g_save          ; x = 2*PI*F, 32 bits: F*TRIG_2PILO,
        lda     #<TRIG_2PILO    ; then + F*TRIG_2PI
        ldy     #>TRIG_2PILO
        jsr     g_lda
        jsr     g_mul
        ldx     #trig_t4-o2_base
        jsr     o2_st
        jsr     g_restore
        lda     #<TRIG_2PI
        ldy     #>TRIG_2PI
        jsr     g_lda
        jsr     g_mul
        ldx     #trig_t4-o2_base
        jsr     o2_ladd
        bit     trig_add        ; TAN
        bmi     @tan
        lda     trig_t
        bne     @cos
        jsr     g_save          ; SIN(x) = x + x*u*Q(u): x*u*Q(u) from
        lda     #<POLY_SIN      ; x rounded, then x itself added
        ldy     #>POLY_SIN
        jsr     g_polyodd
@add:   ldx     #trig_t4-o2_base
        jsr     o2_st
        jsr     g_restore
        ldx     #trig_t4-o2_base
        jsr     o2_ladd
        lda     trig_t          ; TAN from 1/8: 1/TAN(x) (SIN comes
        beq     @round          ; here only with trig_t 0)
        jsr     g_save          ; T = TAN(x), 32 bits
        ldk     KS_ONE          ; q = 1/T: FDIVX divides by FAC's 24
        jsr     g_ldak          ; bits only, so q is within 2^-23,
        jsr     g_div           ; then one Newton step, q + q*(1-T*q),
        ldx     #trig_s-o2_base ; with T's 32 bits: under 2^-30
        jsr     o2_st           ; q (rounded: exact from here)
        jsr     g_restore
        ldx     #trig_s-o2_base
        jsr     o2_lmul         ; T*q
        ldk     KS_MONE
        jsr     g_addk          ; T*q-1, exact
        ldx     #trig_s-o2_base
        jsr     o2_lmul         ; -q*(1-T*q)
        ldx     #trig_s-o2_base
        jsr     o2_lsub         ; q + q*(1-T*q)
@round: jsr     g_round
        bra     @sign
@tan:   asl     trig_q          ; TAN's sign: quarters 1 and 3 (bit 6)
        jsr     g_save          ; negative, made bit 7 for @sign. TAN(x)
        lda     #<POLY_TANP     ; = x + x*u*P(u)/Q(u), as SIN's: N =
        ldy     #>POLY_TANP     ; x*u*P(u) from x rounded
        jsr     g_polyodd
        ldx     #trig_s-o2_base
        jsr     o2_st           ; N
        lda     #<poly_w        ; u, g_sermain's X, still there
        ldy     #>poly_w
        jsr     g_ldf
        lda     #<POLY_TANQ
        ldy     #>POLY_TANQ
        jsr     g_poly          ; Q(u), rounded
        ldx     #trig_s-o2_base
        jsr     o2_ldiv         ; N/Q
        bra     @add
@cos:   ldx     #trig_t4-o2_base ; COS(x) = 1 + u*R(u), u = x^2, x
        jsr     o2_st           ; rounded
        ldx     #trig_t4-o2_base
        jsr     o2_lmul
        lda     #<POLY_COS
        ldy     #>POLY_COS
        jsr     g_poly
.else
; A double (the D builds; a single comes as a double, trig_dbl): F
; rounded, F*P(F^2) all the way (POLY_SIN_D).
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
        lda     #<o2_2pi
        ldy     #>o2_2pi
        jsr     g_lda
        jsr     g_mul
        jsr     g_round
        bra     @sign
@poly:  lda     #<POLY_SIN_D
        ldy     #>POLY_SIN_D
        jsr     g_polyodd
.endif
@sign:  bit     trig_q          ; quarters 2 and 3: negative
        bpl     :+
        jmp     NEGOP
:       rts

; ----------------------------------------------------------------------------
; trig_reduce — F, the fraction of |FAC| / (2*PI), + A/256, folded: its
; quarter in trig_q (bits 7 and 6), the rest folded to 0 to 1/4 in
; trig_p (binary point before it). The product of the mantissa (trig_m,
; TRIG_N bytes) and the constant (trig_cc, TRIG_C bytes) is TRIG_P bytes,
; the binary point before trig_p: a single's 3 by 12 (S builds), a
; double's 7 by 24 (D builds, where every number here is a double). Its
; numbers are in mathfn.s.
; ----------------------------------------------------------------------------
trig_reduce:
        sta     trig_add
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
        beq     @zero           ; 0: the fraction is 0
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
        clc                     ; (trig_add kept: trig_sc reads A
        adc     trig_add        ; there, S builds, $80 for TAN)
        sta     trig_q
        and     #$3F
        sta     trig_p
        bit     trig_q          ; quarter 1 or 3: 1/4 - the rest
        bvs     trig_flip
        rts
; trig_flip — trig_p (the binary point before it) made 1/4 less it.
trig_flip:
        ldx     #TRIG_P-1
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
        rts

; trig_mul — trig_p (TRIG_P bytes) = trig_m (TRIG_N bytes, kept) *
; trig_cc (TRIG_C bytes).
trig_mul:
        ldx     #TRIG_P-1
:       stz     trig_p,x
        dex
        bpl     :-
        lda     #TRIG_N*8
        sta     trig_t
@mbit:  jsr     trig_shl
        lda     trig_m          ; the multiplier's next bit, the
        asl     a               ; multiplier turned round one bit
        ldx     #TRIG_N
:       rol     trig_m-1,x
        dex
        bne     :-
        bcc     @next
        ldy     #TRIG_C-1       ; trig_cc added at the product's end
        ldx     #TRIG_P-1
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

; trig_norm — trig_p (TRIG_P bytes) moved up until its top bit is set,
; FAC one less for each place. C=1: it is 0. (C=0 when it returns with
; the top bit set: the clc here, or trig_shl's last rol, which shifted
; out trig_p's top bit, 0.)
trig_norm:
        ldy     #TRIG_P*8
        clc
@norm:  bit     trig_p
        bmi     @rts
        jsr     trig_shl
        dec     FAC
        dey
        bne     @norm
        sec
@rts:   rts

; trig_fac — FAC's mantissa the top of trig_p, FACEXTENSION the next
; byte, fp_sticky the rest; FACSIGN positive. A double (D builds) then
; rounded; a single (S builds) not: F keeps its 8 bits more for x =
; 2*PI*F (FMULX reads FACEXTENSION).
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
        cpx     #TRIG_P
        bcs     :+
        ora     trig_p,x
        bra     :-
:       sta     fp_sticky
        stz     FACSIGN
.if DOUBLES
        jmp     g_round
.else
        rts
.endif

; trig_shl — trig_p (TRIG_P bytes) one bit left. C: trig_p's top bit
; (trig_norm reads it).
trig_shl:
        ldx     #TRIG_P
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
.endif

.if .not DOUBLES
; ----------------------------------------------------------------------------
; A single's series (S builds), x from 0 to PI/4, u = x^2 (trig_sc): SIN(x) = x +
; x*u*Q(u), Q minimax (its table ends in 0, so g_polyodd gives x*u*Q(u)),
; the error under 2^-27; COS(x) = 1 + u*R(u), R minimax, the error
; under 2^-33. 2*PI in two parts, TRIG_2PI (24 bits) and TRIG_2PILO.
POLY_SIN:
        .byte   $03
        .byte   $74,$CC,$A1,$F0         ; -.0001951528
        .byte   $7A,$08,$83,$9D         ; .008332160
        .byte   $7E,$AA,$AA,$A3         ; -.1666666
        o2_zero POLY_COS                ; 0
POLY_COS:
        .byte   $04
        .byte   $71,$4C,$8B,$50         ; 2.438357E-05
        .byte   $77,$B6,$03,$F9         ; -.001388668
        .byte   $7C,$2A,$AA,$9E         ; .04166662
        .byte   $80,$80,$00,$00         ; -.5
        .byte   $81,$00,$00,$00         ; 1
; TAN(x) = x + x*u*P(u)/Q(u), x up to PI/4: P/Q minimax for TAN's
; relative error, each coefficient rounded in turn and the rest fitted
; again; the error under 2^-31. (The tables end in 0 and 1.)
POLY_TANP:
        .byte   $03
        .byte   $73,$8C,$91,$EF         ; -6.702902E-05
        .byte   $77,$E5,$A3,$46         ; -.001751997
        .byte   $7F,$2A,$AA,$AA         ; .3333333
        o2_zero POLY_TANQ               ; 0
POLY_TANQ:
        .byte   $01
        .byte   $7F,$CF,$7D,$D1         ; -.4052568
        .byte   $81,$00,$00,$00         ; 1
TRIG_2PI:
        .byte   $83,$49,$0F,$DB         ; 6.283185 (2*PI)
TRIG_2PILO:
        .byte   $6A,$BB,$BD,$2F         ; -1.748456E-07 (2*PI - TRIG_2PI)
.else
; A double's: SIN(2*PI*F)/F = P(F^2), F from 0 to 1/4, minimax, the
; error with the coefficients rounded under 2^-57; its last coefficient
; is 2*PI (o2_2pi).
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
o2_2pi: .byte   $83,$49,$0F,$DA,$A2,$21,$68,$C2 ; 2*PI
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
.if DOUBLES
        jsr     o2_recip        ; 1/X (mathfn.s)
.else
        ldk     KS_ONE          ; 1/X
        jsr     g_ldak
        jsr     g_div
        jsr     g_round
.endif
@le1:   ldk     KS_TAN_PI12
        jsr     g_cmpk
        pha                     ; $FF: X below TAN(PI/12)
        bmi     @poly
        ldx     #trig_x-o2_base
        jsr     o2_st
        ldk     KS_SQR3         ; X*SQR(3)-1
        jsr     g_mulk
        ldk     KS_MONE
        jsr     o2_addkr
        ldx     #trig_s-o2_base
        jsr     o2_st
        ldx     #trig_x-o2_base ; X+SQR(3)
        jsr     o2_ldf
        ldk     KS_SQR3
        jsr     o2_addkr
        ldx     #trig_s-o2_base
        jsr     o2_ldiv
        jsr     g_round
@poly:  ldpoly  ATN_C2, ATN_D2
        jsr     g_polyodd
        pla
        bmi     :+
        ldk     KS_PI_SIXTH     ; + PI/6
        jsr     o2_addkr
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
