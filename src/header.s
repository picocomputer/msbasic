.import __IMAGE_START__

; The first two bytes of a dialect asset: where the loader puts the image.
.segment "IMGHDR"
        .word   __IMAGE_START__

.segment "HEADER"

; Below this, back to the start of the image, is start-up code that is
; not needed once BASIC runs: the pager's frames take its pages then
; (paging.s init_done). The frames run from FRAMES (ram.s) up to the
; last whole page below here; MEMTOP is the byte just below here.
MEMTOP  := * - 1

; ------------------------------------------------------------
; reset_reload — a reset of the 6502 comes here (COLD_START sets $FFFC
; to it first thing). The running dialect is loaded again, as NEW
; DIALECT of itself would: BASIC starts afresh, the banner printed and
; the program gone (owner decision: a reset reloads). The reset has
; closed every fd; the new start opens what it needs. When the loader
; can't load it (it returns only before it has changed anything), BASIC
; ends with the OS's error (fatal_os).
; ------------------------------------------------------------
reset_reload:
        ldx #STACK_TOP
        txs
        cld
        ldx #1                    ; RIA_ERRNO in cc65's numbers, for
        lda #RIA_ATTR_ERRNO_OPT   ; fatal_os's table
        jsr ria_attr_set
        lda #SYS_MODE_NEW
        pha
        pha                       ; (any fd)
        lda #<dialect_self
        ldx #>dialect_self
        jsr SYS_LOAD
        lda RIA_ERRNO             ; it could not be loaded: keep why,
        ldy RIA_ERRNO+1           ; open the console to say it
        phy
        pha
        jsr ria_init_io
        pla
        ply
        jmp fatal_errno

; ------------------------------------------------------------
; swap_open — open BASIC's working memory, SAVE:basic.tmp, as swap_fd:
; made when it is not there, exactly 64 KB, and hidden and system, so
; FILES and KILL pass it by (file.s FA_HIDSYS). A file of another length
; is emptied (O_TRUNC) and grown to 64 KB by a seek past its end, which
; fills it with zeros. Any failure ends BASIC (fatal_os). ria_init_io
; calls it: at start-up, and when a dialect switch fails (dialect_switch
; closes it before the loader is called). Then the page tables are set
; up for it (paging.s pg_init), and the fake end of program is put at
; the top of the 64 KB (text.s fake_put).
; A, X and Y changed.
; ------------------------------------------------------------
swap_open:
        lda #O_RDWR | O_CREAT
        jsr @open
        lda #1                    ; its length (cc65's SEEK_END)
        ldx #0                    ; from 0
        jsr @seek
        cmp #0                    ; 64 KB: $00010000
        bne @size
        cpx #0
        bne @size
        lda RIA_SREG
        dec a
        ora RIA_SREG+1
        beq @hide
@size:  lda swap_fd               ; another length: start again
        jsr ria_close
        bmi fatal_os
        lda #O_RDWR | O_CREAT | O_TRUNC
        jsr @open
        lda #2                    ; to 64 KB (cc65's SEEK_SET)
        ldx #1
        jsr @seek
@hide:  jsr @name
        lda #FA_HIDSYS
        sta RIA_XSTACK            ; the attributes to set,
        sta RIA_A                 ; and the ones to change
        lda #RIA_OP_CHMOD
        jsr o6_call
        bmi fatal_os              ; N: X's sign, -1 on failure
        jsr pg_init
        jmp fake_put              ; text.s: the fake end of program

; @open — open it, options A, as swap_fd.
@open:  pha
        jsr @name
        pla
        jsr ria_open              ; C=1: it failed
        bcs fatal_os
        sta swap_fd
        rts

; @seek — move swap_fd to X * 64 KB from A (cc65's whence); A, X and
; RIA_SREG = the new place. A failure is -1, the one negative place, so
; RIA_SREG+1's sign tells it: X's (RIA_SPIN's N) is set from 32 KB up.
@seek:  stz RIA_XSTACK            ; the offset, high byte first
        stx RIA_XSTACK
        stz RIA_XSTACK
        stz RIA_XSTACK
        sta RIA_XSTACK            ; whence
        lda swap_fd
        sta RIA_A
        lda #RIA_OP_LSEEK_CC65
        jsr o6_call
        bit RIA_SREG+1
        bmi fatal_os
        rts

; @name — push "SAVE:basic.tmp", its last character first.
@name:  ldx #swap_name_end - swap_name - 1
:       lda swap_name,x
        sta RIA_XSTACK
        dex
        bpl :-
        rts

swap_name:
        .byte "SAVE:basic.tmp"
swap_name_end:

; ------------------------------------------------------------
; fatal_os — the OS call that just failed ends BASIC; fatal_errno — the
; same for the errno in A (low) and Y (high). Used only where BASIC
; can't go on: no working memory (swap_open, or a read, write or seek
; of it that fails: paging.s) and a reset that can't load the dialect.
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
        phx
        jsr CRDONZ
.if DIALECT = 4
        jsr OUTQUES               ; "?", then err_words's words
.endif                            ; and " ERROR"
        plx
        jsr err_words
fatal_end:                        ; (paging.s pg_stuck too)
        jsr CRDO
        lda #1
        sta RIA_A
        lda #RIA_OP_EXIT
        sta RIA_OP
:       bra :-                    ; the RIA stops the 6502 here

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
