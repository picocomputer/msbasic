.segment "CODE"

; ----------------------------------------------------------------------------
; PEEK, POKE and WAIT reach the memory DEF SEG selects (misc2.s): the
; 6502's (def_seg 0), where the RIA's registers are, or XRAM (bit 7), any
; byte of its 64 KB, through the RIA's portal 0 (ADDR0 and RW0: no OS
; call). Its address is set again for each byte, so STEP0 and what a
; program left in ADDR0 do not matter; a program's own use of portal 0
; finds ADDR0 moved.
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
        jsr     seg_rd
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
; seg_wr — X, the byte, to LINNUM in DEF SEG's memory (POKE). Y kept.
seg_wr:
        bit     def_seg
        bmi     @xram
        txa
        sta     (LINNUM)
        rts
@xram:  jsr     xram_at
        stx     RIA_RW0
        rts

; seg_rd — A = the byte at LINNUM in DEF SEG's memory (PEEK, WAIT).
; X and Y kept.
seg_rd:
        bit     def_seg
        bmi     @xram
        lda     (LINNUM)
        rts
@xram:  jsr     xram_at
        lda     RIA_RW0
        rts

; xram_at — portal 0 at LINNUM in XRAM. X and Y kept.
xram_at:
        lda     LINNUM
        sta     RIA_ADDR0
        lda     LINNUM+1
        sta     RIA_ADDR0+1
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
        jsr     tm_tick         ; ON TIMER keeps counting (events.s)
        jsr     ISCNTC          ; Ctrl-C breaks (GW-BASIC's POLKEY)
        jsr     seg_rd          ; each time round, as PEEK reads it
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
; counts back from 65536, as GW-BASIC's FRQINT (GWMAIN.ASM): 32768 to
; 65535.x less 65536, then FRCINT, which keeps each dialect's rule for a
; fraction (dialect 4 floors, dialect 5 rounds); Overflow outside -32768
; to 65535 (batch M: Overflow in both dialects). An integer (VT_INT) is
; its 16 bits. WAIT's, PEEK's and POKE's address, HEX$'s and OCT$'s
; number, DEF SEG's. FRMADR evaluates the number first (FRMNUM: never
; VT_INT): TAB/SPC, CHAIN's line.
; ----------------------------------------------------------------------------
FRMADR:
        jsr     FRMNUM
GETADR:
        lda     VALTYP
        cmp     #VT_INT
        beq     @done           ; an integer: its 16 bits
        lda     FACSIGN
        bmi     @int
        lda     FAC
        cmp     #$90
        bne     @int            ; under 32768, or too big for FRCINT
        lda     #<NEG65536
        ldy     #>NEG65536
        jsr     LOAD_ARG_FROM_YA
        stz     ARG+5           ; (a double's, for one)
        stz     ARG+6
        stz     ARG+7
        stz     ARG+8
        jsr     fp_val
        jsr     FADDT
@int:   jsr     FRCINT
@done:  lda     FAC_LAST-1
        ldy     FAC_LAST
        sty     LINNUM
        sta     LINNUM+1
RTS3:                           ; float.s's FADD2 branches here
        rts

NEG65536:
        .byte   $91,$80,$00,$00
