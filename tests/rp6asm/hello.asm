; Hello world for the Picocomputer 6502

RIA_READY = $FFE0
RIA_TX    = $FFE1
RIA_OP    = $FFEF
RIA_A     = $FFF4
RIA_X     = $FFF6

        * = $0200

start:  ldx #0
loop:   lda message,x
        beq done
wait:   bit RIA_READY       ; bit 7 set: ready to send
        bpl wait
        sta RIA_TX
        inx
        bne loop
done:   stz RIA_A           ; exit code 0
        stz RIA_X
        lda #$FF            ; exit
        sta RIA_OP

message:
        .byte "Hello, world!", $0D, $0A, 0
