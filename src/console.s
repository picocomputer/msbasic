.segment "EXTRA"

; ------------------------------------------------------------
; chrout_fd — default CHROUT target.
;   Writes A to out_fd: the terminal, a file or device (PRINT #,
;   WRITE #) or SAVE's file; RB_FD is a random file's record buffer
;   (rb_put, file.s). Every write has one rule: -1 is an OS
;   error (a full disk is ENOSPC, "Disk full"); 0 bytes taken means
;   busy (the tx queue of tty: or a device is full until it drains),
;   so try again, and a Ctrl-C while it waits is a Break.
;   Preserves A, X, Y.
; ------------------------------------------------------------
chrout_fd:
        phx
        phy
        tay                       ; stash byte in Y; RIA_SPIN clobbers A/X, not Y
        ldx out_fd
        cpx #RB_FD                ; PRINT # or WRITE # to a random file:
        beq @record               ; into its record buffer
@write_fd:
        sty RIA_XSTACK
        lda out_fd
        sta RIA_A
        lda #RIA_OP_WRITE_XSTACK
        jsr o6_call
        bmi @write_err            ; rc<0 on failure
        lda RIA_A                 ; bytes_written, low byte
        cmp #1
        bcc @none
@write_ok:
        tya                       ; A = original byte (PLY/PLX preserve it)
@ret:
        ply
        plx
        rts

@record:
        jsr rb_put                ; A kept
        bra @ret

@none:
        ria_zxstack
        jsr wr_wait               ; Ctrl-C: a Break, no return
        bra @write_fd

@write_err:
        ; tty: write failures are unrecoverable — ERROR's own message
        ; would just re-enter CHROUT — so eat them. Non-tty out_fd
        ; means either SAVE redirected to a file (disk full mid-LIST)
        ; or PRINT # to a file; either way route the OS error through
        ; ERROR. lsav_panic and io_restore in err_clean put the output
        ; back on the terminal and tear down any SAVE.
        jsr o6_isterm
        beq @write_ok             ; dropped: A = the byte, as written
        ply
        plx
        jmp os_error

; ------------------------------------------------------------
; o6_isterm — Z=1 when output goes to the terminal (out_fd is
;   tty_fd). The flags are CMP's; A = out_fd. X, Y kept.
; ------------------------------------------------------------
o6_isterm:
        lda out_fd
        cmp tty_fd
        rts

; ------------------------------------------------------------
; o6_read1 — read one byte from fd A onto the XSTACK. o6_readx
;   reads up to X bytes (X one count byte: the high byte short-stacks
;   to 0). Out: A = the bytes read (RIA_SPIN's A, low byte), Z=1 and
;   C=1 when exactly one (CMP #1). X changed, Y kept.
; ------------------------------------------------------------
o6_read1:
        ldx #$01
o6_readx:
        stx RIA_XSTACK
        sta RIA_A
        lda #RIA_OP_READ_XSTACK
        jsr o6_call
        cmp #1
        rts

; ------------------------------------------------------------
; chrout_vec_reset — unconditionally restore chrout_vec to
; chrout_fd and zero more_height. Idempotent. Called from:
;   - normal LIST exit (RESTART, before reading the next OK line)
;   - break_to_stop (ISCNTC, or more_prompt's q/Q/Ctrl-C)
;   - ria_tab_completion's end-of-listing restore
; Any "I'm done overlaying CHROUT" site lands here.
; ------------------------------------------------------------
chrout_vec_reset:
        stz     more_height
        lda     #<chrout_fd
        sta     chrout_vec
        lda     #>chrout_fd
        sta     chrout_vec+1
        rts

; ------------------------------------------------------------
; GETIN
;   Non-blocking read of one byte from in_fd (tty:). Returns A=char
;   or A=0/Z=1 if no byte ready. Preserves X, Y. Used by the LIST
;   pager.
; ------------------------------------------------------------
GETIN:
        phx
        phy
        lda in_fd
        jsr o6_read1              ; Z=1: one byte read
        bne @no_data
        lda RIA_XSTACK            ; pop the byte
@done:
        ply                       ; PLY/PLX preserve A
        plx
        cmp #$00                  ; re-establish Z flag from A
        rts
@no_data:
        lda #$00
        bra @done

; ------------------------------------------------------------
; ria_init_io
;   Open "tty:" O_RDWR into tty_fd (the LIST pager reads its keys
;   from it: an O_WRONLY tty: reads nothing), "con:" O_RDONLY into
;   con_fd.
;   Also closes the file table and resets in_fd/out_fd/lsav_fd so a
;   warm start doesn't carry stale fds from the prior run — the OS
;   side has invalidated all of them by the time we reach here.
;   Sets RIA_ERRNO to cc65's numbering, which os_error maps.
;   Reads the terminal's width (tty_width_get), at a cold start and at
;   every warm start.
; ------------------------------------------------------------
ria_init_io:
        ldx #F_MAX
@wipe:
        stz f_mode,x
        dex
        bne @wipe                 ; F_MAX down to 1: no slot 0 (file.s)
        stz lsav_fd
        stz f_err                 ; no close error kept
        stz clr_keep
        lda #<MEMTOP              ; no record buffers: string space
        sta strtop                ; reaches the top
        lda #>MEMTOP
        sta strtop+1
        lda #$FF
        sta CURDVC                ; no PRINT # under way
        sta dir_fd                ; no directory open (FILES, KILL)
        ldx #1                    ; RIA_ERRNO in cc65's numbers
        lda #RIA_ATTR_ERRNO_OPT
        jsr ria_attr_set

        ldx #3                    ; "tty:"
        jsr o6_push4
        lda #O_RDWR
        jsr ria_open
        sta tty_fd

        ldx #7                    ; "con:"
        jsr o6_push4
        lda #O_RDONLY
        jsr ria_open
        sta con_fd

        ; Default CHROUT target = tty_fd. SAVE temporarily swaps this
        ; to a file fd to capture LIST output to disk; PRINT # swaps
        ; it to a file's fd.
        lda tty_fd
        sta out_fd
        ; GETIN's source (the LIST pager's keys) = tty_fd.
        sta in_fd
        ; Default GETLN target = CHRIN. LOAD swaps this to its
        ; own per-byte file-reader, then restores on EOF.
        jsr o5_getln_tty          ; loadsave.s
        ; Default CHROUT dispatch goes to chrout_fd. Tab completion
        ; and the LIST --More-- pager swap this transiently. (This
        ; also zeroes more_height, which only the pager reads, and only
        ; while chrout_vec points at it.)
        jsr chrout_vec_reset
        ; Dialect 4 reads typed letters as upper case, as the old
        ; machines did; dialect 5 takes them as typed. A reset of the
        ; 6502 clears the setting, so set it on every start.
.if DIALECT = 4
        ldx #$01
.else
        ldx #$00
.endif
        jsr ria_caps_set
        jmp tty_width_get         ; the terminal's width, for PRINT: a
                                  ; canvas changed outside BASIC before
                                  ; a reset is seen at the warm start

; o6_push4 — push the 4 bytes of o6_names ending at X, last first, onto
; the XSTACK: a device's name, read from its start. X and Y changed.
o6_push4:
        ldy #4
:       lda o6_names,x
        sta RIA_XSTACK
        dex
        dey
        bne :-
        rts
o6_names:
        .byte "tty:con:"

; ------------------------------------------------------------
; ISCNTC — break detection via OS sidechannel.
;   BIT RIA_IRQ loads bit 6 (the latched Ctrl-C flag) into V and
;   the read clears the latch atomically, so the SIGINT poll itself
;   doesn't compete with GET for tty: bytes.
;   V=0 → no break (rts). V=1 → break:
;     1. Read tty: up to and including the $03 the user's Ctrl-C
;        also queued (without this, a CONT'd GET would assign chr$(3)
;        to its variable). Keys typed before it go too, as GW-BASIC's
;        ITSCTC clears its keyboard queue; keys typed after it stay.
;     2. Call lsav_abort to tear down SAVE state if LIST was mid-
;        iteration; otherwise the BREAK message would land in the
;        save file (out_fd) instead of the terminal.
;     3. Restore chrout_vec to chrout_fd via chrout_vec_reset:
;        ISCNTC can fire deep inside the tab-completion or pager
;        L25A6X loop, and STOP unwinds the whole stack without
;        returning through those routines' own restore code. The
;        reset is unconditional/idempotent — safe in non-overlay
;        cases too.
;     4. Set up STOP entry: A=0, C=1, Z=1 so `bcs END2` is taken
;        and END2's `bne RET1` falls through into the BREAK path.
;        END4's `pla; pla` pops our caller's JSR ISCNTC frame;
;        RESTART → STKINI resets SP.
; ------------------------------------------------------------
ISCNTC:
        bit RIA_IRQ               ; V = bit 6 (sigint latch); read clears
        bvs :+
        rts
:       jsr tty_drain
        bra break_to_stop

; tty_drain — read tty: up to and including the Ctrl-C: GW-BASIC's
; ITSCTC clears its keyboard queue (KYBINI), which holds the keys typed
; before the Ctrl-C; keys typed after it are kept.
tty_drain:
        lda tty_fd
        jsr o6_read1
        bne :+                    ; nothing left
        lda RIA_XSTACK
        cmp #$03
        bne tty_drain
:       ria_zxstack
        rts

; ------------------------------------------------------------
; wr_wait — a write took nothing (chrout_fd, PUT): returns when there
;   was no Ctrl-C, for the caller to try again. A Ctrl-C is a Break,
;   as ISCNTC makes it (tty: drained up to the Ctrl-C, output back on
;   the terminal, SAVE torn down), at the statement's start as a read
;   waiting on a device makes it (dev_break), so CONT runs the
;   statement again. The byte that was not taken is not lost: the
;   statement that wrote it runs again.
;   Keeps A, X, Y when there was no Ctrl-C.
; ------------------------------------------------------------
wr_wait:
        bit RIA_IRQ               ; V = bit 6 (sigint latch); read clears
        bvs :+
        rts
:       jsr tty_drain
        jsr break_io
        sec                       ; C=1: "Break in n"
        jmp CONTROL_C_TYPED

; break_to_stop — a Break at TXTPTR: ISCNTC, and the LIST pager's q,
; Q or Ctrl-C.
break_to_stop:
        jsr break_io
        lda #$00                  ; Z=1 for STOP entry (the jsr above
                                  ; clobbered Z via lda #>chrout_fd, and
                                  ; STOP→END2's `bne RET1` would otherwise
                                  ; short-circuit out of the BREAK path).
        sec                       ; C=1 for STOP entry
        jmp STOP

; break_io — before a Break prints: output back on the terminal.
break_io:
        jsr io_restore            ; PRINT # output back to the terminal
        jsr lsav_abort            ; restore I/O if SAVE was mid-LIST
        jmp chrout_vec_reset      ; restore CHROUT dispatch (pager/tab)

; ------------------------------------------------------------
; CHRIN
;   Blocking read of one byte from "con:" (line-cooked). MS BASIC's
;   GETLN calls this to assemble interactive lines and INPUT replies;
;   "con:" delivers a line ending in LF (per the OS), translated to
;   CR here so BASIC's $0D line-terminator check matches. At that LF
;   POSX is zeroed when output is the terminal, since the line editor
;   echoed Enter as CR LF (unless RIA_ATTR_RLN_SUPPRESS_NL is set).
;
;   While waiting for the first byte (user still typing), polls two
;   sidechannels: RIA_ATTR_SIGINT for break (Ctrl-C at the OK prompt
;   or during INPUT), and RIA_OP_RLN_LASTKEY to catch a TAB and run
;   line-number completion. LASTKEY pushes a "consumed" flag on top
;   of the key bytes — true when the line editor already acted on the
;   key (typing, arrows, backspace, etc.); we drop those so only keys
;   the editor passed through (TAB) reach the completion path.
;   Once con: starts releasing bytes, the read_xstack call succeeds
;   on the first try (the line is queued end-to-end), so the side
;   polls run only while the user is typing.
; ------------------------------------------------------------
CHRIN:
        phx
        phy
@wait:
        ; SIGINT before anything else — once Ctrl-C has latched, we
        ; must not read another con: byte or feed one to the caller.
        bit RIA_IRQ               ; V = bit 6 (sigint latch); read clears
        bvs @sigint

        lda con_fd
        jsr o6_read1
        beq @got_byte             ; line byte ready

        lda offer_len             ; the line editor is reading now: the
        beq :+                    ; offer goes in it (typed.s)
        jsr offer_poke
:
        lda #RIA_OP_RLN_LASTKEY
        jsr o6_call
        cmp #1                    ; exactly one key byte? (TAB is 1-byte)
        bne @drain                ; 0 or 2+ key bytes — just drain
        lda RIA_XSTACK            ; pop consumed flag (pushed last → on top)
        bne @drain                ; line editor already acted on it — ignore
        lda RIA_XSTACK            ; pop the key byte
        cmp #$09                  ; TAB?
        bne @wait                 ; xstack already empty here
        jsr ria_tab_completion
@drain:
        ria_zxstack               ; idempotent: stz RIA_OP
        bra @wait

@sigint:
        ; Drain con: up to the newline that ends its line. The first
        ; read starts the line editor if none is running; a poked
        ; Ctrl-C then ends it with ^C shown. The line comes only after
        ; its echo has gone out, so one read is not enough: a line
        ; read late would run as typed.
        ldy #0                    ; Y: the Ctrl-C is poked
@sdrain:
        ldx #$FF
        lda con_fd
        jsr o6_readx
        tax
        beq @spoke
:       lda RIA_XSTACK
        cmp #$0A
        beq @sdone
        dex
        bne :-
@spoke: tya
        bne @sdrain
        iny
        lda #$03                  ; Ctrl-C ends the line editor's line
        sta RIA_XSTACK
        lda #RIA_OP_RLN_POKE
        jsr o6_call
        bra @sdrain
@sdone:
        ria_zxstack

        ; Return A=$03 as the cancel sentinel. Our INLIN matches it
        ; via `cmp #$03; beq @cancel`, resets its accumulator, and
        ; exits with A=$03. INPUT (after jsr INLIN) checks A and
        ; bails through `sec; jmp CONTROL_C_TYPED` to "?BREAK IN
        ; <line>" + RESTART. Distinct from blank Enter (A=$0D, empty
        ; INBUF → continue with "" / 0) — upstream conflates
        ; them, we don't.
        lda #$03
        bra @ret

@got_byte:
        lda RIA_XSTACK
        cmp #$0A
        bne @ret
        ; End of the line. The line editor echoes Enter as CR LF, which
        ; puts the cursor in column 0, so match it in POSX. Otherwise a
        ; TAB() after INPUT counts the prompt as still on the line.
        ; (Only when output is the terminal: SAVE's out_fd saw no echo.)
        jsr o6_isterm
        bne @cr
        stz POSX
@cr:
        lda #$0D
@ret:
        ply                       ; PLY/PLX preserve A
        plx
        rts
