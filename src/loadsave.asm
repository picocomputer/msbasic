; SAVE writes the program out as plain text — same byte stream LIST
; emits — by redirecting CHROUT (via out_fd) to the save fd and
; listing the program (list_whole).
;
; LOAD, MERGE and CHAIN set lsav_mode, so that the main loop's INLIN
; (inline.asm) reads each line from the file as if the user were typing
; it. NUMBERED_LINE inserts the line and tail-jumps back to L2351, which
; reads the next line, until INLIN finds the file's end, closes it and
; goes back to Ok (RESTART), or runs the program.
;
; Reading lines there sidesteps the fact that NUMBERED_LINE → SETPTRS
; goes through STKINI (which rebases SP to STACK_TOP every line) — that
; makes calling NUMBERED_LINE as a subroutine impossible, so we let
; the existing tail-jump architecture do the work.

.segment CODE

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
; SAVE, LOAD, RUN "file" (with lsav_opt, lsav_open and lsav_ropen), MERGE
; (typed.asm), LIST (program.asm) and the end of CHAIN's file (chain.asm
; chn_ret) are the overlay group OVB (overlay.asm): their code is in XRAM,
; copied to the window to run. Nothing resident may jump, branch or fall
; into it: its labels are private (msbasic.asm).
.segment OVB
ov_save:
        jsr     fs_eval                ; the name (freed in lsav_open)
        ldx     #'A'
        jsr     lsav_opt
.if DIALECT == 5
        beq     @name
        jsr     @name
        jmp     list_stop
.end
@name:  jsr     lsav_open
        jsr     dialect_save_line      ; REM ... dialect <label>

        ; LIST's lines, all of them, through out_fd
        jsr     list_whole
        bra     lsav_close

; lsav_opt — SAVE's ,A and LOAD's ,R: the statement ends here (A = 0,
; Z=1), or with "," and the letter X (A = X, Z=0); else Syntax error.
lsav_opt:
        jsr     CHRGOT
        beq     @rts
        cmp     #','
        bne     @syn
        jsr     CHRGET
.if DIALECT == 5
        jsr     name_step               ; the letter is a name in dialect 5
.end                                    ; (var.asm)
        stx     LINNUM
        cmp     LINNUM
        bne     @syn
        jsr     CHRGET
        bne     @syn
        txa
@rts:   rts
@syn:   jmp     SYNERR                 ; (LOAD: the error closes the file)

; lsav_open — make the file named by fs_desc (fs_eval), empty, and send
; CHROUT to it: SAVE and LIST to a file. The name's temporary is freed
; once the file is open (file.asm f_open); an error frees it with the rest.
lsav_open:
        lda     #O_WRONLY | O_CREAT | O_TRUNC
        jsr     lsav_fopen
        sta     out_fd                 ; redirect CHROUT to the file
        rts

; lsav_close — output back to the terminal, and the file closed, by
; lsav_abort (lsav_fd is not 0 here: lsav_open made it). lsav_fd is
; cleared before a CLOSE failure (failed flush ⇒ truncated file) routes
; through ERROR, so the LOAD-active flag is already down — otherwise
; program.asm's guard would mistake the next direct command for a stray
; non-numbered line. OVB's (SAVE, LIST to a file); BLOAD and BSAVE
; (OVD) have it inline.
lsav_close:
        jsr     lsav_abort
        jmi     os_error               ; flush failed ⇒ file truncated
        rts                            ; (N: lsav_abort's close)
.segment CODE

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
; LOAD is atomic: an error part-way through it
; (a line too long, a bad line number, out of memory, a bad read, a
; direct statement in the file) leaves no program at all, never half of
; one. MERGE keeps the lines it has read.
; ============================================================
lsav_panic:
        lda     lsav_chain             ; a CHAIN: what it kept is lost
        beq     :+                     ; (chain.asm): no variables and no
        stz     lsav_chain             ; strings
        jsr     sp_clear               ; (gc.asm)
        jsr     var_clear
:       bit     lsav_mode              ; LOAD (not MERGE) reading a file?
        bpl     :+
        jsr     prog_empty             ; then no program
:       stz     auto_run
        stz     lsav_mode
        stz     lsav_keep              ; on into lsav_abort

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
        tty_fd  lda
        sta     out_fd
        lda     lsav_fd
        beq     @done
        jsr     ria_close
        stz     lsav_fd                ; STZ: N stays the close's
@done:
        rts

; ============================================================
; LOAD "filename"[,R] and RUN "filename"[,R]
; Open file, clear current program, set lsav_mode, and
; jmp into the interpreter's input loop, which then reads the file's
; lines (INLIN, inline.asm) to its end.
; RUN "filename" is a LOAD that arms auto_run, so the EOF runs it
; as it does for the launch argument. Both close every file once
; the program's file is open, as GW-BASIC does. ,R runs the program and
; keeps the files open (Altair 4.0 manual 2-5c; GW-BASIC's LRUN and
; LOAD, DSKCOM.ASM 296-336: RUNFLG 201 for ,R): lsav_keep tells the RUN
; at the end not to close them. Anything else after the name is a
; Syntax error, found once the file is open, as GW-BASIC finds it.
; ============================================================
.segment OVB
ov_runfile:
        lda     #$01
        .byte   $2C                    ; BIT abs: skips the LDA #0 (it
ov_load:                               ; reads $00A9, zero page)
        lda     #$00
lsav_load:
        pha                            ; auto_run, set once the file is open
        jsr     lsav_ropen
        ldx     #'R'
        jsr     lsav_opt
        sta     lsav_keep              ; ,R: run it, keep the files
        bne     @open
        jsr     close_all_files
        bcc     @open                  ; C: close_all_files's, one failed:
        jmp     close_raise            ; not loaded
@open:  pla
        ora     lsav_keep
        sta     auto_run                ; Z=1: no RUN after it (STA keeps Z)
        bne     :+
        jsr     prog_flush              ; from a program it ends: its keys
:       lda     #$80                    ; go; ,R runs on
        sta     lsav_mode
        jsr     SCRTCH                 ; clear current program
        jmp     lsav_go
.segment CODE
; lsav_go — the end of LOAD, MERGE (typed.asm) and CHAIN (chain.asm), which
; have set lsav_fd and lsav_mode: the file's lines go in through INLIN,
; from the interpreter's input loop. AUTO goes off.
lsav_go:
        jsr     ov_give                ; an overlay's frames (overlay.asm)
        lda     #$01
        sta     lsav_first             ; a dialect line may come first
        stz     in_nx                  ; INBUF holds nothing yet
        stz     in_len
        stz     auto_on
        lda     #$FF                   ; the program's line is done: an error
        sta     CURLIN                 ; from here is the file's
        sta     CURLIN+1
        jmp     L2351                  ; into the interpreter input loop

; lsav_ropen — open the file named by the next expression to read, as
; lsav_fd: LOAD, RUN "file", MERGE and CHAIN. lsav_fopen — open the
; file named by fs_desc with the flags in A, as lsav_fd (A = it). From
; here an error or a Break closes it (lsav_panic, lsav_abort). An OS
; error is raised. Both are OVB's (CHAIN, in OVA, and BLOAD and BSAVE,
; in OVD, have them inline: chain.asm, below).
.segment OVB
lsav_ropen:
        jsr     fs_eval                ; (file.asm)
        lda     #O_RDONLY
lsav_fopen:
        jsr     f_open                 ; (file.asm)
        sta     lsav_fd
        rts
.segment CODE

; ============================================================
; BSAVE "name",address,length and BLOAD "name",address,length (both
; dialects): length bytes of the memory DEF SEG selects
; (XRAM, or RAM with DEF SEG=0, each byte as PEEK and POKE reach it:
; poke.asm seg_rd, seg_wr), from address on. BSAVE makes the file new and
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
; BLOAD and BSAVE are OVD's (overlay.asm; its entry and table there), with
; lsav_fopen and lsav_close (OVB's) inline.
; ============================================================
bl_len          = st_u                  ; the bytes left (2)
bl_op           = st_u+2                ; bit 7: BSAVE
bl_n            = st_u+3                ; the bytes a call moved (2)

.segment OVD
ov_bsave:
        sec
        .byte   $24                     ; BIT zp: skips the CLC
ov_bload:
        clc
        scr_hold SC_BLOAD, st_u, 5
        ror     bl_op
        jsr     fs_eval                 ; the name, kept as a temporary
                                        ; (fs_desc) until the OS has it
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
        pla                             ; DEST: the address; the end,
        sta     DEST                    ; address + length, 65536 at most
        clc
        adc     bl_len
        tax
        pla
        sta     DEST+1
        adc     bl_len+1
        bcc     @fits
        bne     @iq
        txa
        beq     @fits
@iq:    jmp     IQERR
@fits:  lda     #O_RDONLY               ; open it; the name's temporary
        bit     bl_op                   ; freed once the OS has read it
        bpl     :+
        lda     #O_WRONLY | O_CREAT | O_TRUNC
:       jsr     f_open                  ; (lsav_fopen's: file.asm)
        sta     lsav_fd
@next:  lda     bl_len
        ora     bl_len+1
        bne     @more
        jsr     lsav_abort              ; (lsav_close's)
        jmi     os_error
        rts
@more:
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
        lda     (DEST),y
        sta     RIA_XSTACK
        tya
        bne     @push
        ldx     #RIA_OP_WRITE_XSTACK
        bra     @call
@xram:  lda     DEST+1                  ; the address, then the count, each
        sta     RIA_XSTACK              ; high byte first
        lda     DEST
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
        jsr     os_do                   ; (file.asm)
        sta     bl_n
        stx     bl_n+1
        tax                             ; (RAM: all of the count)
        ora     bl_n+1
        bne     :+
        bit     bl_op                   ; none: BLOAD's file has ended;
        jpl     in_past                 ; (lsav_panic closes the file)
        jsr     wr_wait                 ; BSAVE waits, and goes on
:       lda     bl_op                   ; BLOAD to RAM: pull them
        ora     def_seg
        bmi     @on
        ldy     #0
        jsr     rd_cp1                  ; (console.asm)
@on:    clc
        lda     DEST
        adc     bl_n
        sta     DEST
        lda     DEST+1
        adc     bl_n+1
        sta     DEST+1
        sec
        lda     bl_len
        sbc     bl_n
        sta     bl_len
        lda     bl_len+1
        sbc     bl_n+1
        sta     bl_len+1
        jmp     @next
.segment CODE
