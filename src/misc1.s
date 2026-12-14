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
        bcc     :++             ; typed digits
        cmp     #LINCON
        beq     :+
        stz     LINNUM          ; no number
        stz     LINNUM+1
        sec
        rts
:       ldy     #1              ; its 2 bytes, the next page's when
        jsr     txt_pk          ; they cross (text.s)
        sta     LINNUM
        iny
        jsr     txt_pk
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
        stz     LINNUM
        stz     LINNUM+1
L28BE:
        bcs     L28B7           ; C from CHRGET, then NUMGET: no digit
        sbc     #$2F            ; C=0 here: A - "0"
        ldx     #LINNUM         ; line numbers are 0 to 65529 (Altair
        jsr     o4_x10          ; 4.0 manual; GW-BASIC's LINGET): no
        bcc     :++
:
hop_SYNERR2:
        jmp     SYNERR          ; more digits after 6553
:
        jsr     NUMGET
        bra     L28BE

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
        jsr     CHKEQ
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
; (Left unrolled: a loop saves 1 byte and costs every integer LET about
; 8 cycles.)
LETINT:
        lda     FAC_LAST-1
        sta     (FORPNT)
        ldy     #$01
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
        bra     L2963
; o4_x10 — the word in zero page at X (0,X and 1,X) times 10, plus the
; digit A (0 to 9), with C=0; but C=1 and the word left as it was when it
; is 6553 or more (one digit more would pass 65529, the last line
; number). Y kept. The line number readers share it (linget_digits, the
; cruncher's line numbers, tab completion).
o4_x10:
        pha
        lda     0,x
        cmp     #<6553
        lda     1,x
        sbc     #>6553
        bcs     @big
        lda     1,x             ; word * 4: A low, 1,X high
        pha
        lda     0,x
        asl     a
        rol     1,x
        asl     a
        rol     1,x
        clc                     ; + the word: * 5
        adc     0,x
        sta     0,x
        pla
        adc     1,x
        sta     1,x
        asl     0,x             ; * 10 (below 65530: C=0 after)
        rol     1,x
        pla                     ; + the digit
        adc     0,x
        sta     0,x
        bcc     @rts
        inc     1,x
        clc
@rts:   rts
@big:   pla
        rts

L294D:
        lda     (FAC_LAST-1)        ; 65C02 zp-indirect
        jsr     o3_strcpy           ; string.s: STRINI, then MOVINS
        lda     #FAC
        ldy     #$00
L2963:
        sta     DSCPTR
        sty     DSCPTR+1
        jsr     FRETMS
        ldy     #$02                    ; the descriptor's 3 bytes (A, Y
:       lda     (DSCPTR),y              ; and the flags changed: every
        sta     (FORPNT),y              ; caller goes on to CHRGOT, pulls,
        dey                             ; or the next statement)
        bpl     :-
        rts
