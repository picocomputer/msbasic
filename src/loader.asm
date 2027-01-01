; Dialect loader. It is at the top of RAM, where it stays for as long as
; BASIC runs: its entry, a JMP, is SYS_LOAD, the last 3 bytes of RAM. The
; boot code and every dialect call it there. See system.inc for how to
; call it.
;
; A dialect asset, ROM:dialect-<label>, is a 2-byte load address, low
; byte first, then the image. A real load reads the address into the
; reset vector, the image to that address, and starts it as a reset
; would: a whole new ROM. An asset load reads a dialect's drawing code
; for a mode the same way, and returns; an XRAM load reads its data to
; that address in XRAM, with no copy through RAM. The assets are the
; build's own, so nothing in them is checked.
;
; It uses no RAM outside its own and the stack, and no zero page.

.segment LOADER                         ; (msbasic.asm)

; ------------------------------------------------------------
; load: open ROM:dialect-<label>, the label on the XSTACK; A = the mode,
; X = the fd, Y = the cursor's row. A trial (SYS_MODE_TRIAL) closes it
; again and returns, C=0 when it opened, C=1 when not. An asset load
; (SYS_MODE_ASSET) reads it as a real load does, but leaves the reset
; vector alone, and returns, C=0 when it was read, C=1 when it did not
; open (RIA_ERRNO says why); Y is kept. An XRAM load (SYS_MODE_XRAM)
; returns as an asset load does, its data read to XRAM. A real load does
; not return.
; ------------------------------------------------------------
load:   sta     mode
        cmp     #SYS_MODE_TRIAL         ; C=1: a trial or an asset (the
        pha                             ; open keeps C); the mode
        phx                             ; the fd
        ldx     #prefix_end-prefix-1    ; "ROM:dialect-" over the label
:       lda     prefix,x
        sta     RIA_XSTACK
        dex
        bpl     :-
        lda     #O_RDONLY
        ldx     #open_file.op
        jsr     callx
        bmi     ld_no                   ; N: RIA_SPIN's (its LDX): failed
        sta     fd
        bcc     real
        bit     mode                    ; an asset: read it
        bmi     real
tclose: jsr     close_a                 ; a trial: it opens
        clc
ld_back:
        plx
        pla
        rts
ld_no:  bcs     ld_back                 ; a trial or an asset: it doesn't
                                        ; on into fatal: a real load
; A real load that can't open or read the asset: part of the image may
; be in memory already, so nothing can run. Prints "?" and exits with
; code 1.
fatal:  lda     #'?'
        sta     RIA_XSTACK
        lda     #1                      ; stdout
        ldx     #write_xstack.op
        jsr     callx
        stz     RIA_X                   ; (X is the code's high byte)
        lda     #1
        ldx     #ria_exit.op
        bra     callx                   ; the RIA stops the 6502

real:   lda     #2                      ; the load address
        jsr     read
        bmi     fatal                   ; N: RIA_SPIN's (its LDX)
        lda     RIA_XSTACK
        sta     @store+1
        ldx     RIA_XSTACK
        stx     @store+2
        bit     mode                    ; an asset: the reset vector stays
        bvs     @xram                   ; (V: an asset into XRAM)
        bmi     @chunk
        sta     RESET_VECTOR
        stx     RESET_VECTOR+1
@chunk: lda     #$FF                    ; up to 255 bytes (the count's
        jsr     read                    ; high byte short-stacks to 0)
        bmi     fatal                   ; N: RIA_SPIN's (its LDX)
        tax                             ; (Y, the row, is kept throughout)
        beq     @eof
@byte:  lda     RIA_XSTACK
@store: sta     $FFFF
        inc     @store+1
        bne     :+
        inc     @store+2
:       dex
        bne     @byte
        bra     @chunk
; Into XRAM: one READ_XRAM of the rest, up to $7FFF bytes (api.rst
; READ_XRAM): the address, then the count, each high byte first; RIA_SPIN
; returns once the transfer is done. Then closed, and back.
@xram:  stx     RIA_XSTACK
        sta     RIA_XSTACK
        lda     #$7F
        sta     RIA_XSTACK
        lda     #$FF
        ldx     #read_xram.op
        jsr     readx
        bmi     fatal                   ; N: RIA_SPIN's (its LDX)
@eof:   lda     fd
        bit     mode                    ; an asset: closed, and back
        bmi     tclose
        jsr     close_a
        plx                             ; the fd
        pla                             ; the mode
        jmp     (RESET_VECTOR)          ; the new image, as a reset starts it

; read: read from fd onto the XSTACK, A bytes. readx: the same with the
; operation in X, A the last byte to push. Each returns as RIA_SPIN: A =
; the bytes read, N from its LDX.
read:   ldx     #read_xstack.op
readx:  sta     RIA_XSTACK
        lda     fd: #$00                ; self-modified: the asset's fd
        .byte   $2C                     ; BIT abs: skips the LDX
close_a:
        ldx     #close_file.op
callx:  sta     RIA_A                   ; call X, with RIA_A = A, and wait
        txa
        sta     RIA_OP
        jmp     RIA_SPIN

prefix: .byte   "ROM:dialect-"
prefix_end:

mode:   .byte   0                       ; the mode: bit 7 an asset load,
                                        ; bit 6 into XRAM

; dialect: the dialect that is in, 5 or 4; 0 while there is none. Whoever
; starts a dialect stores its number before the load, so it is true from
; the dialect's first instruction: the boot code, and a dialect that
; switches (dialect.asm). Only a debugger reads it (msbasic.asm, loaded=).
dialect: .byte  0

SYS_LOAD:
        jmp     load

; A dialect that is built by itself has these two as numbers (system.inc).
.assert SYS_LOAD == $FEFD, "SYS_LOAD has moved: every dialect built by itself calls it at $FEFD"
.assert LOADER.start >= $FE37, "the loader has grown: a dialect built by itself ends at $FE37 (system.inc)"
