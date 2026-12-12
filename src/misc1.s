.segment "CODE"

; ----------------------------------------------------------------------------
; CONVERT LINE NUMBER
; ----------------------------------------------------------------------------
; LINGET — a line number in a statement (crunched text), entered as after
; CHRGET: LINCON's number (the cruncher's), then A and the flags from
; CHRGET after it. Digits there are a number the cruncher could not take
; as a line number (past 65529, or 10.5), kept as typed: Syntax error
; (decision "Numbers in program lines"). Anything else is no number:
; LINNUM = 0, A kept, C=1. X and Y are changed.
LINGET:
        jcc     SYNERR          ; typed digits
        cmp     #LINCON
        beq     :+
        stz     LINNUM          ; no number
        stz     LINNUM+1
        sec
        rts
:       ldy     #1
        lda     (TXTPTR),y
        sta     LINNUM
        iny
        lda     (TXTPTR),y
        sta     LINNUM+1
        jsr     ADDON           ; at the number's last byte
        jmp     CHRGET

; linget_digits — the typed digits of a line's own number, at TXTPTR in
; INBUF (A and C from CHRGET; C=1, no digit, is 0). A space ends the
; number, as it ends every number (decision "Spaces end names and
; numbers"). Past 65529: Syntax error (Altair 4.0 manual; GW-BASIC's
; LINGET). Returns LINNUM, TXTPTR at the byte after the digits, and A and
; the flags from NUMGOT there. X and Y are changed.
linget_digits:
        ldx     #$00
        stx     LINNUM
        stx     LINNUM+1
L28BE:
        bcs     L28B7
        sbc     #$2F
        sta     CHARAC
        lda     LINNUM+1        ; line numbers are 0 to 65529 (Altair
        sta     INDEX           ; 4.0 manual; GW-BASIC's LINGET): no
        cmp     #>6553          ; more digits after 6553
        bcc     :+
        jne     SYNERR
        lda     LINNUM
        cmp     #<6553
        jcs     SYNERR
:       lda     LINNUM
        asl     a
        rol     INDEX
        asl     a
        rol     INDEX
        adc     LINNUM
        sta     LINNUM
        lda     INDEX
        adc     LINNUM+1
        sta     LINNUM+1
        asl     LINNUM
        rol     LINNUM+1
        lda     LINNUM
        adc     CHARAC
        sta     LINNUM
        bcc     L28EC
        inc     LINNUM+1
L28EC:
        jsr     NUMGET
        jmp     L28BE

; ----------------------------------------------------------------------------
; "LET" STATEMENT
;
; LET <VAR> = <EXP>
; <VAR> = <EXP>
; ----------------------------------------------------------------------------
LET:
        jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
LET_EQ:                         ; FOR: the variable found already
        lda     #TOKEN_EQUAL
        jsr     SYNCHR
        lda     VALTYP+1
        pha
        lda     VALTYP
        pha
        jsr     FRMTYP
        pla
        rol     a
        jsr     CHKVAL
        bne     LETSTRING
        pla
; LET2 — FAC to the variable at FORPNT, of type A (VALTYP+1): an
; integer by FRCINT (an integer, VT_INT, as it is), a single the nearest,
; a double (the D builds) made one.
LET2:
        bpl     L2923
        ldx     VALTYP
        cpx     #VT_INT
        beq     LETINT
        jsr     ROUND_FAC
        jsr     FRCINT          ; out of range: Overflow
; LETINT — the integer in FAC_LAST-1, FAC_LAST to the variable at FORPNT.
LETINT:
        ldy     #$00
        lda     FAC_LAST-1
        sta     (FORPNT),y
        iny
        lda     FAC_LAST
        sta     (FORPNT),y
        rts
L2923:

; ----------------------------------------------------------------------------
; REAL VARIABLE = EXPRESSION
; ----------------------------------------------------------------------------
.if DOUBLES
        pha
        jsr     FRCFLT          ; an integer: a single first
        pla
        cmp     #VN_DBL
        beq     @dbl
        jsr     FRCSNG
.else
        jsr     FRCFLT          ; an integer: a single first
.endif
        jmp     SETFOR
.if DOUBLES
@dbl:   jsr     CDBLF
        ldx     FORPNT
        ldy     FORPNT+1
        jmp     dstore
.endif
LETSTRING:
        pla

; ----------------------------------------------------------------------------
; INSTALL STRING, DESCRIPTOR ADDRESS IS AT FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
PUTSTR:
        ldy     #$02
        lda     (FAC_LAST-1),y
        cmp     FRETOP+1
        bcc     L2946
        bne     L2938
        dey
        lda     (FAC_LAST-1),y
        cmp     FRETOP
        bcc     L2946
L2938:
        ldy     FAC_LAST
        cpy     VARTAB+1
        bcc     L2946
        bne     L294D
        lda     FAC_LAST-1
        cmp     VARTAB
        bcs     L294D
L2946:
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jmp     L2963
L294D:
        lda     (FAC_LAST-1)        ; 65C02 zp-indirect
        jsr     STRINI
        lda     DSCPTR
        ldy     DSCPTR+1
        sta     STRNG1
        sty     STRNG1+1
        jsr     MOVINS
        lda     #FAC
        ldy     #$00
L2963:
        sta     DSCPTR
        sty     DSCPTR+1
        jsr     FRETMS
        ldy     #$00
        lda     (DSCPTR),y
        sta     (FORPNT),y
        iny
        lda     (DSCPTR),y
        sta     (FORPNT),y
        iny
        lda     (DSCPTR),y
        sta     (FORPNT),y
        rts
