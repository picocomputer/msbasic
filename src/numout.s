.segment "CODE"

; ----------------------------------------------------------------------------
; NUMBERS AS TEXT: PRINT, STR$, PRINT USING's digits and LIST's numbers.
; One way in every build (decision "Printing numbers: one way in every
; build"): a single shows 7 digits, a double 16, the next digit rounding
; the last (half up), laid out as GW-BASIC lays them out: plain while it
; fits, else d.ddd with E (a double's D), the sign and two digits.
; LIST shows a constant with the fewest digits that read back as the
; same number of the same type (decision "LIST shows all the digits"):
; up to 9 for a single, 18 for a double; when none reads back, 9 (18).
; PRINT and STR$ take a whole number from 1 to 65535 from its 16 bits
; (as LINPRT). Any other number has its digits worked out in floating
; point (decision "Numbers in and out by float arithmetic"): it is
; scaled by a power of ten to between about .09 and 2.2 (float.s
; ten_scale), and its digits are then taken one at a time, each the
; whole part of the rest times ten. The last digit shown can be one off.
; ----------------------------------------------------------------------------

.if DOUBLES
NO_WANT = 19                    ; the most digits made: LIST's 18, and one more
.else
NO_WANT = 10                    ; a single's 9, and one more
.endif

; FOUTBUF: a number's text, PRINT's, STR$'s and LIST's (and HEX$'s and
; OCT$'s, string.s; and DATE$'s and TIME$'s text, clock.s); in the D
; builds LIST's single of 8 or 9 digits is plain (.000...00123456789!).
; Plain RAM in the code. LIST reads it back with CHRGET (no_check), as
; plain RAM (text.s txt_raw).
.if DOUBLES
FOUTBUF:        .res    52
.else
FOUTBUF:        .res    17
.endif

; ----------------------------------------------------------------------------
; FOUT — FAC, a single (whatever VALTYP holds), as PRINT shows it, at
; FOUTBUF+1, a space or "-" first, ending in a 0; returns (Y,A) at
; FOUTBUF+1. FOUT1: Y = where the sign goes (0: STR$ and LIST, which
; leave it out by starting at FOUTBUF+1). FOUTV and FOUT1V: the same for
; an expression's value, a double (VALTYP VT_DBL, the D builds) too.
; ----------------------------------------------------------------------------
.if DOUBLES
FOUTV:
        ldy     #$01
FOUT1V:
        lda     VALTYP
        cmp     #VT_DBL
        beq     fout_go         ; A = VT_DBL
        bra     FOUT1
.else
FOUTV           := FOUT         ; (a single, always)
FOUT1V          := FOUT1
FOUT:                           ; (the D builds call FOUTV or FOUT1)
        ldy     #$01
.endif
FOUT1:
        lda     #0
fout_go:
        sta     no_type
        stz     no_lst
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
        ldy     no_pd           ; PRINT's digits, rounded by the next
        lda     dfo_d,y
        cmp     #5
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
; type no_type, as LIST shows it, at FOUTBUF+1 ending in a 0; returns
; (Y,A) at FOUTBUF+1. Rounded to n digits, n = 1, 2, ..., each try read
; back by FIN as LOAD reads it, until one gives the same number of the
; same type; when none does, the last try, no_want-1 digits. Just below a power of two the numbers lie twice as close,
; so there a try rounded down that fails is tried rounded up too.
; ----------------------------------------------------------------------------
num_list:
        lda     #$80
        sta     no_lst
        ldx     #<no_v
        ldy     #>no_v
        jsr     no_pack
        stz     dfo_y
        lda     FAC
        bne     :+
        stz     no_form         ; 0: "0", then its "!" or "#"
        lda     #1
        sta     no_n
        lda     #'0'
        jsr     dfo_put
        jsr     no_suffix
        bra     no_end
:       jsr     no_size
        jsr     no_pow2
        ror     no_p2           ; bit 7: a power of two
        jsr     no_scale
        lda     #1
@try:   sta     no_try
        tay
        lda     dfo_d,y         ; rounded by the next digit, half up
        cmp     #5
        php
        jsr     num_round
        jsr     no_check
        pla
        bcs     @rts            ; it reads back
        lsr     a               ; rounded up already?
        bcs     @next
        bit     no_p2
        bpl     @next
        ldy     no_try
        sec
        jsr     num_round
        jsr     no_check
        bcs     @rts
@next:  lda     no_try
        inc     a
        cmp     no_want
        bcc     @try
@rts:   bra     no_ptr

; ----------------------------------------------------------------------------
; num_round — no_r = the first Y digits of dfo_d (Y from 0, PRINT
; USING's, to no_want-1), plus one in the last place when C=1; no_r+Y is
; 0. no_n = how many, less the 0s at the end; no_rk = dfo_k, one more when
; it carries out (99.96 to 100.0; with Y = 0, a 1). X = no_n; Y kept.
; ----------------------------------------------------------------------------
num_round:
        php
        sty     no_n
        lda     dfo_k
        sta     no_rk
        ldx     #0
@cp:    cpx     no_n
        beq     :+
        lda     dfo_d,x
        sta     no_r,x
        inx
        bra     @cp
:       stz     no_r,x
        plp
        bcc     @trim
@up:    dex
        bmi     @carry
        lda     no_r,x
        inc     a
        sta     no_r,x
        cmp     #10
        bcc     @trim
        stz     no_r,x
        bra     @up
@carry: inc     no_r            ; all 9s: a 1 and 0s, ten times as much
        inc     no_rk
        inc     no_n            ; (for Y = 0: the 1)
@trim:  ldx     no_n
        beq     @rts            ; (Y = 0, not rounded up: none)
:       dex
        lda     no_r,x
        beq     :-
        inx
        stx     no_n
@rts:   rts

; no_check — no_r as LIST shows it, at FOUTBUF+1; C=1 when it reads back
; as no_v and no_type. What FIN changes that LIST needs is kept: TXTPTR
; and LOWTRX (list_line's line). A number too big (a try rounded up past
; the largest) comes back by crunch_unwind, with nothing printed.
no_check:
        stz     dfo_y
        jsr     num_text
        jsr     no_suffix
        jsr     no_end          ; (its A and Y not needed)
        lda     TXTPTR          ; TXTPTR's RAM address, kept as it is:
        pha                     ; CHRGET reads FOUTBUF as plain RAM
        lda     TXTPTR+1        ; (txt_raw: text.s), and TXTPG and PIN0
        pha                     ; stay as they are. Nothing here looks a
        lda     LOWTRX          ; page up, so TXTPTR+1's frame still
        pha                     ; holds TXTPG when it is put back.
        lda     LOWTRX+1
        pha
        lda     #$80
        sta     txt_raw
        lda     #<FOUTBUF
        sta     TXTPTR
        lda     #>FOUTBUF
        sta     TXTPTR+1
        lda     #<@fail
        sta     crunch_to
        lda     #>@fail
        sta     crunch_to+1
        jsr     CHRGET          ; (A and C for FIN)
        tsx
        stx     crunch_sp       ; FIN's error comes back to @fail
        ldx     #0              ; program text (FIN's mode 0)
        jsr     FIN
        stz     crunch_sp
.if DOUBLES
        lda     VALTYP          ; the same type?
        cmp     no_type
        bne     @fail
.endif
        ldx     #<no_t
        ldy     #>no_t
        jsr     no_pack
        ldx     no_mb           ; the same bytes?
:       lda     no_v,x
        cmp     no_t,x
        bne     @fail
        dex
        bpl     :-
        sec
        bra     @out
@fail:  clc
@out:   stz     txt_raw
        pla
        sta     LOWTRX+1
        pla
        sta     LOWTRX
        pla
        sta     TXTPTR+1
        pla
        sta     TXTPTR
        rts

; no_suffix — after LIST's number in FOUTBUF, what it needs to read back
; as its type: a "#" after a double with no D (1.5#, 100#); a "!" after a
; single with no "." and no E (100!), and in the D builds after one of 8
; digits or more (it would read as a double; num_text lays it out plain,
; since a "!" can't follow an exponent).
no_suffix:
.if DOUBLES
        lda     no_type
        beq     @sng
        bit     no_form
        bmi     @rts            ; a D
        lda     #'#'
        jmp     dfo_put
@sng:   lda     no_n
        cmp     #8
        bcs     @bang
.endif
        lda     no_form
        bne     @rts            ; a point or an E
@bang:  lda     #'!'
        jmp     dfo_put
@rts:   rts

; no_pack — FAC packed at (Y,X), as a single or (no_type) a double.
no_pack:
.if DOUBLES
        lda     no_type
        jne     dstore
.endif
        jmp     STORE_FAC_AT_YX_ROUNDED

; no_pow2 — C=1 when FAC's mantissa is a power of two: $80, then 0s.
no_pow2:
        ldx     no_mb
:       dex
        beq     @top
        lda     FAC+1,x
        bne     @no
        bra     :-
@top:   lda     FAC+1
        cmp     #$80
        beq     @rts            ; (C=1)
@no:    clc
@rts:   rts

; ----------------------------------------------------------------------------
; no_digits — FAC (not 0; its sign is not looked at), a single or
; (no_type VT_DBL) a double, as no_want digits: dfo_d holds them (0 to
; 9, the first not 0), cut off, not rounded, and FAC is .ddd*10^dfo_k.
; FAC is lost. no_size — no_mb: its mantissa bytes; no_pd: PRINT's
; digits, 7 or 16; no_want: the digits made, PRINT's and one more to
; round them, or with no_lst bit 7 LIST's 9 or 18 and one more. X and Y
; lost. no_scale — no_digits after no_size.
; The number lies from 10^x to 10^(x+1) or a little more, x = INT((e-1)*
; 77/256), e the binary exponent (77/256 is a little less than
; LOG10(2)); scaled by 10^-(x+1) it lies from about .09 to 2.2: its whole
; part is the first digit or none, and nb holds it as a whole byte and
; the mantissa's bits after it (dfo_x the lowest byte). Each digit after
; that is what carries out of the top when the bits are times ten.
; ----------------------------------------------------------------------------
no_digits:
        jsr     no_size
no_scale:
.if DOUBLES
        lda     VALTYP          ; the precision is the number's
        pha
        lda     no_type
        sta     VALTYP
.endif
        stz     FACSIGN
        stz     FACEXTENSION
        stz     fp_sticky
        lda     FAC             ; |e-1|*77, e-1 = FAC-$81: n + 4n +
        sec                     ; 8n + 64n
        sbc     #$81
        php
        bcs     :+
        eor     #$FF
        inc     a
:       sta     ts_n
        sta     ts_t
        stz     ts_k
        stz     ts_h
        ldx     #2
        jsr     @add
        ldx     #1
        jsr     @add
        ldx     #3
        jsr     @add
        plp
        lda     ts_k            ; its high byte, floored: x
        bcs     :+
        lda     #0
        sec
        sbc     ts_n
        lda     #0
        sbc     ts_k
:       inc     a               ; FAC*10^-(x+1), and K = x+1
        sta     dfo_k
        eor     #$FF
        inc     a
        jsr     ten_scale
        ldx     #NB-1           ; nb: 0 for the whole part, then the
        stz     nb,x            ; mantissa, FACEXTENSION and a 0
        ldy     #1
:       dex
        lda     FAC,y
        sta     nb,x
        iny
        cpy     no_mb
        bcc     :-
        beq     :-
        dex
        lda     FACEXTENSION
        sta     nb,x
        dex                     ; then the byte below, 0
        stz     nb,x
        stx     dfo_x
        lda     fp_sticky       ; the scaling cut something off: the
        beq     @put0           ; true value lies above what is left,
        dec     nb,x            ; by up to two steps of FACEXTENSION
        inx                     ; (the S builds' FDIVX may make one bit
        lda     nb,x            ; less) or a little more after several
        clc                     ; steps: up by about three, so one that
        adc     #2              ; is exactly halfway in the digits
        sta     nb,x            ; rounds up, as it should
        bcc     @put0
:       inx
        inc     nb,x
        beq     :-
@put0:
        lda     #NB             ; Y = its bytes
        sec
        sbc     dfo_x
        sta     ts_j
        lda     FAC             ; the point after the whole byte: FAC
        sec                     ; is .09 to 2.2, so up 2 bits at most,
        sbc     #$80            ; down 3
        beq     @dig
        bmi     @down
        tax
@up:    ldy     ts_j
        phx
        ldx     dfo_x
        clc
:       rol     nb,x
        inx
        dey
        bne     :-
        plx
        dex
        bne     @up
        bra     @dig
@down:  tax
@dn:    ldy     ts_j
        phx
        ldx     #NB-1
        clc
:       ror     nb,x
        dex
        dey
        bne     :-
        plx
        inx
        bne     @dn
@dig:   lda     #NB             ; (nb_x10: to nb's top)
        sta     nb_l
        ldy     #0              ; the digits, the whole part first
        lda     nb+NB-1
        beq     @next
        inc     dfo_k           ; 1 or 2: .IFFF*10^(x+2)
@put:   sta     dfo_d,y
        iny
        cpy     no_want
        beq     @end
@next:  stz     nb+NB-1
        ldx     dfo_x
        lda     #0
        jsr     nb_x10
        lda     nb+NB-1
        bne     @put
        cpy     #0
        bne     @put
        dec     dfo_k           ; a 0 before the first digit
        bra     @next
@end:
.if DOUBLES
        pla
        sta     VALTYP
.endif
        rts
; @add — ts_k:ts_n += ts_h:ts_t * 2^X, which it is left.
@add:   asl     ts_t
        rol     ts_h
        dex
        bne     @add
        lda     ts_n
        clc
        adc     ts_t
        sta     ts_n
        lda     ts_k
        adc     ts_h
        sta     ts_k
        rts

; no_size — see no_digits.
no_size:
        ldx     #3
        ldy     #7
.if DOUBLES
        bit     no_type         ; (VT_DBL is bit 6)
        bvc     :+
        ldx     #DMB
        ldy     #16
:
.endif
        stx     no_mb
        sty     no_pd
        iny
        bit     no_lst
        bpl     :+
        iny
        iny
:       sty     no_want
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
; num_text — no_r's no_n digits, the number .ddd*10^no_rk, after the last
; character in FOUTBUF (dfo_y), as GW-BASIC 3.23 prints them: plain when
; the point comes after at most no_pd digits (7, a double's 16), or
; before them with at most no_pd places after it in all (.0000001 and
; 1E-08, 1234567 and 1.234568E+07; .0000000000000001 and 1D-17); else
; d.ddd, then E (a double's D), the sign and two digits. In the D builds
; a single of 8 or more digits (LIST's) is always plain: it reads back as
; a single only with a "!" after it, which can't follow an exponent.
; no_form: bit 7 an exponent, bit 6 a point.
; ----------------------------------------------------------------------------
num_text:
        stz     no_form
.if DOUBLES
        lda     no_type
        bne     :+
        lda     no_n
        cmp     #8
        bcs     @plain
:
.endif
        lda     no_rk
        beq     @le0
        bmi     @le0
        lda     no_pd           ; K digits before the point
        cmp     no_rk
        bcc     @e
        bra     @plain
@le0:   lda     no_n            ; places after the point: n - K
        sec
        sbc     no_rk
        sta     ts_t
        lda     no_pd
        cmp     ts_t
        bcc     @e
@plain: lda     no_rk
        beq     @frac
        bmi     @frac
        ldx     #0              ; K digits, 0 past the last
:       jsr     dfo_dig
        inx
        cpx     no_rk
        bne     :-
        bra     o2_frac         ; then the point and the rest, if any
@frac:  jsr     no_point        ; the point, -K zeros, the digits
        ldx     no_rk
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
        lda     no_rk
        dec     a
        ; falls into o2_enn
; o2_enn — E (a double's D, by no_type), then A's sign and two digits, A
; from -99 to 99, into FOUTBUF (dfo_put). PRINT USING's too.
o2_enn: pha
        lda     #'E'
.if DOUBLES
        ldx     no_type
        beq     :+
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
; o2_frac — when digit X is one of no_r's no_n, a point, then digits X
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
; dfo_dig — digit X of no_r as a character (0 past no_n's) into FOUTBUF.
; X kept.
dfo_dig:
        lda     #'0'
        cpx     no_n
        bcs     dfo_put
        lda     no_r,x
        ora     #'0'
; dfo_put — A into FOUTBUF after the last. X kept.
dfo_put:
        ldy     dfo_y
        iny
        sta     FOUTBUF,y
        sty     dfo_y
        rts

; no_type, no_mb, no_n, no_rk, no_form, dfo_y, no_lst, no_pd, no_want,
; dfo_x and dfo_k are in zero page or LOWBSS (ram.s). The rest are in
; num_u, the number union (float.s). LIST's own (no_try to no_t) from
; TS_END on: above all FIN uses (its read-back FIN, no_check) and the
; digits being made, and over PRINT USING's number, which LIST never
; runs. The digits from PU_END on: above PRINT USING's number, which is
; live with them.
no_try          = num_u+TS_END  ; LIST: the digits tried
no_p2           = no_try+1      ; LIST: bit 7, a power of two
no_v            = no_p2+1       ; LIST: the number, packed, BYTES_VAL
no_t            = no_v+BYTES_VAL ; and what its text reads back as
dfo_d           = num_u+PU_END  ; its digits, NO_WANT
no_r            = dfo_d+NO_WANT ; rounded, and a 0 after them, NO_WANT
NO_END          = no_r+NO_WANT-num_u ; num_u's bytes numout reaches
.assert no_t+BYTES_VAL <= num_u+PU_END, error, "num_u: LIST's own over its digits"
