.segment "CODE"

; ----------------------------------------------------------------------------
; NUMBERS AS TEXT: PRINT, STR$, PRINT USING's digits and LIST's numbers.
; One way in every build (decision "Printing numbers: one way in every
; build"): a single shows 7 digits, a double 16, the next digit rounding
; the last (half up), laid out as GW-BASIC lays them out: plain while it
; fits, else d.ddd with E (a double's D), the sign and two digits.
; LIST shows a constant with the fewest digits that read back as exactly
; the same number of the same type (decision "LIST shows all the
; digits"): up to 9 for a single, 18 for a double.
; The digits are worked out exactly, as big integers (big_*, float.s):
; the number is M*2^q, M its mantissa as a whole number; D = M*2^q/10^x
; cut off to a whole number, for an x that gives D the digits wanted, its
; first ones the number's. A whole number below 10^x is D itself (x = 0),
; so a whole number is quick.
; ----------------------------------------------------------------------------

.if DOUBLES
NO_WANT = 19                    ; exact digits: a double's 18, and one more
.else
NO_WANT = 10                    ; a single's 9, and one more
.endif

; NO_BIG — the most of fin_b (num_u) no_digits uses, M's bytes as it
; grows: PRINT USING keeps its number above them (using.s). M has no_mb
; bytes (3, or a double's 7, NO_MB here). Shifted left (x >= 0) it has
; FAC-$80 bits, 127 at most: 16 bytes. Multiplied (x < 0) by 10^-x,
; -x = no_want less INT((e-1)*77/256), at most NO_WANT+39 (e-1 = -128
; gives -39), it has under 8*NO_MB + (NO_WANT+39)*LOG2(10) bits (3.322,
; rounded up below); big_madd keeps no 0 byte on top. Then it only
; shrinks (big_shr, no_div). 24 bytes in the S builds, 32 in the D.
.if DOUBLES
NO_MB   = DMB
.else
NO_MB   = 3
.endif
NO_BIG  = .max(16, (8*NO_MB + ((NO_WANT+39)*3322+999)/1000 + 7)/8)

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
; same type. Just below a power of two the numbers lie twice as close,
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
:       jsr     no_digits
        jsr     no_pow2
        ror     no_p2           ; bit 7: a power of two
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
; (no_type VT_DBL) a double, as no_want exact digits: dfo_d holds them (0
; to 9, the first not 0), cut off, not rounded, and FAC is .ddd*10^dfo_k.
; no_mb: its mantissa bytes; no_pd: PRINT's digits, 7 or 16; no_want:
; the digits worked out, PRINT's and one more to round them, or with
; no_lst bit 7 LIST's 9 or 18 and one more. D's digits come from x =
; INT((e-1)*77/256) - no_want, e the binary exponent (77/256 is a little
; less than LOG10(2)), which gives D no_want to no_want+2 digits; only
; the first no_want are kept.
; ----------------------------------------------------------------------------
no_digits:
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
        ldx     #0              ; M, low byte first
        ldy     no_mb
:       lda     FAC,y
        sta     fin_b,x
        inx
        dey
        bne     :-
        stx     fin_bl
        lda     FAC             ; |e-1|*77, e-1 = FAC-$81: n + 4n +
        sec                     ; 8n + 64n
        sbc     #$81
        php
        bcs     :+
        eor     #$FF
        inc     a
:       sta     fin_s
        sta     big_t
        stz     fin_s+1
        stz     big_h
        ldx     #2
        jsr     @add
        ldx     #1
        jsr     @add
        ldx     #3
        jsr     @add
        plp
        lda     fin_s+1         ; its high byte, floored: x + no_want
        bcs     :+
        lda     #0
        sec
        sbc     fin_s
        lda     #0
        sbc     fin_s+1
:       sec
        sbc     no_want
        sta     dfo_x           ; x
        bpl     @div
        jsr     no_whole        ; x < 0 and a whole number: x = 0
        bcc     @mul
        stz     dfo_x
@div:   jsr     dfo_shift       ; x >= 0: M*2^q, then divided by 10^x,
        lda     dfo_x           ; 100 at a time
        sta     fin_k
:       lda     fin_k
        beq     @d
        ldx     #10
        dec     fin_k
        beq     :+
        ldx     #100
        dec     fin_k
:       jsr     no_div
        bra     :--
@mul:   lda     dfo_x           ; x < 0: M*10^-x, then *2^q
        eor     #$FF
        inc     a
        sta     fin_k
:       lda     #0
        jsr     big_madd
        dec     fin_k
        bne     :-
        jsr     dfo_shift
@d:     ldy     #0              ; D's digits, the last first, two at
:       ldx     #100            ; a time
        jsr     no_div
        ldx     #'0'-1          ; A = 10*tens + ones
        sec
@ten:   inx
        sbc     #10
        bcs     @ten
        adc     #10
        sta     dfo_t,y
        iny
        txa
        and     #$0F
        sta     dfo_t,y
        iny
        lda     fin_bl
        bne     :-
        tya                     ; a 0 on top: not one of D's
        tax
        lda     dfo_t-1,x
        bne     :+
        dex
:       txa                     ; K = x + the digits
        clc
        adc     dfo_x
        sta     dfo_k
        ldy     #0              ; the first no_want, the first first;
:       lda     #0              ; 0s past D's
        dex
        bmi     :+
        lda     dfo_t,x
:       sta     dfo_d,y
        iny
        cpy     no_want
        bne     :--
        rts
; @add — fin_s += big_h:big_t * 2^X, which it is left.
@add:   asl     big_t
        rol     big_h
        dex
        bne     @add
        lda     fin_s
        clc
        adc     big_t
        sta     fin_s
        lda     fin_s+1
        adc     big_h
        sta     fin_s+1
        rts

; no_div — fin_b = fin_b/X (10 or 100), A = the remainder; the top byte
; goes when it comes to 0. Y kept. float.s's FIN calls it too (X = 10).
no_div:
        stx     big_c
        lda     #0
        ldx     fin_bl
        beq     @rts
        phy
@byte:  dex
        ldy     #8
@bit:   asl     fin_b,x         ; a bit of the dividend in, a bit of
        rol     a               ; the quotient back in its place
        cmp     big_c
        bcc     :+
        sbc     big_c
        inc     fin_b,x
:       dey
        bne     @bit
        cpx     #0
        bne     @byte
        ldx     fin_bl
        ldy     fin_b-1,x
        bne     :+
        dec     fin_bl
:       ply
@rts:   rts

; no_whole — C=1 when FAC (no_mb mantissa bytes) is a whole number: its
; bits after the point, no_mb*8 - (FAC-$80) of them, are all 0.
no_whole:
        lda     FAC
        sec
        sbc     #$80
        beq     @no             ; below 1
        bcc     @no
        sta     big_t
        lda     no_mb
        asl     a
        asl     a
        asl     a
        sec
        sbc     big_t
        bcc     @yes            ; no bits after the point
        ldx     no_mb
@byte:  cmp     #8
        bcc     @bits
        ldy     FAC,x
        bne     @no
        dex
        sbc     #8              ; (C=1)
        bra     @byte
@bits:  tay
        beq     @yes
        lda     FAC,x
:       lsr     a
        bcs     @no
        dey
        bne     :-
@yes:   sec
        rts
@no:    clc
        rts

; dfo_shift — fin_b *2^q, q = FAC - $80 - no_mb*8: left, or right cut off.
; |q| is under 256: FAC is 1 to 255, $80+no_mb*8 152 or 184.
dfo_shift:
        lda     no_mb
        asl     a
        asl     a
        asl     a
        adc     #$80            ; (C=0)
        sta     big_t
        lda     FAC
        sec
        sbc     big_t
        stz     fin_s+1         ; (big_shl reads it; stz keeps C)
        bcs     :+              ; q >= 0: left
        eor     #$FF            ; right, by -q (eor and inc keep C)
        inc     a
:       sta     fin_s
        jcs     big_shl
        ; falls into big_shr (C=0)

; big_shr — fin_b = fin_b / 2^fin_s, cut off; fin_s under 256 (its low
; byte only is read).
big_shr:
        lda     fin_s           ; the bytes: fin_s/8
        lsr     a
        lsr     a
        lsr     a
        beq     @bits
        cmp     fin_bl
        bcc     :+
        stz     fin_bl          ; all of it goes
        rts
:       tax                     ; move down by A
        ldy     #0
:       lda     fin_b,x
        sta     fin_b,y
        iny
        inx
        cpx     fin_bl
        bne     :-
        sty     fin_bl
@bits:  lda     fin_s
        and     #7
        beq     @rts
        sta     big_t
@bit:   ldx     fin_bl
        clc
:       dex
        ror     fin_b,x
        txa
        bne     :-
        ldx     fin_bl          ; the top byte gone to 0
        lda     fin_b-1,x
        bne     :+
        dec     fin_bl
        beq     @rts
:       dec     big_t
        bne     @bit
@rts:   rts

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
        sta     big_t
        lda     no_pd
        cmp     big_t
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
; dfo_x and dfo_k are in zero page (ram.s). The rest are in num_u,
; the number union (float.s). LIST's own (no_try to no_t) from LIST_FIN
; on: above the most of fin_b its read-back FIN (no_check) can use and
; no_digits's big number, and over PRINT USING's number, which LIST never
; runs. The digits from PU_END on: above PRINT USING's number, which is
; live with them. no_r lies over dfo_t: no_digits is done with D's digits
; (copied to dfo_d) before num_round writes it.
no_try          = num_u+LIST_FIN ; LIST: the digits tried
no_p2           = no_try+1      ; LIST: bit 7, a power of two
no_v            = no_p2+1       ; LIST: the number, packed, BYTES_VAL
no_t            = no_v+BYTES_VAL ; and what its text reads back as
dfo_d           = num_u+PU_END  ; its exact digits, NO_WANT
dfo_t           = dfo_d+NO_WANT ; D's digits, the last first, NO_WANT+3
no_r            = dfo_t         ; rounded, and a 0 after them, NO_WANT
NO_END          = dfo_t+NO_WANT+3-num_u ; num_u's bytes numout reaches
; LIST_FIN — the most of fin_b FIN uses reading back a number LIST
; wrote (no_check): FOUTBUF's text, at most NO_WANT digits, the value
; 2.9E-39 or more, so k = -E (fin_cvt) is at most 39+NO_WANT. Then
; fin_cvt's Q = N*2^s has 27k/8 + 8*NO_MB+4 bits (s makes it so) before
; the k divisions shrink it; with E >= 0 it stops at 18 bytes (2^136,
; Overflow). One byte more for big_shl's carry.
LIST_FIN        = .max(18, (27*(39+NO_WANT)/8 + 8*NO_MB+4 + 7)/8 + 1)
.assert LIST_FIN >= NO_BIG, error, "num_u: LIST's own over the big number"
.assert no_t+BYTES_VAL <= num_u+PU_END, error, "num_u: LIST's own over its digits"
