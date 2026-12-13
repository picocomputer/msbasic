.segment "CODE"

; ----------------------------------------------------------------------------
; PEEK, POKE and WAIT reach the 6502's memory only, in every build: DEF
; SEG selects nothing else (misc2.s; decisions 239, 240). The RIA's
; registers are in that memory.
; ----------------------------------------------------------------------------
; "PEEK" FUNCTION. LINNUM is kept: POKE and WAIT hold their address
; there while their next number is worked out (POKE A,PEEK(B)).
; ----------------------------------------------------------------------------
PEEK:
        lda     LINNUM+1
        pha
        lda     LINNUM
        pha
        jsr     GETADR
        lda     (LINNUM)
        tay
        pla
        sta     LINNUM
        pla
        sta     LINNUM+1
        jmp     SNGFLT          ; Y: the byte

; ----------------------------------------------------------------------------
; "POKE" STATEMENT
; ----------------------------------------------------------------------------
POKE:
        jsr     GTNUM
        txa
        sta     (LINNUM)
        rts

; ----------------------------------------------------------------------------
; "WAIT" STATEMENT: WAIT I,J[,K] reads the byte at I (as PEEK does),
; until (byte XOR K) AND J is not 0. Ctrl-C breaks the wait, as
; GW-BASIC's FNWAIT (GWEVAL.ASM 1570-1595) polls the keyboard.
; ----------------------------------------------------------------------------
WAIT:
        jsr     GTNUM
        stx     FORPNT
        ldx     #$00
        jsr     CHRGOT
        beq     L3628
        jsr     COMBYTE
L3628:
        stx     FORPNT+1
L362C:
        jsr     ISCNTC          ; Ctrl-C breaks (GW-BASIC's POLKEY)
        lda     (LINNUM)        ; each time round, as PEEK reads it
        eor     FORPNT+1
        and     FORPNT
        beq     L362C
        rts

; ----------------------------------------------------------------------------
; EVALUATE "EXP1,EXP2" (POKE and WAIT)
;
; CONVERT EXP1 TO 16-BIT NUMBER IN LINNUM
; CONVERT EXP2 TO 8-BIT NUMBER IN X-REG
; ----------------------------------------------------------------------------
GTNUM:
        jsr     FRMNUMT
        jsr     GETADR

; ----------------------------------------------------------------------------
; EVALUATE ",EXPRESSION"
; CONVERT EXPRESSION TO SINGLE BYTE IN X-REG
; ----------------------------------------------------------------------------
COMBYTE:
        jsr     CHKCOM
        jmp     GETBYT

; ----------------------------------------------------------------------------
; CONVERT (FAC) TO A 16-BIT VALUE IN LINNUM: an address. A negative one
; counts back from 65536.
; Dialect 4, as the Altair BASIC 4.0 manual has POKE ("-32768<I<65536.
; If I is negative, address is 65536+I"): floored; FC outside that.
; Dialect 5, as GW-BASIC's FRQINT (GWMAIN.ASM): 32768 to 65535.x less
; 65536, then FRCINT: rounded; Overflow outside -32768 to 65535.
; An integer (VT_INT) is its 16 bits (dialect 4: -32768 itself FC).
; WAIT's, PEEK's and POKE's address. FRMADR evaluates the
; number first (FRMNUM: never VT_INT): TAB/SPC, CLEAR's sizes, DEF SEG.
; ----------------------------------------------------------------------------
FRMADR:
        jsr     FRMNUM
GETADR:
        lda     VALTYP
        cmp     #VT_INT
.if DIALECT = 4
        beq     @chk            ; an integer: its 16 bits; -32768 FC
.else
        beq     @done           ; an integer: its 16 bits
.endif
.if DOUBLES
        jsr     FRCSNGI         ; a double: as its single rounded to odd
.endif
.if DIALECT = 4
        lda     FACSIGN
        bpl     @pos
        jsr     AYINT           ; floored; FC below -32768
@chk:   lda     FAC_LAST-1
        cmp     #$80
        bne     @done
        lda     FAC_LAST
        beq     @to_iqerr       ; -32768 itself
        bra     @done
@pos:   lda     FAC
        cmp     #$91
        bcc     @past_iqerr
@to_iqerr: jmp     IQERR
@past_iqerr:
        jsr     QINT
.else
        lda     FACSIGN
        bmi     @int
        lda     FAC
        cmp     #$90
        bne     @int            ; under 32768, or too big for FRCINT
        lda     #<NEG65536
        ldy     #>NEG65536
        jsr     FADD
@int:   jsr     FRCINT
.endif
@done:  lda     FAC_LAST-1
        ldy     FAC_LAST
        sty     LINNUM
        sta     LINNUM+1
RTS3:                           ; float.s's FADD2 branches here
        rts

.if DIALECT = 5
NEG65536:
        .byte   $91,$80,$00,$00
.endif
