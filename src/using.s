.segment "CODE"

; ----------------------------------------------------------------------------
; PRINT USING f$; list  and  PRINT #n, USING f$; list
;
; As the Altair 4.0 manual has it (section 5-5, and PRINT USING in the
; statement list) and as GW-BASIC's PRINUS does it (BIPRTU.ASM), with the
; numbers laid out as GW-BASIC's PUFOUT lays them out (MATH2.ASM 1551,
; $PUF 1262-1496, $PUFE and $PUFXE MATH1.ASM 145-480; decision "PRINT
; USING": the full GW set), except that a minus is never dropped: where
; GW-BASIC leaves it out (no free place before the digits for it, in an
; E field or a fixed field with a $), the number keeps it, with a % when
; it then does not fit. GW-BASIC's 7-digit limits are 6 here.
;
; f$ is scanned, its characters printed, until a field comes; a field
; takes the next value of the list. The values are separated by ";" or
; ","; f$ is used again from its start while values are left (a pass
; that prints none is Illegal function call, as is a null f$). After the
; last value, f$ is printed up to its next field or its end, then a new
; line unless the list ended with ";" or ",".
;
; String fields: ! (the first character), \ n spaces \ (2+n characters),
; and in dialect 5 & (the whole string; BASIC-80 5.0). A number there is
; Type mismatch.
; Numeric fields: # digit places, one . anywhere, ** (asterisk fill, two
; places), $$ (a floating $, two places, one for the $), **$ (both, three
; places), commas left of the point (a place each; every three digits get
; one), a leading +, or a trailing + or -, and ^^^^ after the places for
; E+nn. More than 24 places with the point is Illegal function call; a
; string there is Type mismatch. A number too big for its field is
; printed whole after a %.
; In dialect 5, _ prints the next character as it is (BASIC-80 5.0). In
; dialect 4, & and _ are ordinary characters (decision "USING ! \ \ &").
;
; Numbers have 6 digits (singles), 16 in the D builds' doubles (GW-
; BASIC's, with D in place of E); more places are printed as 0.
; ----------------------------------------------------------------------------

PU_DIGITS = 6                   ; a single's digits
.if DOUBLES
PU_SMAX = 17                    ; a double's 16, and one a rounding adds
.else
PU_SMAX = PU_DIGITS
.endif
pu_desc:        .word   0       ; f$'s descriptor
pu_len:         .byte   0       ; LEN(f$)
pu_cnt:         .byte   0       ; characters of f$ still to scan
pu_end:         .byte   0       ; bit 7: the list has ended
pu_crlf:        .byte   0       ; bit 7: a new line when done
pu_any:         .byte   0       ; a value printed in this pass
pu_plus:        .byte   0       ; a + waits: printed unless a number follows
pu_ch:          .byte   0
pu_flags:       .byte   0       ; as PUFOUT's: $40 commas, $20 asterisks,
                                ; $10 $, $08 sign + or -, $04 sign after,
                                ; $01 E form
pu_e:           .byte   0       ; places before the point (a + included)
pu_c:           .byte   0       ; places after it, the point included
pu_w:           .byte   0       ; a string field's width (0: all)
; The number
pu_sign:        .byte   0       ; its sign: "-", "+" or " "
pu_d:           .byte   0       ; digits after the point
pu_al:          .byte   0       ; its scale: the number is FAC*10^pu_al
pu_sh:          .byte   0       ; digits divided off before rounding
pu_m:           .res    3       ; the digits as an integer, high first
pu_s:           .res    PU_SMAX ; and as characters,
pu_l:           .byte   0       ;   this many
pu_lz:          .byte   0       ; zeros before them
pu_ni:          .byte   0       ; digits before the point
pu_np:          .byte   0       ; E form: the field's places for them
pu_x:           .byte   0       ; E form: the exponent
pu_neg:         .byte   0       ; bit 7: the number is negative
pu_k:           .res    2
pu_nd:          .byte   0       ; the number's digits: 6, or 16
.if DOUBLES
pu_dbl:         .byte   0       ; bit 7: the number is a double
.endif
PU_BUF = 32
pu_buf:         .res    PU_BUF  ; the part before the point, built back
                                ; from its end

; TXTPTR at USING.
prinus:
        jsr     CHRGET
        jsr     FRMEVL
        jsr     CHKSTR
        lda     #';'
        jsr     SYNCHR
        lda     FAC_LAST-1
        sta     pu_desc
        lda     FAC_LAST
        sta     pu_desc+1
        lda     (FAC_LAST-1)
        jeq     IQERR           ; a null f$
        sta     pu_len
        stz     pu_end
pu_reuse:
        stz     pu_any
        lda     pu_len
        sta     pu_cnt
pu_scan:
        lda     pu_cnt
        jeq     @eos
        stz     pu_plus
@disp:  jsr     pu_getc
        cmp     #'!'
        jeq     @bang
        cmp     #'#'
        beq     @hash
.if DIALECT = 5
        cmp     #'&'
        jeq     @amp
.endif
        ldx     pu_cnt
        jeq     @last
        cmp     #'+'
        jeq     @plusc
        cmp     #'.'
        beq     @dot
.if DIALECT = 5
        cmp     #'_'
        jeq     @under
.endif
        cmp     #'\'
        jeq     @bslash
        sta     pu_ch           ; $$ or ** (**$)?
        ldy     #0
        jsr     pu_peek
        cmp     pu_ch
        bne     @litch
        cmp     #'$'
        beq     @dollar
        cmp     #'*'
        bne     @litch
        jsr     pu_getc
        lda     pu_cnt
        beq     @star
        ldy     #0
        jsr     pu_peek
        cmp     #'$'
        bne     @star
        jsr     pu_getc
        ldx     #$30
        lda     #3
        bra     @numf
@star:  ldx     #$20
        lda     #2
        bra     @numf
@dollar:
        jsr     pu_getc
        ldx     #$10
        lda     #2
        bra     @numf
@hash:  ldx     #0
        lda     #1
@numf:  stx     pu_flags
        sta     pu_e
        stz     pu_c
        jmp     pu_numl
@dot:   ldy     #0              ; .# starts a field
        jsr     pu_peek
        cmp     #'#'
        bne     @litdot
        jsr     pu_getc
        stz     pu_flags
        stz     pu_e
        lda     #2
        sta     pu_c
        jmp     pu_aftl
@litdot:
        lda     #'.'
        bra     @litp
@litbs: lda     #'\'
        bra     @litp
@litch: lda     pu_ch
@litp:  jsr     pu_lit
        jmp     pu_scan
@last:  jsr     pu_lit          ; f$'s last character
        jmp     @eos
@plusc: jsr     pu_flush        ; another + before: that one prints
        dec     pu_plus
        jmp     @disp
.if DIALECT = 5
@under: jsr     pu_getc         ; _x: x as it is
        jsr     pu_lit
        jmp     pu_scan
@amp:   lda     #0
        bra     @strf
.endif
@bang:  lda     #1
        bra     @strf
@bslash:
        ldy     #0              ; \, spaces, \ ?
:       cpy     pu_cnt
        bcs     @litbs
        jsr     pu_peek
        iny
        cmp     #' '
        beq     :-
        cmp     #'\'
        bne     @litbs
        sty     pu_k            ; past them
        lda     pu_cnt
        sec
        sbc     pu_k
        sta     pu_cnt
        iny
        tya
@strf:  sta     pu_w
        jsr     pu_flush
        bit     pu_end
        bmi     pu_done
        jsr     FRMEVL
        jsr     CHKSTR
        jsr     FREFAC          ; A: its length, INDEX: its text
        ldy     pu_w
        beq     :+              ; & : all of it
        cmp     pu_w
        bcc     :+
        tya                     ; longer than the field: cut
:       tax
        sec                     ; pu_w: the spaces after it
        lda     pu_w
        stx     pu_k
        sbc     pu_k
        bcs     :+
        lda     #0
:       sta     pu_w
        ldy     #0
        txa
        beq     @pad
:       lda     (INDEX),y
        jsr     OUTDO
        iny
        dex
        bne     :-
@pad:   ldx     pu_w
        beq     pu_after
:       jsr     OUTSP
        dex
        bne     :-
        bra     pu_after
@eos:   bit     pu_end          ; f$ ended: again while values are left
        bmi     pu_done
        lda     pu_any
        jeq     IQERR
        jmp     pu_reuse

; The value list after a value: its end, or ";" or "," (GW-BASIC's FNSTRF).
pu_after:
        jsr     CHRGOT
        bne     :+
        lda     #$80            ; the end: a new line when done
        sta     pu_end
        sta     pu_crlf
        jmp     pu_scan
:       sta     pu_any
        cmp     #';'
        beq     :+
        cmp     #','
        jne     SYNERR
:       jsr     CHRGET
        bne     :+
        lda     #$80            ; ended by ";" or ",": no new line
        sta     pu_end
        stz     pu_crlf
:       jmp     pu_scan

pu_done:
        bit     pu_crlf
        bpl     :+
        jsr     CRDO
:       lda     pu_desc         ; f$'s temporary, if it is one
        ldy     pu_desc+1
        jmp     FRETMP

; A numeric field's places: # and , before a point, # after it, then
; ^^^^, then a trailing sign (GW-BASIC's NUMNUM, AFTDOT, FINNUM, ENDNUS).
pu_numl:
        lda     pu_cnt
        beq     pu_endn
        ldy     #0
        jsr     pu_peek
        cmp     #'#'
        beq     @more
        cmp     #','
        bne     :+
        lda     pu_flags
        ora     #$40
        sta     pu_flags
@more:  jsr     pu_getc
        inc     pu_e
        bra     pu_numl
:       cmp     #'.'
        bne     pu_fin
        jsr     pu_getc
        lda     #1
        sta     pu_c
pu_aftl:
        lda     pu_cnt
        beq     pu_endn
        ldy     #0
        jsr     pu_peek
        cmp     #'#'
        bne     pu_fin
        jsr     pu_getc
        inc     pu_c
        bra     pu_aftl
pu_fin: lda     pu_cnt          ; ^^^^
        cmp     #4
        bcc     pu_endn
        ldy     #3
:       jsr     pu_peek
        cmp     #'^'
        bne     pu_endn
        dey
        bpl     :-
        lda     pu_cnt
        sbc     #4              ; C=1
        sta     pu_cnt
        inc     pu_flags        ; $01, which nothing has set
pu_endn:
        lda     pu_plus
        beq     @trail
        inc     pu_e            ; a leading + is a place
        lda     #$08
        bra     @flag
@trail: lda     pu_cnt
        beq     @field
        ldy     #0
        jsr     pu_peek
        ldx     #$04
        cmp     #'-'
        beq     :+
        ldx     #$0C
        cmp     #'+'
        bne     @field
:       dec     pu_cnt
        txa
@flag:  ora     pu_flags
        sta     pu_flags
@field: bit     pu_end
        jmi     pu_done
        jsr     FRMEVL
        lda     pu_e
        clc
        adc     pu_c
        cmp     #25
        jcs     IQERR           ; more than 24 places
        jsr     CHKNUM
        jsr     pu_number
        jmp     pu_after

; pu_ptr — INDEX at the next character of f$. Y kept.
pu_ptr:
        lda     pu_desc
        sta     INDEX
        lda     pu_desc+1
        sta     INDEX+1
        phy
        lda     (INDEX)
        sec
        sbc     pu_cnt
        clc
        ldy     #1
        adc     (INDEX),y
        tax
        iny
        lda     (INDEX),y
        adc     #0
        sta     INDEX+1
        stx     INDEX
        ply
        rts
; pu_getc — A: the next character of f$, taken.
pu_getc:
        jsr     pu_ptr
        dec     pu_cnt
        lda     (INDEX)
        rts
; pu_peek — A: the character Y on from the next, not taken. Y kept.
pu_peek:
        jsr     pu_ptr
        lda     (INDEX),y
        rts
; pu_flush — a waiting + is printed (GW-BASIC's PLSPRT). A kept.
pu_flush:
        bit     pu_plus
        bpl     :+
        pha
        lda     #'+'
        jsr     OUTDO
        stz     pu_plus
        pla
:       rts
; pu_lit — print A, a waiting + first.
pu_lit:
        jsr     pu_flush
        jmp     OUTDO

; ----------------------------------------------------------------------------
; pu_number — print FAC in the field pu_flags, pu_e, pu_c, as GW-BASIC's
; PUFOUT does. The digits: FAC is scaled to 6 digits before its point
; by FOUT_SCALE, as PRINT scales it (so the digits are PRINT's), divided
; by 10 for each digit the field has no place for, then rounded once, as
; $PUF and $PUFE do; places past the 6 digits are 0. The part before
; the point is right-aligned in pu_e places, filled with spaces or *, a
; leading 0 dropped when a digit follows the point; when it still does
; not fit, a % goes before it ($PUFXE).
; ----------------------------------------------------------------------------
pu_number:
        lda     #PU_DIGITS
.if DOUBLES
        stz     pu_dbl
        ldx     VALTYP
        cpx     #VT_DBL
        bne     :+
        dec     pu_dbl
        lda     #16
:
.endif
        sta     pu_nd
        ldx     #' '
        lda     pu_flags
        and     #$08
        beq     :+
        ldx     #'+'
:       lda     FACSIGN
        sta     pu_neg
        bpl     :+
        ldx     #'-'
:       stx     pu_sign
        stz     FACSIGN
        lda     pu_c
        beq     :+
        dec     a
:       sta     pu_d
        stz     pu_al
        stz     pu_sh
        stz     pu_m
        stz     pu_m+1
        stz     pu_m+2
        ldx     pu_e            ; E form: the places before the point
        beq     :+              ; for digits, one less for a sign before
        lda     pu_flags        ; them
        and     #$04
        bne     :+
        dex
:       stx     pu_ni
        stx     pu_np
        lda     pu_flags
        lsr     a
        bcs     @scale          ; E form
.if DOUBLES
        bit     pu_dbl
        bpl     :+
        lda     #<DCON_1E16     ; (a double against a double's 10^16)
        ldy     #>DCON_1E16
        jsr     dload_arg
        jsr     dcmp
        bra     @c16
:
.endif
        lda     #<CON_1E16      ; 10^16 or more: % and the number as
        ldy     #>CON_1E16      ; PRINT has it ($PUF)
        jsr     FCOMP
@c16:   bmi     @scale
        lda     #'%'
        jsr     OUTDO
        lda     pu_neg
        sta     FACSIGN
        jsr     FOUTV
        sta     INDEX
        sty     INDEX+1
        ldy     #0
:       lda     (INDEX),y
        beq     @rts
        jsr     OUTDO
        iny
        bra     :-
@rts:   rts

@scale: lda     FAC
        jeq     @zero
.if DOUBLES
        bit     pu_dbl          ; a double: its digits as PRINT has them
        bpl     :+              ; (dfo_digits16): FAC is
        jsr     dfo_digits16    ; d1...d16*10^(K-16)
        lda     dfo_k
        sec
        sbc     #16
        bra     @al
:
.endif
        jsr     FOUT_SCALE      ; as FOUT scales, so the digits are PRINT's
        lda     INDX
@al:    sta     pu_al
        lda     pu_flags
        lsr     a
        bcs     @sci
        lda     pu_al           ; fixed: -pu_al digits after the point,
        bpl     @round          ; the field has places for pu_d
        eor     #$FF
        inc     a
        sec
        sbc     pu_d
        bcc     @round
        sta     pu_sh           ; the ones without a place: divided off
        bra     @round
@sci:   lda     pu_ni           ; E form: pu_ni+pu_d digits
        clc
        adc     pu_d
        sec
        sbc     pu_nd
        bcs     @round          ; 6 (16) or more: all of them
        eor     #$FF
        inc     a
        sta     pu_sh
@round:
.if DOUBLES
        bit     pu_dbl
        jmi     @dround
.endif
        lda     pu_sh
        cmp     #PU_DIGITS+1
        bcs     @sdig           ; all divided off: 0
        sta     pu_k
        tax
        beq     :++
:       jsr     DIV10           ; (X not kept)
        dec     pu_k
        bne     :-
:       jsr     FADDH
        jsr     QINT
        lda     FAC+1
        sta     pu_m
        lda     FAC+2
        sta     pu_m+1
        lda     FAC+3
        sta     pu_m+2
@sdig:  jsr     pu_dig
@got:   lda     pu_flags        ; E form: the exponent, for the digits
        lsr     a               ; all after the point,
        bcc     @digits
        lda     pu_al
        clc
        adc     pu_nd
        sta     pu_x
        lda     pu_nd           ; then one more when rounding made a
        sec                     ; digit more ($PUFE): 10^(6-pu_sh) or
        sbc     pu_sh           ; more, one digit dropped
        cmp     pu_l
        bcs     @expo
        inc     pu_x
        dec     pu_l
@expo:  lda     pu_x            ; the exponent: for pu_ni digits before
        sec                     ; the point
        sbc     pu_ni
        sta     pu_x
@digits:
        stz     pu_lz
        lda     pu_flags
        lsr     a
        jcs     @place          ; E form: pu_ni as worked out
        lda     pu_al           ; fixed, all before the point: the
        bmi     :+              ; digits, then pu_al zeros
        clc
        adc     pu_l
        sta     pu_ni
        jmp     @place
:       eor     #$FF            ; else F = -pu_al-pu_sh of them after it:
        sec                     ; zeros before them if not that many,
        sbc     pu_sh           ; and the rest before it
        inc     a               ; (-pu_al = ~pu_al+1)
        sta     pu_k            ; F
        sec
        sbc     pu_l
        bcc     :+
        sta     pu_lz           ; F-L
        lda     #0
        bra     :++
:       eor     #$FF            ; L-F
        inc     a
:       sta     pu_ni
        bra     @place
.if DOUBLES
        ; A double's digits, rounded at the place the field ends (half
        ; up, as $PUF adds a half): 16-pu_sh of them, from PRINT's 16
        ; (dfo_digits16); a carry is a 1 and zeros.
@dround:
        lda     #16
        sec
        sbc     pu_sh
        bcc     @dz             ; all divided off: 0
        sta     pu_k            ; the digits kept
        ldy     #0
:       cpy     pu_k
        beq     :+
        lda     dfo_d,y
        ora     #'0'
        sta     pu_s,y
        iny
        bra     :-
:       sty     pu_l
        lda     dfo_d,y         ; the next one rounds
        cmp     #5
        jcc     @got
:       dey                     ; up: from the last
        bmi     @all9
        lda     pu_s,y
        inc     a
        cmp     #'9'+1
        bcc     :+
        lda     #'0'
        sta     pu_s,y
        bra     :-
:       sta     pu_s,y
        jmp     @got
@all9:  ldy     pu_l            ; all 9: a 1, then pu_l zeros
        beq     :+
        lda     #'0'
        sta     pu_s,y
:       lda     #'1'
        sta     pu_s
        inc     pu_l
        jmp     @got
@dz:    stz     pu_l
        jmp     @got
.endif
@zero:  stz     pu_x            ; 0: no digits ("0" before the point);
        stz     pu_l            ; E form: E+00
        stz     pu_lz
        stz     pu_ni

        ; The part before the point, from its end: the digits, with a
        ; comma before each three more (fixed form), the $, the sign.
@place: ldx     #PU_BUF
        ldy     pu_ni
        bne     :+
        lda     pu_flags        ; no digits there: a 0, except in the E
        lsr     a               ; form with no point. There $FOTZS
        bcc     @z0             ; blanks the zeros and, at the E, puts
        lda     pu_c            ; no 0 back: $FINCH (MATH1.ASM 670) has
        beq     @dol            ; "e" before "E", so FZ45 (297-307)
                                ; sends "E" to FZ60, not FZ50
@z0:    lda     #'0'
        dex
        sta     pu_buf,x
        bra     @dol
:       lda     #3
        sta     pu_k
@int:   lda     pu_k
        bne     :+
        lda     pu_flags
        and     #$41
        cmp     #$40
        bne     :+
        lda     #','
        dex
        sta     pu_buf,x
        lda     #3
        sta     pu_k
:       dey
        jsr     pu_getdig
        dex
        sta     pu_buf,x
        dec     pu_k
        tya
        bne     @int
@dol:   lda     pu_flags
        and     #$10
        beq     :+
        lda     #'$'
        dex
        sta     pu_buf,x
:       lda     pu_flags
        and     #$04
        bne     @fit            ; the sign goes after
        ; Fixed form with a $: $PUF lays out 7 digits (6 here) from
        ; $FBUFF+2, after the sign's place, with leading zeros to fill the
        ; field; $FOTZS puts the $ and the sign before the first digit
        ; that is not 0. With no zero there (the digits before the point
        ; fill the field and reach 6 with the places after it), the sign
        ; lands before $FBUFF+1 and is not printed: a + goes (PRINT USING
        ; "+$$#.#";12345 prints %$12345.0). GW-BASIC drops a minus there
        ; too; we never do.
        lda     pu_flags
        and     #$11
        cmp     #$10
        bne     @sign
        lda     pu_sign
        cmp     #'+'
        bne     @sign
        lda     pu_ni
        cmp     pu_e
        bcc     @sign
        clc
        adc     pu_d
        cmp     pu_nd
        bcs     @fill
@sign:  lda     pu_flags        ; ** and no sign: * there
        and     #$20
        beq     :+
        lda     pu_sign
        cmp     #' '
        bne     :++
        lda     #'*'
        bra     :++
:       lda     pu_sign
:       dex
        sta     pu_buf,x
        ; E form: $PUFE builds the part before the point from $FBUFF+1,
        ; the sign's place, then the digits $FOTCV and $FOTZC put
        ; there: PU_DIGITS-pu_d of them, or pu_np when more. $FOTZS
        ; puts the sign, $ and 0 before the first digit that is not 0,
        ; and $PUFXE fits what is from $FBUFF+1 on (MATH1.ASM 156), so
        ; what lands before it is not printed: a + or $ with no leading
        ; 0 digit to take its place (PRINT USING "+.######^^^^";5 prints
        ; 0.500000E+01). GW-BASIC drops a minus there too; we never do:
        ; the field keeps all of it and, too long, gets a % (PRINT
        ; USING ".######^^^^";-5 prints %-.500000E+01).
@fit:   lda     pu_flags
        lsr     a
        bcc     @fill
        lda     pu_nd
        sec
        sbc     pu_d
        bcc     :+              ; pu_d > PU_DIGITS
        cmp     pu_np
        bcs     :++
:       lda     pu_np
:       inc     a               ; the places from $FBUFF+1 to the point
        sta     pu_k
        lda     #PU_BUF
        sec
        sbc     pu_k            ; the first of them in pu_buf
        sta     pu_k
        stx     pu_k+1
        cmp     pu_k+1
        bcc     @fill           ; nothing before it
        beq     @fill
        txa
        tay
:       lda     pu_buf,y        ; a minus there: all of it stays
        cmp     #'-'
        beq     @fill
        iny
        cpy     pu_k
        bne     :-
        ldx     pu_k
@fill:  ldy     #' '
        lda     pu_flags
        and     #$20
        beq     :+
        ldy     #'*'
:       sty     pu_k            ; the fill
@pad:   jsr     pu_over
        bcs     @drop
        beq     @print
        dex
        lda     pu_k
        sta     pu_buf,x
        bra     @pad
@drop:  lda     pu_buf,x        ; too long: drop fill
        cmp     #' '
        beq     :+
        cmp     #'*'
        bne     @zero0
:       inx
        jsr     pu_over
        bcs     @drop
        bra     @print
@zero0: txa                     ; a 0 just before the point, after signs
        tay                     ; and $, goes if a digit follows the point
:       lda     pu_buf,y
        cmp     #'-'
        beq     @sk
        cmp     #'+'
        beq     @sk
        cmp     #'$'
        bne     :+
@sk:    iny
        bra     :-
:       cpy     #PU_BUF-1
        bne     @pct
        cmp     #'0'
        bne     @pct
        lda     pu_d
        beq     @pct
:       cpy     pu_k+1          ; move what is before it up over it
        beq     :+              ; (pu_k+1: X, from pu_over)
        dey
        lda     pu_buf,y
        sta     pu_buf+1,y
        bra     :-
:       inx
        jsr     pu_over
        bcc     @print
@pct:   dex
        lda     #'%'
        sta     pu_buf,x
@print: cpx     #PU_BUF
        beq     :+
        lda     pu_buf,x
        jsr     OUTDO
        inx
        bra     @print
:
        ; The point and the digits after it.
        lda     pu_c
        beq     @ex
        lda     #'.'
        jsr     OUTDO
        ldx     pu_d
        beq     @ex
        ldy     pu_ni
:       jsr     pu_getdig
        jsr     OUTDO
        iny
        dex
        bne     :-
@ex:    lda     pu_flags        ; E+nn (a double's D+nn)
        lsr     a
        bcc     @tr
        lda     #'E'
.if DOUBLES
        bit     pu_dbl
        bpl     :+
        lda     #'D'
:
.endif
        jsr     OUTDO
        ldx     #'+'
        lda     pu_x
        bpl     :+
        ldx     #'-'
        eor     #$FF
        inc     a
:       pha
        txa
        jsr     OUTDO
        pla
        ldx     #'0'-1
        sec
:       inx
        sbc     #10
        bcs     :-
        adc     #'0'+10
        pha
        txa
        jsr     OUTDO
        pla
        jsr     OUTDO
@tr:    lda     pu_flags        ; a sign after
        and     #$04
        beq     :+
        lda     pu_sign
        jmp     OUTDO
:       rts

; pu_over — compare the length of pu_buf from X with pu_e: C=1 longer,
; Z=1 the same. X kept.
pu_over:
        stx     pu_k+1
        lda     #PU_BUF
        sec
        sbc     pu_k+1
        cmp     pu_e
        bne     :+
        clc
:       rts

; pu_getdig — A: digit Y of the number (from the first place before the
; point): pu_lz zeros, then pu_s's pu_l digits, then zeros. X, Y kept.
pu_getdig:
        tya
        sec
        sbc     pu_lz
        bcc     @z
        cmp     pu_l
        bcs     @z
        phx
        tax
        lda     pu_s,x
        plx
        rts
@z:     lda     #'0'
        rts

; pu_dig — pu_m as decimal characters in pu_s, without leading zeros
; (none for 0); pu_l of them. pu_m is less than 10^6.
pu_dig:
        ldx     #0
        ldy     #0
@pow:   lda     #'0'
        sta     pu_k
@sub:   sec
        lda     pu_m+2
        sbc     pu_pow+2,x
        pha
        lda     pu_m+1
        sbc     pu_pow+1,x
        pha
        lda     pu_m
        sbc     pu_pow,x
        bcc     @no
        sta     pu_m
        pla
        sta     pu_m+1
        pla
        sta     pu_m+2
        inc     pu_k
        bra     @sub
@no:    pla
        pla
        lda     pu_k
        cmp     #'0'
        bne     :+
        cpy     #0
        beq     @skip
:       sta     pu_s,y
        iny
@skip:  inx
        inx
        inx
        cpx     #PU_DIGITS*3
        bne     @pow
        sty     pu_l
        rts

pu_pow: .byte   $01,$86,$A0     ; 100000
        .byte   $00,$27,$10     ; 10000
        .byte   $00,$03,$E8     ; 1000
        .byte   $00,$00,$64     ; 100
        .byte   $00,$00,$0A     ; 10
        .byte   $00,$00,$01     ; 1

CON_1E16:
        .byte   $B6,$0E,$1B,$CA
.if DOUBLES
DCON_1E16:
        .byte   $B6,$0E,$1B,$C9,$BF,$04,$00,$00
.endif
