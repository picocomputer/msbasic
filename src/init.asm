.segment INIT


COLD_START:
        ; The loader jumps here, the first byte of the image, whenever
        ; this dialect starts, with A = why (SYS_MODE_*, system.inc),
        ; X = the program file's fd for SYS_MODE_LOAD and SYS_MODE_RUN,
        ; and Y = the terminal's cursor row, CSRLIN's: 0 from the boot
        ; ROM, the last dialect's from a switch.
        sty tty_row
        ; First, a reset ends BASIC (header.asm reset_exit): the OS
        ; mounts SAVE:, and so the working memory, only when a program
        ; is launched. Till now the reset vector was here, as the
        ; loader set it.
        ldy #<reset_exit
        sty $FFFC
        ldy #>reset_exit
        sty $FFFD
        sta init_mode
        stx init_fd
        ldx #STACK_TOP
        txs
        stx SAVSTK                ; an error goes back to this stack
        lda #(>XR_HIST)+HIST_N-1  ; the prompt's history is empty
:       jsr hist_ptr              ; (tabcomp.asm: A its page)
        stx RIA_RW0               ; HIST_END
        dec a
        cmp #>XR_HIST
        bcs :-
        cld

        ; CHRGET runs in zero page; the image carries a copy.
        ldx #CHRGETZP.data - 1
:       lda chrget_copy,x
        sta CHRGET,x
        dex
        bpl :-
        stz TXTPG                 ; its cursor in page 0 (INBUF1's,
                                  ; frame $02: chrget.asm), as TXTPTR+1 says
        stz SCN                   ; a scan's low byte: always 0 (ram.asm)

        ; The clock's frames (paging.asm): from FRAMES up to the image
        ; while INIT runs; init_done adds INIT's pages. (The page tables
        ; are set up below, once basic.tmp is open.)
        lda #FR_FIRST
        sta pg_lo
        sta pg_hand
        lda #>STARTUP.start
        jsr pg_limit

        ; The zero-page variables that were 0 in the loaded image start
        ; at 0, as they did there, and so do buf_clr's in BUFFERS
        ; (ram.asm); before tty_width is read, below.
        ldx #zp_clr_end-zp_clr
:       stz zp_clr-1,x
        dex
        bne :-
        scr_all                   ; (the scratch run starts dead: ram.asm)
        ldx #buf_clr_end-buf_clr  ; and their colder fellows, moved out
:       stz buf_clr-1,x           ; to BUFFERS
        dex
        bne :-

        ; CURLIN = $FFFF marks direct mode; otherwise error handling
        ; would print bogus line numbers from ZP garbage on cold boot.
        lda #$FF
        sta CURLIN
        sta CURLIN+1
        stz ERRNUM                ; ERR; CLEARC (from SCRTCH) does the rest
.if DIALECT == 5
        stz ovf_mode
.else
        lda #<NAMBUF              ; dialect 4's names are read there
        sta VARNAM                ; (var.asm name_scan)
        lda #>NAMBUF
        sta VARNAM+1
.end

        lda #$FF              ; no PRINT # under way (file.asm)
        sta CURDVC
        stz POSX
        stz lsav_fd
        stz auto_run          ; auto-load/RUN state machine (see loadsave.asm)
        ldx #TEMPST
        stx TEMPPT

        ; RIA_ERRNO in cc65's numbers, which os_error maps.
        ldx #1
        lda #RIA_ATTR_ERRNO_OPT
        jsr ria_attr_set

        ; The console: tty:, read and written (the LIST pager reads its
        ; keys from it: an O_WRONLY tty: reads nothing), and con:, read.
        ; Output and INKEY$'s keys (the pager's too) are tty:; INLIN
        ; reads con: (con_read). Output works from here (POSX), so a
        ; fatal error below can be printed.
        ldx #3                    ; "tty:"
        jsr o6_push4
        lda #O_RDWR
        jsr ria_open
        jsr tty_set               ; into its operands (macros.asm tty_fd)
        sta out_fd
        ldx #7                    ; "con:"
        jsr o6_push4
        lda #O_RDONLY
        jsr ria_open
        sta con_fd
        ; CHROUT goes to chrout_fd; a line listed into INBUF or measured
        ; swaps it while it runs (program.asm).
        jsr chrout_reset

        ; BASIC's tables in XRAM: the messages, the error words and the
        ; maths' series and constants, and the overlays' code (overlay.asm),
        ; ROM:dialect-<label>y, read
        ; straight there (the loader's SYS_MODE_XRAM; defines.asm XR_TAB),
        ; before anything is printed. They are this dialect's, so every
        ; start reads them, a dialect switch's too. An asset from the ROM
        ; is trusted; should it not open, BASIC can't print its words: it
        ; prints "?" and ends, as the loader does.
        lda #'y'
        sta RIA_XSTACK
        lda #'0' + DIALECT
        sta RIA_XSTACK
        lda #SYS_MODE_XRAM
        jsr SYS_LOAD
        bcc :+
        jsr OUTQUES
        jmp fatal_end
:

        ; Dialect 4 reads typed letters as upper case, as the old
        ; machines did; dialect 5 takes them as typed. Set at every
        ; start: the other dialect may have changed it.
.if DIALECT == 4
        ldx #$01
.else
        ldx #$00
.end
        lda #RIA_ATTR_RLN_CAPS
        jsr ria_attr_set
        ; The line editor holds LINE_MAX (254) characters, which with
        ; the "," before them and the 0 after them fill INBUF's page.
        ldx #LINE_MAX
        lda #RIA_ATTR_RLN_LENGTH
        jsr ria_attr_set

        ; The terminal's width and height, into tty_width and
        ; tty_height (the screen mode sets them). Read here, and again after every change of the
        ; screen (gfx.asm tty_size).
        ; PRINT, the column count, CSRLIN, FILES and the LIST pager use
        ; them.
        jsr tty_size

        ; BASIC's working memory, SAVE:basic.tmp, as swap_fd: made when
        ; it is not there, exactly 64 KB, and hidden and system, so FILES
        ; and KILL pass it by (file.asm FA_HIDSYS). A file of another
        ; length is emptied (O_TRUNC) and grown to 64 KB by a seek past
        ; its end, which fills it with zeros. Any failure ends BASIC
        ; (fatal_os).
        lda #O_RDWR | O_CREAT
        jsr sw_open
        lda #1                    ; its length (cc65's SEEK_END)
        ldx #0                    ; from 0
        jsr sw_seek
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
        bmi @to_fatal_os
        lda #O_RDWR | O_CREAT | O_TRUNC
        jsr sw_open
        lda #2                    ; to 64 KB (cc65's SEEK_SET)
        ldx #1
        jsr sw_seek
@hide:  jsr sw_name
        lda #FA_HIDSYS
        sta RIA_XSTACK            ; the attributes to set,
        sta RIA_A                 ; and the ones to change
        lda #RIA_OP_CHMOD
        jsr o6_call
        bpl @past_fatal_os        ; N: X's sign, -1 on failure
@to_fatal_os:
        jmp fatal_os
@past_fatal_os:

        ; The page tables (paging.asm), for a fresh basic.tmp: every page
        ; fresh, in the slot of its own number, not in RAM, and none
        ; pinned; pages 0 and 1 in frames $02 and $03 (INBUF1's and
        ; KBUF's pages). Every frame of the clock's is empty.
        ldx #0                    ; (PGSLOT in XRAM: paging.asm pg_sl)
        stx RIA_ADDR1
        lda #>XR_SLOT
        sta RIA_ADDR1+1
        lda #1
        sta RIA_STEP1
:       stz PG2FR,x
        stz PGUSED,x
        stx RIA_RW1
        lda #PG_FRESH
        sta PGSTATE,x
        inx
        bne :-
        ldx #$7F                  ; FR2PG's top half is LOWBSS (ram.asm)
:       stz FR2PG,x
        dex
        bpl :-
        lda #>INBUF1
        sta PG2FR
        lda #>KBUF
        sta PG2FR+1
        lda #1
        sta FR2PG + (>KBUF)       ; (page 0's, at FR2PG + (>INBUF1), is 0)
        stz PIN0
        stz PIN1
        stz PIN2
.if PAGER_TEST
        ldx #pgt_nofit - pgt_lo
:       stz pgt_lo,x
        dex
        bpl :-
.end

        ; The fake end of program (GW-BASIC's ENDPRG, program.asm) at
        ; FAKE_END in the 64 KB: ":", then a line's end and a zero link.
        ; String space is below it.
        lda #>FAKE_END
        jsr scn_atw
        ldy #<FAKE_END
        lda #':'
        ldx #3
:       sta (SCN),y
        dex
        bmi :+                    ; (no step past the last: the page
        SCN_INYW                  ; after may be no page)
        lda #0
        bra :-
:

        ; Seed RND from the OS (RIA_ATTR_LRAND, 31 random bits), so a
        ; program that never seeds does not repeat (rnd.asm). This is the
        ; only seeding: nothing sets RND back after start-up.
        lda #RIA_ATTR_LRAND
        jsr ria_attr_get
        ; All of X, GW-BASIC's 24-bit state (rnd.asm): any value is one of
        ; its states, so no step is needed. The low 24 of the 31 bits.
        sta RNDSEED
        stx RNDSEED+1
        lda RIA_SREG
        sta RNDSEED+2

        ; The regions (region.asm), empty, after an empty program;
        ; prog_empty and var_clear then lay them out.
        lda #<(TXTTAB+3)
        sta TXTEND
        lda #>(TXTTAB+3)
        sta TXTEND+1
        jsr sp_reset              ; (gc.asm)
        lda #(>TXTTAB)+1
        sta RBTAB
        sta VARPG
        sta VAREND+1
        sta ARYPG
        sta ARYTAB+1
        sta STREND+1
        sta ARYEND
        stz VAREND
        stz ARYTAB
        stz STREND
        ; The devices (tick.asm): the keyboard, the gamepads and the
        ; tablet in XRAM, for good, before CLEARC reads the tablet's
        ; wheel (tb_init).
        lda #>XR_KEYBOARD
        ldx #<XR_KEYBOARD
        ldy #0
        jsr dv_map
        lda #>XR_GAMEPAD
        ldx #<XR_GAMEPAD
        ldy #2
        jsr dv_map
        lda #>XR_TABLET
        ldx #<XR_TABLET
        ldy #3
        jsr dv_map
        jsr SCRTCH            ; the 0 before line 1 (prog_empty), then
                              ; CLEARC, which empties string space
        ; The tick, on VSYNC and on Ctrl-C (the write to RIA_IRQ clears
        ; what was pending). The interrupts were off till here: from a
        ; reset, or the dialect's g_shut.
.if SCRATCH_CHECK
        lda #<irq_ck          ; (scheck.asm: the tick, checked)
        sta $FFFE
        lda #>irq_ck
        sta $FFFF
.else
        lda #<irq
        sta $FFFE
        lda #>irq
        sta $FFFF
.end
        lda #$C0              ; VSYNC and SIGINT
        sta RIA_IRQ
        cli

        ; The banner: what this is, its version (the build's date and
        ; time), which dialect, and the memory free.
        ; STROUT prints them where they lie, in RAM, with no lookup:
        ; these pages are not frames till init_done.
        lda #<QT_BANNER
        ldy #>QT_BANNER
        jsr STROUT

        jsr fre_sum           ; FRE(0)'s bytes (gc.asm): A high, Y low
        pha
        tya
        tax
        pla
        jsr LINPRTNS
        lda #<QT_BYTES_FREE
        ldy #>QT_BYTES_FREE
        jsr STROUT

        ; Started by a switch: NEW DIALECT starts empty, and a LOAD or RUN
        ; that met another dialect's line goes on reading its file here.
        lda init_mode
        beq @boot
        cmp #SYS_MODE_LOAD
        bcs @continue_load
        jsr init_done
        jmp RESTART
@continue_load:
        ; carry set: SYS_MODE_LOAD (2) or SYS_MODE_RUN (3)
        and #$01                  ; 1 for RUN
        sta auto_run
        lda init_fd
        sta lsav_fd
        ; The dialect line has been read (lsav_first is 0). INBUF is as
        ; the last dialect left it, the file's next bytes from its start
        ; and in_len (zero page, ram.asm) their count: INLIN goes on from
        ; there. The loader and this start-up, till here, touch neither.
        stz in_nx
        lda #$80                  ; LOAD is reading (dialect.asm)
        sta lsav_mode
        jsr init_done
        jmp L2351
@boot:

        ; Pull argv into INBUF1's page, all 256 bytes, for parsing. The
        ; OS argv blob starts with a 2-byte offset table (offset_to_argv0,
        ; offset_to_argv1, …) null-terminated, followed by
        ; null-terminated string data; offsets are relative to the
        ; start of the blob, so an absolute pointer is INBUF1 +
        ; offset. Bytes past the pushed count short-stack to 0, so
        ; a short argv just zero-fills trailing offset slots.
        lda #RIA_OP_ARGV
        sta RIA_OP
        jsr RIA_SPIN
        ldy #$00
@argv_pop:
        lda RIA_XSTACK
        sta INBUF1,y
        iny
        bne @argv_pop
        ria_zxstack

        ; Walk argv[1..]: -d<label> picked this dialect in the boot ROM
        ; and is skipped here; the first other argument is the file to
        ; LOAD+RUN.
        stz DEST                  ; DEST = first filename pointer (0 = none)
        stz DEST+1
        ldy #$02                  ; Y walks the offset table at INBUF1
@argv_loop:
        lda INBUF1,y
        sta INDEX
        iny
        lda INBUF1,y
        sta INDEX+1
        iny
        ; null entry → end of table
        lda INDEX
        ora INDEX+1
        beq @argv_done
        ; offset → absolute pointer
        clc
        lda INDEX
        adc #<INBUF1
        sta INDEX
        lda INDEX+1
        adc #>INBUF1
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
        ; As LOAD does, then RUN: RESTART → L2351 → INLIN reads the
        ; program's lines from the file, and then runs it.
        lda #$80
        sta lsav_mode
        lda #$01
        sta auto_run
        jsr init_done
        jmp lsav_go
@argv_skip_load:
        jsr init_done
        jmp RESTART
@argv_open_failed:
        lda DEST+1                ; no autorun asset is not an error
        beq @argv_skip_load
        jsr init_done
        jmp os_error              ; the file named to run won't open

; ria_open — open the name pushed on the XSTACK (in reverse order; its
; trailing 0 short-stacks) with the O_* flags in A: A = the fd, C=1 when
; it failed. The start-up's own (BASIC's are file.asm f_open).
ria_open:
        sta RIA_A
        lda #RIA_OP_OPEN
        jmp fs_op                 ; (file.asm) C = X's sign: rc<0

; sw_open — open basic.tmp, options A, as swap_fd.
sw_open:
        pha
        jsr sw_name
        pla
        jsr ria_open              ; C=1: it failed
        bcs sw_fatal
        sta swap_fd
        rts

; sw_seek — move swap_fd to X * 64 KB from A (cc65's whence); A, X and
; RIA_SREG = the new place. A failure is -1, the one negative place, so
; RIA_SREG+1's sign tells it: X's (RIA_SPIN's N) is set from 32 KB up.
sw_seek:
        stz RIA_XSTACK            ; the offset, high byte first
        stx RIA_XSTACK
        stz RIA_XSTACK
        stz RIA_XSTACK
        sta RIA_XSTACK            ; whence
        lda swap_fd
        sta RIA_A
        lda #RIA_OP_LSEEK
        jsr o6_call
        bit RIA_SREG+1
        bmi sw_fatal
        rts

sw_fatal:
        jmp fatal_os

; sw_name — push "SAVE:basic.tmp", its last character first.
sw_name:
        ldx #swap_name_end - swap_name - 1
:       lda swap_name,x
        sta RIA_XSTACK
        dex
        bpl :-
        rts

swap_name:
        .byte "SAVE:basic.tmp"
swap_name_end:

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

; init_done — start-up is over: its code, below HEADER, is free, and the
; clock may take its pages. Every way out of INIT comes here first.
; pg_limit — the clock's frames end below frame A (fewer with
; CACHE_FRAMES). A changed.
init_done:
        lda #>(MEMTOP + 1)
pg_limit:
.if CACHE_FRAMES
        cmp #FR_FIRST + CACHE_FRAMES
        bcc :+
        lda #FR_FIRST + CACHE_FRAMES
:
.end
        sta pg_hi
        rts

QT_AUTORUN:
        .byte   "ROM:AUTORUN.BAS", 0

init_mode:                    ; A and X from the loader
        .byte   0
init_fd:
        .byte   0

.segment INITFD
        rts                   ; tty_set's end: every tty_fd is above
chrget_copy:
        .byte   CHRGETZP      ; COLD_START puts it in zero page
.segment INIT

.if DIALECT == 4
QT_BANNER:
        .byte   "PICOCOMPUTER BASIC ", BASIC_VERSION.upper(), CR, LF
        .byte   "MICROSOFT BASIC DIALECT 4", CR, LF, 0
QT_BYTES_FREE:
        .byte   " BYTES FREE", CR, LF, 0
.else
QT_BANNER:
        .byte   "Picocomputer BASIC ", BASIC_VERSION, CR, LF
        .byte   "Microsoft BASIC dialect 5", CR, LF, 0
QT_BYTES_FREE:
        .byte   " Bytes free", CR, LF, 0
.end
