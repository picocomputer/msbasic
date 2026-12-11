.segment "CODE"

; ----------------------------------------------------------------------------
; "FRE" FUNCTION: the bytes free, 0 to 65535, as GW-BASIC's FRE
; (BISTRS.ASM): a string argument collects the garbage first, a number
; does not.
; ----------------------------------------------------------------------------
FRE:
        lda     VALTYP
        beq     L3188
        jsr     FREFAC
        jsr     GARBAG
L3188:
        sec
        lda     FRETOP
        sbc     STREND
        tay
        lda     FRETOP+1
        sbc     STREND+1
        ldx     #$00            ; float it unsigned
        stx     VALTYP
        sta     FAC+1
        sty     FAC+2
        ldx     #$90
        sec
        jmp     FLOAT2

; ----------------------------------------------------------------------------
; FLOAT THE SIGNED INTEGER IN A,Y
; ----------------------------------------------------------------------------
GIVAYF:
        ldx     #$00
        stx     VALTYP
        sta     FAC+1
        sty     FAC+2
        ldx     #$90
        jmp     FLOAT1
; POS(x): the column, from 0 in dialect 4 (Altair BASIC 4.x: "Leftmost
; position =0"), from 1 in dialect 5 (GW-BASIC, GIOSCN.ASM: CSRX, and 1
; when the cursor waits past the last column).
POS:
        ldy     POSX
.if DIALECT = 5
        iny
        cpy     tty_width
        bcc     SNGFLT
        beq     SNGFLT
        ldy     #1
.endif

; ----------------------------------------------------------------------------
; FLOAT (Y) INTO FAC, GIVING VALUE 0-255
; ----------------------------------------------------------------------------
SNGFLT:
        lda     #$00
        beq     GIVAYF

; ----------------------------------------------------------------------------
; CHECK FOR DIRECT OR RUNNING MODE
; GIVING ERROR IF DIRECT MODE
; ----------------------------------------------------------------------------
ERRDIR:
        ldx     CURLIN+1
        inx
        bne     RTS9
        ldx     #ERR_ILLDIR
        .byte   $2C ; BIT past 2 bytes
LD288:
        ldx     #ERR_UNDEFFN
L31AF:
        jmp     ERROR
DEF:
        jsr     FNC
        jsr     ERRDIR
        jsr     CHKOPN
        lda     #$80
        sta     SUBFLG
        jsr     PTRGET
        jsr     CHKNUM
        jsr     CHKCLS
        lda     #TOKEN_EQUAL
        jsr     SYNCHR
        lda     VARPNT+1
        pha
        lda     VARPNT
        pha
        lda     TXTPTR+1
        pha
        lda     TXTPTR
        pha
        jsr     DATA
        jmp     L3250
FNC:
        lda     #TOKEN_FN
        jsr     SYNCHR
        ora     #$80
        sta     SUBFLG
        jsr     PTRGET3
        sta     FNCNAM
        sty     FNCNAM+1
        jmp     CHKNUM
L31F3:
        jsr     FNC
        lda     FNCNAM+1
        pha
        lda     FNCNAM
        pha
        jsr     PARCHK
        jsr     CHKNUM
        pla
        sta     FNCNAM
        pla
        sta     FNCNAM+1
        ldy     #$02
        lda     (FNCNAM),y
        sta     VARPNT
        tax
        iny
        lda     (FNCNAM),y
        beq     LD288
        sta     VARPNT+1
L3219:
        lda     (VARPNT),y
        pha
        dey
        bpl     L3219
        ldy     VARPNT+1
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     TXTPTR+1
        pha
        lda     TXTPTR
        pha
        lda     (FNCNAM),y
        sta     TXTPTR
        iny
        lda     (FNCNAM),y
        sta     TXTPTR+1
        lda     VARPNT+1
        pha
        lda     VARPNT
        pha
        lda     FNSTK           ; link the frame, so that an error can
        pha                     ; put the parameter back (see ERROR)
        tsx
        stx     FNSTK
        jsr     FRMNUM
        jsr     CHRGOT          ; junk after the body: the frame is still
        beq     L324A           ; linked, so ERROR puts the parameter back
        jmp     SYNERR
L324A:
        pla
        sta     FNSTK
        pla
        sta     FNCNAM
        pla
        sta     FNCNAM+1
        pla
        sta     TXTPTR
        pla
        sta     TXTPTR+1
L3250:
        ldy     #$00
        pla
        sta     (FNCNAM),y
        pla
        iny
        sta     (FNCNAM),y
        pla
        iny
        sta     (FNCNAM),y
        pla
        iny
        sta     (FNCNAM),y
        rts
