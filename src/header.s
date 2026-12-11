.import __IMAGE_START__

; The first two bytes of a dialect asset: where the loader puts the image.
.segment "IMGHDR"
        .word   __IMAGE_START__

.segment "HEADER"

; Program memory ends here. Everything below, back to the start of the
; image, is start-up code that string space may overwrite once BASIC runs.
MEMTOP:

WARM_START:
        ldx #STACK_TOP
        txs
        cld
        jsr ria_init_io
        stz input_fin_sp          ; a reset mid-FIN must not leave INPUT armed
        stz ONEFLG                ; nor a handler running
.if DIALECT = 5
        stz ovf_mode
.endif
        jmp RESTART
