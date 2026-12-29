; A picture, and two levels that are loaded when they are needed.

.include "rp6502.inc"

.region zeropage, at=$00, max=$0100
.region picture, at=$1000, space=xram

.window level, at=$4000, max=$6000      ; the levels take turns here
.region castle, in=level
.region cave, in=level

.asset "castle", castle
.asset "cave", cave

.vector irq=ignore

.segment picture
        .byte file("picture.bin")

.segment zeropage
target: .res 2
fd:     .res 1

.segment CODE
.macro enter name               ; loads a level and calls it
        ldx #size(text, text_end) - 1
@push:  lda text,x              ; the end of the name goes first
        sta RIA_XSTACK
        dex
        bpl @push
        jsr load
        jsr level.start
        bra done
text:   .byte "ROM:", name
text_end:
done:
.end

start:  enter "castle"
        enter "cave"
        stz RIA_A
        stz RIA_X
        lda #RIA_OP_EXIT
        sta RIA_OP
ignore: rti

load:   lda #1                  ; only to read; the name is on XSTACK
        sta RIA_A
        lda #RIA_OP_OPEN
        sta RIA_OP
        jsr RIA_SPIN
        sta fd
        lda #<level.start
        sta target
        lda #>level.start
        sta target+1
@more:  lda #128                ; bytes to read at a time
        sta RIA_XSTACK
        lda fd
        sta RIA_A
        lda #RIA_OP_READ_XSTACK
        sta RIA_OP
        jsr RIA_SPIN
        tax                     ; how many came
        beq @close
        ldy #0
@copy:  lda RIA_XSTACK
        sta (target),y
        iny
        dex
        bne @copy
        tya
        clc
        adc target
        sta target
        bcc @more
        inc target+1
        bra @more
@close: lda fd
        sta RIA_A
        lda #RIA_OP_CLOSE
        sta RIA_OP
        jmp RIA_SPIN

print:  ldy #0                  ; prints the text at target
@loop:  lda (target),y
        beq @done
:       bit RIA_READY
        bpl :-
        sta RIA_TX
        iny
        bne @loop
@done:  rts

.macro say text
        lda #<string
        sta target
        lda #>string
        sta target+1
        jmp print
string: .byte text, 0
.end

.segment castle
        say "A castle.\n"
        .res 300                ; more than one read

.segment cave
        nop
        say "A cave.\n"
