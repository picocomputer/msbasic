; ----------------------------------------------------------------------------
; PLAY, SFX and INSTRUMENT are the sound code (snd.asm),
; the asset dialect-<label>z, which the first PLAY, SFX or INSTRUMENT
; reads (snd_need) into the page cache's top frames, from its first page
; up to HEADER (msbasic.asm, the overlay sound). A mode's drawing code takes the first frames
; (gfx.asm SCREEN), so the two never meet, and either may come first. The
; instruments are read with it, straight into XRAM (ROM:dialect-gm,
; system.inc SYS_MODE_XRAM, xram.asm XR_GM).
;
; RUN, NEW, CLEAR, LOAD and a changed line drop it all (snd_drop, from
; CLEARC, program.asm): the OPL2 unmapped, which resets the chip and cuts
; every note, and the frames back; the next read starts again from the
; standard instruments and settings. CHAIN keeps it, as it keeps a
; mode's code. A dialect switch comes only after one of those (NEW
; DIALECT's NEW, LOAD's; CHAIN can't switch, dialect.asm), so g_shut
; (tick.asm) needs no unmap of its own.
;
; Here: the statements' stub, snd_need and snd_drop; PLAY(n)'s is in
; float.asm (PLAY_FN). ON PLAY,
; PLAY ON, OFF and STOP read nothing (events.asm, tick.asm). The tick calls
; the sound code each frame while it is read (tick.asm, snd_on).
; ----------------------------------------------------------------------------

.segment HEADER

; ----------------------------------------------------------------------------
; PLAY, SFX and INSTRUMENT: the sound code read, then its statement,
; through its table (snd.asm SND_STMTS) with X the statement's place there.
; PLAY_STMT is entered from TIMER_STMT (events.asm) with TXTPTR after PLAY;
; the others from NEWSTT. The sound code takes its first character again
; (CHRGOT).
; ----------------------------------------------------------------------------
SFX_STMT:
        ldx     #SND_SFX
        .byte   $2C             ; BIT abs: skips the LDX
INSTR_STMT:
        ldx     #SND_INSTR
        .byte   $2C
PLAY_STMT:
        ldx     #SND_PLAY
        phx                     ; on into snd_need

; ----------------------------------------------------------------------------
; snd_need — the sound code and the instruments read, once (snd_on).
; Its frames, from its first page up (sound.start) to HEADER, are emptied
; and taken from the clock (pg_hi down), as SCREEN takes a mode's, and
; CHRGET's page is brought back (txt_pg); none when it fits in the part
; of a page under HEADER that is no frame. A capped cache (CACHE_FRAMES) lies under the sound code: no
; frames, no check. Then ROM:dialect-<label>z into them, and its
; SND_INIT, which reads ROM:dialect-gm into XRAM and sets the chip. When
; either asset can't be read, the frames go back and the error is the
; file system's (ria_error's). Then the statement, whose place is pushed.
; ----------------------------------------------------------------------------
snd_need:
        bbs0    snd_on,@go
.if CACHE_FRAMES == 0
        ldx     #>sound.start   ; pg_hi from HEADER's page down to the
        stx     pg_hi           ; sound code's first
        lda     #>(MEMTOP + 1)
        jsr     fr_empty        ; (paging.asm)
        ldy     TXTPG           ; CHRGET's page, back in a frame
        jsr     txt_pg
.end
        lda     #'z'            ; ROM:dialect-<label>z
        sta     snd_in          ; (not 0) the sound is there from here on
        sta     RIA_XSTACK
        lda     #'0' + DIALECT
        sta     RIA_XSTACK
        lda     #SYS_MODE_ASSET
        jsr     SYS_LOAD        ; (C=1: it did not open)
        bcs     snd_err
        jsr     SND_INIT        ; (snd.asm: the instruments; C=1: not)
        bcs     snd_err
        inc     snd_on          ; (0 to 1) the tick calls it from now
@go:    plx
        jmp     (SND_STMTS,x)
snd_err: jsr     snd_back
        jmp     ria_error        ; (file.asm)
.if CACHE_FRAMES
.assert FR_FIRST + CACHE_FRAMES <= >sound.start, "snd_need: a capped cache must lie under the sound code"
.end

; ----------------------------------------------------------------------------
; snd_drop — CLEARC's (program.asm), but not while CHAIN reads its file:
; the sound dropped, if it is read. snd_on goes first, so the tick no
; longer calls the sound code (one store: the tick sees 1 or 0). A, X, Y
; changed.
; snd_back — the sound code's frames back to the clock: pg_hi back to
; HEADER's page, as init_done set it (init.asm; a capped cache never
; moved), and snd_in to 0: the sound is gone. A changed.
; ----------------------------------------------------------------------------
snd_drop:
        bbr0    snd_on,snd_rts
        stz     snd_on
        jsr     SND_DROP
snd_back:
        stz     snd_in
.if CACHE_FRAMES == 0
        lda     #>(MEMTOP + 1)
        sta     pg_hi
.end
snd_rts: rts
