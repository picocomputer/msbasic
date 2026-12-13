.import __IMAGE_START__

; The first two bytes of a dialect asset: where the loader puts the image.
.segment "IMGHDR"
        .word   __IMAGE_START__

.segment "HEADER"

; Below this, back to the start of the image, is start-up code that is
; not needed once BASIC runs. Its top 257 bytes become KBUF: a typed line
; without a number, crunched, as it runs, with the ":" where its first
; statement starts before it (program.s). They take no room in the file.
; (When the start-up code is shorter, KBUF reaches down into what would
; have been program memory.) Program memory ends at MEMTOP, below KBUF;
; string space may overwrite the rest of the start-up code.
KBUF    := * - 256
MEMTOP  := KBUF - 1

WARM_START:
        ldx #STACK_TOP
        txs
        stx SAVSTK                ; an error goes back to this stack
        cld
        jsr ria_init_io
        stz input_fin_sp          ; a reset mid-FIN must not leave INPUT armed
        stz crunch_sp             ; nor the cruncher's
        stz pw_sp                 ; nor a power
.if DOUBLES
        stz o1_cur                ; a reset mid-o1_len: patch again
.endif
        stz ONEFLG                ; nor a handler running
.if EXTRAS
        stz auto_on               ; nor AUTO
.endif
        stz offer_len             ; nor an offer, MERGE or LOAD ,R
        stz lsav_merge
        stz lsav_keep
        stz ln_hint+1             ; nor ln_find's hint (a reset mid-edit)
.if DIALECT = 5
        stz ovf_mode
        stz FNSTK                 ; nor an FN call's parameters (a reset
        stz fn_cur                ; inside one left them for PTRGET and
                                  ; GARBAG to read off a dead stack)
        lda var_busy              ; a reset while the variable table's
        beq :+                    ; shape was changing: the variables go
        jsr var_clear             ; (var.s); else they stay, as ever
:
.endif
        ; The OS starts its run clocks again when the 6502 is reset
        ; (clk_run, a RUN driver hook), so TIMER(x)'s bases go back to
        ; 0 as at a cold start: TIMER(x) counts from the 6502's start
        ; until the next RUN, never (small - old base). X is not read
        ; after this (RESTART sets what it uses).
        ldx #15
@timer: stz timer_base,x
        dex
        bpl @timer
        jmp RESTART
