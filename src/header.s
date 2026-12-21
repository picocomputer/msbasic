.import __IMAGE_START__

; The first two bytes of a dialect asset: where the loader puts the image.
.segment "IMGHDR"
        .word   __IMAGE_START__

.segment "HEADER"

; Below this, back to the start of the image, is start-up code that is
; not needed once BASIC runs: the pager's frames take its pages then
; (init.s init_done). The frames run from FRAMES (ram.s) up to the
; last whole page below here; MEMTOP is the byte just below here.
MEMTOP  := * - 1
; Every frame is below $80, so FR2PG's top half is free: LOWBSS (ram.s).
.assert MEMTOP < $8000, lderror, "a frame at $80 or above: FR2PG's top half is LOWBSS (ram.s)"

; ------------------------------------------------------------
; fatal_os — the OS call that just failed ends BASIC; fatal_errno — the
; same for the errno in A (low) and Y (high). Used only where BASIC
; can't go on: no working memory (opening it at start-up, init.s, or a
; read, write or seek of it that fails: paging.s).
; The error is printed as an error is, its words from the one errno
; table (file.s errno_num), straight from the code, then
; BASIC exits to the OS with exit code 1 (RIA_OP_EXIT), which does not
; return.
; ------------------------------------------------------------
fatal_os:
        lda RIA_ERRNO
        ldy RIA_ERRNO+1
fatal_errno:
        jsr errno_num             ; X = the error
        jsr chrout_reset          ; (program.s) a line was being listed
        jsr err_line              ; (A only)
fatal_end:                        ; (paging.s pg_stuck too)
        jsr CRDO
reset_exit:                       ; a reset comes here (init.s): with no
                                  ; SAVE: after it, BASIC can't go on
        stz RIA_X                 ; (X is the code's high byte)
        lda #1
        ldx #RIA_OP_EXIT
        jmp o6_callx              ; the RIA stops the 6502 in its spin

; ------------------------------------------------------------
; prog_flush — when a program ends, the keys typed while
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
        jsr ev_typed              ; (events.s)
        beq flush_rts             ; a typed line
tty_flush:
        stz ink_esc               ; an ESC INKEY$ kept goes too
tty_fl1:
        ldx #$7F                  ; up to 127 bytes a read
        lda tty_fd
        jsr o6_readx              ; flags: CMP #1 of the count
        stz RIA_OP                ; drop them: ria_zxstack (extra.s,
                                  ; not yet defined here); STZ keeps
                                  ; the flags
        bcc flush_rts             ; C=0: nothing read, done
        bpl tty_fl1               ; N=0: 1-127 read; N=1 is -1 ($FF),
flush_rts:                        ; a failed read: stop, never hang
        rts
; ink_esc — $1B: the next INKEY$ starts with ESC, the second of an
; ESC ESC its last read (INKEY_FN, console.s); else 0
ink_esc:
        .byte 0
