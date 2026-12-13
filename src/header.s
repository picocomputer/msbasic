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
        jsr ev_init               ; nor an event trap: the GOSUBs it would
                                  ; return to are gone (events.s), and
                                  ; NEWSTT's call is patched again
        stz auto_on               ; nor AUTO
        stz offer_len             ; nor an offer, MERGE or LOAD ,R
        stz lsav_merge
        stz lsav_keep
        stz lsav_chain            ; nor a CHAIN (ria_init_io has put
                                  ; strtop back)
        stz ln_hint+1             ; nor ln_find's hint (a reset mid-edit)
.if DIALECT = 5
        stz ovf_mode
        stz FNSTK                 ; nor an FN call's parameters (a reset
        stz fn_cur                ; inside one left them for PTRGET and
                                  ; GARBAG to read off a dead stack)
.endif
        lda var_busy              ; a reset while the variable table's
        beq :+                    ; shape was changing: the variables go
        jsr var_clear             ; (var.s); else they stay, as ever
:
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

; ------------------------------------------------------------
; prog_flush — decision 51: when a program ends, the keys typed while
;   it ran are dropped before the editor reads its next line, in both
;   dialects. The callers are the ends: L2701 (flow1.s: END, STOP,
;   running off the end, and every Break: Ctrl-C, INPUT's Ctrl-C, the
;   LIST pager's Q), an error (ERRFATAL), and the statements that end a
;   program and go back to the editor (prog_stop: LIST, RENUM, SAVE ,A,
;   AUTO, MERGE; DELETE; LOAD without ,R). Each flushes before anything
;   is printed, so a prompt is never shown with old keys still queued
;   behind it. A Ctrl-C is one more way back: its own $03, queued in
;   tty: with the keys, goes with them. A typed line (CURLIN 65535)
;   drops nothing, so a program pasted in, line by line, goes in as
;   before.
;   It lives here, below the interpreter, because the image is placed by
;   its top: code added low moves none of the busy code above it.
; tty_flush — the same with no check: the caller knows a program line
;   ran. Reads tty: until a read finds nothing.
;   Both: A, X, Y changed; C changed too (L2701 keeps it round the
;   call). Flags: the loop reads o6_readx's CMP #1.
; ------------------------------------------------------------
prog_flush:
        lda CURLIN
        and CURLIN+1
        inc a
        beq flush_rts             ; a typed line
tty_flush:
        ldx #$7F                  ; up to 127 bytes a read
        lda tty_fd
        jsr o6_readx              ; flags: CMP #1 of the count
        stz RIA_OP                ; drop them: ria_zxstack (extra.s,
                                  ; not yet defined here); STZ keeps
                                  ; the flags
        bcc flush_rts             ; C=0: nothing read, done
        bpl tty_flush             ; N=0: 1-127 read; N=1 is -1 ($FF),
flush_rts:                        ; a failed read: stop, never hang
        rts
