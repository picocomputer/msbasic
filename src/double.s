.segment "CODE"

; ----------------------------------------------------------------------------
; DOUBLES, THE D BUILDS (4D AND 5D): GW-BASIC's double precision. A double
; is 8 bytes, the single's exponent byte and a 56-bit mantissa, so it has
; the single's range and 16 digits. Unpacked it is FAC (or ARG): the
; exponent, then FAC+1 to FAC+7 the mantissa, top bit set, FACSIGN its
; sign; FACEXTENSION and fp_sticky hold what falls below the mantissa
; while it is worked out. An expression's value is a double when VALTYP
; is VT_DBL (defines.s); a single in FAC then has FAC+4 to FAC+7 0.
; As in GW-BASIC (without its /D switch), + - * / and the relations are
; worked out as doubles when either side is one; ^ and the functions
; SQR, LOG, EXP, SIN, COS, TAN and ATN take singles. Rounding and the
; limits are the singles' rules (decisions "Rounding: halfway to even",
; "Results too close to zero collapse to 0"): every result is the
; nearest double, a halfway one the even one; too close to zero is 0;
; too big is OVERFLOW.
; ----------------------------------------------------------------------------

DMB             := BYTES_DBL - 1        ; a double's mantissa bytes

; ----------------------------------------------------------------------------
; FRCSNG — a double (VALTYP VT_DBL) made the nearest single, as GW-
; BASIC's CSNG; anything else is left as it is. FRCSNGI — the same, but
; rounded to odd: if any bit that goes was set, the single's last bit is
; set, so a rounding to a whole number after it (CINT, an integer
; variable, a subscript, a file number) gives what it gives for the
; double itself. Both leave VALTYP 0 and FAC+4 to FAC+7 0. X and Y kept.
; ----------------------------------------------------------------------------
FRCSNG:
        lda     VALTYP
        cmp     #VT_DBL
        bne     frc_rts
        jsr     dbl_low
        jmp     ROUND_FAC
FRCSNGI:
        lda     VALTYP
        cmp     #VT_DBL
        bne     frc_rts
        jsr     dbl_low
        lda     FACEXTENSION
        ora     fp_sticky
        beq     :+
        lda     FAC
        beq     :+
        lda     #$01
        tsb     FAC_LAST
:       stz     FACEXTENSION
        stz     fp_sticky
frc_rts:
        rts

; dbl_low — FAC+4 to FACEXTENSION, whether FAC+5 to FAC+7 are not 0 to
; fp_sticky; FAC+4 to FAC+7 and VALTYP 0. X and Y kept.
dbl_low:
        lda     FAC+4
        sta     FACEXTENSION
        lda     FAC+5
        ora     FAC+6
        ora     FAC+7
        sta     fp_sticky
        stz     FAC+4
        stz     FAC+5
        stz     FAC+6
        stz     FAC+7
        stz     VALTYP
        rts

; ----------------------------------------------------------------------------
; CDBLF — FAC made a double: a single gains four 0 bytes (exactly the
; same number, as GW-BASIC's CDBL). arg_dbl: ARG the same, by ARGTYP.
; X and Y kept.
; ----------------------------------------------------------------------------
CDBLF:
        lda     VALTYP
        cmp     #VT_DBL
        beq     frc_rts
        stz     FAC+4
        stz     FAC+5
        stz     FAC+6
        stz     FAC+7
        lda     #VT_DBL
        sta     VALTYP
        rts
arg_dbl:
        lda     ARGTYP
        cmp     #VT_DBL
        beq     frc_rts
        stz     ARG+4
        stz     ARG+5
        stz     ARG+6
        stz     ARG+7
        rts

; ----------------------------------------------------------------------------
; dload_fac — FAC = the packed double at (Y,A); VALTYP VT_DBL. dload_arg —
; ARG the same, SGNCPR set, A = FAC (as LOAD_ARG_FROM_YA). INDEX is
; used.
; ----------------------------------------------------------------------------
dload_fac:
        ldx     #FAC
        jsr     dload
        lda     #VT_DBL
        sta     VALTYP
        rts
dload_arg:
        ldx     #ARG
        jsr     dload
        lda     ARGSIGN
        eor     FACSIGN
        sta     SGNCPR
        lda     FAC
        rts
; dload — the packed double at (Y,A) unpacked at X (FAC or ARG).
dload:
        sta     INDEX
        sty     INDEX+1
        lda     (INDEX)
        sta     0,x
        beq     @zero           ; 0: its mantissa 0 too
        phx
        ldy     #1
:       inx
        lda     (INDEX),y
        sta     0,x
        iny
        cpy     #BYTES_DBL
        bne     :-
        plx
        lda     1,x             ; the sign, then the top bit back
        sta     BYTES_DBL,x     ; (FACSIGN or ARGSIGN)
        ora     #$80
        sta     1,x
        bra     @rts
@zero:  ldy     #BYTES_DBL
:       stz     0,x
        inx
        dey
        bne     :-
        stz     0,x             ; the sign
@rts:   stz     FACEXTENSION
        rts

; ----------------------------------------------------------------------------
; dstore — FAC, a rounded double, packed at (Y,X); 0 is 8 zeros.
; ----------------------------------------------------------------------------
dstore:
        stx     INDEX
        sty     INDEX+1
        ldy     #BYTES_DBL-1
        lda     FAC
        beq     @zero
:       lda     FAC,y
        sta     (INDEX),y
        dey
        bne     :-
        lda     FACSIGN
        ora     #$7F
        and     FAC+1
        ldy     #1
        sta     (INDEX),y
        lda     FAC
        sta     (INDEX)
        rts
@zero:  sta     (INDEX),y
        dey
        bpl     @zero
        rts

; ----------------------------------------------------------------------------
; dround — FAC rounded to 56 bits by FACEXTENSION and fp_sticky, as
; ROUND_FAC rounds a single: above halfway up, exactly halfway to the
; even one; both left 0. A mantissa that carries out is .1 with the
; exponent one more; past the top, OVERFLOW.
; ----------------------------------------------------------------------------
dround:
        lda     FAC
        beq     @keep
        asl     FACEXTENSION    ; C: the half bit
        bcc     @keep
        bne     @up             ; more below it
        lda     fp_sticky
        bne     @up             ; more below the extension
        lda     FAC+DMB         ; exactly halfway: up only if odd
        lsr     a
        bcc     @keep
@up:    stz     FACEXTENSION
        stz     fp_sticky
        ldx     #DMB
:       inc     FAC,x
        bne     @rts
        dex
        bne     :-
        lda     #$80            ; all ones were rounded up: .1, and
        sta     FAC+1           ; twice as much
        inc     FAC
        bne     @rts
        jmp     OVERFLOW
@keep:  stz     FACEXTENSION
        stz     fp_sticky
@rts:   rts

; ----------------------------------------------------------------------------
; dnorm — FAC normalized: shifted left, with FACEXTENSION, until FAC+1's
; top bit is set, the exponent one less a bit; a mantissa of 0, or an
; exponent that runs out, is 0 (too close to zero). Then dround.
; ----------------------------------------------------------------------------
dnorm:
        ldy     #DMB+1          ; whole bytes first, 8 at most
@byte:  lda     FAC+1
        bne     @bits
        dey
        beq     @zero           ; all of it 0
        ldx     #1
:       lda     FAC+1,x
        sta     FAC,x
        inx
        cpx     #DMB
        bne     :-
        lda     FACEXTENSION
        sta     FAC+DMB
        stz     FACEXTENSION
        lda     FAC
        sec
        sbc     #8
        bcc     @zero
        beq     @zero
        sta     FAC
        bra     @byte
@bits:  bmi     @done
@bit:   asl     FACEXTENSION
        ldx     #DMB
:       rol     FAC,x
        dex
        bne     :-
        dec     FAC
        beq     @zero
        bit     FAC+1
        bpl     @bit
@done:  jmp     dround
@zero:  jmp     ZERO_FAC

; ----------------------------------------------------------------------------
; dadd — FAC = ARG + FAC; dsub — FAC = ARG - FAC; both doubles. The one
; with the smaller exponent is shifted right to line up with the other,
; the bits that fall below FACEXTENSION kept in fp_sticky, as FADDX does.
; ----------------------------------------------------------------------------
dsub:
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN
dadd:
        lda     FAC
        bne     :+
        jmp     darg_fac        ; ARG + 0
:       lda     ARG
        beq     @rts            ; 0 + FAC
        cmp     FAC
        bcs     :+
        jsr     dswap           ; ARG has the bigger exponent
:       stz     FACEXTENSION
        stz     fp_sticky
        lda     ARG
        sec
        sbc     FAC
        jsr     dshr            ; FAC lined up with ARG
        lda     ARG
        sta     FAC
        lda     ARGSIGN
        eor     FACSIGN
        bmi     @sub
        clc                     ; the same signs: the sum
        ldx     #DMB
:       lda     FAC,x
        adc     ARG,x
        sta     FAC,x
        dex
        bne     :-
        lda     ARGSIGN
        sta     FACSIGN
        bcc     @round
        ldx     #<-DMB          ; carried out: one bit right
:       ror     FAC+DMB+1,x     ; (FAC+1 to FAC+7; inx keeps C)
        inx
        bne     :-
        ror     FACEXTENSION
        bcc     :+
        rol     fp_sticky       ; C=1: a bit fell off the end
:       inc     FAC
        bne     @round
        jmp     OVERFLOW
@round: jmp     dround
@sub:   lda     #0              ; the difference, ARG - FAC; bits that
        cmp     fp_sticky       ; fell off FAC make it a little less:
        sbc     FACEXTENSION    ; one borrowed at the bottom
        sta     FACEXTENSION
        ldx     #DMB
:       lda     ARG,x
        sbc     FAC,x
        sta     FAC,x
        dex
        bne     :-
        lda     ARGSIGN
        sta     FACSIGN
        bcs     :+
        jsr     dneg_mant       ; FAC was the bigger (the exponents are
        lda     FACSIGN         ; the same, so nothing fell off)
        eor     #$FF
        sta     FACSIGN
:       jmp     dnorm
@rts:   rts

; darg_fac — FAC = ARG.
darg_fac:
        ldx     #BYTES_DBL
:       lda     ARG,x
        sta     FAC,x
        dex
        bpl     :-
        stz     FACEXTENSION
        rts

; dswap — FAC and ARG change places.
dswap:
        ldx     #BYTES_DBL
:       lda     ARG,x
        ldy     FAC,x
        sta     FAC,x
        sty     ARG,x
        dex
        bpl     :-
        rts

; dneg_mant — FAC+1 to FAC+7 and FACEXTENSION negated (two's complement).
dneg_mant:
        lda     FACEXTENSION
        eor     #$FF
        clc
        adc     #1
        sta     FACEXTENSION
        ldx     #DMB
:       lda     FAC,x
        eor     #$FF
        adc     #0
        sta     FAC,x
        dex
        bne     :-
        rts

; dshr — FAC+1 to FAC+7 and FACEXTENSION shifted right A bits; what falls
; off the end goes to fp_sticky.
dshr:
        cmp     #BYTES_DBL*8
        bcc     @some
        lda     FACEXTENSION    ; all of it
        ldx     #DMB
:       ora     FAC,x
        stz     FAC,x
        dex
        bne     :-
        stz     FACEXTENSION
        ora     fp_sticky
        sta     fp_sticky
        rts
@some:  tay
@bytes: cpy     #8
        bcc     @bits
        lda     FACEXTENSION    ; a whole byte
        ora     fp_sticky
        sta     fp_sticky
        lda     FAC+DMB
        sta     FACEXTENSION
        ldx     #DMB-1
:       lda     FAC,x
        sta     FAC+1,x
        dex
        bne     :-
        stz     FAC+1
        tya
        sbc     #8              ; C=1
        tay
        bra     @bytes
@bits:  cpy     #0
        beq     @rts
        clc
        ldx     #<-DMB
:       ror     FAC+DMB+1,x
        inx
        bne     :-
        ror     FACEXTENSION
        bcc     :+
        rol     fp_sticky
:       dey
        bra     @bits
@rts:   rts

; ----------------------------------------------------------------------------
; dmul — FAC = ARG * FAC. As FMULX: for each bit of FAC's mantissa, from
; the bottom, ARG's is added in when it is set, and the sum shifted right;
; the top 64 bits are kept, the rest in fp_sticky. A 0 byte is a shift of
; 8 at once (a single made a double has four).
; ----------------------------------------------------------------------------
dmul:
        lda     FAC
        jeq     @rts            ; 0 * ARG
        lda     ARG
        jeq     ZERO_FAC        ; ARG = 0
        lda     ARGSIGN
        eor     FACSIGN
        sta     FACSIGN
        lda     ARG             ; the exponent, ARG + FAC - $80, 16 bits
        clc                     ; in dd_e; it is checked once the
        adc     FAC             ; product is normalized
        sta     dd_e
        lda     #0
        adc     #0
        sta     dd_e+1
        lda     dd_e
        sec
        sbc     #$80
        sta     dd_e
        bcs     :+
        dec     dd_e+1
:       stz     FACEXTENSION
        stz     fp_sticky
        ldx     #DMB-1
:       stz     DRES,x
        dex
        bpl     :-
        ldx     #DMB            ; FAC+7 first
@mbyte: lda     FAC,x
        bne     @bits
        lda     FACEXTENSION    ; a 0 byte: 8 bits right at once
        ora     fp_sticky
        sta     fp_sticky
        lda     DRES+DMB-1
        sta     FACEXTENSION
        ldy     #DMB-2
:       lda     DRES,y
        sta     DRES+1,y
        dey
        bpl     :-
        stz     DRES
        bra     @next
@bits:  lsr     a               ; the bits, the bottom first; a 1 above
        ora     #$80            ; them marks the end
@bit:   tay
        bcc     @shift
        phx
        clc
        ldx     #DMB-1
:       lda     DRES,x
        adc     ARG+1,x
        sta     DRES,x
        dex
        bpl     :-
        plx
@shift: ror     DRES
        ror     DRES+1
        ror     DRES+2
        ror     DRES+3
        ror     DRES+4
        ror     DRES+5
        ror     DRES+6
        ror     FACEXTENSION
        bcc     :+
        rol     fp_sticky       ; C=1: a bit fell off the end
:       tya
        lsr     a
        bne     @bit
@next:  dex
        bne     @mbyte
        bit     DRES            ; the product of two halves or more is a
        bmi     @norm           ; quarter or more: one bit left at most
        asl     FACEXTENSION
        ldx     #DMB-1
:       rol     DRES,x
        dex
        bpl     :-
        lda     dd_e
        bne     :+
        dec     dd_e+1
:       dec     dd_e
@norm:  lda     dd_e+1          ; too big: OVERFLOW; too close to zero: 0
        bmi     @zero
        bne     @ovf
        lda     dd_e
        beq     @zero
        sta     FAC
        ldx     #DMB-1
:       lda     DRES,x
        sta     FAC+1,x
        dex
        bpl     :-
        jmp     dround
@zero:  jmp     ZERO_FAC
@ovf:   jmp     OVERFLOW
@rts:   rts

; ----------------------------------------------------------------------------
; ddiv — FAC = ARG / FAC. The quotient's bits one at a time, as FDIVX
; finds them: 64 of them (65 when the first is 0), what is left over
; fp_sticky. By 0: as L3A02 for singles.
; ----------------------------------------------------------------------------
ddiv:
        lda     FAC
        bne     :+
        jmp     L3A02           ; division by zero
:       lda     ARG
        jeq     ZERO_FAC        ; 0 / FAC
        lda     ARGSIGN
        eor     FACSIGN
        sta     FACSIGN
        lda     ARG             ; the exponent: ARG - FAC + $81, 16 bits
        sec                     ; in dd_e
        sbc     FAC
        sta     dd_e
        lda     #0
        sbc     #0
        sta     dd_e+1
        lda     dd_e
        clc
        adc     #$81
        sta     dd_e
        bcc     :+
        inc     dd_e+1
:       stz     dd_top          ; ARG's bit above its mantissa
        stz     FACEXTENSION
        ldx     #DMB-1
:       stz     DRES,x
        dex
        bpl     :-
        lda     #64
        sta     dd_n
@loop:  jsr     @step
        dec     dd_n
        bne     @loop
        bit     DRES            ; the first bit 0: one more, the
        bmi     :+              ; exponent one less
        jsr     @step
        lda     dd_e
        bne     @dec
        dec     dd_e+1
@dec:   dec     dd_e
:       lda     dd_top          ; what is left: fp_sticky
        ldx     #DMB
:       ora     ARG,x
        dex
        bne     :-
        sta     fp_sticky
        ldx     #DMB-1
:       lda     DRES,x
        sta     FAC+1,x
        dex
        bpl     :-
        lda     dd_e+1
        bmi     @zero
        bne     @ovf
        lda     dd_e
        beq     @zero
        sta     FAC
        jmp     dround
@zero:  jmp     ZERO_FAC
@ovf:   jmp     OVERFLOW
; @step — one bit of the quotient: is ARG (and dd_top) at least FAC? If
; so, take FAC from it; the bit into DRES, ARG shifted left.
@step:  lda     dd_top
        bne     @take
        ldx     #1
:       lda     ARG,x
        cmp     FAC,x
        bne     :+
        inx
        cpx     #DMB+1
        bne     :-
:       bcc     @bit            ; C=0: less
@take:  sec
        ldx     #DMB
:       lda     ARG,x
        sbc     FAC,x
        sta     ARG,x
        dex
        bne     :-
        stz     dd_top          ; (what is left is less than FAC)
        sec
@bit:   rol     FACEXTENSION
        ldx     #DMB-1
:       rol     DRES,x
        dex
        bpl     :-
        asl     ARG+DMB
        ldx     #DMB-1
:       rol     ARG,x
        dex
        bne     :-
        rol     dd_top
        rts

dd_e:   .res    2
dd_top: .res    1
dd_n:   .res    1

; ----------------------------------------------------------------------------
; dcmp — compare ARG with FAC, two doubles: A = 1 when ARG < FAC, 0 when
; they are the same, $FF when ARG > FAC (as FCOMP gives).
; ----------------------------------------------------------------------------
dcmp:
        lda     ARG
        jeq     SIGN            ; ARG = 0: FAC's sign
        lda     FAC
        bne     :+
        lda     ARGSIGN         ; FAC = 0: ARG's sign, turned over
        eor     #$FF
        jmp     SIGN2
:       lda     ARGSIGN
        eor     FACSIGN
        bpl     :+
        lda     FACSIGN         ; the signs differ: ARG > FAC when FAC
        jmp     SIGN2           ; is the negative one
:       ldx     #0
:       lda     ARG,x
        cmp     FAC,x
        bne     :+
        inx
        cpx     #BYTES_DBL
        bne     :-
        lda     #0
        rts
:       lda     FACSIGN         ; C=1: ARG is the bigger in size
        bcc     :+
        eor     #$FF
:       jmp     SIGN2

; ----------------------------------------------------------------------------
; dint — FAC's whole part, rounded down (INT); dfix — toward 0 (FIX). A
; double stays one.
; ----------------------------------------------------------------------------
dint:
        sec
        .byte   $24             ; BIT zp: skip the clc
dfix:
        clc
        ror     dd_n            ; bit 7: down
        lda     FAC
        jeq     @rts
        cmp     #$80+DMB*8
        jcs     @rts            ; 2^56 or more: whole already
        cmp     #$81
        bcs     @part
        bit     dd_n            ; under 1: 0, or -1 down from a negative
        bpl     @zero
        bit     FACSIGN
        bpl     @zero
        lda     #$81
        sta     FAC
        lda     #$80
        sta     FAC+1
        ldx     #DMB
:       cpx     #1
        beq     @rts
        stz     FAC,x
        dex
        bra     :-
@zero:  jmp     ZERO_FAC
@part:  lda     #$80+DMB*8      ; the bits after the point: from the end
        sec
        sbc     FAC
        sta     dd_e            ; how many
        stz     dd_top          ; any of them set
        ldx     #DMB
:       lda     dd_e
        cmp     #8
        bcc     :+
        lda     FAC,x           ; a whole byte of them
        tsb     dd_top
        stz     FAC,x
        dex
        lda     dd_e
        sbc     #8              ; C=1
        sta     dd_e
        bra     :-
:       tay                     ; the rest of them, in byte X
        lda     #$FF
:       cpy     #0
        beq     :+
        asl     a
        dey
        bra     :-
:       sta     dd_e+1          ; the mask of the bits kept
        eor     #$FF
        and     FAC,x
        tsb     dd_top
        lda     FAC,x
        and     dd_e+1
        sta     FAC,x
        bit     dd_n            ; down, from a negative with a part
        bpl     @rts            ; gone: one more in size
        bit     FACSIGN
        bpl     @rts
        lda     dd_top
        beq     @rts
        lda     dd_e+1          ; the lowest bit kept, added
        eor     #$FF
        inc     a
        clc
        adc     FAC,x
        sta     FAC,x
        bcc     @rts
:       dex
        beq     @carry
        inc     FAC,x
        beq     :-
        rts
@carry: lda     #$80            ; it carried out of the top: .1, twice
        sta     FAC+1           ; as much
        inc     FAC
@rts:   rts

; ----------------------------------------------------------------------------
; The doubles' functions and operators. INT_FN, FIX_FN's double, ABS (as
; for singles), CDBL, MKD$, CVD; UNARY passes them the double as it is.
; ----------------------------------------------------------------------------
INT_FN:
        lda     VALTYP
        cmp     #VT_DBL
        jne     INT
        jmp     dint

CDBL_FN:
        jmp     CDBLF

; MKD$(n): the 8 bytes of the double n, GW-BASIC's Microsoft Binary
; Format: the lowest mantissa byte first and the exponent last, so its
; packed number reversed. CVD(s$): back again, exactly.
MKD_FN:
        jsr     CHKNUM
        jsr     CDBLF
        ldx     #<cv_num
        ldy     #>cv_num
        jsr     dstore
        lda     #BYTES_DBL
        jsr     STRSPA
        ldy     #BYTES_DBL-1
        ldx     #0
:       lda     cv_num,x
        sta     (FAC+1),y
        inx
        dey
        bpl     :-
        jmp     mk_done
CVD_FN:
        jsr     GETSTR
        cpy     #BYTES_DBL
        jcc     IQERR
        ldy     #BYTES_DBL-1
        ldx     #0
:       lda     (INDEX),y
        sta     cv_num,x
        inx
        dey
        bpl     :-
        lda     #<cv_num
        ldy     #>cv_num
        jmp     dload_fac

; ----------------------------------------------------------------------------
; The operators' entries in MATHTBL (token.s): the left operand is ARG
; (its VALTYP in ARGTYP), the right FAC. When either is a double, both
; are, and so is the result; else the single's routine.
; ----------------------------------------------------------------------------
op_add:
        jsr     op_dbl
        jcc     FADDT
        jsr     dadd
        bra     op_done
op_sub:
        jsr     op_dbl
        jcc     FSUBT
        jsr     dsub
        bra     op_done
op_mul:
        jsr     op_dbl
        jcc     FMULTT
        jsr     dmul
        bra     op_done
op_div:
        jsr     op_dbl
        jcc     FDIVT
        jsr     ddiv
op_done:
        lda     #VT_DBL
        sta     VALTYP
        rts
; ^ takes singles (GW-BASIC's without /D): both made the nearest single.
op_pwr:
        lda     ARGTYP
        cmp     #VT_DBL
        bne     :+
        jsr     FRCSNG          ; FAC, kept while ARG is made a single
        ldx     #<op_t
        ldy     #>op_t
        jsr     STORE_FAC_AT_YX_ROUNDED
        jsr     darg_fac
        lda     #VT_DBL
        sta     VALTYP
        jsr     FRCSNG
        jsr     COPY_FAC_TO_ARG_ROUNDED
        lda     #<op_t
        ldy     #>op_t
        jsr     LOAD_FAC_FROM_YA
:       jsr     FRCSNG
        lda     ARGSIGN
        eor     FACSIGN
        sta     SGNCPR
        lda     FAC
        jmp     FPWRT
; op_dbl — C=1 when either operand is a double: both made doubles, the
; flags as FRM_PERFORM2 leaves them. C=0: neither; A = FAC, Z from it.
op_dbl:
        lda     VALTYP
        cmp     #VT_DBL
        beq     :+
        lda     ARGTYP
        cmp     #VT_DBL
        beq     :+
        lda     FAC
        clc
        rts
:       jsr     CDBLF
        jsr     arg_dbl
        sec
        rts
; dbl_relop — RELOPS for doubles: C=1 and A as FCOMP gives when either
; side is one; C=0 when neither.
dbl_relop:
        jsr     op_dbl
        bcc     :+
        jsr     dcmp
        stz     VALTYP
        sec
:       rts

op_t:   .res    BYTES_FP

; ----------------------------------------------------------------------------
; DFOUT — FAC, a double, as text at FOUTBUF+1, as GW-BASIC 3.23 prints a
; double: up to 16 digits, the 17th rounding the 16th (half up), plain
; when that fits and with a D exponent when not. DFOUT1: Y = where the
; sign goes (0: STR$). Returns (Y,A) at FOUTBUF+1.
; Dialect 5 (GW-BASIC): plain when the point would come after at most
; 16 digits, or before them with at most 16 places after it in all
; (.0000000000000001, 1D-17), as it does for singles with their digits.
; Dialect 4: plain from .01 up to 16 digits before the point, as FOUT
; has it for singles (.0dddddd to dddddd).
; ----------------------------------------------------------------------------
DFOUT:
        ldy     #$01
DFOUT1:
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
        jmp     dfo_end
:       jsr     dfo_digits16
        ldx     #16             ; the digits less the zeros at the end
:       dex
        lda     dfo_d,x
        beq     :-
        inx
        stx     dfo_n
.if DIALECT = 5
        lda     dfo_k
        beq     @le0
        bmi     @le0
        cmp     #17
        bcs     @e              ; 17 digits or more before the point
        bra     @plain
@le0:   lda     dfo_n           ; places after the point: n - K
        sec
        sbc     dfo_k
        cmp     #17
        bcs     @e
.else
        lda     dfo_k
        bmi     :+
        cmp     #17
        bcs     @e
        bra     @plain
:       cmp     #<-1
        bne     @e              ; under .01
.endif
@plain: lda     dfo_k
        beq     @frac
        bmi     @frac
        ldx     #0              ; K digits, 0 past the last
:       jsr     dfo_dig
        inx
        cpx     dfo_k
        bne     :-
        cpx     dfo_n
        bcs     dfo_end         ; no more
        lda     #'.'
        jsr     dfo_put
:       jsr     dfo_dig
        inx
        cpx     dfo_n
        bne     :-
        bra     dfo_end
@frac:  lda     #'.'            ; the point, -K zeros, the digits
        jsr     dfo_put
        lda     dfo_k
        beq     @digs
:       pha
        lda     #'0'
        jsr     dfo_put
        pla
        inc     a
        bne     :-
@digs:  ldx     #0
:       jsr     dfo_dig
        inx
        cpx     dfo_n
        bne     :-
        bra     dfo_end
@e:     ldx     #0              ; d.ddd, then D, the sign and K-1
        jsr     dfo_dig
        inx
        cpx     dfo_n
        beq     :++
        lda     #'.'
        jsr     dfo_put
:       jsr     dfo_dig
        inx
        cpx     dfo_n
        bne     :-
:       lda     #'D'
        jsr     dfo_put
        ldx     #'+'
        lda     dfo_k
        dec     a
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
        jsr     dfo_put
dfo_end:
        ldy     dfo_y
        lda     #0
        sta     FOUTBUF+1,y
        lda     #<(FOUTBUF+1)
        ldy     #>(FOUTBUF+1)
        rts
; dfo_dig — digit X as a character (0 past dfo_n's) into FOUTBUF. X kept.
dfo_dig:
        lda     #'0'
        cpx     dfo_n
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

; ----------------------------------------------------------------------------
; dfo_digits16 — FAC (a double, not 0) as PRINT shows its digits: the
; first 16 of dfo_digits', rounded by the 17th, half up; dfo_d+16 is then
; 0. PRINT USING rounds these again where its field ends, as GW-BASIC's
; $PUF works on the digits its FOUT makes (.0005# with "#.###" is 0.001,
; though the double is a little less than .0005).
; ----------------------------------------------------------------------------
dfo_digits16:
        jsr     dfo_digits
        lda     dfo_d+16
        stz     dfo_d+16
        cmp     #5
        bcc     @rts
        ldx     #15
:       inc     dfo_d,x
        lda     dfo_d,x
        cmp     #10
        bcc     @rts
        stz     dfo_d,x
        dex
        bpl     :-
        lda     #1              ; 9999999999999999.5: 1 and 15 zeros,
        sta     dfo_d           ; ten times as much
        inc     dfo_k
@rts:   rts

; ----------------------------------------------------------------------------
; dfo_digits — FAC (a double, not 0) as 17 exact digits: dfo_d holds
; them (0 to 9, its first digit not 0), and FAC is .ddd...*10^dfo_k;
; they are cut off, not rounded. Worked out as GW-BASIC's digits are
; meant to be, but exactly: FAC = M*2^q, M the mantissa as a 56-bit whole
; number; D = M*2^q/10^x cut off to a whole number, as big integers, for
; an x that gives D 17 to 19 digits: x = INT((e-1)*77/256) - 17, e the
; binary exponent (77/256 a little less than LOG10(2)). Only the first
; 17 of D's digits are kept.
; ----------------------------------------------------------------------------
dfo_digits:
        ldx     #0              ; M, low byte first
        ldy     #DMB
:       lda     FAC,y
        sta     fin_b,x
        inx
        dey
        bne     :-
        lda     #DMB
        sta     fin_bl
        lda     FAC             ; |e-1|*77, e-1 = FAC-$81
        sec
        sbc     #$81
        php
        bcs     :+
        eor     #$FF
        inc     a
:       sta     big_t
        stz     fin_s
        stz     fin_s+1
        ldx     #77
:       lda     fin_s           ; (77 additions)
        clc
        adc     big_t
        sta     fin_s
        bcc     :+
        inc     fin_s+1
:       dex
        bne     :--
        plp
        lda     fin_s+1         ; its high byte, floored: x + 17
        bcs     :+
        lda     #0
        sec
        sbc     fin_s
        lda     #0
        sbc     fin_s+1
:       sec
        sbc     #17
        sta     dfo_x           ; x
        bmi     @mul
        jsr     dfo_shift       ; x >= 0: M*2^q, then x divisions
        lda     dfo_x
        beq     @d
        sta     fin_k
:       jsr     big_div10
        dec     fin_k
        bne     :-
        bra     @d
@mul:   eor     #$FF            ; x < 0: M*10^-x, then *2^q
        inc     a
        sta     fin_k
:       lda     #0
        jsr     big_madd
        dec     fin_k
        bne     :-
        jsr     dfo_shift
@d:     ldx     #0              ; D's digits, the last first
:       phx
        jsr     big_div10
        plx
        sta     dfo_t,x
        inx
        lda     fin_bl
        bne     :-
        txa                     ; K = x + the digits
        clc
        adc     dfo_x
        sta     dfo_k
        ldy     #0              ; the first 17, the first first
:       dex
        lda     dfo_t,x
        sta     dfo_d,y
        iny
        cpy     #17
        bne     :-
        rts
; dfo_shift — fin_b *2^q, q = FAC - $80 - 56: left, or right cut off.
dfo_shift:
        lda     FAC
        sec
        sbc     #$80+DMB*8
        sta     fin_s
        lda     #0
        sbc     #0
        sta     fin_s+1
        bpl     :+
        lda     #0              ; right: by -q
        sec
        sbc     fin_s
        sta     fin_s
        lda     #0
        sbc     fin_s+1
        sta     fin_s+1
        jmp     big_shr
:       jmp     big_shl

; big_shr — fin_b = fin_b / 2^fin_s, cut off.
big_shr:
        lda     fin_s+1         ; the bytes: fin_s/8
        sta     big_h
        lda     fin_s
        lsr     big_h
        ror     a
        lsr     big_h
        ror     a
        lsr     big_h
        ror     a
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

.segment "BUFFERS"
dfo_y:  .res    1               ; FOUTBUF's last
dfo_x:  .res    1
dfo_k:  .res    1               ; the number is .ddd*10^dfo_k
dfo_n:  .res    1               ; its digits
dfo_d:  .res    17
dfo_t:  .res    20
.segment "CODE"
