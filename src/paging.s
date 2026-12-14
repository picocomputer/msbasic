.segment "CODE"

; ----------------------------------------------------------------------------
; THE PAGER: BASIC's paged 64 KB working memory.
;
; The working memory is 64 KB, kept in SAVE:basic.tmp (swap_fd, opened by
; header.s swap_open). It is in 256-byte pages; a page is brought into a
; RAM frame when it is used, and goes back to the file when the frame is
; wanted for another. The five tables at $0400-$08FF (ram.s) say where
; each page is:
;   PG2FR    page -> its frame (a RAM page's high byte); 0: not in RAM.
;   FR2PG    frame -> its page. For a frame of the clock's, 0 is empty
;            and 1 lent out (pg_borrow): pages 0 and 1 never use one.
;   PGUSED   page -> not 0: used since the clock last passed it.
;   PGSLOT   page -> its slot in basic.tmp (the file offset / 256).
;   PGSTATE  page -> 0 when its slot holds the page as it is; not 0 when
;            the slot is stale: the frame has been written since (MAPW),
;            or the page was never written at all and reads as zeros (a
;            fresh page, PG_FRESH). A stale page in RAM is written out
;            when it leaves; a fresh one not in RAM is read as zeros.
; Used and stale are kept by page, not by frame, so the lookups (MAPR and
; MAPW, macros.s) mark them with plain stores and keep X and Y.
;
; Pages 0 and 1 are INBUF and KBUF, in frames $02 and $03 for good: the
; clock never takes those frames, so they are never written out or read.
; A pointer whose high byte is 0 or 1 is a text address there, or, for a
; value or a string descriptor, zero page or the stack as it is: pg_vr
; and pg_vw leave it alone.
;
; The clock (pg_victim) takes frames pg_lo up to pg_hi: from TXTTAB to
; the image while INIT runs, then up to HEADER (init_done), or
; CACHE_FRAMES of them (defines.s). It passes by the pinned frames (PIN0
; to PIN2) and the lent ones, gives a used page a second chance, and
; stops BASIC (pg_stuck) when no frame can be had at all, which is a
; bug: with at least 4 frames and 3 pins, one is always there unless
; frames are lent.
;
; For now (while the paged memory is built), the identity map: each page
; of program memory, TXTTAB to MEMTOP, is in the frame of the same
; number, so a 64 KB address is the same RAM address and the code that
; does no lookup yet works as before. Program text (text.s) looks its
; pages up; nothing may look up a page outside program memory (or 0 and
; 1), which would take a frame from the identity map.
; ----------------------------------------------------------------------------

; pg_r — MAPR as a subroutine; pg_w — MAPW. pg_vr and pg_vw — the same
; for the address of a value or a string descriptor: a page below 2 is
; zero page or the stack, given back as it is (X kept).
pg_vr:  cmp     #2
        bcc     pg_rts
pg_r:   MAPR
pg_rts: rts

pg_vw:  cmp     #2
        bcc     pg_rts
pg_w:   MAPW
        rts

; pg_miss — page X is not in RAM (MAPR's and MAPW's slow path): take a
; frame from the clock and bring the page into it. Out: A = the frame,
; X = the page. Y kept.
pg_miss:
        phy
        phx
        jsr     pg_victim
        plx
        jsr     pg_load
        ply
        rts

; pg_load — bring page X into the empty frame A: read from its slot, or
; zeros for a fresh page (which stays stale, so its zeros are written
; when it leaves). Out: A = the frame, X = the page. Y changed.
pg_load:
        sta     PG2FR,x
        tay
        txa
        sta     FR2PG,y
        lda     PGSTATE,x
        beq     pg_in
        sty     @zero+2
        lda     #0
        tay
@zero:  sta     $FF00,y           ; (the frame, set above)
        iny
        bne     @zero
        lda     PG2FR,x
        rts

; pg_in — read page X from its slot into its frame. Out: A = the frame,
; X kept. Y changed.
pg_in:
        lda     PG2FR,x
        sta     @put+2
        jsr     pg_seek
        lda     #>256             ; the count, high byte first
        sta     RIA_XSTACK
        stz     RIA_XSTACK
        lda     #RIA_OP_READ_XSTACK
        jsr     pg_xfer
.if PAGER_TEST
        inc     pgt_reads
.endif
        ldy     #0
@get:   lda     RIA_XSTACK        ; the first byte is on top
@put:   sta     $FF00,y           ; (the frame, set above)
        iny
        bne     @get
        lda     PG2FR,x
        rts

; pg_out — write frame A, which holds page X, to the page's slot; the
; slot then holds it (PGSTATE 0). X kept; A and Y changed.
pg_out:
        sta     @get+2
        jsr     pg_seek
        ldy     #0
@put:   dey                       ; the last byte first, so the first is
@get:   lda     $FF00,y           ; on top (the frame, set above)
        sta     RIA_XSTACK
        tya
        bne     @put
        lda     #RIA_OP_WRITE_XSTACK
        jsr     pg_xfer
.if PAGER_TEST
        inc     pgt_writes
.endif
        stz     PGSTATE,x
        rts

; pg_seek — move basic.tmp to page X's slot, unless it is there already
; (swap_pos). X and Y kept. A failure ends BASIC. A slot from $80 up is
; past 32 KB, where X's sign (RIA_SPIN's N) is set, so a failure, -1, is
; told by RIA_SREG+1's sign.
pg_seek:
        lda     PGSLOT,x
        cmp     swap_pos
        beq     @rts
        sta     swap_pos
        stz     RIA_XSTACK        ; the offset, slot * 256, high byte first
        stz     RIA_XSTACK
        sta     RIA_XSTACK
        stz     RIA_XSTACK
        lda     #2                ; SEEK_SET (cc65's)
        sta     RIA_XSTACK
        lda     #RIA_OP_LSEEK_CC65
        phx
        jsr     pg_call
        plx
.if PAGER_TEST
        inc     pgt_seeks
.endif
        bit     RIA_SREG+1
        bmi     pg_fail
@rts:   rts

; pg_xfer — run RIA operation A, a read or write of 256 bytes, on
; basic.tmp; it must move all of them. X and Y kept. Anything else ends
; BASIC: -1 with the OS's error; a part with "Device I/O error" (errno
; 0), after the part read is dropped.
pg_xfer:
        phx
        jsr     pg_call
        cpx     #>256
        bne     @short
        cmp     #<256
        bne     @short
        inc     swap_pos          ; past the slot ($FF wraps to 0: not
        plx                       ; known)
        rts
@short: inx
        beq     pg_fail           ; -1: the OS's error
        ria_zxstack
        lda     #0
        tay
        jmp     fatal_errno
pg_fail:
        jmp     fatal_os

; pg_call — run RIA operation A on swap_fd. Out: RIA_SPIN's A and X. Y
; kept.
pg_call:
        pha
        lda     swap_fd
        sta     RIA_A
        pla
        jmp     o6_call

; pg_victim — the clock: find a frame for a page and empty it. The hand
; moves on from the frame it last took; a frame pinned or lent is passed
; by; a page used since the hand last came is given a second chance (its
; mark cleared); the first frame that is empty, or whose page has no
; mark, is taken: its page leaves (pg_drop). Out: A = the frame, empty.
; X and Y changed. Each frame that can be taken is found within two
; rounds, so a third round means there is none: pg_stuck.
pg_victim:
        ldy     #3                ; the rounds begun, counted down
@next:  ldx     pg_hand
        inx
        cpx     pg_hi
        bcc     @at
        dey
        beq     pg_stuck
        ldx     pg_lo
@at:    stx     pg_hand
        cpx     PIN0
        beq     @next
        cpx     PIN1
        beq     @next
        cpx     PIN2
        beq     @next
        lda     FR2PG,x
        beq     @take             ; empty
        cmp     #1
        beq     @next             ; lent
        tax
        lda     PGUSED,x
        beq     @old
        stz     PGUSED,x          ; a second chance
        bra     @next
@old:   lda     pg_hand
        jsr     pg_drop
@take:  lda     pg_hand
        rts

; pg_drop — page X leaves frame A: written to its slot first when the
; slot is stale. The frame is then empty. A and Y changed; X kept.
pg_drop:
        ldy     PGSTATE,x
        beq     @gone
        jsr     pg_out
@gone:  ldy     PG2FR,x
        lda     #0
        sta     FR2PG,y
        stz     PG2FR,x
        rts

; pg_stuck — the clock found no frame: every one is pinned or lent. A
; bug, so BASIC says so and ends, as fatal_os does (header.s).
pg_stuck:
        jsr     CRDONZ
        lda     #<pg_stuck_msg
        ldy     #>pg_stuck_msg
        jsr     STROUT
        jmp     fatal_end
pg_stuck_msg:
.if DIALECT = 4
        .byte   "?INTERNAL ERROR: NO FRAME FREE", 0
.else
        .byte   "Internal error: no frame free", 0
.endif

; pg_borrow — lend a frame out of the cache (file.s FILES, KILL and
; NAME; text.s ln_ram): the clock empties one, as for a page, and then
; passes it by till pg_give. Out: A = the frame. X and Y changed.
pg_borrow:
        jsr     pg_victim
        tax
        lda     #1                ; lent
        sta     FR2PG,x
        txa
        rts

; pg_give — frame A, lent by pg_borrow, comes back to the cache, empty.
; X changed.
pg_give:
        tax
        stz     FR2PG,x
        rts

; pg_free — page X is given up (a region that shrinks): it loses its
; frame, unwritten, and is fresh again, zeros. A and Y changed; X kept.
pg_free:
        ldy     PG2FR,x
        beq     @out
        lda     #0
        sta     FR2PG,y
        stz     PG2FR,x
@out:   stz     PGUSED,x
        lda     #PG_FRESH
        sta     PGSTATE,x
        rts

; pg_up — a region move: the run of pages A to X (X included) turns by
; Y places (1 up to fewer than the run has): each page moves up Y
; pages, and the top Y wrap round to the bottom of the run. Nothing is
; copied: the page tables are rewritten, and FR2PG follows. A frame
; keeps its RAM, so a pinned pointer stays good. pg_down turns the run
; the other way. The run is pages 2 and up (pages 0 and 1 never move).
; A, X and Y changed.
pg_up:
        jsr     pm_set
@turn:  ldx     pm_hi             ; the top page's entries, kept
        jsr     pm_push
@move:  cpx     pm_lo
        beq     @bottom
        lda     PG2FR-1,x
        sta     PG2FR,x
        lda     PGUSED-1,x
        sta     PGUSED,x
        lda     PGSLOT-1,x
        sta     PGSLOT,x
        lda     PGSTATE-1,x
        sta     PGSTATE,x
        dex
        bra     @move
@bottom:
        jsr     pm_pull           ; go to the bottom
        dec     pm_k
        bne     @turn
        bra     pm_fix

pg_down:
        jsr     pm_set
@turn:  ldx     pm_lo             ; the bottom page's entries, kept
        jsr     pm_push
@move:  cpx     pm_hi
        beq     @top
        lda     PG2FR+1,x
        sta     PG2FR,x
        lda     PGUSED+1,x
        sta     PGUSED,x
        lda     PGSLOT+1,x
        sta     PGSLOT,x
        lda     PGSTATE+1,x
        sta     PGSTATE,x
        inx
        bra     @move
@top:   jsr     pm_pull           ; go to the top
        dec     pm_k
        bne     @turn
; pm_fix — each page of the run that is in RAM: its frame's FR2PG.
pm_fix: ldx     pm_lo
@page:  lda     PG2FR,x
        beq     @next
        tay
        txa
        sta     FR2PG,y
@next:  cpx     pm_hi
        inx
        bcc     @page
        rts

pm_set: sta     pm_lo
        stx     pm_hi
        sty     pm_k
        rts

; pm_push — page X's entries into pm_keep; pm_pull — them back, to page
; X. X kept.
pm_push:
        lda     PG2FR,x
        sta     pm_keep
        lda     PGUSED,x
        sta     pm_keep+1
        lda     PGSLOT,x
        sta     pm_keep+2
        lda     PGSTATE,x
        sta     pm_keep+3
        rts
pm_pull:
        lda     pm_keep
        sta     PG2FR,x
        lda     pm_keep+1
        sta     PGUSED,x
        lda     pm_keep+2
        sta     PGSLOT,x
        lda     pm_keep+3
        sta     PGSTATE,x
        rts

; pg_init — set the tables up for a fresh basic.tmp (swap_open's end):
; every page fresh, in the slot of its own number, and none pinned;
; pages 0 and 1 in frames $02 and $03 (INBUF1's and KBUF's pages); and
; the identity map: each page of program memory, TXTTAB to MEMTOP, in
; its own frame, stale (RAM is its only copy). The clock's range is
; COLD_START's and init_done's. A, X changed.
pg_init:
        ldx     #0
@all:   stz     PG2FR,x
        stz     FR2PG,x
        stz     PGUSED,x
        txa
        sta     PGSLOT,x
        lda     #PG_FRESH
        sta     PGSTATE,x
        inx
        bne     @all
        lda     #>INBUF1
        sta     PG2FR
        lda     #>KBUF
        sta     PG2FR+1
        lda     #1
        sta     FR2PG + (>KBUF)   ; (page 0's, at FR2PG + (>INBUF1), is 0)
        ldx     #FR_FIRST
@id:    txa
        sta     PG2FR,x
        sta     FR2PG,x
        inx
        cpx     #(>MEMTOP) + 1
        bne     @id
        stz     PIN0
        stz     PIN1
        stz     PIN2
        stz     swap_pos          ; not known
.if PAGER_TEST
        ldx     #pgt_cross - pgt_lo
:       stz     pgt_lo,x
        dex
        bpl     :-
.endif
        rts

; init_done — start-up is over: its code, below HEADER, is free, and the
; clock may take its pages. Every way out of INIT comes here first.
; pg_limit — the clock's frames end below frame A (fewer with
; CACHE_FRAMES). A changed.
init_done:
        lda     #>(MEMTOP + 1)
pg_limit:
.if CACHE_FRAMES
        cmp     #FR_FIRST + CACHE_FRAMES
        bcc     :+
        lda     #FR_FIRST + CACHE_FRAMES
:
.endif
        sta     pg_hi
        rts

; pg_shift — the pages A up to X (not included) move rg_k pages (signed,
; not 0): up into free pages, or down over pages given up (region.s
; rg_mv). With the identity map (PG_IDENTITY, defines.s) their bytes are
; copied, so each page stays in the frame of its number; else the page
; tables turn (pg_up, pg_down): nothing is copied, and a pinned frame
; keeps its page. A, X and Y changed.
pg_shift:
        sta     sh_lo
        stx     sh_hi
        cmp     sh_hi
        beq     @rts            ; no pages
.if PG_IDENTITY
        bit     rg_k
        bmi     @down
        ldx     sh_hi           ; up: from the top page down
@up:    dex
        txa
        clc
        adc     rg_k
        jsr     pg_cpy
        cpx     sh_lo
        bne     @up
@rts:   rts
@down:  ldx     sh_lo           ; down: from the bottom page up
@dn:    txa
        clc
        adc     rg_k
        jsr     pg_cpy
        inx
        cpx     sh_hi
        bne     @dn
        rts
; pg_cpy — RAM page X copied to RAM page A. X kept; A and Y changed.
pg_cpy:
        sta     @put+2
        stx     @get+2
        ldy     #0
@get:   lda     $FF00,y         ; (the pages, set above)
@put:   sta     $FF00,y
        iny
        bne     @get
        rts
.else
        bit     rg_k
        bmi     @down
        lda     sh_hi           ; up: the run sh_lo to sh_hi - 1 + k
        clc                     ; turns up k
        adc     rg_k
        dec     a
        tax
        lda     sh_lo
        ldy     rg_k
        jmp     pg_up
@down:  lda     #0              ; down: the run sh_lo + k to sh_hi - 1
        sec                     ; turns down -k
        sbc     rg_k
        tay
        ldx     sh_hi
        dex
        lda     sh_lo
        clc
        adc     rg_k
        jmp     pg_down
@rts:   rts
.endif

; pg_rel — the pages A up to X (not included) are given up: a region
; has shrunk. With the identity map nothing happens (each keeps its
; frame, whose bytes the code that does no lookup yet may still use);
; else each is fresh again and loses its frame (pg_free). A, X and Y
; changed.
pg_rel:
.if !PG_IDENTITY
        sta     sh_lo
        stx     sh_hi
        ldx     sh_lo
@p:     cpx     sh_hi
        bcs     @rts
        jsr     pg_free
        inx
        bra     @p
@rts:
.endif
        rts
