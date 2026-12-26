.segment "CODE"

; ----------------------------------------------------------------------------
; THE PAGER: BASIC's paged 64 KB working memory.
;
; The working memory is 64 KB, kept in SAVE:basic.tmp (swap_fd, opened by
; init.s COLD_START). It is in 256-byte pages; a page is brought into a
; RAM frame when it is used, and goes back to the file when the frame is
; wanted for another. Five tables say where each page is, four at
; $0400-$07FF (ram.s) and PGSLOT in XRAM (defines.s XR_SLOT, read by
; pg_sl only on a miss, beside an OS call):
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
;            PG_JUNK: an empty string page (gc.s), neither written nor
;            read nor zeroed, till MAPW makes it stale.
; Used and stale are kept by page, not by frame, so the lookups (MAPR and
; MAPW, macros.s) mark them with plain stores and keep X and Y.
;
; Pages 0 and 1 are INBUF and KBUF, in frames $02 and $03 for good: the
; clock never takes those frames, so they are never written out or read.
; A pointer whose high byte is 0 or 1 is a text address there, or, for a
; value or a string descriptor, zero page or the stack as it is: pg_vr
; and pg_vw leave it alone.
;
; The clock (pg_victim) takes frames pg_lo up to pg_hi: from FRAMES to
; the image while INIT runs, then up to HEADER (init_done), or
; CACHE_FRAMES of them (defines.s). It passes by the pinned frames (PIN0
; to PIN2) and the lent ones and gives a used page a second chance. A
; miss that finds no frame at all stops BASIC (pg_stuck), which is a
; bug: with at least 4 frames and 3 pins, one is always there unless
; frames are lent.
;
; A page of the program's text or the arrays is read with the page after
; it, in one 512-byte read, when the clock can give up a second frame
; (pg_in): the RIA reads 512 bytes in about the time of 256.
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
        .assert * - pg_w = 15, error, "MAPW is not 15 bytes: fix FP_MAPW's bcc (macros.s)"
        rts

; pg_miss — page X is not in RAM (MAPR's and MAPW's slow path): take a
; frame from the clock and bring the page into it. Out: A = the frame,
; X = the page. Y kept.
pg_miss:
.if PAGER_TEST
        lda     SCN                     ; (the test build: SCN's low byte
        beq     :+                      ; must be 0, ram.s)
        jmp     pg_scn_bad
:
.endif
        phy
        phx
        jsr     pg_victim
        bcs     pg_stuck
        plx
        jsr     pg_load
        ply
        rts

; pg_stuck — the clock found no frame: every one is pinned or lent. A
; bug, so BASIC says so and ends, as fatal_os does (header.s).
pg_stuck:
        lda     #pg_stuck_msg-msgs      ; (message.s)
        jsr     msg_nl
        jmp     fatal_end
.if PAGER_TEST
pg_scn_bad:                             ; (the test build: pg_miss)
        jsr     CRDONZ
        lda     #<@msg
        ldy     #>@msg
        jsr     STROUT
        jmp     fatal_end
@msg:   .byte   "Internal error: SCN", 0
.endif

; pg_borrow — lend a frame out of the cache (file.s FILES, KILL and
; NAME; text.s ln_ram): the clock empties one, as for a page, and then
; passes it by till pg_give. Out: A = the frame. X and Y changed.
pg_borrow:
        jsr     pg_victim
        bcs     pg_stuck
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
        cmp     #PG_JUNK          ; a string page's: its old bytes are
        beq     @junk             ; not read (gc.s)
        sty     @zero+2
        lda     #0
        tay
@zero:  sta     $FF00,y           ; (the frame, set above)
        iny
        bne     @zero
@junk:  lda     PG2FR,x
        rts

; pg_in — read page X from its slot into its frame, Y (pg_load). When
; X is in the program's text or the arrays, and so is the page after it,
; which is not in RAM and whose slot holds it and follows X's, that page
; comes too, in the same read, into a frame the clock gives up; with
; none to give up, X comes alone. Out: A
; = X's frame, X kept. Y changed.
pg_in:
        cpx     TXTEND+1          ; the next page is the text's
        bcc     @next
        cpx     ARYPG             ; or the arrays'
        bcc     @one
        txa
        inc     a
        beq     @one              ; page 255: the next would be page 0
        cmp     ARYEND
        bcs     @one
@next:  lda     PGSTATE+1,x
        ora     PG2FR+1,x
        bne     @one
        jsr     pg_sl
        inc     a
        cmp     RIA_RW1           ; (portal 1 stepped on to page X+1's)
        bne     @one
        lda     #1                ; X's frame is lent while the clock
        sta     FR2PG,y           ; looks, so it is not taken; and only a
        phx                       ; frame with nothing to write is (a
        dec     pg_clean          ; guess costs no write)
        jsr     pg_victim
        stz     pg_clean
        plx
        bcs     @one              ; none
        sta     PG2FR+1,x
        sta     PGUSED+1,x        ; a second chance, as any page has
        tay
        txa
        inc     a
        sta     FR2PG,y
        ldy     #2
        bra     @read
@one:   ldy     #1
@read:  lda     PG2FR,x
        sta     @put+2
        jsr     pg_seek
        sty     RIA_XSTACK        ; the count, high byte first
        stz     RIA_XSTACK
        lda     #RIA_OP_READ_XSTACK
        jsr     pg_xfer
.if PAGER_TEST
        inc     pgt_reads
.endif
@page:  phy
        ldy     #0
@get:   lda     RIA_XSTACK        ; the first byte is on top
@put:   sta     $FF00,y           ; (the frame, set above)
        iny
        bne     @get
        ply
        dey
        beq     @done
        lda     PG2FR+1,x         ; the next page's frame
        sta     @put+2
        bra     @page
@done:  ldy     PG2FR,x           ; X's frame is X's (again, if lent)
        txa
        sta     FR2PG,y
        tya
        rts

; pg_sl — A = page X's slot, PGSLOT's entry (in XRAM, XR_SLOT): portal 1
; set to it, step 1, so a second read of RIA_RW1 is page X+1's. X and Y
; kept. pg_sw — page X's slot = A. Y changed; A and X kept. Portal 1 is
; set at each use: the pager may run in the middle of anything.
pg_sl:  stx     RIA_ADDR1
        lda     #>XR_SLOT
        sta     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        lda     RIA_RW1
        rts
pg_sw:  stx     RIA_ADDR1
        ldy     #>XR_SLOT
        sty     RIA_ADDR1+1
        sta     RIA_RW1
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
        iny                       ; one page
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
        jsr     pg_sl
        cmp     #$00              ; self-modified: swap_pos, basic.tmp's
swap_pos = * - 1                  ; position / 256; 0: not known (slot 0
        beq     @rts              ; is page 0's, never read or written)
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

; pg_xfer — run RIA operation A, a read or write of Y pages, on
; basic.tmp; it must move all of them. X and Y kept. Anything else ends
; BASIC: -1 with the OS's error; a part with "Device I/O error" (errno
; 0), after the part read is dropped.
pg_xfer:
        sty     @n+1
        phx
        jsr     pg_call
        cmp     #0                ; whole pages
        bne     @short
@n:     cpx     #$FF              ; (Y, set above)
        bne     @short
        tya                       ; past the slots ($FF wraps to 0: not
        clc                       ; known)
        adc     swap_pos
        sta     swap_pos
        plx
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
        lda     #$FF              ; self-modified: swap_fd, basic.tmp's
swap_fd = * - 1                   ; OS fd (init.s COLD_START opens it)
        sta     RIA_A
        pla
        jmp     o6_call

; pg_victim — the clock: find a frame for a page and empty it. The hand
; moves on from the frame it last took; a frame pinned or lent is passed
; by; a page used since the hand last came is given a second chance (its
; mark cleared); the first frame that is empty, or whose page has no
; mark, is taken: its page leaves (pg_drop); with bit 7 of pg_clean, only
; a page with nothing to write (pg_in's read-ahead). Out: C=0 and A = the
; frame, empty; X and Y changed. Each frame that can be taken is found
; within two rounds, so a third round means there is none: C=1.
; The clock's variables are operands here: pg_hand, the frame it looked
; at last; its frames, pg_lo up to pg_hi, not pg_hi itself; and
; pg_clean.
pg_hand = pg_victim + 3
pg_hi = pg_victim + 6
pg_lo = pg_victim + 13
pg_clean = pg_victim + 40
pg_victim:
        ldy     #3                ; the rounds begun, counted down
@next:  ldx     #$FF              ; self-modified: pg_hand
        .assert * - 1 = pg_hand, error, "pg_hand: not this operand"
        inx
        cpx     #$FF              ; self-modified: pg_hi
        .assert * - 1 = pg_hi, error, "pg_hi: not this operand"
        bcc     @at
        dey
        beq     @rts              ; (C=1)
        ldx     #$FF              ; self-modified: pg_lo
        .assert * - 1 = pg_lo, error, "pg_lo: not this operand"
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
        lda     #$00              ; self-modified: pg_clean. Read-ahead:
        .assert * - 1 = pg_clean, error, "pg_clean: not this operand"
        bpl     :+                ; a page to write is passed by
        lda     PGSTATE,x
        bne     @next
:       lda     PGUSED,x
        beq     @old
        stz     PGUSED,x          ; a second chance
        bra     @next
@old:   lda     pg_hand
        jsr     pg_drop
@take:  lda     pg_hand
        clc
@rts:   rts

; fr_empty — the frames X up to A (not A itself; none when X = A) are
; emptied for code to be read into them (gfx.s SCREEN, sound.s snd_need):
; each page in one leaves it (pg_drop). An empty or lent frame (FR2PG 0
; or 1) is left as it is. The caller takes them from the clock (pg_lo,
; pg_hi), then brings CHRGET's page back (text.s txt_pg), which may have
; been in one. Out: X = A. A and Y changed.
fr_empty:
        sta     @lim+1
        bra     @lim
@fr:    ldy     FR2PG,x         ; the frame's page, if it has one
        cpy     #2
        bcc     @nx
        phx
        phy
        txa
        plx
        jsr     pg_drop         ; page X leaves frame A
        plx
@nx:    inx
@lim:   cpx     #$FF            ; (set above)
        bne     @fr
        rts

; pg_drop — page X leaves frame A: written to its slot first when the
; slot is stale, but not an empty string page's junk (PG_JUNK, gc.s
; sp_junk). The frame is then empty. A and Y changed; X kept.
pg_drop:
        ldy     PGSTATE,x
        beq     pg_gone
        cpy     #PG_JUNK
        beq     pg_gone
        jsr     pg_out
; pg_gone — page X leaves its frame, unwritten. With none, the 0 goes to
; FR2PG's entry for frame 0, which is no frame's. A and Y changed; X
; kept.
pg_gone:
        ldy     PG2FR,x
        lda     #0
        sta     FR2PG,y
        stz     PG2FR,x
        rts

; pg_free — page X is given up (a region that shrinks): it loses its
; frame, unwritten, and is fresh again, zeros. A and Y changed; X kept.
pg_free:
        jsr     pg_gone
        stz     PGUSED,x
        lda     #PG_FRESH
        sta     PGSTATE,x
        rts

; pg_shift — the pages A up to X (not included) move rg_k pages (signed,
; not 0): up into free pages, or down over pages given up (region.s
; rg_mv). Nothing is copied: the run they move in turns (pm_rot), and a
; pinned frame keeps its page. A, X and Y changed.
pg_shift:
        stx     pm_q
        cmp     pm_q
        beq     pm_rts          ; no pages
        bit     rg_k
        bmi     @down
        sta     pm_p            ; up: they and the k free pages above
        txa                     ; change places
        clc
        adc     rg_k
        sta     pm_r
        bra     pm_rot
@down:  stx     pm_r            ; down: the -k pages below and they
        sta     pm_q            ; change places
        clc
        adc     rg_k
        sta     pm_p
; pm_rot — the pages pm_p up to pm_q and pm_q up to pm_r (neither
; included) change places, by three reversals. Nothing is copied: the
; page tables' rows swap (gc.s gc_swap), and FR2PG follows. A frame
; keeps its RAM, so a pinned pointer stays good. Pages 2 and up (pages
; 0 and 1 never move). A, X and Y changed.
pm_rot: lda     #$FF            ; self-modified: pm_p,
pm_p = * - 1
        ldx     #$FF            ; pm_q
pm_q = * - 1
        jsr     pm_rev
        lda     pm_q
        ldx     #$FF            ; and pm_r
pm_r = * - 1
        jsr     pm_rev
        lda     pm_p
        ldx     pm_r
; pm_rev — the pages A up to X (not included), reversed.
pm_a = pm_rev + 5
pm_rev: sta     pm_a
@l:     dex
        cpx     #$FF            ; self-modified: pm_a, its place
        .assert * - 1 = pm_a, error, "pm_a: not this operand"
        beq     pm_rts
        bcc     pm_rts
        ldy     pm_a
        jsr     gc_swap         ; (X kept)
        inc     pm_a
        bra     @l
pm_rts: rts

; pg_rel — the pages A up to X (not included) are given up: a region
; has shrunk. Each is fresh again and loses its frame (pg_free). A, X
; and Y changed.
pg_rel:
        stx     @end
        tax
@p:     cpx     #$FF            ; self-modified: the end
@end = * - 1
        bcs     pm_rts
        jsr     pg_free
        inx
        bra     @p
