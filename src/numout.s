.segment "CODE"

; ----------------------------------------------------------------------------
; NUMBERS AS TEXT: PRINT, STR$, PRINT USING's digits and LIST's numbers.
; One way in every build (decision "Printing numbers: one way in every
; build"): a single shows 7 digits, a double 16, the next digit rounding
; the last (half up), laid out as GW-BASIC lays them out: plain while it
; fits, else d.ddd with E (a double's D), the sign and two digits. LIST
; shows the same digits. The number is multiplied or divided by a power of
; ten (float.s ten_scale) to a whole number of a few digits more, whose
; digits are then taken; the last one shown can be off. A whole number
; from 1 to 65535 is taken from its 16 bits (as LINPRT).
; ----------------------------------------------------------------------------

.if DOUBLES
NO_WANT = 19                    ; the digits made: a double's 16, and 3 more
.else
NO_WANT = 10                    ; a single's 7, and 3 more
.endif

; FOUTBUF: a number's text, PRINT's, STR$'s and LIST's (and HEX$'s and
; OCT$'s, string.s; and DATE$'s and TIME$'s text, clock.s). Plain RAM in
; the code.
.if DOUBLES
FOUTBUF:        .res    24
.else
FOUTBUF:        .res    17
.endif

; ----------------------------------------------------------------------------
; FOUT — FAC, a double when VALTYP is VT_DBL, else a single, as PRINT
; shows it, at FOUTBUF+1, a space or "-" first, ending in a 0; returns
; (Y,A) at FOUTBUF+1. FOUT1: Y = where the sign goes (0: STR$ and LIST,
; which leave it out by starting at FOUTBUF+1).
; ----------------------------------------------------------------------------
FOUT:
        ldy     #$01
FOUT1:
        stz     no_form
        lda     #' '
        bit     FACSIGN
        bpl     :+
        lda     #'-'
:       sta     FOUTBUF,y
        sty     dfo_y
        lda     FAC
        bne     :+
        lda     #'0'
        jsr     dfo_put
        bra     no_end
:       jsr     no_whole        ; a whole number under 65536: its
        bcc     :+              ; digits from the 16 bits (as LINPRT)
        jsr     no_dec16
        bra     no_end
:       jsr     no_digits
        ldy     no_pd
        jsr     num_round
        jsr     num_text
no_end: ldy     dfo_y
        lda     #0
        sta     FOUTBUF+1,y
no_ptr: lda     #<(FOUTBUF+1)
        ldy     #>(FOUTBUF+1)
        rts

; ----------------------------------------------------------------------------
; num_list — FAC, a constant from a program line (never negative), of
; VALTYP's type, as LIST shows it, at FOUTBUF+1 ending in a 0; returns
; (Y,A) at FOUTBUF+1: as PRINT does, then what it needs to read back as
; its type: a "#" after a double with no D (1.5#, 100#), a "!" after a
; single with no "." and no E (100!).
; ----------------------------------------------------------------------------
num_list:
        ldy     #0
        jsr     FOUT1
.if DOUBLES
        lda     #'#'
        bit     no_form
        bmi     no_end          ; a D, or a single's E
        bit     VALTYP
        bvs     @put
.endif
        lda     no_form
        bne     no_end          ; a point or an E
        lda     #'!'
@put:   jsr     dfo_put
        bra     no_end

; ----------------------------------------------------------------------------
; num_round — the digits cut to Y of them (0 to NO_WANT-1), the next one
; rounding the last, half up. no_n = how many, less the 0s at the end.
; When it carries out (99.96 to 100.0; with Y = 0, a 1) the digits are a 1
; and 0s, and Y and dfo_k one more.
; ----------------------------------------------------------------------------
num_round:
        tya
        tax
        lda     dfo_d,x
        stz     dfo_d,x
        cmp     #5
        bcc     @trim
@up:    dex
        bmi     @carry
        inc     dfo_d,x
        lda     dfo_d,x
        cmp     #10
        bcc     @trim
        stz     dfo_d,x
        bra     @up
@carry: inc     dfo_d
        inc     dfo_k
        iny
@trim:  tya
        tax
        beq     @none           ; (Y = 0, not rounded up)
:       dex
        lda     dfo_d,x
        beq     :-
        inx
@none:  stx     no_n
        rts

; ----------------------------------------------------------------------------
; no_digits — FAC (not 0; its sign is not looked at) as no_w digits, dfo_d
; (0 to 9, the first not 0), cut off: FAC is .ddd*10^dfo_k. FAC, X and Y
; are lost.
; With x = INT((e-1)*77/256), e the binary exponent (77/256 is a little
; less than LOG10(2)), the number lies from 10^x to 10^(x+1), or a little
; off either end. So times 10^(no_w-2-x) it is a whole number of no_w
; digits or one or two fewer, which fits the mantissa and FACEXTENSION.
; ----------------------------------------------------------------------------
no_digits:
        jsr     no_prec
        stz     FACEXTENSION
        lda     FAC             ; x+39 = INT((FAC*77+51)/256), by shift
        sta     ts_n            ; and add
        lda     #51
        ldx     #8
@mul:   lsr     ts_n
        bcc     :+
        clc
        adc     #77
:       ror     a
        dex
        bne     @mul
        sec
        sbc     #37             ; x+2: the point, if it has all no_w
        sta     dfo_k
        lda     no_w
        sec
        sbc     dfo_k
        jsr     ten_scale
.if DOUBLES
        jsr     o2_sz           ; its units to the bottom bit of
        jsr     o1_len          ; FACEXTENSION
        lda     fp_l
        inc     a
        asl     a
        asl     a
        asl     a
        ora     #$80
        sec
        sbc     FAC
        jsr     dshr
        ldx     fp_l            ; FACEXTENSION after the mantissa
        lda     FACEXTENSION
        sta     FAC+1,x
        inx
        stx     ts_c            ; its bytes
.else
@down:  lda     FAC             ; its units to the bottom bit of
        cmp     #$A0            ; FACEXTENSION
        bcs     :+
        lsr     FAC+1
        ror     FAC+2
        ror     FAC+3
        ror     FACEXTENSION
        inc     FAC
        bra     @down
:       lda     FACEXTENSION    ; FACEXTENSION after the mantissa
        sta     FACSIGN
.endif
        lda     no_w
        sta     ts_n
@digit: ldx     #$FF            ; divided by ten: what is left over is
@skip:  inx                     ; the digit, from the last. From the
.if DOUBLES
        cpx     ts_c            ; first byte that is not 0
.else
        cpx     #BYTES_VAL
.endif
        beq     @put            ; (none: 0)
        lda     FAC+1,x
        beq     @skip
        lda     #0
@byte:  ldy     #8
@bit:   rol     FAC+1,x         ; FLAG: C, the quotient's bit before
        rol     a
        cmp     #10
        bcc     :+
        sbc     #10             ; (C=1)
:       dey
        bne     @bit
        rol     FAC+1,x
        inx
.if DOUBLES
        cpx     ts_c
.else
        cpx     #BYTES_VAL
.endif
        bne     @byte
@put:   dec     ts_n
        ldx     ts_n
        sta     dfo_d,x
        bne     @digit
@lead:  lda     dfo_d           ; a 0 first: up one
        bne     @rts
        ldx     #0
:       lda     dfo_d+1,x
        sta     dfo_d,x
        inx
        cpx     no_w
        bne     :-
        dec     dfo_k
        bra     @lead
@rts:   rts

; no_prec — by VALTYP: no_pd, PRINT's digits (7, or 16); no_w, the
; digits made. X and Y kept.
no_prec:
        lda     #7+3
.if DOUBLES
        bit     VALTYP
        bvc     :+
        lda     #16+3
:
.endif
        sta     no_w
        sec
        sbc     #3
        sta     no_pd
        rts

; no_whole — C=1 when FAC (not 0) is a whole number from 1 to 65535:
; ts_h:ts_t its 16 bits. FAC+3 on (a single's FAC+4 to FAC+7 are 0 in
; the D builds) must be 0, and the bits shifted out below the units.
no_whole:
        lda     FAC
        cmp     #$81
        bcc     @no             ; under 1
        cmp     #$91
        bcs     @no             ; 65536 or more
        ldx     #BYTES_VAL-1
:       lda     FAC,x
        bne     @no
        dex
        cpx     #3
        bcs     :-
        lda     FAC+1
        sta     ts_h
        lda     FAC+2
        sta     ts_t
        lda     #$90            ; to the units: 16 less the bits
        sec
        sbc     FAC
        beq     @yes
        tax
:       lsr     ts_h
        ror     ts_t
        bcs     @no             ; a bit after the point
        dex
        bne     :-
@yes:   sec
        rts
@no:    clc
        rts

; no_dec16 — ts_h:ts_t (0 to 65535) in decimal, no leading zeros, after
; the last character in FOUTBUF (dfo_put): 10000, 1000, 100 and 10 taken
; away as often as they go, then the units.
no_dec16:
        ldx     #3
        ldy     #0              ; not 0 once a digit is put
@pow:   lda     #'0'
        sta     ts_c
@sub:   lda     ts_t
        cmp     no_dlo,x
        lda     ts_h
        sbc     no_dhi,x
        bcc     @dig            ; under it
        sta     ts_h
        lda     ts_t
        sbc     no_dlo,x        ; (C=1)
        sta     ts_t
        inc     ts_c
        bra     @sub
@dig:   lda     ts_c
        cpy     #0
        bne     :+
        cmp     #'0'
        beq     @next           ; a leading 0
:       phy
        jsr     dfo_put
        ply
        iny
@next:  dex
        bpl     @pow
        lda     ts_t
        ora     #'0'
        jmp     dfo_put
no_dlo: .byte   <10, <100, <1000, <10000
no_dhi: .byte   >10, >100, >1000, >10000

; ----------------------------------------------------------------------------
; num_text — dfo_d's no_n digits, the number .ddd*10^dfo_k, after the last
; character in FOUTBUF (dfo_y), as GW-BASIC 3.23 prints them: plain when
; the point comes after at most no_pd digits (7, a double's 16), or
; before them with at most no_pd places after it in all (.0000001 and
; 1E-08, 1234567 and 1.234568E+07; .0000000000000001 and 1D-17); else
; d.ddd, then E (a double's D), the sign and two digits.
; no_form: bit 7 an exponent, bit 6 a point.
; ----------------------------------------------------------------------------
num_text:
        lda     dfo_k
        beq     @le0
        bmi     @le0
        lda     no_pd           ; K digits before the point
        cmp     dfo_k
        bcc     @e
        bra     @plain
@le0:   lda     no_n            ; places after the point: n - K
        sec
        sbc     dfo_k
        sta     ts_t
        lda     no_pd
        cmp     ts_t
        bcc     @e
@plain: lda     dfo_k
        beq     @frac
        bmi     @frac
        ldx     #0              ; K digits, 0 past the last
:       jsr     dfo_dig
        inx
        cpx     dfo_k
        bne     :-
        bra     o2_frac         ; then the point and the rest, if any
@frac:  jsr     no_point        ; the point, -K zeros, the digits
        ldx     dfo_k
        beq     @digs
:       lda     #'0'
        jsr     dfo_put
        inx
        bne     :-
@digs:  bra     o2_digs         ; (X=0)
@e:     lda     #$80
        sta     no_form
        ldx     #0              ; d.ddd, then E or D, the sign and K-1
        jsr     dfo_dig
        inx
        jsr     o2_frac
        lda     dfo_k
        dec     a
        ; falls into o2_enn
; o2_enn — E (a double's D, by VALTYP), then A's sign and two digits, A
; from -99 to 99, into FOUTBUF (dfo_put). PRINT USING's too.
o2_enn: pha
        lda     #'E'
.if DOUBLES
        bit     VALTYP
        bvc     :+
        lda     #'D'
:
.endif
        jsr     dfo_put
        ldx     #'+'
        pla                     ; (N from A)
        bpl     :+
        ldx     #'-'
        eor     #$FF
        inc     a
:       pha
        txa
        jsr     dfo_put
        pla
        ldx     #'0'-1
        sec
:       inx
        sbc     #10
        bcs     :-
        adc     #'0'+10
        pha
        txa
        jsr     dfo_put
        pla
        bra     dfo_put
; o2_frac — when digit X is one of dfo_d's no_n, a point, then digits X
; to no_n-1 (o2_digs: those digits, X under no_n). X ends at no_n.
o2_frac:
        cpx     no_n
        bcs     o2_rts
        jsr     no_point
o2_digs:
        jsr     dfo_dig
        inx
        cpx     no_n
        bne     o2_digs
o2_rts: rts
; no_point — a "." into FOUTBUF; no_form bit 6.
no_point:
        lda     #$40
        tsb     no_form
        lda     #'.'
        bra     dfo_put
; dfo_dig — digit X of dfo_d as a character (0 past no_n's) into FOUTBUF.
; X kept.
dfo_dig:
        lda     #'0'
        cpx     no_n
        bcs     dfo_put
        lda     dfo_d,x
        ora     #'0'
; dfo_put — A into FOUTBUF after the last. X kept.
dfo_put:
        ldy     dfo_y
        iny
        sta     FOUTBUF,y
        sty     dfo_y
        rts

; dfo_d lies in num_u, the number union (float.s), from PU_END on: above
; PRINT USING's number, which is live with it.
dfo_d           = num_u+PU_END  ; the digits, NO_WANT, and a byte after
NO_END          = PU_END+NO_WANT+1 ; num_u's bytes numout reaches
