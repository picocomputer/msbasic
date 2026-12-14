.segment "CODE"

; ----------------------------------------------------------------------------
; COMPUTE ADDRESS OF FIRST VALUE IN ARRAY
; HIGHDS = LOWTR + #DIMS*2 + 5, a 64 KB address: LOWTR's low byte in
; page lowtr_pg (the header ends on that page, or at its end).
; ----------------------------------------------------------------------------
GETARY:
        lda     EOLPNTR
        asl     a
        adc     #$05
        adc     LOWTR
        ldy     lowtr_pg
        bcc     L2FAF
        iny
L2FAF:
        sta     HIGHDS
        sty     HIGHDS+1
        rts

.if DIALECT = 4
; ----------------------------------------------------------------------------
NEG32768:                       ; (FITINT's only)
        .byte   $90,$80,$00,$00
.endif

; ----------------------------------------------------------------------------
; EVALUATE NUMERIC FORMULA AT TXTPTR
; CONVERTING RESULT TO INTEGER 0 <= X <= 32767
; IN FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
MAKINT:
        jsr     CHRGET
        jsr     FRMTYP

; ----------------------------------------------------------------------------
; Conversion of FAC to a 16-bit integer, in FAC_LAST-1 (high) and FAC_LAST.
;
; Dialect 4 drops the fraction downwards, as Altair BASIC 4.x does
; (CINT(X)=INT(X), decision "Floors"); dialect 5 rounds, half away from
; zero, as GW-BASIC's FRCINT does (MATH2.ASM): -32768.4 is -32768.
; Outside -32768 to 32767 is "Overflow" in both, everywhere (an ordinary
; error, not the arithmetic overflow that goes on). AYINT and FRCINT are
; the same: RNDINT's error with the dialect's conversion.
; RNDINT: the rounding conversion in both dialects; MKI$ uses it, as file
; I/O is one implementation in both (GW-BASIC 3.23).
; In the D builds a double in FAC (VALTYP VT_DBL) is first made a single
; rounded to odd (FRCSNGI), which gives the same whole number as the
; double itself: 2.4999999999# is 2, not the single 2.5's 3.
; MKINT: the same, then "Illegal function call" if negative.
; FITINT, FITRND: the conversion without the error: C=1 when out of range
; (FAC is then lost), else C=0. Keyboard INPUT uses it to ask again.
; An integer (VT_INT) is taken as it is, its 16 bits where these leave
; them; VALTYP is not changed. FLAG: so VALTYP must describe FAC; after
; the S builds' FIN (which leaves VALTYP alone) the callers clear it
; (inp_check in input.s, RANDOMIZE in rnd.s).
; ----------------------------------------------------------------------------
MKINT:
        jsr     CHKNUM
        jsr     AYINT
        lda     FAC_LAST-1
        jmi     IQERR
        rts
AYINT           := FRCINT
.if DIALECT = 4
FRCINT:
        jsr     FITINT
        bra     fit_err         ; C=1: out of range
FITINT:
        lda     VALTYP
        cmp     #VT_INT
        beq     fit_int
.if DOUBLES
        jsr     FRCSNGI         ; a double: as its single rounded to odd
.endif
        lda     FAC
        cmp     #$90
        bcc     @fit            ; under 32768 in size
        lda     #<NEG32768
        ldy     #>NEG32768
        jsr     FCOMP
        tay                     ; only -32768 itself
        beq     @fit
        sec
        rts
@fit:   jsr     QINT
        clc
        rts
.else
FRCINT          := RNDINT
FITINT          := FITRND
.endif

RNDINT:
        jsr     FITRND
fit_err:                        ; FITINT's or FITRND's C: 1 out of range
        bcc     :+
        jmp     o3_iovf         ; eval.s: Overflow
:       rts
FITRND:
        lda     VALTYP
        cmp     #VT_INT
        beq     fit_int
.if DOUBLES
        jsr     FRCSNGI         ; a double: as its single rounded to odd
.endif
        lda     FAC
        cmp     #$80
        bcs     @half           ; 0.5 or more in size
        stz     FAC_LAST-1
        stz     FAC_LAST
        clc
        rts
@half:  cmp     #$91
        bcs     @ovf            ; 65536 or more
        lda     #$98            ; shift the mantissa right until only
        sec                     ; the whole part is left; the last bit
        sbc     FAC             ; out is the half, added back
        tax
:       lsr     FAC+1
        ror     FAC+2
        ror     FAC+3
        dex
        bne     :-
        lda     FAC+3
        adc     #0
        sta     FAC+3
        lda     FAC+2
        adc     #0
        sta     FAC+2
        bcs     @ovf
        bit     FACSIGN
        bmi     @neg
        tax                     ; 32767 at most
        bmi     @ovf
        rts                     ; (C=0)
@neg:   cmp     #$80            ; 32768 at most
        bcc     :+
        bne     @ovf
        lda     FAC+3
        bne     @ovf
:       lda     FAC+2
        ldy     FAC+3
        jsr     o3_neg
        sta     FAC+2
        sty     FAC+3
        clc
        rts
@ovf:   sec
        rts
fit_int:
        clc
        rts

; ----------------------------------------------------------------------------
; "CINT" FUNCTION: as FRCINT, an integer.
; ----------------------------------------------------------------------------
; (UNARY has checked the argument is a number.)
CINT_FN:
        jsr     FRCINT
        jmp     o3_setint

; ----------------------------------------------------------------------------
; LOCATE ARRAY ELEMENT OR CREATE AN ARRAY
; ----------------------------------------------------------------------------
; Dialect 5: the name is read where it is in the text (var.s name_scan),
; and the subscripts move TXTPTR on (and their own names change VARNAM):
; the array is looked for first. Over each subscript
; a 64 KB place is kept, in VARNAM's place on the stack: its entry
; (LOWTR's low byte, lowtr_pg) when it is found (bit 7 of var_end set,
; which is never past 43 otherwise), looked up again after, else
; nam_at, the name's place in the text (nam_where), from which it is
; copied to NAMBUF (nam_copy) to look again, and to make it. So the stack holds no more
; than before. A subscript may make an array, which goes at the end:
; none moves.
ARRAY:
        lda     DIMFLG
        ora     VALTYP+1
        pha
        lda     VALTYP
        pha
.if DIALECT = 5
        jsr     find_array      ; C=1: LOWTR at it
        bcc     :+
        lda     #$80            ; found
        tsb     var_end
        lda     lowtr_pg        ; (its page in LOWTR+1's place)
        bra     :++
:       jsr     nam_where       ; none (yet): the name's place
        lda     nam_at
        sta     LOWTR
        lda     nam_at+1
:       sta     LOWTR+1
.endif
        ldy     #$00
L2FDE:
        phy
.if DIALECT = 5
        lda     LOWTR+1
        pha
        lda     LOWTR
        pha
        lda     var_key         ; a subscript may run PTRGET again
        pha
        lda     var_end
        pha
.else
        lda     VARNAM+1
        pha
        lda     VARNAM
        pha
.endif
        jsr     MAKINT
.if DIALECT = 5
        pla
        sta     var_end
        pla
        sta     var_key
.endif
        ; OPTION BASE 1: a subscript of 0 is Subscript out of range, and
        ; the others count from 1 (GW-BASIC's PTRGET, BIPTRG.ASM 376-385);
        ; DIM's too, so DIM A(10) holds 10. (Base 0 costs only the test.)
        lda     opt_base
        beq     @base0
        lda     FAC_LAST
        bne     :+
        lda     FAC_LAST-1
        jeq     SUBERR          ; (the subscripts on the stack go with
                                ; the error's stack reset)
        dec     FAC_LAST-1
:       dec     FAC_LAST
@base0:
.if DIALECT = 5
        pla
        sta     LOWTR
        pla
        sta     LOWTR+1
.else
        pla
        sta     VARNAM
        pla
        sta     VARNAM+1
.endif
        ply
        tsx
        lda     STACK+2,x
        pha
        lda     STACK+1,x
        pha
        lda     FAC_LAST-1
        sta     STACK+2,x
        lda     FAC_LAST
        sta     STACK+1,x
        iny
        jsr     CHRGOT
        cmp     #$2C
        beq     L2FDE
        sty     EOLPNTR
        cmp     #']'            ; ) or ] closes, whichever opened
        bne     :+              ; (GW-BASIC's PTRGET, BIPTRG.ASM 405-410)
        jsr     CHRGET
        bra     :++
:       jsr     CHKCLS
:
        pla
        sta     VALTYP
        pla
        sta     VALTYP+1
        and     #$5F            ; (the type's bits: $80, VN_DBL)
        sta     DIMFLG
.if DIALECT = 5
        lda     #$80            ; found before the subscripts
        trb     var_end         ; (TRB: Z=0 when bit 7 was set)
        bne     :+
        lda     LOWTR           ; else its name back, and look again
        sta     nam_at          ; (a subscript may have made it)
        lda     LOWTR+1
        sta     nam_at+1
        jsr     nam_copy
        jsr     find_array
        bcc     MAKE_NEW_ARRAY
        bra     :++
:       lda     LOWTR+1         ; its page, looked up again (subscripts
        sta     lowtr_pg        ; look pages up)
        MAPR
        sta     LOWTR+1
:       lda     var_end         ; ary_at at LOWTR, inline: LOWTR +
        sec                     ; var_end - 2 (the header never crosses
        sbc     #2              ; a page)
        clc
        adc     LOWTR
        sta     LOWTR
        bra     USE_OLD_ARRAY

; ----------------------------------------------------------------------------
; find_array — dialect 5: the array of the name PTRGET read (var.s): C=1
; found, LOWTR at its entry (lowtr_pg its page); C=0 none. Its header
; part (ary_at, as ARRAY and MAKE_NEW_ARRAY have it) is at the entry +
; var_end - 2: where the 6502 source's array header would start, so
; that its size is at (LOWTR),2 (its own, from the entry's start), its
; number of dimensions at (LOWTR),4, the dimensions from (LOWTR),5, and
; the code below reads them as it always has.
; ----------------------------------------------------------------------------
find_array:
        lda     #$20
        sta     var_kind
        jmp     var_find
.else
        jsr     find_array
        bcs     USE_OLD_ARRAY
        bra     MAKE_NEW_ARRAY

; ----------------------------------------------------------------------------
; SEARCH ARRAY TABLE FOR THE ARRAY NAMED VARNAM: C=1 FOUND, LOWTR AT IT
; (a RAM address, its page in lowtr_pg); C=0 NOT THERE. Each array's
; size takes the walk to the next (a gap before it too: region.s), and
; each header is on one page, looked up.
; ----------------------------------------------------------------------------
find_array:
        lda     ARYTAB
        ldx     ARYTAB+1
L301F:
        sta     LOWTR
        cpx     STREND+1
        bne     L302B
        cmp     STREND
        bne     L302B
        clc
        rts
L302B:
        stx     lowtr_pg
        txa
        MAPR
        sta     LOWTR+1
        lda     (LOWTR)
        ldy     #$01
        cmp     VARNAM
        bne     L303A
        lda     VARNAM+1
        cmp     (LOWTR),y
        beq     L3049           ; C=1
L303A:
        iny
        lda     (LOWTR),y
        clc
        adc     LOWTR
        pha
        iny
        lda     (LOWTR),y
        adc     lowtr_pg
        tax
        pla
        bra     L301F
L3049:
        rts
.endif

; ----------------------------------------------------------------------------
; ERROR:  BAD SUBSCRIPTS
; ----------------------------------------------------------------------------
SUBERR:
        ldx     #ERR_BADSUBS
        .byte   $2C

; ----------------------------------------------------------------------------
; ERROR:  ILLEGAL QUANTITY
; ----------------------------------------------------------------------------
IQERR:
        ldx     #ERR_ILLQTY
JER:
        jmp     ERROR

; ----------------------------------------------------------------------------
; FOUND THE ARRAY
; ----------------------------------------------------------------------------
USE_OLD_ARRAY:
        ldx     #ERR_REDIMD
        lda     DIMFLG
        bne     JER
        jsr     GETARY
        lda     EOLPNTR
        ldy     #$04
        cmp     (LOWTR),y
        bne     SUBERR
        jmp     FIND_ARRAY_ELEMENT

; ----------------------------------------------------------------------------
; CREATE A NEW ARRAY, UNLESS CALLED FROM GETARYPT
; ----------------------------------------------------------------------------
; It goes at STREND or past it (region.s ary_place): its header, at most
; 256 bytes (more is Subscript out of range), on one page, and its
; elements on multiples of their size (an integer 2, a single and a
; string 4, a double 8), so none crosses a page. The gap before it is
; the last array's (its size reaches this one), or ARYTAB is this one.
; Its pages are found first (rg_room: Out of memory), then it is
; written: dialect 4's header at LOWTR; dialect 5's entry at DEST, its
; header part at LOWTR (as ary_at has it), its key and name, and it is
; linked into its chain once it is whole (ent_link). The elements are
; zeroed. ap_s: its 64 KB address; ap_e: its end.
MAKE_NEW_ARRAY:
.if DIALECT = 5
        lda     var_key         ; its element size
        jsr     el_size
.else
        lda     VARNAM
        jsr     el_size4
.endif
        sta     STRNG2          ; the bytes so far: an element's
        stz     STRNG2+1
        dec     a
        sta     ap_m
        lda     EOLPNTR         ; its header's size less 1: dialect 4
        cmp     #$80            ; 4 + 2n, dialect 5 var_end + 2 + 2n;
        bcs     @big            ; past 255: Subscript out of range
        asl     a
.if DIALECT = 5
        adc     var_end
        bcs     @big
        adc     #2
.else
        adc     #4
.endif
        bcc     :+
@big:   bra     SUBERR
:       sta     ap_h
        jsr     ary_place       ; region.s: where it goes
        sta     ap_s
        stx     ap_s+1
        txa                     ; room for its header's page
        sec
        sbc     ARYEND
        bcc     :+
        inc     a
        jsr     rg_room         ; (region.s)
:       jsr     ary_gap         ; the gap before it: zeros (region.s)
        lda     ap_s+1          ; its header, written: LOWTR
        sta     lowtr_pg
        MAPW
        sta     LOWTR+1
.if DIALECT = 5
        sta     DEST+1
        lda     ap_s
        sta     DEST
        clc                     ; LOWTR = its entry + var_end - 2 (ary_at)
        adc     var_end
        sec
        sbc     #2
        sta     LOWTR
        jsr     ent_name
        lda     EOLPNTR
        ldy     #$04
        sta     (LOWTR),y
.else
        lda     ap_s
        sta     LOWTR
        ldy     #$00
        lda     VARNAM
        sta     (LOWTR),y
        iny
        lda     VARNAM+1
        sta     (LOWTR),y
        lda     EOLPNTR
        ldy     #$04
        sta     (LOWTR),y
.endif
L308A:
        lda     opt_base        ; a dimension not given: 10, as GW-
        eor     #$0B            ; BASIC's (0 to 10, or 1 to 10 with
        tax                     ; OPTION BASE 1: BIPTRG.ASM 527-533)
        lda     #$00
        bit     DIMFLG
        bvc     L309A
        pla
        clc
        adc     #$01
        tax
        pla
        adc     #$00
L309A:
        iny
        sta     (LOWTR),y
        iny
        txa
        sta     (LOWTR),y
        jsr     MULTIPLY_SUBSCRIPT
        stx     STRNG2
        sta     STRNG2+1
        ldy     INDEX
        dec     EOLPNTR
        bne     L308A
        lda     ap_s            ; HIGHDS: the elements' start, past the
        sec                     ; header
        adc     ap_h
        sta     HIGHDS
        lda     ap_s+1
        adc     #0
        sta     HIGHDS+1
        lda     HIGHDS          ; ap_e: their end
        clc
        adc     STRNG2
        sta     ap_e
        lda     HIGHDS+1
        adc     STRNG2+1
        bcs     @gme            ; (C=1)
        sta     ap_e+1
        lda     ap_e            ; room for its pages, to its end rounded
        cmp     #1              ; up
        lda     ap_e+1
        adc     #0
@gme:   jcs     GME
        sec
        sbc     ARYEND
        bcc     :+
        beq     :+
        jsr     rg_room         ; (Out of memory when there are too few)
:       jsr     ary_zero
        lda     ARYTAB          ; the first array, or the last one's
        cmp     STREND          ; size reaches it
        bne     :+
        lda     ARYTAB+1
        cmp     STREND+1
        bne     :+
        lda     ap_s
        sta     ARYTAB
        lda     ap_s+1
        sta     ARYTAB+1
        bra     :++
:       lda     ap_s
        ldx     ap_s+1
        jsr     ary_tail        ; (region.s)
:       lda     ap_s            ; the last array: this one
        sta     ARYLAST
        lda     ap_s+1
        sta     ARYLAST+1
        lda     ap_e
        sta     STREND
        lda     ap_e+1
        sta     STREND+1
        jsr     ary_end         ; (region.s)
        lda     lowtr_pg        ; its own size, at (LOWTR),2
        MAPW
        sta     LOWTR+1
        sec
        lda     STREND
        sbc     ap_s
        ldy     #$02
        sta     (LOWTR),y
        lda     STREND+1
        sbc     ap_s+1
        iny
        sta     (LOWTR),y
.if DIALECT = 5
        lda     ap_s            ; first in its bucket's chain
        sta     DEST
        ldy     #2
        lda     (VARNAM),y
        and     #$1F
        asl     a
        tax
        lda     lowtr_pg
        jsr     ent_link
.endif
        lda     DIMFLG
        bne     RTS9
        lda     lowtr_pg        ; (looked up again: ent_link's lookups)
        MAPR
        sta     LOWTR+1
        ldy     #$04

; ----------------------------------------------------------------------------
; FIND SPECIFIED ARRAY ELEMENT
;
; (LOWTR),Y POINTS AT # OF DIMS IN ARRAY DESCRIPTOR
; THE SUBSCRIPTS ARE ALL ON THE STACK AS INTEGERS
; ----------------------------------------------------------------------------
FIND_ARRAY_ELEMENT:
        lda     (LOWTR),y
        sta     EOLPNTR
        lda     #$00
        sta     STRNG2
L30F6:
        sta     STRNG2+1
        iny
        plx
        stx     FAC_LAST-1
        pla
        sta     FAC_LAST
        cmp     (LOWTR),y
        bcc     FAE2
        bne     GSE
        iny
        txa
        cmp     (LOWTR),y
        bcc     FAE3
; ----------------------------------------------------------------------------
GSE:
        jmp     SUBERR
GME:
        jmp     MEMERR
; ----------------------------------------------------------------------------
FAE2:
        iny
FAE3:
        lda     STRNG2+1
        ora     STRNG2
        clc
        beq     L3124
        jsr     MULTIPLY_SUBSCRIPT
        txa
        adc     FAC_LAST-1      ; (FLAG: C=0 from MULTIPLY_SUBSCRIPT)
        tax
        tya
        ldy     INDEX
L3124:
        adc     FAC_LAST
        stx     STRNG2
        dec     EOLPNTR
        bne     L30F6
        sta     STRNG2+1
.if DIALECT = 5
        ; The element's offset, STRNG2, times its size, by shifts (the
        ; type in var_key's bits 7-6: a single 4, a double 8, an integer
        ; 2, a string 4), not MULTIPLY_SUBS1's 16 rounds. No carry out:
        ; the subscripts are in range, and the array's size, made when it
        ; was, fits (MAKE_NEW_ARRAY's GME). So every ROL leaves C=0 (FLAG:
        ; for the ADCs at @add).
        bit     var_key
        bpl     @num
        asl     STRNG2          ; an integer or a string: 2
        rol     STRNG2+1
        bvc     @add            ; an integer
        asl     STRNG2          ; a string: 4
        rol     STRNG2+1
        bra     @add
@num:   asl     STRNG2          ; a single: 4
        rol     STRNG2+1
        asl     STRNG2
        rol     STRNG2+1
        bvc     @add
        asl     STRNG2          ; a double: 8
        rol     STRNG2+1
@add:   lda     STRNG2
        adc     HIGHDS          ; (C=0, above)
        sta     VARPNT
        lda     STRNG2+1
        adc     HIGHDS+1
.else
        lda     VARNAM
        jsr     el_size4
        sta     RESULT_LAST-2
        lda     #$00
        jsr     MULTIPLY_SUBS1
        txa
        adc     HIGHDS          ; (FLAG: C=0 from MULTIPLY_SUBS1)
        sta     VARPNT
        tya
        adc     HIGHDS+1
.endif
        sta     VARPNT+1
        tay
        lda     VARPNT
RTS9:
        rts

.if DIALECT = 4
; el_size4 — A = the element size of the array whose first name byte is
; A: an integer's (bit 7) 2, a double's (VN_DBL, not bit 7) 8, a
; single's or a string's 4 (a string's descriptor and a spare byte, so
; no element crosses a page). X, Y kept.
el_size4:
        asl     a
        bcs     @int
.if DOUBLES
        and     #VN_DBL*2
        bne     @dbl
.endif
        lda     #BYTES_FP
        rts
@int:   lda     #2
        rts
.if DOUBLES
@dbl:   lda     #BYTES_DBL
        rts
.endif
.endif



; ----------------------------------------------------------------------------
; FLOAT THE SIGNED INTEGER IN A,Y
; o3_uflt (misc2.s): the same for 0 to 65535 (FRE, ERL, a line number,
; 32768).
; Both make VALTYP a single (0); X is lost. (GIVAYF is here, not in
; misc2.s with the rest, for speed: where it sits moves the code around
; it, and so which busy branches cross a page; see msbasic.s.)
; ----------------------------------------------------------------------------
GIVAYF:
        pha
        eor     #$FF            ; C = positive, as FLOAT1 works it out
        asl     a
        pla
        jmp     o3_flt2

; ----------------------------------------------------------------------------
; MULTIPLY (STRNG2) BY ((LOWTR),Y)
; LEAVING PRODUCT IN A,X.  (HI-BYTE ALSO IN Y.)
; USED ONLY BY ARRAY SUBSCRIPT ROUTINES
; FLAG: returns C=0 (every carry out goes to GME): MAKE_NEW_ARRAY's
; adc HIGHDS+1 and FIND_ARRAY_ELEMENT's two adc (dialect 4's) count on it.
; ----------------------------------------------------------------------------
MULTIPLY_SUBSCRIPT:
        sty     INDEX
        lda     (LOWTR),y
        sta     RESULT_LAST-2
        dey
        lda     (LOWTR),y
MULTIPLY_SUBS1:
        sta     RESULT_LAST-1
        lda     #$10
        sta     INDX
        ldx     #$00
        ldy     #$00
L3163:
        txa
        asl     a
        tax
        tya
        rol     a
        tay
@gme:   bcs     GME
        asl     STRNG2
        rol     STRNG2+1
        bcc     L317C
        clc
        txa
        adc     RESULT_LAST-2
        tax
        tya
        adc     RESULT_LAST-1
        tay
        bcs     @gme            ; (GME is out of reach: the BCS there)
L317C:
        dec     INDX
        bne     L3163
        rts
