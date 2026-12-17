.segment "CODE"

; ----------------------------------------------------------------------------
; NUMBERS AS TEXT: PRINT, STR$, PRINT USING's digits and LIST's numbers.
; One way in every build:
; a single shows 7 digits, a double 16, rounded to the nearest (a half up),
; laid out as GW-BASIC lays them out: plain while it
; fits, else d.ddd with E (a double's D), the sign and two digits. LIST
; shows as many as the number needs (num_list). The number is multiplied or
; divided by a power of ten (float.s ten_scale) to a whole number of 9
; digits, a double's 18, and those are taken. A whole number
; from 1 to 65535 is taken from its 16 bits (as LINPRT).
; ----------------------------------------------------------------------------

NO_WANT = 19                    ; the digits made, a double's 18, and the half

; FOUTBUF: a number's text, PRINT's, STR$'s and LIST's (and HEX$'s and
; OCT$'s, string.s; and DATE$'s and TIME$'s text, clock.s). Plain RAM in
; the code.
; The longest: a byte before it, 1.23456789012345678D+29, and the 0.
FOUTBUF:        .res    25
FOUTBUF_END:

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
        lda     #<(FOUTBUF+1)
        ldy     #>(FOUTBUF+1)
        rts

; ----------------------------------------------------------------------------
; num_list — FAC, a constant from a program line (never negative), of
; VALTYP's type, as LIST and SAVE show it, at FOUTBUF+1 ending in a 0;
; returns (Y,A) at FOUTBUF+1. The fewest digits that read back as exactly
; the number (ten_num, FIN's own way, says so): 7 digits are enough for a
; single typed with no more and 16 for a double, and 9 and 18 for any. When
; more than 7 (16) are needed and the number is exactly one of 9 (18) digits
; or fewer, that. Plain in at most 7 (16) places or as many as the digits,
; or a whole number up to 2^24 (2^56); else with E or D. Then the mark it
; needs to read back as its type: "#" for a double with no D, "!" for a
; single with no point and no E, or with more than 7 digits and no E, or
; when num_nx says that the next thing in the line would read on. After an
; E or a D no mark may stand (list_num puts a space before a number).
; ----------------------------------------------------------------------------
nl_x            = fp_t1+1       ; the number: the exponent, the mantissa
nl_k            = fp_t1         ; its dfo_k
nl_d            = fp_t2         ; its digits, as no_digits made them
num_nx:         .byte   0       ; bit 7: the next thing would read on; bit 6:
                                ; it is a number (lst_on, program.s)
num_list:
        stz     no_form
        stz     dfo_y
        lda     FAC
        bne     :+
        lda     #'0'
        jsr     dfo_put
        jmp     @mark
:       jsr     no_whole        ; a whole number under 65536
        bcc     :+
        jsr     no_dec16
        jmp     @mark
:       jsr     fp_val
        ldx     #fp_t1-fp_t0
        jsr     fp_sta
        jsr     no_digits
        lda     dfo_k
        sta     nl_k
        ldx     #NO_WANT
:       lda     dfo_d,x
        sta     nl_d,x
        dex
        bpl     :-
        ldy     no_pd           ; a double from 16 digits,
        bit     VALTYP
        bvs     @try
        dey                     ; a single from 6, so one typed with 6 or
@try:   phy                     ; fewer keeps its digits (9E9)
        jsr     @round
        stz     FACSIGN         ; the digits as N, for ten_num
        ldx     #BYTES_VAL
        stx     fin_l
:       stz     FAC,x
        dex
        bne     :-
        ldy     #0
:       lda     dfo_d,y
        jsr     fin_dig
        iny
        cpy     no_n
        bne     :-
        lda     dfo_k
        sec
        sbc     no_n
        stz     cr_ovf          ; (too big is not it, and no message)
        dec     crunch_sp
        jsr     ten_num
        stz     crunch_sp
        lda     cr_ovf
        bne     @more
        ldx     fp_len          ; (the size it was rounded to)
        dex
:       lda     FAC,x
        cmp     nl_x,x
        bne     @more
        dex
        bpl     :-
        ply
        bra     @show
@more:  ply
        cpy     no_pd
        bne     :+
        bit     nl_d+NO_WANT    ; exactly its 9 or 18 digits: those
        bmi     :+
        ldy     no_w
        bra     @last
:       iny
        cpy     no_w
        bcc     @try
@last:  jsr     @round
@show:  lda     no_pd           ; the places it may take
        cmp     no_n
        bcs     :+
        lda     no_n
:       ldx     dfo_k           ; a whole number up to 2^24 or 2^56: all
        bmi     @text           ; it needs
        ldx     no_n
        cpx     dfo_k
        beq     @whole
        bcs     @text
@whole: ldx     nl_x
        ldy     #$98
        bit     VALTYP
        bvc     :+
        ldy     #$B8
:       sty     no_pd
        cpx     no_pd
        beq     :+
        bcs     @text
:       cmp     dfo_k
        bcs     @text
        lda     dfo_k
@text:  sta     no_pd
        jsr     num_text
@mark:  lda     #'#'
        bit     no_form
        bmi     @end            ; an E or a D
        bit     VALTYP
        bvs     @put
        lda     #'!'
        bit     no_form
        bvc     @put            ; no point
        bit     num_nx
        bmi     @put
        ldx     no_n
        cpx     #8
        bcc     @end
@put:   jsr     dfo_put
@end:   jmp     no_end
; @round — the digits again, rounded to Y.
@round: lda     nl_k
        sta     dfo_k
        ldx     #NO_WANT
:       lda     nl_d,x
        sta     dfo_d,x
        dex
        bpl     :-
        bra     num_round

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
; (0 to 9, the first not 0), cut off: FAC is .ddd*10^dfo_k. After them a 5
; when what was cut is a half or more, else a 0, so num_round rounds right
; at any of them; and dfo_d+NO_WANT: bit 7 clear when nothing was cut. FAC,
; X and Y are lost.
; LOG10 is guessed from the exponent and the mantissa's top byte, dfo_k one
; more than it; the number times 10^(no_w-dfo_k) is a whole number of no_w
; digits. One digit more or fewer, and the guess was one off: again.
; ----------------------------------------------------------------------------
no_digits:
        jsr     no_prec
        lda     FACM            ; V = 256*(e-1) + the mantissa less its top
        asl     a               ; bit: 256*LOG2, near enough, + 128*256
        sta     INDEX
        lda     FAC
        dec     a
        sta     INDEX+1
        lda     #77             ; V*77/65536, and .53 more, is LOG10 + 39
        sta     RESULT
        ldx     #8
        jsr     umul_x          ; (eval.s)
        lda     RESULT+2        ; (V*77)/256
        clc
        adc     #$87
        lda     RESULT+3
        adc     #0
        sec
        sbc     #38             ; LOG10 + 1
        sta     dfo_k
        jsr     fp_val          ; the number kept where its digits go
        ldx     #dfo_d-fp_t0
        jsr     fp_sta
        bra     @go
@big:   inc     dfo_k
        .byte   $2C             ; BIT abs: skips the dec
@small: dec     dfo_k
        jsr     fp_val
        ldx     #dfo_d-fp_t0
        jsr     fp_ldfacx
@go:    stz     fp_stk
        lda     no_w
        sec
        sbc     dfo_k
        bit     fp_mode
        bmi     :+
        jsr     ten_fit         ; a single past 10^13 either way: as a
        bcc     :+              ; double
        pha
        jsr     fp_wide
        jsr     fp_dbl
        pla
:       jsr     ten_scale
        lda     fp_len          ; its units to the mantissa's bottom bit
        asl     a
        asl     a
        asl     a
        ora     #$80
        sec
        sbc     FAC
        bcc     @big            ; (2^32 or more)
        stz     ts_c            ; bit 0: the last bit that went, the half
        beq     @whole
        sta     ts_n
@down:  lda     ts_c
        tsb     fp_stk
        ldx     #0
        ldy     fp_len
        clc
:       ror     FACM,x
        inx
        dey
        bne     :-
        stz     ts_c            ; (C to bit 0; the rest is in fp_stk)
        rol     ts_c
        dec     ts_n
        bne     @down
@whole: lda     no_w            ; to decimal, two digits a byte, by doubling:
        lsr     a               ; 5 bytes or 10 at fp_r
        inc     a
        sta     ts_n
        ldx     #9
:       stz     fp_r,x
        dex
        bpl     :-
        ldy     #0
        sed
@byte:  lda     FACM,y
        sta     fp_mb
        phy
        ldy     #8
@bit:   ldx     ts_n
        asl     fp_mb
:       lda     fp_r-1,x
        adc     fp_r-1,x
        sta     fp_r-1,x
        dex
        bne     :-
        dey
        bne     @bit
        ply
        iny
        cpy     fp_len
        bne     @byte
        cld
        ldx     #0              ; a single: digit 1 of 0 to 9 is 0, then its
        lda     fp_r            ; 9; a double: 0 and 1 of 0 to 19 are
        bit     VALTYP
        bvc     :+
        tay
        bne     @to_big
        inx
        lda     fp_r+1
        cmp     #$10
        bcc     @to_small
        bra     @out
:       cmp     #$10
        bcc     @past_big
@to_big:
        jmp     @big
@past_big:
        tay
        bne     @past_small
@to_small:
        jmp     @small
@past_small:
@out:   ldy     #0              ; X: the byte; Y: the digit
        bit     VALTYP
        bvc     @low            ; (a single's first is a byte's low one)
@high:  lda     fp_r,x
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     dfo_d,y
        iny
@low:   lda     fp_r,x
        and     #$0F
        sta     dfo_d,y
        iny
        inx
        cpx     ts_n
        bne     @high
        lda     ts_c            ; the half
        beq     :+
        lda     #5
:       sta     dfo_d,y
        ora     fp_stk
        beq     :+
        lda     #$80
:       sta     dfo_d+NO_WANT
        rts

; no_prec — by VALTYP: no_pd, PRINT's digits (7, or 16); no_w, the
; digits made. A big whole number the type holds exactly, up to 2^24 (2^56),
; has one digit more, so all of them show. X changed, Y kept.
no_prec:
        lda     #7
        ldx     #2              ; the mantissa's last byte
        bit     VALTYP
        bvc     :+
        lda     #16
        ldx     #6
:       sta     no_pd
        clc
        adc     #2
        sta     no_w
        txa                     ; $98 or $B8: 2^23 or 2^55's exponent
        asl     a
        asl     a
        asl     a
        adc     #$88            ; (C=0)
        sec
        sbc     FAC             ; the bits after the point
        cmp     #3
        bcc     @frac           ; (else under 2^22 or 2^54: it fits)
        inc     a
        bne     @rts
        lda     FACM            ; over: 2^24 or 2^56 itself
        asl     a
:       ora     FACM,x
        dex
        bne     :-
        tax
        bne     @rts
@big:   inc     no_pd
@rts:   rts
@frac:  pha
        lda     FACM,x
        plx
:       dex
        bmi     @big
        lsr     a
        bcc     :-
        rts

; no_whole — C=1 when FAC (not 0) is a whole number from 1 to 65535:
; ts_h:ts_t its 16 bits. The mantissa from FAC+3 on must be 0, and the
; bits shifted out below the units.
no_whole:
        lda     FAC
        cmp     #$81
        bcc     @no             ; under 1
        cmp     #$91
        bcs     @no             ; 65536 or more
        ldx     #BYTES_FP-1
        bit     VALTYP
        bvc     :+
        ldx     #BYTES_DBL-1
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
        bit     VALTYP
        bvc     :+
        lda     #'D'
:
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
