; Calls a routine of BASIC's maths for each record of the asset cases, and
; writes what came back to the file out. tests/float.py makes the ROM, with
; the dialect in it, and the macro CALL.

.include "rp6asm.inc"
.include "fcntl.inc"

        .org $0900
case:                           ; a record as it is read
number: .byte [0] * 10          ; for FAC: the sign, the exponent, the mantissa
second: .byte [0] * 10          ; for ARG
reg_a:  uint8  0
reg_x:  uint8  0
reg_y:  uint8  0
case_end:
        .byte 0

result:                         ; a record as it is written
r_fac:  .byte [0] * 10
r_a:    uint8  0
r_c:    uint8  0                 ; the carry
r_err:  uint8  0                 ; the error, 0 for none
r_s:    uint8  0                 ; the stack pointer, $FF when all is well
r_shown: .byte [0] * 32          ; what is at SHOWN
result_end:

cases:  uint8  0                 ; the open files
out:    uint8  0
seed:   uint8  0
noise:  .byte bytes(NOISE)      ; 256 bytes of junk
buf:    .byte [0] * 16

.macro open_fd name, flags
        .for c in reversed(name)
        lda #ord(c)
        sta RIA_XSTACK
        .end
        lda #flags
        sta RIA_A
        stz RIA_X
        lda #open_file.op
        sta RIA_OP
        jsr RIA_SPIN
.end

reset:  ldx #$FF
        txs
        cld
        stz crunch_sp           ; as when BASIC runs a program
        stz input_fin_sp
        open_fd "ROM:cases", O_RDONLY
        sta cases
        open_fd "out", O_WRONLY | O_CREAT | O_TRUNC
        sta out

more:   lda #case_end - case
        sta RIA_XSTACK
        lda cases
        sta RIA_A
        lda #read_xstack.op
        sta RIA_OP
        jsr RIA_SPIN
        tax
        jeq done
        ldx #0
@read:  lda RIA_XSTACK
        sta case,x
        inx
        cpx #case_end - case
        bne @read

        ldx seed                ; junk in all that the maths may change
        .for place, count in JUNK
        ldy #count - 1
:       lda noise,x
        sta place,y
        inx
        dey
        bpl :-
        .end
        inx
        stx seed

        .if DOUBLE
        jsr fp_dbl
        lda #$40
        .else
        jsr fp_sng
        lda #0
        .end
        sta VALTYP
        ldx #9
@put:   lda number,x
        sta FAC-1,x
        lda second,x
        sta ARG-1,x
        dex
        bpl @put
        stz r_err
        lda reg_a
        ldx reg_x
        ldy reg_y
        CALL
back:   sta r_a
        lda #0
        rol
        sta r_c
        tsx
        stx r_s
        ldx #$FF
        txs
        ldx #9
@get:   lda FAC-1,x
        sta r_fac,x
        dex
        bpl @get
        ldx #31
@peek:  lda SHOWN,x
        sta r_shown,x
        dex
        bpl @peek

        ldx #result_end - result - 1
@write: lda result,x
        sta RIA_XSTACK
        dex
        bpl @write
        lda out
        sta RIA_A
        lda #write_xstack.op
        sta RIA_OP
        jsr RIA_SPIN
        jmp more

done:   stz RIA_A
        stz RIA_X
        lda #ria_exit.op
        sta RIA_OP

wrong:  stx r_err               ; BASIC's ERROR jumps here
        ldx #$FF
        txs
        jmp back
