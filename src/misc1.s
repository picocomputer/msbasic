.segment "CODE"

; ----------------------------------------------------------------------------
; CONVERT LINE NUMBER
; ----------------------------------------------------------------------------
; Entered as after CHRGET. Takes the digits of a line number, or a
; LINCON's binary number (the cruncher's), and returns A and the flags
; from CHRGET after it. X and Y are changed.
LINGET:
        bcs     linget_nd
LINGET0:
        ldx     #$00              ; sets Z=1 in addition to zeroing
        stx     LINNUM            ; LINNUM/LINNUM+1; the Z=1 is
        stx     LINNUM+1          ; load-bearing — see program.s:497
                                  ; `bne L2520` after the second
                                  ; LINGET in the LIST n1-n2 path,
                                  ; which trips on syntax-error inputs
                                  ; like "LIST 10-X" if Z isn't forced
                                  ; here.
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
        jsr     CHRGET
        jmp     L28BE
linget_nd:
        cmp     #LINCON
        beq     :+
        sec                     ; not a number: LINNUM = 0, Z=1, C=1
        bra     LINGET0
:       ldy     #1
        lda     (TXTPTR),y
        sta     LINNUM
        iny
        lda     (TXTPTR),y
        sta     LINNUM+1
        jsr     ADDON           ; at the number's last byte
        jmp     CHRGET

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
        lda     #TOKEN_EQUAL
        jsr     SYNCHR
        lda     VALTYP+1
        pha
        lda     VALTYP
        pha
        jsr     FRMEVL
        pla
        rol     a
        jsr     CHKVAL
        bne     LETSTRING
        pla
LET2:
        bpl     L2923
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
        jmp     SETFOR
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
