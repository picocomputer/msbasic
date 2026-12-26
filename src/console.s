.segment "EXTRA"

; ------------------------------------------------------------
; chrout_fd — default CHROUT target, one character: A to out_fd, the
;   terminal, a file or device (PRINT #, WRITE #) or SAVE's file; RB_FD
;   is a random file's record buffer (rb_put, file.s). POSX follows it,
;   and the LIST pager may wait for a key before it. Text goes out a
;   block at a time instead (strprt_m, print.s). chrout_raw: no POSX
;   and no pager (the pager's own prompt). A, X and Y kept.
; ------------------------------------------------------------
chrout_fd:
        phx
        jsr out_col               ; (print.s)
        bcc :+
        jsr more_prompt
:       plx
chrout_raw:
        phx
        phy
        tay                       ; RIA_SPIN clobbers A and X, not Y
        ldx out_fd
        cpx #RB_FD                ; PRINT # or WRITE # to a random file:
        beq @record               ; into its record buffer
:       sty RIA_XSTACK
        jsr wr_call
        beq :-                    ; not taken yet
        tya
@ret:
        ply                       ; PLY/PLX preserve A
        plx
        rts
@record:
        jsr rb_put                ; A kept
        bra @ret

; ------------------------------------------------------------
; wr_call — write what is on the XSTACK to out_fd. Every write has one
;   rule: -1 is an OS error (a full disk is ENOSPC, "Disk full"), never
;   tried again; fewer bytes taken than offered, or none, is a full
;   buffer (tty:, PCM:, a serial port). Out: A = the bytes taken, Z from
;   it; the caller offers the rest again. When none were, it has waited
;   first (wr_wait: a Ctrl-C is a Break). X changed, Y kept.
; ------------------------------------------------------------
wr_call:
        lda out_fd
        ldx #RIA_OP_WRITE_XSTACK
        jsr os_do                 ; (file.s) -1: its OS error
        tax
        bne :+
        jsr wr_wait
        txa                       ; (Z=1 again)
:       rts

; ------------------------------------------------------------
; o6_isterm — Z=1 when output goes to the terminal (out_fd is
;   tty_fd). The flags are CMP's; A = out_fd. X, Y kept.
; ------------------------------------------------------------
o6_isterm:
        lda out_fd
        tty_fd cmp
        rts

; ------------------------------------------------------------
; o6_read1 — read one byte from fd A onto the XSTACK. o6_readx
;   reads up to X bytes (X one count byte: the high byte short-stacks
;   to 0). Out: A = the bytes read (RIA_SPIN's A, low byte), Z=1 and
;   C=1 when exactly one (CMP #1). X changed, Y kept. Flags: tty_flush
;   (header.s) reads this CMP's C (one or more) and N (-1, $FF:
;   failed).
; ------------------------------------------------------------
o6_read1:
        ldx #$01
o6_readx:
        stx RIA_XSTACK
        ldx #RIA_OP_READ_XSTACK
        jsr o6_callx
        cmp #1
        rts

; ------------------------------------------------------------
; INKEY_FN — INKEY$ (UNARY: no argument): the key waiting on tty:, or
;   "" when none; it never waits. A key that sends an escape sequence
;   (the arrow keys, F1, ...) comes whole: after ESC, the bytes waiting
;   are read to the sequence's end, as col_adv follows one (print.s),
;   and ESC O takes one byte more (SS3: F1-F4); an ESC with nothing
;   waiting after it is the Escape key. So is an ESC with another ESC
;   right after it, as when Escape is pressed twice, or held, while the
;   program is busy: the second is kept in ink_esc (header.s), and the next INKEY$
;   starts with it. At most 24 bytes (FOUTBUF); the rest come next time.
;   Printing's place in a sequence is kept.
; ink_key — the key alone, in FOUTBUF with a 0 after it; Y = its length,
;   0 for none. A and X changed. The LIST pager's too (pager.s).
; ------------------------------------------------------------
INKEY_FN:
        jsr ink_key
        jmp LD353                 ; a new string, as DATE$'s (clock.s)
ink_key:
        lda col_esc
        pha
        stz col_esc
        ldy #0
        lda #0                    ; self-modified: ink_esc (header.s)
ink_esc = * - 1
        stz ink_esc               ; (flags kept)
        bne @got                  ; the ESC kept: col_esc is 0
@next:  tty_fd lda
        jsr o6_read1              ; Z=1: one byte (Y kept)
        bne @end
        lda RIA_XSTACK
        cmp #$1B                  ; ESC ESC: the first is the Escape key
        bne @got
        ldx col_esc
        cpx #$81
        bne @got
        sta ink_esc
        bra @end
@got:   sta FOUTBUF,y
        iny
        ldx col_esc               ; ESC O: as after an intermediate,
        cpx #$81                  ; one byte more
        bne :+
        cmp #'O'
        bne :+
        lda #'('
:       jsr col_adv               ; (A and Y kept)
        cpy #FOUTBUF_END-FOUTBUF-1
        bcs @end
        lda col_esc
        bne @next                 ; in a sequence: read on
@end:   lda #0                    ; its 0 after it
        sta FOUTBUF,y
        pla
        sta col_esc
        rts

; ------------------------------------------------------------
; ISCNTC — break detection via OS sidechannel.
;   sig_get (tick.s) loads the latched Ctrl-C flag into V and
;   clears the latch: the tick's copy, since the tick's read of
;   RIA_IRQ clears it there. So the SIGINT poll itself
;   doesn't compete with GET for tty: bytes.
;   V=0 → no break (rts). V=1 → break:
;     1. Call lsav_abort to tear down SAVE state if LIST was mid-
;        iteration; otherwise the BREAK message would land in the
;        save file (out_fd) instead of the terminal.
;     2. Turn the LIST pager off.
;     3. Go in at brk_end (flow1.s) with C=1 for "Break in n". END4
;        puts SP back to where the statement started, so any call of
;        ISCNTC will do. On the way, L2701's prog_flush drops the
;        keys typed while a program ran, the Ctrl-C's own $03 with
;        them (a CONT'd GET never sees it), as every way back to the
;        prompt from a program does.
; nst_cc — NEWSTT's check while no event is on (ev_jsr, flow1.s): the
;   same, and NEWSTT calls it no more till the tick sees a Ctrl-C (or
;   ev_patch, events.s, patches again). The opcode goes before the
;   look, so a Ctrl-C between them is not lost. A changed.
; ------------------------------------------------------------
nst_cc: lda     #$2C              ; BIT abs: no call
        sta     ev_jsr
ISCNTC:
        jsr     sig_get           ; V = the Ctrl-C latch; cleared (tick.s)
        bvs break_to_stop
        rts

; ------------------------------------------------------------
; wr_wait — a write took nothing (wr_call, BSAVE): returns when there
;   was no Ctrl-C, for the caller to try again. A Ctrl-C is a Break,
;   as ISCNTC makes it (output back on the terminal, SAVE torn down,
;   the program's keys dropped at L2701), at the statement's start as
;   a read waiting on a device makes it (dev_break), so CONT runs the
;   statement again, and what was not taken is written then.
;   Keeps A, X, Y when there was no Ctrl-C.
; ------------------------------------------------------------
wr_wait:
        jsr tm_wait               ; ON TIMER keeps counting (events.s)
        jsr     sig_get           ; V = the Ctrl-C latch; cleared (tick.s)
        bvs :+
wr_rts: rts
:       jsr break_io
        jmp CONTROL_C_TYPED

; break_to_stop — a Break at TXTPTR: ISCNTC, and the LIST pager's q,
; Q or Ctrl-C.
break_to_stop:
        jsr break_io
        sec                       ; C=1: "Break in n"
        jmp brk_end

; break_io — before a Break prints: output back on the terminal.
break_io:
        jsr io_restore            ; PRINT # output back to the terminal
        jsr lsav_abort            ; restore I/O if SAVE was mid-LIST
        stz more_height           ; the LIST pager off
        rts

; ------------------------------------------------------------
; The raising reads; o6_read1 above does not raise (tty_flush, header.s,
; runs on the Break and END path).
; rd_mem — rd_file, then the bytes read go to (DEST),y on: Y moves past
;   them. X = 0 after.
; rd_file — read up to A bytes (1-255) of file f_cur.
; in_read — read from fd A as many bytes as INBUF has room for after
;   in_len.
; rd_fd — read up to X bytes (1-255) from fd A. rd_xs: the count is
;   already on the XSTACK.
; Out: the bytes on the XSTACK, X = how many, Z from it; none is the end
;   of a file, or nothing waiting. A failed read is its OS error. A
;   changed, Y kept (rd_mem: moved).
; ------------------------------------------------------------
rd_mem:
        jsr rd_file
        beq rd_cpd
; rd_cp1 — the X bytes (not 0) on the XSTACK to (DEST),y on (BLOAD).
rd_cp1: lda RIA_XSTACK
        sta (DEST),y
        iny
        dex
        bne rd_cp1
rd_cpd: rts
rd_file:
        sta RIA_XSTACK            ; (the high byte short-stacks to 0)
        ldx f_cur
        lda f_fd,x
        bra rd_xs
in_read:
        pha
        lda in_len                ; 255 less in_len
        eor #$FF
        tax
        pla
rd_fd:
        stx RIA_XSTACK
rd_xs:  ldx #RIA_OP_READ_XSTACK
        jsr os_do                 ; (file.s)
        tax
        rts

; ------------------------------------------------------------
; con_read — wait for a typed line (INBUF empty: in_len 0). The OS line
;   editor hands it over whole, with its LF, in one read of con:.
;   Out: C=0, X = its bytes, on the XSTACK; C=1 for Ctrl-C, with
;   nothing on it. POSX and tty_row follow the editor's echo (@line).
;
;   An offer (typed.s) is poked before the first read: the poke starts
;   the line with it, and what the user typed ahead goes after it
;   (term.rst, "poke the text before the first read()").
;
;   While the user types, it polls the Ctrl-C latch and
;   RIA_OP_RLN_LASTKEY, to catch a TAB, which brings back a program line,
;   and Up and Down, which bring back a command (tabcomp.s).
;   LASTKEY pushes a "consumed" flag on top of the key bytes — true when
;   the line editor already acted on the key (typing, arrows,
;   backspace, etc.); we drop those so only keys the editor passed
;   through (TAB) reach the completion path. LASTKEY comes before each
;   read: the user's Enter waits until the next read() (term.rst), so a
;   TAB typed with its Enter is completed before the read ends the line.
; ------------------------------------------------------------
offer_len = con_read + 9          ; (its operand, below)
con_read:
        jsr tm_wait               ; (events.s) ON TIMER keeps counting
        ; SIGINT before anything else — once Ctrl-C has latched, no line
        ; goes to the caller.
        jsr     sig_get           ; V = the Ctrl-C latch; cleared (tick.s)
        bvs @sigint

        lda #$00                  ; self-modified: offer_len, the text
        .assert * - 1 = offer_len, error, "offer_len: not this operand"
        beq :+                    ; at INBUF to offer: it starts the line
                                  ; (typed.s)
        jsr offer_poke
:
        lda #RIA_OP_RLN_LASTKEY
        jsr o6_call
        tax                       ; the key's bytes
        beq @read                 ; no key
        ldy RIA_XSTACK            ; pop consumed flag (pushed last → on top)
        bne @drain                ; line editor already acted on it — ignore
:       ldy RIA_XSTACK            ; Y = its last byte: TAB, or an arrow's
        dex
        bne :-
        jsr ria_tab_completion
@drain:
        ria_zxstack               ; idempotent: stz RIA_OP
@read:  lda #0                    ; self-modified: con_fd, the fd of the
@con_fd = * - 1                   ; RP6502 con: device (init.s)
        jsr in_read
        beq con_read

        ; The line's characters, less its LF, as the editor echoed them
        ; from the prompt's column: on the terminal POSX and tty_row go
        ; past them (print.s out_col; the pager is off). A row they fill
        ; the editor ends with CR LF itself; else Enter's newline comes
        ; after them, but not for INPUT; and LINE INPUT; (in_semi_nl).
@line:  phx
        txa
        tay
        lda #' '
:       dey
        beq :+
        jsr out_col               ; (A and Y kept)
        bra :-
:       bit tty_wrap
        bmi @dn
        lda in_semi_nl
        bne @on
        stz POSX
@dn:    jsr row_dn
@on:    plx
        clc
        rts

@sigint:
        ; Drain con: of the line. The first read starts the line editor
        ; if none is running; a poked Ctrl-C then ends it with ^C shown.
        ; The line comes only after its echo has gone out, so one read
        ; is not enough: a line read late would run as typed.
        ldy #0                    ; Y: the Ctrl-C is poked
@sdrain:
        lda con_fd
        jsr in_read
        bne @sdone
        tya
        bne @sdrain
        iny
        lda #$03                  ; Ctrl-C ends the line editor's line
        sta RIA_XSTACK
        jsr o4_rlnpoke            ; (tabcomp.s)
        bra @sdrain
@sdone:                           ; the editor ended its line with CR LF,
        ria_zxstack               ; but not for INPUT; and LINE INPUT;
con_fd = @con_fd                  ; (its name, for the rest)
        lda #0                    ; (in_semi_nl): there BASIC's own new
in_semi_nl = * - 1                ; line comes before Break. Self-
        bne :+                    ; modified: in_semi_nl, 1 while INPUT;
                                  ; or LINE INPUT; reads its reply
        stz POSX
        jsr row_dn
:       sec
        rts
