; Waits for the A key

.include "rp6502.inc"

KEYBOARD = $1000                ; where the RIA keeps the keys, in XRAM
KEY_A    = $04

        * = $0200

start:  xreg 0, 0, 0, KEYBOARD
        ldx #0
@loop:  lda message,x
        beq @done
@wait:  bit RIA_READY
        bpl @wait
        sta RIA_TX
        inx
        bne @loop

@done:  lda #<(KEYBOARD + KEY_A // 8)
        sta RIA_ADDR0
        lda #>(KEYBOARD + KEY_A // 8)
        sta RIA_ADDR0+1
        stz RIA_STEP0
@key:   lda RIA_RW0
        and #1 << KEY_A % 8     ; a bit for each key
        beq @key

        stz RIA_A
        stz RIA_X
        lda #RIA_OP_EXIT
        sta RIA_OP

message:
        .byte "Press A", $0D, $0A, 0
