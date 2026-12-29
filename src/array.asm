.segment CODE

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

.if DIALECT == 4
; ----------------------------------------------------------------------------
NEG32768:                       ; (FITINT's only)
        .byte   $90,$80,$00,$00
.end

; ----------------------------------------------------------------------------
; EVALUATE NUMERIC FORMULA AT TXTPTR
; CONVERTING RESULT TO INTEGER 0 <= X <= 32767
; IN FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
MAKINT:
        jsr     CHRGET
        jsr     FRMTYP
        scr_evl

; ----------------------------------------------------------------------------
; Conversion of FAC to a 16-bit integer, in FAC_LAST-1 (high) and FAC_LAST.
;
; Dialect 4 drops the fraction downwards, as Altair BASIC 4.x does
; (CINT(X)=INT(X)); dialect 5 rounds, half away from
; zero, as GW-BASIC's FRCINT does (MATH2.ASM): -32768.4 is -32768.
; Outside -32768 to 32767 is "Overflow" in both, everywhere (an ordinary
; error, not the arithmetic overflow that goes on). AYINT and FRCINT are
; the same: RNDINT's error with the dialect's conversion.
; RNDINT: the rounding conversion in both dialects; MKI$ uses it, as file
; I/O is one implementation in both (GW-BASIC 3.23).
; A double is converted itself: 2.4999999999# is 2, not the single 2.5's 3.
; MKINT: the same, then "Illegal function call" if negative.
; FITINT, FITRND: the conversion without the error: C=1 when out of range
; , else C=0. Keyboard INPUT uses it to ask again.
; An integer (VT_INT) is taken as it is, its 16 bits where these leave
; them, and VALTYP kept; a number's VALTYP is 0 after.
; ----------------------------------------------------------------------------
MKINT:
        jsr     CHKNUM
        jsr     AYINT
        lda     FAC_LAST-1
        jmi     IQERR
        rts
AYINT            = FRCINT
.if DIALECT == 4
FRCINT:
        jsr     FITINT
        bra     fit_err         ; C=1: out of range
.else
FRCINT           = RNDINT
FITINT           = FITRND
.end

RNDINT:
        jsr     FITRND
fit_err:                        ; FITINT's or FITRND's C: 1 out of range
        bcc     fit_rts
        jmp     o3_iovf         ; eval.asm: Overflow
.if DIALECT == 4
FITINT:
        clc                     ; downwards
        .byte   $24             ; BIT zp: skip the sec
.end
FITRND:
        sec                     ; rounded
        lda     #VT_INT         ; (BIT keeps C; a number's VALTYP is 0,
        bit     VALTYP          ; VT_INT or VT_DBL: A = VT_INT out, as
        bne     @int            ; it was)
        jsr     fp_whole        ; (fp.asm) fp_w: its size
        bcs     fit_rts
        stz     VALTYP
        lda     fp_w+1
        ldy     fp_w
        ldx     FACSIGN
        jsr     int_sgn         ; (eval.asm)
        bcs     fit_rts
        sta     FAC_LAST-1
        sty     FAC_LAST
        rts
@int:   clc
fit_rts:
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
; The subscripts move TXTPTR on, and their own names change VARNAM (in
; dialect 5 the name is read where it is in the text; dialect 4 reads
; each name into NAMBUF): the array is looked for first. Over each
; subscript 2 bytes are kept on the stack: its entry's 64 KB place
; (LOWTR's low byte, lowtr_pg) when it is found (bit 7 of var_end set,
; which is never past 43 otherwise), looked up again after, else the
; name's token (var.asm nam_where), from which the name is had again
; (nam_copy) to look again, and to make it. A subscript may make an
; array, which goes at the end: none moves.
ARRAY:
        scr_hold SC_VAR, var_end, 1, var_key, 2
        lda     DIMFLG          ; VALTYP+1: the type, and DIMFLG's bits
        tsb     VALTYP+1        ; (kept over each subscript, below)
        jsr     find_array      ; C=1: LOWTR at it
        bcc     :+
        lda     #$80            ; found
        tsb     var_end
        lda     lowtr_pg        ; (its page in LOWTR+1's place)
        bra     :++
:       jsr     nam_where       ; none (yet): the name's token
        lda     nam_at
        sta     LOWTR
        lda     nam_at+1
:       sta     LOWTR+1
        ldy     #$00
L2FDE:
        phy
        lda     LOWTR+1
        pha
        lda     LOWTR
        pha
        lda     var_key         ; a subscript may run PTRGET again
        pha
        lda     var_end
        pha
        lda     VALTYP+1
        pha
        lda     VALTYP
        pha
        scr_drop SC_VAR, var_end, 1, var_key, 2
        jsr     MAKINT
        scr_hold SC_VAR, var_end, 1, var_key, 2
        pla
        sta     VALTYP
        pla
        sta     VALTYP+1
        pla
        sta     var_end
        pla
        sta     var_key
        ; OPTION BASE 1: a subscript of 0 is Subscript out of range, and
        ; the others count from 1 (GW-BASIC's PTRGET, BIPTRG.ASM 376-385);
        ; DIM's too, so DIM A(10) holds 10. (Base 0 costs only the test.)
        lda     opt_base: #$00  ; self-modified: opt_base
        beq     @base0
        lda     FAC_LAST
        bne     :+
        lda     FAC_LAST-1
        beq     SUBERR          ; (the subscripts on the stack go with
                                ; the error's stack reset)
        dec     FAC_LAST-1
:       dec     FAC_LAST
@base0:
        pla
        sta     LOWTR
        pla
        sta     LOWTR+1
        ply
        lda     FAC_LAST-1      ; the subscript, its low byte on top
        pha
        lda     FAC_LAST
        pha
        iny
        jsr     CHRGOT
        cmp     #$2C
        beq     L2FDE
        sty     EOLPNTR
        jsr     CHKCLS
        lda     VALTYP+1
        and     #$5F            ; (the type's bits: $80, VN_DBL)
        sta     DIMFLG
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
; find_array — the array of the name PTRGET read (var.asm): C=1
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

; ap_map — the new array's entry at ap_s (MAKE_NEW_ARRAY), written:
; DEST at it, LOWTR+1 its frame, lowtr_pg its page. A = ap_s's low byte.
ap_map: lda     ap_s+1
        sta     lowtr_pg
        jsr     pg_w
        sta     LOWTR+1
        sta     DEST+1
        lda     ap_s
        sta     DEST
        rts

; ----------------------------------------------------------------------------
; CREATE A NEW ARRAY, UNLESS CALLED FROM GETARYPT
; ----------------------------------------------------------------------------
; It goes at STREND or past it (region.asm ary_place): its header, at most
; 256 bytes (more is Subscript out of range), on one page, and its
; elements on multiples of their size (an integer 2, a single and a
; string 4, a double 8), so none crosses a page. The gap before it is
; the last array's (its size reaches this one), or ARYTAB is this one.
; Its pages are found first (rg_room: Out of memory), then it is
; written: its entry at DEST, its header part at LOWTR (as ary_at has
; it), its key and name, and it is linked into its chain once it is
; whole (ent_link). The elements are
; zeroed. ap_s: its 64 KB address; ap_e: its end.
MAKE_NEW_ARRAY:
        lda     var_key         ; its element size
        jsr     el_size
        sta     STRNG2          ; the bytes so far: an element's
        stz     STRNG2+1
        dec     a
        sta     ap_m
        lda     EOLPNTR         ; its header's size less 1: var_end +
        cmp     #$80            ; 2 + 2n; past 255: Subscript out of
        bcs     @big            ; range
        asl     a
        adc     var_end
        bcs     @big
        adc     #2
        bcc     :+
@big:   bra     SUBERR
:       sta     ap_h
        jsr     ary_place       ; region.asm: where it goes
        scr_take SC_AP, ap_s, 4
        sta     ap_s
        stx     ap_s+1
        txa                     ; room for its header's page
        sec
        sbc     ARYEND
        bcc     :+
        inc     a
        jsr     rg_room         ; (region.asm)
:       jsr     ary_gap         ; the gap before it: zeros (region.asm)
        jsr     ap_map          ; its header, written: LOWTR
        clc                     ; LOWTR = its entry + var_end - 2 (ary_at)
        adc     var_end
        sec
        sbc     #2
        sta     LOWTR
        jsr     ent_name
        jsr     GETARY          ; HIGHDS: the elements' start, past the
                                ; header (EOLPNTR: the dimensions still)
        lda     EOLPNTR
        ldy     #$04
        sta     (LOWTR),y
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
        dec     EOLPNTR
        bne     L308A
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
@gme:   bcs     GME
        sec
        sbc     ARYEND
        bcc     :+
        beq     :+
        jsr     rg_room         ; (Out of memory when there are too few)
:       jsr     ary_zero
        lda     ap_s            ; the last array: this one (region.asm)
        ldx     ap_s+1
        jsr     ary_put
        lda     ap_e
        sta     STREND
        lda     ap_e+1
        sta     STREND+1
        jsr     ary_fin         ; (region.asm) its own size: to STREND
        jsr     ap_map          ; (looked up again: the lookups above)
        scr_drop SC_AP, ap_s, 4
        jsr     nam_link        ; (var.asm) first in its bucket's chain
        lda     DIMFLG
        bne     RTS9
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
        pha
        txa
        adc     FAC_LAST-1      ; (FLAG: C=0 from MULTIPLY_SUBSCRIPT)
        tax
        pla
L3124:
        adc     FAC_LAST
        stx     STRNG2
        dec     EOLPNTR
        bne     L30F6
        sta     STRNG2+1
        ; The element's offset, STRNG2, times its size, by shifts (the
        ; type in var_key's bits 7-6: a single 4, a double 8, an integer
        ; 2, a string 4), not MULTIPLY_SUBSCRIPT's 16 rounds. No carry
        ; out: the subscripts are in range, and the array's size, made
        ; when it was, fits (MAKE_NEW_ARRAY's GME). So every ROL leaves
        ; C=0 (FLAG: for the ADCs at @add).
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
        tax
        lda     STRNG2+1
        adc     HIGHDS+1
        tay
        txa
RTS9:
        scr_drop SC_VAR, var_end, 1 | SCR_KEEP, var_key, 2 | SCR_KEEP
        rts

; ----------------------------------------------------------------------------
; FLOAT THE SIGNED INTEGER IN A,Y
; o3_uflt (float.asm): the same for 0 to 65535 (FRE, ERL, a line number,
; 32768).
; Both make VALTYP a single (0); X is lost. (GIVAYF is here, not in
; misc2.asm with the rest, for speed: where it sits moves the code around
; it, and so which busy branches cross a page; see msbasic.asm.)
; ----------------------------------------------------------------------------
GIVAYF:
        sta     FACSIGN
        tax                     ; (N)
        jsr     iabs            ; (eval.asm)
        jmp     o3_flt2         ; (float.asm)

; ----------------------------------------------------------------------------
; MULTIPLY (STRNG2) BY ((LOWTR),Y-1), (LOWTR),Y its low byte: the product
; in A (high), X (low). Y kept.
; USED ONLY BY ARRAY SUBSCRIPT ROUTINES
; FLAG: returns C=0: FIND_ARRAY_ELEMENT's adc FAC_LAST-1 counts on it.
; ----------------------------------------------------------------------------
MULTIPLY_SUBSCRIPT:
        lda     (LOWTR),y
        sta     RESULT
        dey
        lda     (LOWTR),y
        sta     RESULT+1
        iny
        lda     STRNG2
        sta     INDEX
        lda     STRNG2+1
        sta     INDEX+1
        jsr     umul            ; (eval.asm)
        lda     RESULT+2
        ora     RESULT+3
        bne     GME
        clc
        ldx     RESULT
        lda     RESULT+1
        rts
