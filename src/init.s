.segment "INIT"

.import __CHRGET_LOAD__, __CHRGET_SIZE__

COLD_START:
        ; The loader jumps here, the first byte of the image, whenever
        ; this dialect starts, with A = why (SYS_MODE_*, system.inc) and
        ; X = the program file's fd for SYS_MODE_LOAD and SYS_MODE_RUN.
        ; HEADER's warm shim does the same setup on every later reset,
        ; once we rewrite $FFFC below.
        sta init_mode
        stx init_fd
        ldx #STACK_TOP
        txs
        stx SAVSTK                ; an error goes back to this stack
        cld

        ; CHRGET runs in zero page; the image carries a copy.
        ldx #<(__CHRGET_SIZE__ - 1)
:       lda __CHRGET_LOAD__,x
        sta CHRGET,x
        dex
        bpl :-

        ; The zero-page variables that were 0 in the loaded image start
        ; at 0, as they did there, and so do buf_clr's in BUFFERS
        ; (zeropage.s); before ria_init_io, which sets strtop and
        ; tty_width.
        ldx #zp_clr_end-zp_clr
:       stz zp_clr-1,x
        dex
        bne :-
        ldx #buf_clr_end-buf_clr  ; and their colder fellows, moved out
:       stz buf_clr-1,x           ; to BUFFERS
        dex
        bne :-

        jsr ria_init_io           ; also sets the caps mode and width

        ; CURLIN+1 = $FF marks direct mode; otherwise error handling
        ; would print bogus line numbers from ZP garbage on cold boot.
        lda #$FF
        sta CURLIN
        sta CURLIN+1
        stz ERRNUM                ; ERR; CLEARC (from SCRTCH) does the rest
.if DIALECT = 5
        stz ovf_mode
.endif

        lda #$03
        sta DSCLEN

        stz SHIFTSIGNEXT
        stz LASTPT+1
        lda #$FF              ; no PRINT # under way (file.s)
        sta CURDVC
        stz Z14
        stz POSX
        stz lsav_fd
        stz auto_run          ; auto-load/RUN state machine (see loadsave.s)
        ldx #TEMPST
        stx TEMPPT

        ; The line editor holds 255 characters. The OS default is 254,
        ; room for a C program's newline; BASIC never stores the
        ; newline, so INBUF takes 255 and its zero.
        ldx #255
        lda #RIA_ATTR_RLN_LENGTH
        jsr ria_attr_set

        ; Seed RND from the OS (RIA_ATTR_LRAND, 31 random bits), so a
        ; program that never seeds does not repeat (rnd.s).
        lda #RIA_ATTR_LRAND
        sta RIA_A
        lda #RIA_OP_ATTR_GET
        sta RIA_OP
        jsr RIA_SPIN
.if DIALECT = 5
        ; The top two bytes of RND's start value, which CLEARC (from
        ; SCRTCH) puts in RNDSEED.
        sta rnd_start
        stx rnd_start+1
.else
        ; RNDSEED is 4 bytes of FP: exponent + 3-byte mantissa. Set
        ; exponent $80 for a well-formed value; the RND step below
        ; normalizes. Bit 7 of mantissa byte 1 is the sign bit in
        ; storage, so use RIA_SREG+1 there: lrand masks 0x7FFFFFFF, so
        ; that byte's high bit is zero (positive). The other two bytes
        ; carry random bits with no sign-position constraint.
        sta RNDSEED+2
        stx RNDSEED+3
        lda RIA_SREG+1
        sta RNDSEED+1
        lda #$80
        sta RNDSEED

        ; Step the generator once (RND with a positive argument) so
        ; RNDSEED holds normalized algorithm output rather than raw
        ; entropy bits. Needs SHIFTSIGNEXT = 0 (set above; FADD's
        ; shift path sign-extends from it); only FAC's sign matters.
        lda #$80
        sta FAC
        stz FACSIGN
        jsr RND
.endif

        stz __TXTTAB_START__  ;synthetic "previous-line terminator"
        jsr SCRTCH            ; falls through to CLEARC, which sets FRETOP

        ; ZP and program-memory pointers are now valid, so HEADER's
        ; warm shim can take over. Hand future hardware resets to it.
        lda #<WARM_START
        sta $FFFC
        lda #>WARM_START
        sta $FFFD

        ; The banner: what this is, which build, which dialect, and the
        ; memory free.
        ; init_puts, not STROUT: these texts lie where KBUF will be, and
        ; STROUT would copy them into string space, which starts just
        ; below KBUF, over this code. Nothing here may take string space.
        lda #<QT_BANNER
        ldy #>QT_BANNER
        jsr init_puts
        lda #<dialect_self
        ldy #>dialect_self
        jsr init_puts
        lda #<QT_BANNER_END
        ldy #>QT_BANNER_END
        jsr init_puts

        lda #>(MEMTOP - __TXTTAB_START__ - 3)
        sta FAC+1
        lda #<(MEMTOP - __TXTTAB_START__ - 3)
        sta FAC+2
        ldx #$90
        sec
        jsr FLOAT2
        ldy #$00
        jsr FOUT1                 ; no STROUT: it would copy FOUTBUF into
        jsr init_puts             ; string space, over this code
        lda #<QT_BYTES_FREE
        ldy #>QT_BYTES_FREE
        jsr init_puts

        ; Started by a switch: NEW DIALECT starts empty, and a LOAD or RUN
        ; that met another dialect's line goes on reading its file here.
        lda init_mode
        beq @boot
        cmp #SYS_MODE_LOAD
        bcs @continue_load
        jmp RESTART
@continue_load:
        ; carry set: SYS_MODE_LOAD (2) or SYS_MODE_RUN (3)
        and #$01                  ; 1 for RUN
        sta auto_run
        lda init_fd
        sta lsav_fd
        stz TEMP1                 ; lsav_load_chrin's per-line count
        stz lsav_first            ; the dialect line has been read
        lda #<lsav_load_chrin
        sta getln_vec
        lda #>lsav_load_chrin
        sta getln_vec+1
        jmp L2351
@boot:

        ; Pull argv into INPUTBUFFER for parsing. The OS argv blob
        ; starts with a 2-byte offset table (offset_to_argv0,
        ; offset_to_argv1, …) null-terminated, followed by
        ; null-terminated string data; offsets are relative to the
        ; start of the blob, so an absolute pointer is INPUTBUFFER +
        ; offset. Bytes past the pushed count short-stack to 0, so
        ; a short argv just zero-fills trailing offset slots.
        lda #RIA_OP_ARGV
        sta RIA_OP
        jsr RIA_SPIN
        ldy #$00
@argv_pop:
        lda RIA_XSTACK
        sta INBUF,y
        iny
        bne @argv_pop
        ria_zxstack

        ; Walk argv[1..]: -d<label> picked this dialect in the boot ROM
        ; and is skipped here; the first other argument is the file to
        ; LOAD+RUN.
        stz DEST                  ; DEST = first filename pointer (0 = none)
        stz DEST+1
        ldy #$02                  ; Y walks the offset table at INPUTBUFFER
@argv_loop:
        lda INBUF,y
        sta INDEX
        iny
        lda INBUF,y
        sta INDEX+1
        iny
        ; null entry → end of table
        lda INDEX
        ora INDEX+1
        beq @argv_done
        ; offset → absolute pointer
        clc
        lda INDEX
        adc #<INBUF
        sta INDEX
        lda INDEX+1
        adc #>INBUF
        sta INDEX+1

        phy                       ; save loop Y across the (INDEX),y reads
        ldy #$00
        lda (INDEX),y
        cmp #'-'
        bne @argv_filename
        iny
        lda (INDEX),y
        ora #$20                  ; -d or -D
        cmp #'d'
        beq @argv_next

@argv_filename:
        lda DEST+1                ; first non-flag wins
        bne @argv_next
        lda INDEX
        sta DEST
        lda INDEX+1
        sta DEST+1

@argv_next:
        ply
        bra @argv_loop

@argv_done:
        ; If a filename was found, push it and auto-load. Without one,
        ; ROM:AUTORUN.BAS is loaded when the ROM has it, and DEST stays
        ; 0 so a failed open is not an error.
        lda DEST+1
        bne @argv_named
        lda #<QT_AUTORUN
        sta INDEX
        lda #>QT_AUTORUN
        sta INDEX+1
        bra @argv_push_name
@argv_named:
        lda DEST
        sta INDEX
        lda DEST+1
        sta INDEX+1
@argv_push_name:

        ; Push filename ((INDEX) string) to xstack in reverse.
        ; OS-side terminator short-stacks to 0.
        ldy #$00
@argv_strlen:
        lda (INDEX),y
        beq @argv_open
        iny
        bne @argv_strlen
@argv_open:
        tya                       ; empty filename (Y=0) → skip
        beq @argv_skip_load
@argv_push:
        dey
        lda (INDEX),y
        sta RIA_XSTACK
        tya
        bne @argv_push

        lda #O_RDONLY
        jsr ria_open
        bcs @argv_open_failed     ; same path as a typed LOAD failure
        sta lsav_fd
        stz TEMP1                 ; lsav_load_chrin's per-line byte
                                  ; counter; must start at 0 (see
                                  ; loadsave.s)
        lda #$01
        sta lsav_first            ; a dialect line may come first

        ; Hook GETLN to lsav_load_chrin and arm the auto-run state
        ; machine. RESTART → L2351 → INLIN feeds program lines from
        ; the file; on EOF, lsav_load_chrin emits "RUN\r" so the
        ; program kicks off automatically.
        lda #<lsav_load_chrin
        sta getln_vec
        lda #>lsav_load_chrin
        sta getln_vec+1
        lda #$01
        sta auto_run
@argv_skip_load:
        jmp RESTART
@argv_open_failed:
        lda DEST+1                ; no autorun asset is not an error
        beq @argv_skip_load
        jmp os_error              ; the file named to run won't open

; init_puts — print the text at (A,Y), ended by a NUL, with no string
; descriptor.
init_puts:
        sta INDEX
        sty INDEX+1
        ldy #0
:       lda (INDEX),y
        beq :+
        jsr OUTDO
        iny
        bne :-
:       rts

QT_AUTORUN:
        .byte   "ROM:AUTORUN.BAS", 0

init_mode:                    ; A and X from the loader
        .byte   0
init_fd:
        .byte   0

.include "version.inc"        ; BASIC_VERSION, made by the build

.if DIALECT = 4
QT_BANNER:
        .byte   "PICOCOMPUTER BASIC ", BASIC_VERSION_UPPER, CR, LF
  .if DOUBLES
        .byte   "MICROSOFT BASIC 4 COMPATIBLE WITH SINGLES AND DOUBLES ("
  .else
        .byte   "MICROSOFT BASIC 4 COMPATIBLE WITH SINGLES ("
  .endif
        .byte   0
QT_BANNER_END:
        .byte   ")", CR, LF, 0
QT_BYTES_FREE:
        .byte   " BYTES FREE", CR, LF, 0
.else
QT_BANNER:
        .byte   "Picocomputer BASIC ", BASIC_VERSION, CR, LF
  .if DOUBLES
        .byte   "Microsoft BASIC 5 compatible with singles and doubles ("
  .else
        .byte   "Microsoft BASIC 5 compatible with singles ("
  .endif
        .byte   0
QT_BANNER_END:
        .byte   ")", CR, LF, 0
QT_BYTES_FREE:
        .byte   " Bytes free", CR, LF, 0
.endif
