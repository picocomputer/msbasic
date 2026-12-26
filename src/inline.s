.segment "CODE"

; ------------------------------------------------------------
; INLIN — the next line into INBUF, ended by a 0: typed, or, while LOAD,
; MERGE or CHAIN reads its file (lsav_mode), the file's. in_at is its
; place in INBUF, which is also the low byte of the TXTPTR before it.
; A = 0, or 3 for Ctrl-C while it was typed (an empty line).
;
; Both come in blocks. INBUF is filled with as much as it has room for;
; each call takes the next line from it, from in_nx on, where it lies;
; when no whole line is left, what is left moves down to INBUF's start
; (in_shift) and the rest is filled again. INBUF holds nothing else till
; the file ends (ram.s). A typed line comes whole, with nothing after it.
;
; A line ends at LF or CR (the other of a CR LF is then an empty line,
; which the main loop passes by). A Ctrl-Z ends the file (GW-BASIC's
; SAVE ,A writes one): what
; follows it is read and dropped. A last line needs no line end. A
; control character can't be typed, so in a file it is corrupt:
; any byte 0-31 or 127,
; in a string or a remark too, is a Syntax error, and ERROR's
; lsav_panic ends the LOAD (no program) or the MERGE (the lines before
; it in). A tab is the one exception: a space. A line of more than
; LINE_MAX characters, which INBUF can't hold, is GW-BASIC's LBOERR.
; ------------------------------------------------------------
INLIN:
        lda #$00                  ; self-modified: lsav_mode (dialect.s)
lsav_mode = * - 1
        bne @line
        stz in_nx                 ; typed: INBUF starts empty
        stz in_len
@line:  ldx in_nx
        stx in_at
@ch:    cpx in_len
        beq @more
        lda INBUF,x
        inx
        cmp #' '
        bcc @ctl
        cmp #$7F
        bne @ch
@bad:   ldx #ERR_SYNTAX
        .byte $2C                 ; BIT abs: skips the next LDX (it reads
                                  ; $xxA2, xx an error number under $80:
                                  ; RAM)
@long:  ldx #ERR_LBO
        jmp ERROR
@ctl:   cmp #LF
        beq @end
        cmp #CR
        beq @end
        cmp #$1A
        beq @ctrlz
        cmp #$09
        bne @bad
        lda #' '
        sta INBUF-1,x
        bra @ch
@end:   stx in_nx                 ; what comes after the line end
        dex
@term:  stz INBUF,x
@a0:    lda #0
        rts

@more:  jsr in_shift              ; (X = what is left: part of a line)
        stz in_at
        cpx #LINE_MAX+1
        beq @long
        lda lsav_mode
        beq @typed
        lda lsav_fd
        jsr in_read               ; (console.s)
        beq @eof
@take:  ldy in_len
:       lda RIA_XSTACK
        sta INBUF,y
        iny
        dex
        bne :-
        sty in_len
        bra @line                 ; (in_nx is 0)
@typed: jsr con_read              ; (console.s)
        bcc @take
        stz INBUF                 ; Ctrl-C
        lda #$03
        rts

@ctrlz: dex                       ; the file ends here
        stx in_len
:       lda lsav_fd
        jsr in_read
        stz RIA_OP                ; drop them (STZ keeps Z)
        bne :-
@eof:   ldx in_len                ; a last line with no line end?
        stx in_nx
        cpx in_at
        bne @term
        ; The file's end: LOAD and MERGE go back to Ok, or the program
        ; runs (auto_run), as RUN runs it; CHAIN runs it (chain.s).
        jsr lsav_abort            ; closed: lsav_fd 0 before anything
                                  ; can fail
        jsr lsav_none             ; (a later error is not the file's)
        stz lsav_mode
        lda lsav_chain
        jne chn_ret               ; (its stub: overlay.s)
        lda auto_run
        bne :+
        pla                       ; (the main loop called: L2351)
        pla
        jmp RESTART
:       stz auto_run              ; RUN, as a typed RUN starts it:
        ldx #$FF                  ; from no line
        stx CURLIN
        stx CURLIN+1
        jsr STXTPT
        jsr timer_run             ; (its CLEARC resets the stack)
        jmp NEWSTT

; in_shift — what INBUF still holds, from in_nx up to in_len, moves down
; to its start. X = in_len = how many bytes that is; in_nx = 0. A and Y
; changed. A dialect switch does this last, so that the new dialect's
; LOAD goes on from there (dialect.s).
in_shift:
        ldx #0
        ldy in_nx
:       cpy in_len
        beq :+
        lda INBUF,y
        sta INBUF,x
        inx
        iny
        bra :-
:       stx in_len
        stz in_nx
        rts
