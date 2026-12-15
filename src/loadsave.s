; SAVE writes the program out as plain text — same byte stream LIST
; emits — by redirecting CHROUT (via out_fd) to the save fd and
; listing the program (list_whole).
;
; LOAD, MERGE and CHAIN set lsav_mode, so that the main loop's INLIN
; (inline.s) reads each line from the file as if the user were typing
; it. NUMBERED_LINE inserts the line and tail-jumps back to L2351, which
; reads the next line, until INLIN finds the file's end, closes it and
; goes back to Ok (RESTART), or runs the program.
;
; Reading lines there sidesteps the fact that NUMBERED_LINE → SETPTRS
; goes through STKINI (which rebases SP to STACK_TOP every line) — that
; makes calling NUMBERED_LINE as a subroutine impossible, so we let
; the existing tail-jump architecture do the work.

.segment "CODE"

; ============================================================
; SAVE "filename"
; Open file for write (creating/truncating), redirect CHROUT
; to the file fd, list the program (list_whole), restore
; CHROUT back to tty, close the file.
; ============================================================
; SAVE "name"[,A]: ,A (Altair 4.0 manual 2-5d) writes the same text, as
; every program file here is text. Any other option, ,P included, is a
; Syntax error before the file is made (GW-BASIC's SAVE, DSKCOM.ASM
; 477-515, checks before it opens). In dialect 5, SAVE with ,A then goes
; back to Ok, as LIST does (list_stop): GW-BASIC 3.23 saves ,A with LIST,
; so the rest of the line and the program do not run; a plain SAVE goes
; on (GW-BASIC's binary SAVE does), though both write text here.
SAVE:
        jsr     FRMSTK                 ; A = length, INDEX = its bytes
                                       ; (freed in lsav_open)
        pha
        jsr     CHRGOT
        beq     @name
        cmp     #','
        bne     @syn
        jsr     CHRGET
.if DIALECT = 5
        jsr     name_step               ; A is a name in dialect 5 (var.s)
.endif
        cmp     #'A'
        bne     @syn
        jsr     CHRGET
        bne     @syn
.if DIALECT = 5
        pla
        jsr     @save
        jmp     list_stop
.endif
@name:  pla
@save:  jsr     lsav_open
        jsr     dialect_save_line      ; REM ... dialect <label>

        ; LIST's lines, all of them, through out_fd
        jsr     list_whole
        bra     lsav_close
@syn:   jmp     SYNERR

; lsav_open — make the file named by A (length) and INDEX (its bytes),
; empty, and send CHROUT to it: SAVE and LIST to a file. The name's
; temporary (FRMSTK's) is freed once the file is open (string.s
; fr_late); an error frees it with the rest.
lsav_open:
        jsr     ria_push_name
        lda     #O_WRONLY | O_CREAT | O_TRUNC
        jsr     ria_open
        bcs     :+
        sta     lsav_fd
        sta     out_fd                 ; redirect CHROUT to the file
        jmp     fr_late

; lsav_close — output back to the terminal, and the file closed, by
; lsav_abort (lsav_fd is not 0 here: lsav_open made it). lsav_fd is
; cleared before a CLOSE failure (failed flush ⇒ truncated file) routes
; through ERROR, so the LOAD-active flag is already down — otherwise
; program.s's guard would mistake the next direct command for a stray
; non-numbered line.
lsav_close:
        jsr     lsav_abort
        bpl     :++
:
        jmp     os_error               ; flush failed ⇒ file truncated
:
        rts                            ; (N: lsav_abort's close)

; ============================================================
; lsav_abort — release SAVE-mid-LIST state when Ctrl-C interrupts
; LIST's iteration. Restores out_fd to the terminal so the BREAK
; message goes there (not into the save file), closes the file
; fd, and clears the LOAD-active flag. A no-op when out_fd is
; already tty (the only redirector is SAVE). Called from
; ISCNTC before the Break (brk_end); STKINI in the Break→RESTART
; path resets SP, so we don't preserve registers.
; Flags out: N=1 when the close failed (RIA_SPIN's LDX of the result's
; high byte; the STZ after it keeps N), N=0 when no file was open.
; lsav_close reads N.
; ============================================================
lsav_abort:
        lda     tty_fd
        sta     out_fd
        lda     lsav_fd
        beq     @done
        jsr     ria_close
        stz     lsav_fd                ; STZ: N stays the close's
@done:
        rts

; ============================================================
; lsav_panic — recover I/O state on any BASIC error mid-LOAD or
; mid-SAVE. Restores out_fd to tty, ends LOAD's reading (lsav_mode),
; closes lsav_fd if open, and cancels any
; pending auto-run. Idempotent: when no LOAD/SAVE is active
; this is all no-ops, so calling it from ERROR's prologue
; covers the rare cases that don't have a dedicated teardown
; (e.g. OOMERR while NUMBERED_LINE inserts a loaded line, or
; any future error path inside LIST during SAVE) without
; disturbing normal-error flow.
; LOAD is atomic (decision 151 item 11): an error part-way through it
; (a line too long, a bad line number, out of memory, a bad read, a
; direct statement in the file) leaves no program at all, never half of
; one. MERGE keeps the lines it has read.
; ============================================================
lsav_panic:
        lda     lsav_chain             ; a CHAIN: what it kept is lost
        beq     :+                     ; (chain.s): no variables and no
        stz     lsav_chain             ; strings
        jsr     sp_clear               ; (gc.s)
        jsr     var_clear
:       bit     lsav_mode              ; LOAD (not MERGE) reading a file?
        bpl     :+
        jsr     prog_empty             ; then no program
:       lda     tty_fd
        sta     out_fd
        sta     in_fd
        stz     auto_run
        stz     lsav_mode
        stz     lsav_keep
        lda     lsav_fd
        beq     @done
        stz     lsav_fd
        jmp     ria_close
@done:
        rts

; ============================================================
; LOAD "filename"[,R] and RUN "filename"[,R]
; Open file, clear current program, set lsav_mode, and
; jmp into the interpreter's input loop, which then reads the file's
; lines (INLIN, inline.s) to its end.
; RUN "filename" is a LOAD that arms auto_run, so the EOF types
; RUN as it does for the launch argument. Both close every file once
; the program's file is open, as GW-BASIC does. ,R runs the program and
; keeps the files open (Altair 4.0 manual 2-5c; GW-BASIC's LRUN and
; LOAD, DSKCOM.ASM 296-336: RUNFLG 201 for ,R): lsav_keep tells the RUN
; at the end not to close them. Anything else after the name is a
; Syntax error, found once the file is open, as GW-BASIC finds it.
; ============================================================
RUNFILE:
        lda     #$01
        .byte   $2C                    ; BIT abs: skips the LDA #0 (it
LOAD:                                  ; reads $00A9, zero page)
        lda     #$00
lsav_load:
        pha                            ; auto_run, set once the file is open
        jsr     lsav_ropen
        pha
        stz     lsav_keep
        jsr     CHRGOT
        beq     @close
        cmp     #','
        bne     lsav_syn
        jsr     CHRGET
.if DIALECT = 5
        jsr     name_step               ; R is a name in dialect 5 (var.s)
.endif
        cmp     #'R'
        bne     lsav_syn
        jsr     CHRGET
        bne     lsav_syn
        plx                            ; ,R: run it, keep the files
        pla
        lda     #$01
        pha
        phx
        sta     lsav_keep
        bra     @open
@close: jsr     close_all_files        ; (lsav_fd is still 0)
        bcc     @open                  ; C: close_all_files's, one failed
        pla                            ; a close failed: not loaded
        jsr     ria_close
        jmp     close_raise
@open:  pla
        sta     lsav_fd
        pla
        sta     auto_run                ; Z=1: no RUN after it (STA keeps Z)
        bne     :+
        jsr     prog_flush              ; from a program it ends: its keys
:       lda     #$80                    ; go (decision 51); ,R runs on
        sta     lsav_mode
        jsr     SCRTCH                 ; clear current program
; lsav_go — the end of LOAD, MERGE (typed.s) and CHAIN (chain.s), which
; have set lsav_fd and lsav_mode: the file's lines go in through INLIN,
; from the interpreter's input loop.
lsav_go:
        lda     #$01
        sta     lsav_first             ; a dialect line may come first
        stz     in_nx                  ; INBUF holds nothing yet
        stz     in_len
        jmp     L2351                  ; into the interpreter input loop

; lsav_syn — Syntax error after the name, the file (its fd on the stack)
; closed first. LOAD and MERGE.
lsav_syn:
        pla
        jsr     ria_close
        jmp     SYNERR

; lsav_ropen — open the file named by the next expression to read:
; A = its fd. An OS error is raised (the stack is reset by the error).
; LOAD, RUN "file" and MERGE.
lsav_ropen:
        jsr     ria_push_string
        lda     #O_RDONLY
        jsr     ria_open
        bcs     bl_oserr
        jmp     fr_late                ; the name's temporary (A kept)

; ============================================================
; BSAVE "name",address,length and BLOAD "name",address,length (both
; dialects, every build): length bytes of the memory DEF SEG selects
; (RAM, or XRAM with DEF SEG="X", each byte as PEEK and POKE reach it:
; poke.s seg_rd, seg_wr), from address on. BSAVE makes the file new and
; writes them, a raw copy with no header; BLOAD reads them from the
; file's start. Both numbers are needed (a missing one is the error a
; missing argument gives), each as PEEK's address (GETADR: 0 to 65535,
; a negative one counting back from 65536). An address and length that
; run past 65535 are Illegal function call, before the file is
; opened. Length 0: BSAVE makes an empty file, BLOAD reads nothing (the
; file must still open). BLOAD reads no more than length bytes; a file
; that ends first has what it holds read, then Input past end.
; The file is SAVE's and LOAD's: lsav_fd, so any error closes it
; (lsav_panic), as a Break does (lsav_abort). Its bytes move in blocks:
; RAM's over the XSTACK, up to 255 a call; XRAM's straight from or to the
; file, up to $7FFF. Each call says how many it moved, and the next goes
; on from there. A write that moves none waits (wr_wait); a read that
; moves none is the file's end. A failed OS call is its error through the
; one table (os_error).
; ============================================================
bl_len          = st_u                  ; the bytes left (2)
bl_op           = st_u+2                ; bit 7: BSAVE
bl_n            = st_u+3                ; the bytes a call moved (2)

BSAVE:  sec
        .byte   $24                     ; BIT zp: skips the CLC
BLOAD:  clc
        ror     bl_op
        jsr     FRMEVL                  ; the name, kept as a temporary
        jsr     o5_fs_eval1             ; (fs_desc) until the OS has it
        jsr     CHKCOM
        jsr     FRMADR                  ; the address
        lda     LINNUM+1
        pha
        lda     LINNUM
        pha
        jsr     CHKCOM
        jsr     FRMADR                  ; the length
        jsr     CHKEND
        lda     LINNUM
        sta     bl_len
        lda     LINNUM+1
        sta     bl_len+1
        pla                             ; LINNUM: the address; the end,
        sta     LINNUM                  ; address + length, 65536 at most
        clc
        adc     bl_len
        tax
        pla
        sta     LINNUM+1
        adc     bl_len+1
        bcc     @fits
        bne     @iq
        txa
        beq     @fits
@iq:    jmp     IQERR
@fits:  jsr     fs_take                 ; open it; the name's temporary
        jsr     fs_push                 ; freed once the OS has read it
        lda     #O_RDONLY
        bit     bl_op
        bpl     :+
        lda     #O_WRONLY | O_CREAT | O_TRUNC
:       jsr     ria_open
        bcc     bl_open
bl_oserr:
        jmp     os_error
bl_open:
        sta     lsav_fd
        jsr     fs_drop
@next:  lda     bl_len
        ora     bl_len+1
        jeq     lsav_close
        bit     def_seg
        bmi     @xram
        ldy     bl_len                  ; RAM: Y = the bytes, 255 at most
        lda     bl_len+1
        beq     :+
        ldy     #$FF
:       ldx     #RIA_OP_READ_XSTACK
        bit     bl_op
        bmi     @push
        sty     RIA_XSTACK              ; (the high byte short-stacks to 0)
        bra     @call
@push:  dey                             ; the last byte first
        lda     (LINNUM),y
        sta     RIA_XSTACK
        tya
        bne     @push
        ldx     #RIA_OP_WRITE_XSTACK
        bra     @call
@xram:  lda     LINNUM+1                ; the address, then the count, each
        sta     RIA_XSTACK              ; high byte first
        lda     LINNUM
        sta     RIA_XSTACK
        lda     bl_len+1
        bpl     :+
        lda     #$7F
:       sta     RIA_XSTACK
        lda     bl_len
        sta     RIA_XSTACK
        ldx     #RIA_OP_READ_XRAM
        bit     bl_op
        bpl     @call
        ldx     #RIA_OP_WRITE_XRAM
@call:  lda     lsav_fd
        jsr     o6_callx
        bmi     bl_oserr
        sta     bl_n
        stx     bl_n+1
        tax                             ; (RAM: all of the count)
        ora     bl_n+1
        beq     @none
        lda     bl_op                   ; BLOAD to RAM: pull them
        ora     def_seg
        bmi     @on
        ldy     #0
:       lda     RIA_XSTACK
        sta     (LINNUM),y
        iny
        dex
        bne     :-
@on:    clc
        lda     LINNUM
        adc     bl_n
        sta     LINNUM
        lda     LINNUM+1
        adc     bl_n+1
        sta     LINNUM+1
        sec
        lda     bl_len
        sbc     bl_n
        sta     bl_len
        lda     bl_len+1
        sbc     bl_n+1
        sta     bl_len+1
        jmp     @next
@none:  bit     bl_op
        jpl     in_past                 ; (lsav_panic closes the file)
        jsr     wr_wait
        jmp     @next
