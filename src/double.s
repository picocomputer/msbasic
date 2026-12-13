.segment "CODE"

; ----------------------------------------------------------------------------
; DOUBLES, THE D BUILDS (4D AND 5D): GW-BASIC's double precision. A double
; is 8 bytes, the single's exponent byte and a 56-bit mantissa, so it has
; the single's range and 16 digits. Unpacked it is FAC (or ARG): the
; exponent, then FAC+1 to FAC+7 the mantissa, top bit set, FACSIGN its
; sign; FACEXTENSION and fp_sticky hold what falls below the mantissa
; while it is worked out. An expression's value is a double when VALTYP
; is VT_DBL (defines.s); a single in FAC then has FAC+4 to FAC+7 0.
; As in GW-BASIC, + - * / ^ and the relations are worked out as doubles
; when either side is one, and the functions SQR, LOG, EXP, SIN, COS, TAN
; and ATN work in doubles on a double (as GW-BASIC's /D switch, decision
; "Maths functions in double precision"; mathfn.s). Rounding and the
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
; o1_zlo — FAC+4 to FAC+7 0; A, X, Y and the flags kept (CDBLF and
; float.s fin_typ return the flags they had before it).
dbl_low:
        lda     FAC+4
        sta     FACEXTENSION
        lda     FAC+5
        ora     FAC+6
        ora     FAC+7
        sta     fp_sticky
        stz     VALTYP
o1_zlo: stz     FAC+4
        stz     FAC+5
        stz     FAC+6
        stz     FAC+7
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
        lda     #VT_DBL         ; (A = VT_DBL, N=0 Z=0 on return, as
        sta     VALTYP          ; before)
        bra     o1_zlo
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
; dload_fac — FAC = the packed double at (Y,A), FACEXTENSION 0; VALTYP
; VT_DBL. dload_arg — ARG the same, SGNCPR set, A = FAC (as
; LOAD_ARG_FROM_YA); FAC's FACEXTENSION is kept. INDEX is used.
; ----------------------------------------------------------------------------
dload_fac:
        ldx     #FAC
        jsr     dload
        stz     FACEXTENSION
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
@rts:   rts

; ----------------------------------------------------------------------------
; dstore — FAC, a rounded double, packed at (Y,X); 0 is 8 zeros. Returns
; A = FAC, Y = 0 (float.s o1_pack; no caller reads Y or the flags).
; ----------------------------------------------------------------------------
dstore:
        stx     INDEX
        sty     INDEX+1
        ldy     #BYTES_DBL-1
        jmp     o1_pack

; ----------------------------------------------------------------------------
; THE D BUILDS' ARITHMETIC, ONE COPY FOR SINGLES AND DOUBLES (decision
; "Maths libraries", batch G): + - * /, normalizing and rounding work on
; the size in fp_l (zeropage.s), the mantissa bytes: MANTISSA_BYTES (3)
; for a single, DMB (7) for a double. FAC is the exponent, FAC+1 to
; FAC+fp_l the mantissa, then FACEXTENSION and fp_sticky below it; ARG
; and DRES the same. A single never reads or writes FAC+4 to FAC+7.
; Every entry sets the size: the single names the S builds have (FADDX,
; FMULX, FDIVX, FADDT, FSUBT, FMULTT, FDIVT, FADD, ROUND_FAC,
; NORMALIZE_FAC1, NORMALIZE_FAC2) a single's, the d names a double's.
; The rules are the same for both (decisions "Rounding: halfway to even",
; "Results too close to zero collapse to 0"): a result is the nearest
; number of its size, a halfway one the even one.
;
; Speed: the busiest steps are written out, not looped. The product's
; and the quotient's bit loops are written out once for each size
; (o1_mbd/o1_mbs, o1_dld/o1_dls), reached by a jmp; the sum, the
; difference, the right shift and the normalizing shifts are written out
; for 7 bytes, and for a single a bra (skip4) steps over the 4 low
; bytes. Self-modifying (optimise.md): o1_len writes those jmp targets
; and bra offsets (the P_ labels) when the size changes, so a single
; runs about as fast as in the S builds' own code (+0 to 2% a
; statement) and a double faster than its old loops did.
; ----------------------------------------------------------------------------

; skip4 — a bra over the next 4 steps, its offset patched by o1_len (0 to
; run them, a double's).
.macro skip4 name
name:   .byte   $80, $00
.endmacro

; ----------------------------------------------------------------------------
; ROUND_FAC — FAC rounded to the nearest single; dround — to the nearest
; double; o1_rnd — to the size in fp_l. By FACEXTENSION and fp_sticky:
; above halfway up, exactly halfway to the even one; both left 0. A
; mantissa that carries out is .1 with the exponent one more; past the
; top, OVERFLOW. X and Y kept (STORE_FAC_AT_YX_ROUNDED, OVERFLOW).
; ----------------------------------------------------------------------------
ROUND_FAC:
        lda     #MANTISSA_BYTES
        .byte   $2C             ; BIT abs: skips the lda #DMB
dround: lda     #DMB
o1_rnda:
        sta     fp_l            ; (o1_rnda: A the size)
o1_rnd: lda     FAC
        beq     @keep
        asl     FACEXTENSION    ; C: the half bit
        bcc     @keep
        bne     @up             ; more below it
        lda     fp_sticky
        bne     @up             ; more below the extension
        phx                     ; exactly halfway: up only if odd
        ldx     fp_l
        lda     FAC,x
        plx
        lsr     a
        bcc     @keep
@up:    stz     FACEXTENSION
        stz     fp_sticky
        phx
        ldx     fp_l
:       inc     FAC,x
        bne     @done
        dex
        bne     :-
        lda     #$80            ; all ones were rounded up: .1, and
        sta     FAC+1           ; twice as much
        inc     FAC
        bne     @done
        plx
        jmp     OVERFLOW
@done:  plx
        rts
@keep:  stz     FACEXTENSION
        stz     fp_sticky
        rts

; ----------------------------------------------------------------------------
; The rounded operations, the right operand in FAC, the left in ARG:
; FADDT, FSUBT, FMULTT, FDIVT a single's (eval.s), dadd, dsub, dmul, ddiv
; a double's. FADD: FAC = (Y,A) + FAC, singles (NEXT). FAC's FACEXTENSION
; is part of the number for a single (as in the S builds); a double's
; starts at 0.
; ----------------------------------------------------------------------------
FADD:   jsr     LOAD_ARG_FROM_YA
        bra     FADDT
FSUBT:  jsr     o1_negsgn
FADDT:  jsr     FADDX
        bra     o1_rnd
FMULTT: jsr     FMULX
        bra     o1_rnd
FDIVT:  jsr     FDIVX
        bra     o1_rnd
dsub:   jsr     o1_negsgn
dadd:   stz     FACEXTENSION
        jsr     daddx
        bra     o1_rnd
dmul:   stz     FACEXTENSION
        jsr     dmulx
        bra     o1_rnd
ddiv:   jsr     ddivx
        bra     o1_rnd

; (o1_len and its tables come after the rounded operations, not before
; ROUND_FAC, for speed: o1_rnd, its branches and the bra to it from
; each operation then stay on one page in 4D and 5D.)
; o1_len — A = the size: fp_l = A, and the code patched for it (only
; when the size changes: o1_cur is what it is patched for now): the bra
; offsets (skip4) and the jmp targets (P_mb, P_dl, P_dsh) in o1_pa, each
; set to its value in o1_pd (a double's) or o1_ps (a single's). X and Y
; are lost.
o1_len: sta     fp_l
        cmp     o1_cur
        beq     @rts
        sta     o1_cur
        ldy     #2*O1_N-1       ; a single's values: o1_ps
        cmp     #DMB
        bne     :+
        ldy     #O1_N-1         ; a double's: o1_pd
:       ldx     #O1_N-1
@set:   lda     o1_pa,x         ; (self-modifying: @st's address)
        sta     @st+1
        lda     o1_pah,x
        sta     @st+2
        lda     o1_pd,y
@st:    sta     $FFFF
        dey
        dex
        bpl     @set
@rts:   rts
; o1_cur (zeropage.s): the size the code below is patched for; 0, which
; no size is, until the first o1_len patches it (it is assembled for a
; double). Cleared at a cold start, and by WARM_START: a reset inside the
; loop above leaves o1_cur new and some bytes old.
; The patched bytes, low and high halves of their addresses, and their
; values for each size: a double's (as assembled), then a single's.
.define O1_P P_ror+1, P_nl+1, P_nb+1, P_as+1, P_ss+1, P_mb+1, P_mb+2, P_dl+1, P_dl+2, P_dsh+1, P_dsh+2
O1_N    = 11
o1_pa:  .lobytes O1_P
o1_pah: .hibytes O1_P
o1_pd:  .byte   0, 0, 0, 0, 0
        .lobytes o1_mbd
        .hibytes o1_mbd
        .lobytes o1_dld
        .hibytes o1_dld
        .lobytes o1_dshd
        .hibytes o1_dshd
o1_ps:  .byte   4*2, 4*2, 4*4, 4*6, 4*6
        .lobytes o1_mbs
        .hibytes o1_mbs
        .lobytes o1_dls
        .hibytes o1_dls
        .lobytes o1_dshs
        .hibytes o1_dshs
.assert o1_ps-o1_pd = O1_N, error, "o1_len: O1_N values a size"
.assert o1_pah-o1_pa = O1_N, error, "o1_len: O1_N patched bytes"

; darg_fac — FAC = ARG, its size, FACEXTENSION 0.
darg_fac:
        lda     ARGSIGN
        sta     FACSIGN
        ldx     fp_l
:       lda     ARG,x
        sta     FAC,x
        dex
        bpl     :-
        stz     FACEXTENSION
        rts

; dswap — FAC and ARG change places, their size and signs.
dswap:
        ldx     fp_l
:       lda     ARG,x
        ldy     FAC,x
        sta     FAC,x
        sty     ARG,x
        dex
        bpl     :-
        lda     ARGSIGN
        ldy     FACSIGN
        sta     FACSIGN
        sty     ARGSIGN
o1_srts:
        rts

; ----------------------------------------------------------------------------
; FADDX (single), daddx (double), o1_add (A = the size) — FAC = ARG +
; FAC, not rounded (mathfn.s): FAC's FACEXTENSION is part of it, and the
; sum keeps FACEXTENSION and fp_sticky. The one with the smaller exponent
; is shifted right to line up with the other, the bits that fall below
; FACEXTENSION kept in fp_sticky.
; ----------------------------------------------------------------------------
FADDX:  lda     #MANTISSA_BYTES
        .byte   $2C             ; BIT abs: skips the lda #DMB
daddx:  lda     #DMB
o1_add: jsr     o1_len
        lda     FAC
        beq     darg_fac        ; ARG + 0
        lda     ARG
        beq     o1_srts         ; 0 + FAC
        stz     ARGEXTENSION
        cmp     FAC
        bcs     :+
        lda     FACEXTENSION    ; FAC has the bigger exponent: swapped,
        sta     ARGEXTENSION    ; its extension with it
        stz     FACEXTENSION
        jsr     dswap
:       stz     fp_sticky
        lda     ARG
        sec
        sbc     FAC
        jsr     dshr            ; FAC lined up with ARG
        lda     ARG
        sta     FAC
        lda     ARGSIGN
        eor     FACSIGN
        bmi     o1_asub
        clc                     ; the same signs: the sum
        lda     FACEXTENSION
        adc     ARGEXTENSION
        sta     FACEXTENSION
        skip4   P_as            ; (a single: to its 3 bytes)
        lda     FAC+7
        adc     ARG+7
        sta     FAC+7
        lda     FAC+6
        adc     ARG+6
        sta     FAC+6
        lda     FAC+5
        adc     ARG+5
        sta     FAC+5
        lda     FAC+4
        adc     ARG+4
        sta     FAC+4
o1_as3: lda     FAC+3
        adc     ARG+3
        sta     FAC+3
        lda     FAC+2
        adc     ARG+2
        sta     FAC+2
        lda     FAC+1
        adc     ARG+1
        sta     FAC+1
        lda     ARGSIGN
        sta     FACSIGN
        bcc     o1_arts
        jsr     o1_dror         ; carried out: one bit right, C in
        inc     FAC
        bne     o1_arts
        jmp     OVERFLOW
o1_asub:
        lda     #0              ; the difference, ARG - FAC; bits that
        cmp     fp_sticky       ; fell off FAC make it a little less:
        lda     ARGEXTENSION    ; one borrowed at the bottom
        sbc     FACEXTENSION
        sta     FACEXTENSION
        skip4   P_ss            ; (a single: to its 3 bytes)
        lda     ARG+7
        sbc     FAC+7
        sta     FAC+7
        lda     ARG+6
        sbc     FAC+6
        sta     FAC+6
        lda     ARG+5
        sbc     FAC+5
        sta     FAC+5
        lda     ARG+4
        sbc     FAC+4
        sta     FAC+4
o1_ss3: lda     ARG+3
        sbc     FAC+3
        sta     FAC+3
        lda     ARG+2
        sbc     FAC+2
        sta     FAC+2
        lda     ARG+1
        sbc     FAC+1
        sta     FAC+1
        lda     ARGSIGN
        sta     FACSIGN
        bcs     :+
        ldy     fp_l            ; FAC was the bigger (the exponents are
        jsr     o1_negm         ; the same, so nothing fell off)
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN
:       jmp     dnorm
o1_arts:
        rts
.assert o1_as3 - (P_as+2) = 4*6, error, "P_as: 4 steps of 6 bytes"
.assert o1_ss3 - (P_ss+2) = 4*6, error, "P_ss: 4 steps of 6 bytes"

; dshr — FAC+1 on and FACEXTENSION shifted right A bits; what falls off
; the end goes to fp_sticky. From 64 bits all of it goes at once (a
; single's 32 to 63 go byte by byte, as rare as they are).
dshr:
        cmp     #BYTES_DBL*8
        bcc     @some
        lda     FACEXTENSION    ; all of it
        ldx     fp_l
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
        ldx     fp_l
        lda     FAC,x
        sta     FACEXTENSION
        dex
:       lda     FAC,x
        sta     FAC+1,x
        dex
        bne     :-
        stz     FAC+1
        tya
        sbc     #8              ; C=1 (the cpy)
        tay
        bra     @bytes
@bits:  tya                     ; the bits, Y of them
        beq     o1_drts
        clc
        bra     o1_drory

; o1_dror — FAC+1 on and FACEXTENSION one bit right, C into the top; a
; bit off the end goes to fp_sticky. o1_drory — Y bits right (not 0), C
; into the top for the first, 0 for the rest. X kept; Y comes back 0.
o1_dror:
        ldy     #1
o1_drory:
        ror     FAC+1
        ror     FAC+2
        ror     FAC+3
        skip4   P_ror           ; (a single: to the extension)
        ror     FAC+4
        ror     FAC+5
        ror     FAC+6
        ror     FAC+7
o1_dror_x:
        ror     FACEXTENSION
        bcc     :+
        rol     fp_sticky       ; C=1: a bit fell off the end
:       clc
        dey
        bne     o1_drory
o1_drts:
        rts
.assert o1_dror_x - (P_ror+2) = 4*2, error, "P_ror: 4 steps of 2 bytes"

; ----------------------------------------------------------------------------
; dcmp and MKD$ sit here, not with the other double functions below, for
; speed: they put the arithmetic from FMULX to o1_ndone 44 bytes higher,
; where fewer of its busy branches cross a page in 4D and 5D (each that
; does costs a cycle when taken: the multiply's bit loop o1_mbd and
; dnorm's o1_nbit, in 5D, cost 3% of a multiply).
; ----------------------------------------------------------------------------
; dcmp — compare ARG with FAC, two doubles: A = 1 when ARG < FAC, 0 when
; they are the same, $FF when ARG > FAC (as FCOMP gives): ARG packed in
; place (its sign into ARG+1, as RELOPS does for a single) and compared
; by FCOMP at a double's size (float.s o1_cmp). dcmpm — FAC compared with
; the packed double at (Y,A) (mathfn.s g_cmp, using.s).
; ----------------------------------------------------------------------------
dcmp:
        lda     ARGSIGN
        ora     #$7F
        and     ARG+1
        sta     ARG+1
        lda     #<ARG
        ldy     #>ARG
dcmpm:  sta     DEST
        sty     DEST+1
        ldx     #DMB
        jmp     o1_cmp

; ----------------------------------------------------------------------------
; MKD$(n): the 8 bytes of the double n, GW-BASIC's Microsoft Binary
; Format: the lowest mantissa byte first and the exponent last, so its
; packed number reversed. CVD(s$), below with CDBL: back again, exactly.
MKD_FN:
        jsr     CHKNUM
        jsr     CDBLF
        ldx     #<cv_num
        ldy     #>cv_num
        jsr     dstore
        lda     #BYTES_DBL
        jsr     STRSPA
        ldy     #BYTES_DBL-1
        jmp     mk_copy         ; file.s

; ----------------------------------------------------------------------------
; FMULX (single), dmulx (double), o1_mul (A = the size) — FAC = ARG *
; FAC, not rounded (mathfn.s): FAC's FACEXTENSION is part of it, and the
; product keeps FACEXTENSION and fp_sticky. For each bit of FAC's
; mantissa, from the bottom, ARG's is added in when it is set, and the
; sum shifted right; the top bits are kept, the rest in fp_sticky. A 0
; byte is a shift of 8 at once (a single made a double has four). The
; exponent is worked out in 16 bits (dd_e), so a product that is one past
; the largest before it is normalized is not taken for an overflow
; (2^62*2^64 is 2^126). A product that comes to exponent 0 is 2^-128, the
; nearest (fac_min).
; ----------------------------------------------------------------------------
FMULX:  lda     #MANTISSA_BYTES
        .byte   $2C             ; BIT abs: skips the lda #DMB
dmulx:  lda     #DMB
o1_mul: jsr     o1_len
        lda     FAC
        beq     @rts            ; 0 * ARG
        jsr     o1_dsgn         ; ARG = 0: 0
        ldx     fp_l            ; the product so far: 0
:       stz     DRES-1,x
        dex
        bne     :-
        ldx     #0              ; the exponent, ARG + FAC - $80, 16 bits
        lda     FAC             ; in dd_e: ARG plus FAC - $80 as a
        eor     #$80            ; signed byte (X its high byte); it is
        bpl     :+              ; checked once the product is normalized
        dex
:       clc
        adc     ARG
        sta     dd_e
        txa
        adc     #0
        sta     dd_e+1
        lda     FACEXTENSION    ; FAC's extension, the lowest byte
        stz     FACEXTENSION
        stz     fp_sticky
        jsr     o1_mby
        ldx     fp_l            ; then FAC+fp_l up to FAC+1
:       lda     FAC,x
        jsr     o1_mby
        dex
        bne     :-
        bit     DRES            ; the product of two halves or more is a
        bmi     @norm           ; quarter or more: one bit left at most
        asl     FACEXTENSION
        ldx     fp_l
:       rol     DRES-1,x
        dex
        bne     :-
        jsr     o1_dde
@norm:  jmp     o1_dres
@rts:   rts

; o1_mby — one byte of the multiplier, A: for each of its bits, from the
; bottom, ARG's mantissa added to DRES when it is set, then DRES and
; FACEXTENSION shifted right one bit. A 0 byte: 8 bits right at once. X
; kept.
o1_mby: tay
        bne     o1_mbits
        lda     FACEXTENSION    ; a 0 byte: 8 bits right at once
        ora     fp_sticky
        sta     fp_sticky
        ldy     fp_l
        lda     DRES-1,y
        sta     FACEXTENSION
        dey
:       lda     DRES-1,y
        sta     DRES,y
        dey
        bne     :-
        stz     DRES
        rts
o1_mbits:
        lsr     a               ; the bits, the bottom first; a 1 above
        ora     #$80            ; them marks the end
P_mb:   jmp     o1_mbd          ; (o1_len: o1_mbs for a single)
; o1_mbd, o1_mbs — the bits of A (C the first) at a double's size and a
; single's: written out for each, as the busiest loop of the arithmetic.
o1_mbd: tay
        bcc     :+
        clc                     ; + ARG, from the bottom
        lda     DRES+6
        adc     ARG+7
        sta     DRES+6
        lda     DRES+5
        adc     ARG+6
        sta     DRES+5
        lda     DRES+4
        adc     ARG+5
        sta     DRES+4
        lda     DRES+3
        adc     ARG+4
        sta     DRES+3
        lda     DRES+2
        adc     ARG+3
        sta     DRES+2
        lda     DRES+1
        adc     ARG+2
        sta     DRES+1
        lda     DRES
        adc     ARG+1
        sta     DRES
:       ror     DRES            ; C: the carry out of the top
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
        bne     o1_mbd
        rts
o1_mbs: tay
        bcc     :+
        clc
        lda     DRES+2
        adc     ARG+3
        sta     DRES+2
        lda     DRES+1
        adc     ARG+2
        sta     DRES+1
        lda     DRES
        adc     ARG+1
        sta     DRES
:       ror     DRES
        ror     DRES+1
        ror     DRES+2
        ror     FACEXTENSION
        bcc     :+
        rol     fp_sticky
:       tya
        lsr     a
        bne     o1_mbs
        rts

; ----------------------------------------------------------------------------
; The doubles' functions: INT_FN and FIX_FN's double (dint, dfix), ABS
; (as for singles), CDBL, MKD$ (with dcmp, above), CVD; UNARY passes them
; the double as it is.
; ----------------------------------------------------------------------------
; CDBL and CVD sit here, not with the other double functions, for speed:
; they put the division and dnorm higher, where its bit loop and dnorm's
; stay off page edges in 4D and 5D.
CDBL_FN:
        jmp     CDBLF

CVD_FN:
        jsr     GETSTR
        cpy     #BYTES_DBL
        jcc     IQERR
        ldy     #BYTES_DBL-1
        jsr     cv_copy         ; file.s
        jmp     dload_fac

; o1_dsgn — the start of the product and the quotient: ARG = 0, FAC = 0
; and back from the caller (ZERO drops its return); else FACSIGN = the
; result's sign.
o1_dsgn:
        lda     ARG
        jeq     ZERO
        lda     ARGSIGN
        eor     FACSIGN
        sta     FACSIGN
        rts

; o1_dde — dd_e, 16 bits, one less.
o1_dde:
        lda     dd_e
        bne     :+
        dec     dd_e+1
:       dec     dd_e
        rts

; ----------------------------------------------------------------------------
; FDIVX (single), ddivx (double), o1_div (A = the size) — FAC = ARG /
; FAC, not rounded (mathfn.s), the quotient's FACEXTENSION and fp_sticky
; kept. The quotient's bits one at a time: the mantissa's and
; FACEXTENSION's (32 for a single, 64 for a double; one more when the
; first is 0), what is left over fp_sticky. By 0: L3A02. The exponent in
; 16 bits (dd_e): ARG's less FAC's plus $81 (1E38/.75 fits); exponent 0:
; 2^-128, the nearest (fac_min). The sign is the two signs' at every
; exponent (-4E-39/1 stays negative).
; ----------------------------------------------------------------------------
FDIVX:  lda     #MANTISSA_BYTES
        .byte   $2C             ; BIT abs: skips the lda #DMB
ddivx:  lda     #DMB
o1_div: jsr     o1_len
        lda     FAC
        bne     :+
        jmp     L3A02           ; division by zero
:       jsr     o1_dsgn         ; 0 / FAC: 0
        ldx     #0              ; the exponent: ARG - FAC + $81, 16 bits
        lda     ARG             ; in dd_e (X its high byte)
        sec
        sbc     FAC
        bcs     :+
        dex
:       clc
        adc     #$81
        sta     dd_e
        bcc     :+
        inx
:       stx     dd_e+1
        stz     FACEXTENSION
        ldx     #0              ; X: the quotient's bytes made so far
        lda     #$01            ; the byte being made, in dd_top: a 1
        sta     dd_top          ; below its bits marks how many
        clc                     ; ARG has no bit above its mantissa
P_dl:   jmp     o1_dld          ; (o1_len: o1_dls for a single)
; The quotient's bits, written out for each size (o1_dld a double's,
; o1_dls a single's). FLAG: C on each pass is the bit that ARG's shift
; left pushed out of its top: 1, ARG is more than FAC whatever its
; mantissa says. X is kept for o1_dbyte.
o1_dld: bcs     o1_dtd
        lda     ARG+1           ; the mantissas from the top
        cmp     FAC+1
        bne     :+
        lda     ARG+2
        cmp     FAC+2
        bne     :+
        lda     ARG+3
        cmp     FAC+3
        bne     :+
        lda     ARG+4
        cmp     FAC+4
        bne     :+
        lda     ARG+5
        cmp     FAC+5
        bne     :+
        lda     ARG+6
        cmp     FAC+6
        bne     :+
        lda     ARG+7
        cmp     FAC+7
:       bcc     o1_dbd          ; C=0: less, the bit is 0
o1_dtd: sec                     ; ARG - FAC, from the bottom
        lda     ARG+7
        sbc     FAC+7
        sta     ARG+7
        lda     ARG+6
        sbc     FAC+6
        sta     ARG+6
        lda     ARG+5
        sbc     FAC+5
        sta     ARG+5
        lda     ARG+4
        sbc     FAC+4
        sta     ARG+4
        lda     ARG+3
        sbc     FAC+3
        sta     ARG+3
        lda     ARG+2
        sbc     FAC+2
        sta     ARG+2
        lda     ARG+1
        sbc     FAC+1
        sta     ARG+1
        sec                     ; the bit is 1 (a borrow out of the top
                                ; only takes the bit above it)
o1_dbd: rol     dd_top          ; the bit in; the marker out (C=1): a
        bcs     o1_dbyte        ; byte made
o1_dshd:
        asl     ARG+7           ; ARG one bit left, C its top bit
        rol     ARG+6
        rol     ARG+5
        rol     ARG+4
        rol     ARG+3
        rol     ARG+2
        rol     ARG+1
        bra     o1_dld
; o1_dbyte — a byte of the quotient made (dd_top), X the bytes before it:
; to DRES, or the last one (the fp_l+1st) to FACEXTENSION, then the
; next (P_dsh: o1_dshd or o1_dshs). When the quotient's first bit is 0,
; a double's one bit more is made (X fp_l+1, the marker at the top of
; dd_top, so it comes as a byte at once) and added at the bottom, the
; quotient shifted up for it and the exponent one less; a single's last
; bit is 0 then, as the S builds' FDIVX (24 bits and 7 more are plenty
; to round by). ARG, no bit above it after a compare, is then what is
; left over.
o1_dbyte:
        lda     dd_top
        cpx     fp_l            ; (Z for o1_dlast's bne: X = fp_l)
        bcs     o1_dlast
        sta     DRES,x
        inx
        lda     #$01
        sta     dd_top
P_dsh:  jmp     o1_dshd         ; (o1_len: o1_dshs for a single)
o1_dlast:                       ; (Z from o1_dbyte's cpx fp_l, not the
        bne     o1_dxtra        ; lda: X = fp_l+1 is the bit more)
        sta     FACEXTENSION
        bit     DRES
        bmi     o1_dleft
        jsr     o1_dde          ; the first bit 0
        asl     FACEXTENSION
        ldx     fp_l
:       rol     DRES-1,x
        dex
        bne     :-
        ldx     fp_l            ; a single: done
        cpx     #DMB
        bne     o1_dleft
        inx                     ; (X past the last: the bit more)
        lda     #$80
        sta     dd_top
        bra     o1_dshd
o1_dxtra:
        ora     FACEXTENSION
        sta     FACEXTENSION
o1_dleft:
        lda     #0              ; what is left: fp_sticky
        ldx     fp_l
:       ora     ARG,x
        dex
        bne     :-
        sta     fp_sticky
        bra     o1_dres
o1_dls: bcs     o1_dts          ; a single's
        lda     ARG+1
        cmp     FAC+1
        bne     :+
        lda     ARG+2
        cmp     FAC+2
        bne     :+
        lda     ARG+3
        cmp     FAC+3
:       bcc     o1_dbs
o1_dts: sec
        lda     ARG+3
        sbc     FAC+3
        sta     ARG+3
        lda     ARG+2
        sbc     FAC+2
        sta     ARG+2
        lda     ARG+1
        sbc     FAC+1
        sta     ARG+1
        sec
o1_dbs: rol     dd_top
        bcs     o1_dbyte
o1_dshs:
        asl     ARG+3
        rol     ARG+2
        rol     ARG+1
        bra     o1_dls
; o1_dres — the end of the product and the quotient: FAC+1 on = DRES,
; FAC = the exponent dd_e: too big, OVERFLOW; too close to zero, 0;
; exponent 0, 2^-128 (fac_min). (A 0 or an overflow does not look at the
; mantissa.)
o1_dres:
        ldx     fp_l
:       lda     DRES-1,x
        sta     FAC,x
        dex
        bne     :-
        lda     dd_e+1
        bmi     o1_dzero
        bne     o1_dovf
        lda     dd_e
        sta     FAC
o1_dfmin:                       ; (dnorm and mathfn.s EXP come here, Z
                                ; from FAC)
        bne     :+
        ldx     fp_l            ; exponent 0: 2^-128 (fac_min)
        jmp     fac_min
:       rts
o1_dzero:
        jmp     ZERO_FAC
o1_dovf:
        jmp     OVERFLOW

; ----------------------------------------------------------------------------
; NORMALIZE_FAC1 — FAC (a single) normalized, its mantissa and sign
; negated first when C=0 (FLOAT2, INT); NORMALIZE_FAC2 — normalized
; (file.s, rnd.s); dnorm — at the size in fp_l. Shifted left, with
; FACEXTENSION, until FAC+1's top bit is set, the exponent one less a
; bit; a mantissa of 0, or an exponent that runs out, is 0 (too close to
; zero); exponent 0 is 2^-128 (fac_min). Not rounded. (Placed after
; o1_dres, whose end it shares.)
; ----------------------------------------------------------------------------
NORMALIZE_FAC1:
        bcs     NORMALIZE_FAC2
        jsr     COMPLEMENT_FAC
NORMALIZE_FAC2:
        lda     #MANTISSA_BYTES
        jsr     o1_len
dnorm:
        ldy     fp_l            ; whole bytes first, fp_l + 1 at most
        iny
o1_nbyte:
        lda     FAC+1
        bne     o1_nbits
        dey
        beq     o1_dzero        ; all of it 0
        lda     FAC+2           ; a byte up
        sta     FAC+1
        lda     FAC+3
        sta     FAC+2
        skip4   P_nb            ; (a single: to the extension)
        lda     FAC+4
        sta     FAC+3
        lda     FAC+5
        sta     FAC+4
        lda     FAC+6
        sta     FAC+5
        lda     FAC+7
        sta     FAC+6
o1_nbx: ldx     fp_l
        lda     FACEXTENSION
        sta     FAC,x
        stz     FACEXTENSION
        lda     FAC
        sec
        sbc     #8
        bcc     o1_dzero
        sta     FAC
        bra     o1_nbyte
o1_nbits:
        bmi     o1_ndone
        ldx     #0              ; then bits, counted in X
o1_nbit:
        inx
        asl     FACEXTENSION    ; a bit up
        skip4   P_nl            ; (a single: to its 3 bytes)
        rol     FAC+7
        rol     FAC+6
        rol     FAC+5
        rol     FAC+4
o1_nl3: rol     FAC+3
        rol     FAC+2
        rol     FAC+1           ; (N: its top bit)
        bpl     o1_nbit
        txa                     ; the exponent X less: FAC + ~X + 1
        eor     #$FF
        sec
        adc     FAC
        bcc     o1_dzero        ; it ran out: too close to zero
        sta     FAC
o1_ndone:
        lda     FAC             ; exponent 0: 2^-129 up to 2^-128, the
        bra     o1_dfmin        ; nearest is 2^-128 (fac_min); Z from FAC
.assert o1_nbx - (P_nb+2) = 4*4, error, "P_nb: 4 steps of 4 bytes"
.assert o1_nl3 - (P_nl+2) = 4*2, error, "P_nl: 4 steps of 2 bytes"


; dd_e and dd_top are in zero page, dd_n in BUFFERS (zeropage.s).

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
        beq     @rts
        cmp     #$80+DMB*8
        bcs     @rts            ; 2^56 or more: whole already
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
        ldx     #DMB-1          ; (the flags on return are not read: the
:       stz     FAC+1,x         ; functions go back to FRMEVL)
        dex
        bne     :-
        rts
@zero:  jmp     ZERO_FAC
@part:  lda     #$80+DMB*8      ; the bits after the point: from the end,
        sec                     ; A of them
        sbc     FAC
        stz     dd_top          ; any of them set
        ldx     #DMB
:       cmp     #8
        bcc     :+
        tay
        lda     FAC,x           ; a whole byte of them
        tsb     dd_top
        stz     FAC,x
        dex
        tya
        sbc     #8              ; C=1 (cmp)
        bra     :-
:       tay                     ; the rest of them, in byte X
        lda     #$FF
:       dey
        bmi     :+
        asl     a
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
