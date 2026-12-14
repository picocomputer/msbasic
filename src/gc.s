.segment "CODE"

; ----------------------------------------------------------------------------
; STRING SPACE AND ITS COLLECTOR (the owner's algorithm, 2026-12-14).
;
; String space is the pages sp_lo up to $FF, at the top of the 64 KB. A
; string in it never crosses a page; strings of different lengths share
; a page. SPFREE (ram.s, RAM, read with no lookup) holds each string
; page's free bytes, F: they are all at its bottom, [0, F), and its
; strings fill [F, top), top being 256, or $FC in page $FF (FAKE_END is
; above). F is also where the next string goes: at F less its length.
; 256 free is never kept: a page gets its first string as it is taken,
; a collection gives up the pages it empties, and FRETMP sees to a page
; it empties (string.s).
;
; A new string (GETSPA, string.s) goes in the highest page with room
; for it. If none has room, string space grows down a page into the
; free pages above the arrays (ARYEND up to sp_lo). Only when there is
; none either does BASIC collect (GARBAG), once; then it is Out of
; string space. The search starts at the hint page, sp_hint; sp_bound
; is a bound on F over every page above it, and SPG one for each group
; of 16 pages, so a search passes a group whole when it can.
;
; A collection (GARBAG) always runs to its end: mark (one walk over
; every descriptor: the live bytes of each page), plan (the pages with
; the fewest live bytes, as many as the others have room for, are
; emptied), squeeze (each other page with garbage has its strings packed
; to its top, a window of pages at a time: a walk marks a bitmap of the
; live bytes, the strings slide up, a walk fixes the descriptors), then
; relocate (a last walk moves each string out of the pages to be
; emptied, into the highest page with room). The pages then take their
; new numbers in the page tables, with nothing copied: the kept ones go
; to the top, in their old order, and the empty ones to the bottom,
; where they are given up (pg_rel). FRE("") and CHAIN collect too, and
; rg_room (region.s) when the regions are short of pages.
; ----------------------------------------------------------------------------

; sp_reset — string space empty: page $FF only, all of it free.
; sp_clear — the same, after the old string pages but $FF are given up:
; they lose their frames unwritten (CLEARC). A, X and Y changed.
sp_clear:
        lda     sp_lo
        ldx     #$FF
        jsr     pg_rel
sp_reset:
        lda     #$FF
        sta     sp_lo
        lda     #<MEMSIZ
        sta     SPFREE+$FF
        jmp     sp_spg

; fre_sum — FRE(0)'s bytes: what strings can take with no collection,
; the free pages whole and each string page's free bytes. Out: A = the
; high byte, Y = the low. X changed.
fre_sum:
        lda     sp_lo
        sec
        sbc     ARYEND
        sta     sp_seen
        ldy     #0
        ldx     sp_lo
fre_sum_p:
        tya
        clc
        adc     SPFREE,x
        tay
        bcc     :+
        inc     sp_seen
:       inx
        bne     fre_sum_p
        lda     sp_seen
        rts

; sp_freed — page Y's free bytes are A now, more than before: the bounds
; that cover it are raised. A changed; X and Y kept.
sp_freed:
        sta     SPFREE,y
        cpy     sp_hint
        beq     :+
        bcc     :+
        cmp     sp_bound        ; above the hint
        bcc     :+
        sta     sp_bound
:       phx
        pha
        tya
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tax
        pla
        cmp     SPG,x
        bcc     :+
        sta     SPG,x
:       plx
        rts

; ----------------------------------------------------------------------------
; gs_slow — GETSPA's other cases (string.s), sp_len not 0: the highest
; page with room, or a new page, or a collection and then again; else
; Out of string space.
; ----------------------------------------------------------------------------
gs_slow:
        jsr     gs_place
        bcs     gs_slow_ret
        lda     sp_len          ; (the moves use it)
        pha
        jsr     GARBAG
        pla
        sta     sp_len
        jsr     gs_place
        bcs     gs_slow_ret
        ldx     #ERR_STRSPACE
        jmp     ERROR
gs_slow_ret:
        jmp     gs_ret

; gs_place — sp_len bytes taken in the highest page with room (gs_seek),
; or in a new page below the lowest, when the regions leave a free page.
; Out: C=1, Y = the page, A = the place (its new F); C=0: no room. X
; changed.
gs_place:
        jsr     gs_seek
        bcs     gs_place_take
        lda     sp_lo           ; a free page above the arrays?
        cmp     ARYEND
        beq     gs_place_none
        dec     a
        sta     sp_lo
        sta     sp_hint
        tay
        lda     #0              ; empty: 256 less the string
        sec
        sbc     sp_len
        jsr     sp_freed
        sec
        rts
gs_place_take:
        lda     SPFREE,y
        sbc     sp_len          ; (C=1)
        sta     SPFREE,y
gs_place_rts:
        rts                     ; (C=1 after the take: SPFREE was >= it)
gs_place_none:
        clc
        rts

; gs_seek — the highest string page with sp_len bytes free: above the
; hint only when sp_bound says one may have them (sp_bound then becomes
; what the search saw there), then the hint, then below it (sp_bound
; then takes the hint's and what was passed). The page found becomes the
; hint. Out: C=1, Y = the page; C=0: none. A and X changed.
gs_seek:
        lda     sp_bound
        cmp     sp_len
        bcc     gs_seek_hint           ; no page above has room
        ldx     sp_hint
        cpx     #$FF
        beq     gs_seek_hint
        inx
        stx     sp_stop
        ldx     #$FF
        jsr     sp_scan
        lda     sp_seen
        sta     sp_bound
        bcc     gs_seek_hint
        stx     sp_hint
        txa
        tay
        rts
gs_seek_hint:
        ldy     sp_hint
        lda     SPFREE,y
        cmp     sp_len
        bcs     gs_seek_rts
        lda     sp_lo           ; below the hint
        sta     sp_stop
        ldx     sp_hint
        dex
        jsr     sp_scan
        php
        lda     SPFREE,y        ; the old hint's and what was passed,
        cmp     sp_seen         ; under sp_bound
        bcs     :+
        lda     sp_seen
:       cmp     sp_bound
        bcc     :+
        sta     sp_bound
:       plp
        bcc     gs_seek_rts
        stx     sp_hint
        txa
        tay
gs_seek_rts:
        rts

; sp_scan — pages X down to sp_stop (at least 2): the first with sp_len
; bytes free. A group of 16 pages, all in the range, whose bound (SPG)
; is below sp_len is passed whole; one looked at page by page to its
; end gets its true bound. Out: C=1, X = the page; C=0: none. sp_seen:
; the most free bytes (or a bound on them) of the pages passed. A
; changed; Y kept.
sp_scan:
        phy
        stz     sp_seen
sp_scan_loop:
        cpx     sp_stop
        bcc     sp_scan_none
        txa
        and     #$0F
        cmp     #$0F
        bne     sp_scan_page           ; not a group's top
        txa
        and     #$F0
        cmp     sp_stop
        bcc     sp_scan_page           ; its bottom is out of the range
        txa
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tay
        lda     SPG,y
        cmp     sp_len
        bcs     sp_scan_group          ; it may have room
        jsr     sp_scan_see
        txa                     ; X less 16
        sec
        sbc     #16
        tax
        bra     sp_scan_loop
sp_scan_group:
        stz     sp_gmax         ; page by page, its most kept
sp_scan_gp:
        lda     SPFREE,x
        cmp     sp_len
        bcs     sp_scan_found
        jsr     sp_scan_see
        cmp     sp_gmax
        bcc     :+
        sta     sp_gmax
:       dex
        txa
        and     #$0F
        cmp     #$0F
        bne     sp_scan_gp
        lda     sp_gmax         ; the group's true bound
        sta     SPG,y
        bra     sp_scan_loop
sp_scan_page:
        lda     SPFREE,x
        cmp     sp_len
        bcs     sp_scan_found
        jsr     sp_scan_see
        dex
        bra     sp_scan_loop
sp_scan_none:
        clc
sp_scan_found:
        ply
        rts
sp_scan_see:
        cmp     sp_seen         ; A kept
        bcc     :+
        sta     sp_seen
:       rts

; ----------------------------------------------------------------------------
; GARBAG — a collection, run to its end. Not run (the caller's room test
; then fails) while PIN1 or PIN2 is held (the copies use them: the test
; build stops instead), or when fewer than 3 frames of the clock's are
; free to take: one for T (a page's live bytes, then its new number),
; one for a map, one for the page the walks and slides are on. No BASIC
; error can come from it. The walk's bytes are kept in gc_sv (not on the
; stack); it writes no other caller's byte (DEST, LOWTR, HIGHTR, FORPNT,
; TXTPTR, SCN, VARNAM, the line pointers' and DIM's, STRNG1/2, DSCPTR,
; FAC, ARG, st_u and INBUF are never written). A, X and Y changed.
; ----------------------------------------------------------------------------
GARBAG:
        lda     PIN1
        ora     PIN2
.if PAGER_TEST
        beq     :+
        jmp     pgt_gc_pin
:
.else
        bne     garbag_rts
.endif
        ldx     pg_lo           ; the clock's frames free to take: not
        ldy     #0              ; PIN0, not lent
garbag_cnt:
        cpx     PIN0
        beq     garbag_nx
        lda     FR2PG,x
        cmp     #1
        beq     garbag_nx
        iny
garbag_nx:
        inx
        cpx     pg_hi
        bne     garbag_cnt
        cpy     #3
        bcs     :+
garbag_rts:
        rts
:       sty     gc_f
        ldx     #1              ; the walk's bytes kept
:       lda     INDEX,x
        sta     gc_sv,x
        lda     HIGHDS,x
        sta     gc_sv+2,x
        dex
        bpl     :-
        lda     DSCLEN
        sta     gc_sv+4
        lda     gc_pg
        sta     gc_sv+5
        lda     ap_t
        sta     gc_sv+6
        lda     sp_lo
        sta     gc_old
        jsr     pg_borrow       ; T: one byte for each page
        ldx     #gc_tn - gc_tp - 2
garbag_pt:
        ldy     gc_tp,x         ; T's frame into every instruction that
        sty     garbag_st+1           ; reads or writes it
        ldy     gc_tp+1,x
        sty     garbag_st+2
garbag_st:
        sta     $FFFF
        dex
        dex
        bpl     garbag_pt
        ldx     gc_old
:       stz     $FF00,x
gc_ta = * - 1
        inx
        bne     :-
        ldx     #3              ; gc_cnt and gc_byt
:       stz     gc_cnt,x
        dex
        bpl     :-

        ; 1. Mark: each page's live bytes in T, at most 255 (a text two
        ; descriptors share counts twice: it only overstates).
        lda     #<gc_mark
        ldy     #>gc_mark
        jsr     gc_walk

        ; 2. Plan: the room kept in each page that stays, the average
        ; length (rounded up); then the highest gc_th whose pages (live
        ; bytes gc_th or fewer, not page $FF) fit in the others' room.
        stz     gc_slk
        lda     gc_cnt
        ora     gc_cnt+1
        beq     garbag_avg
garbag_div:
        lda     gc_byt
        sec
        sbc     gc_cnt
        tax
        lda     gc_byt+1
        sbc     gc_cnt+1
        bcc     garbag_rem
        sta     gc_byt+1
        stx     gc_byt
        inc     gc_slk
        bra     garbag_div
garbag_rem:
        lda     gc_byt
        ora     gc_byt+1
        beq     garbag_avg
        inc     gc_slk
garbag_avg:
        stz     gc_bl           ; 0 always fits (no live bytes)
        lda     #254            ; (a page counted 255 is never emptied)
        sta     gc_bh
garbag_bs:
        lda     gc_bl
        cmp     gc_bh
        bcs     garbag_bsd
        sec                     ; the middle, rounded up
        adc     gc_bh
        ror     a
        sta     gc_th
        jsr     gc_fits
        lda     gc_th
        bcc     :+
        sta     gc_bl
        bra     garbag_bs
:       dec     a
        sta     gc_bh
        bra     garbag_bs
garbag_bsd:
        sta     gc_th

        ; Pages one above gc_th tie: as many of them as still fit go too,
        ; the lowest first (with every page alike, gc_th alone would
        ; take none of them).
        jsr     gc_fits         ; the bytes to move and the room, at gc_th
        lda     gc_th
        inc     a
        cmp     #255            ; (a page counted 255 stays)
        beq     garbag_td
        sta     gc_q            ; their live bytes
        eor     #$FF            ; each one's room lost: 256 less them
        inc     a               ; (1 or more) less the slack, or none
        sec
        sbc     gc_slk
        bcs     :+
        lda     #0
:       sta     gc_w
        ldx     gc_old
garbag_tp:
        cpx     #$FF
        beq     garbag_td
        lda     $FF00,x
gc_t18 = * - 1
        cmp     gc_q
        bne     garbag_tn
        lda     gc_nd           ; it moves, and its room goes: is the
        clc                     ; room still enough? (if not, nothing
        adc     gc_q            ; more goes, so gc_nd and gc_rm are not
        sta     gc_nd           ; wanted after)
        bcc     :+
        inc     gc_nd+1
:       lda     gc_rm
        sec
        sbc     gc_w
        sta     gc_rm
        bcs     :+
        lda     gc_rm+1
        beq     garbag_td
        dec     gc_rm+1
:       lda     gc_rm
        cmp     gc_nd
        lda     gc_rm+1
        sbc     gc_nd+1
        bcc     garbag_td
        stz     $FF00,x         ; yes: it goes (T 0)
gc_t19 = * - 1
garbag_tn:
        inx
        bra     garbag_tp
garbag_td:

        ; T: 0 a page to empty, 1 a page kept, 2 a page kept and squeezed
        ; (it has garbage: F and its live bytes come short of its top).
        stz     gc_ns
        ldx     gc_old
garbag_rc:
        lda     $FF00,x
gc_t1 = * - 1
        cpx     #$FF
        beq     garbag_kp
        cmp     gc_th
        beq     garbag_ev
        bcs     garbag_kp
garbag_ev:
        lda     #0
        bra     garbag_sto
garbag_kp:
        clc
        adc     SPFREE,x
        bcs     garbag_k1             ; 256 or more: no garbage
        cpx     #$FF
        bne     garbag_sq
        cmp     #<MEMSIZ
        bcs     garbag_k1
garbag_sq:
        inc     gc_ns
        lda     #2
        bra     garbag_sto
garbag_k1:
        lda     #1
garbag_sto:
        sta     $FF00,x
gc_t2 = * - 1
        inx
        bne     garbag_rc

        ; 3. Squeeze, gc_nk map frames: as many as the pages need (4 a
        ; frame), but 16 at most, and 2 frames left to the clock.
        lda     gc_ns
        bne     :+
        jmp     gc_num
:       clc
        adc     #3
        ror     a
        lsr     a
        cmp     #16
        bcc     :+
        lda     #16
:       ldx     gc_f
        dex
        dex
        stx     gc_q
        cmp     gc_q
        bcc     :+
        lda     gc_q
:
.if PAGER_TEST
        bit     pgt_k1
        bpl     :+
        lda     #1
:
.endif
        sta     gc_nk
        ldx     #0
:       phx
        jsr     pg_borrow
        plx
        sta     gc_mf,x
        inx
        cpx     gc_nk
        bne     :-
        ldx     #$FF
        jmp     gc_win

; gc_walk — dsc_walk with each descriptor to the routine at Y,A; then
; TIMER is kept up (tm_wait).
gc_walk:
        sta     dsc_fn
        sty     dsc_fn+1
        jsr     dsc_walk
        jmp     tm_wait

; gc_mark — walk 1 (dsc_walk's dsc_fn): T[page] gains the length, and
; the descriptors and their bytes are counted.
gc_mark:
        cmp     gc_old
        bcc     gc_next         ; not string space
        tax
        lda     gc_len
        clc
        adc     $FF00,x
gc_t3 = * - 1
        bcc     :+
        lda     #$FF
:       sta     $FF00,x
gc_t4 = * - 1
        inc     gc_cnt
        bne     :+
        inc     gc_cnt+1
:       lda     gc_len
        clc
        adc     gc_byt
        sta     gc_byt
        bcc     gc_next
        inc     gc_byt+1
        bne     gc_next
        lda     #$FF            ; (more than 65535: as many)
        sta     gc_byt
        sta     gc_byt+1
gc_next:
        jmp     CHECK_BUMP

; gc_fits — the pages with gc_th live bytes or fewer (not page $FF): do
; their bytes fit in the room the others leave, each keeping gc_slk? C=1
; when they do. A and X changed.
gc_fits:
        ldx     #3              ; gc_nd and gc_rm
:       stz     gc_nd,x
        dex
        bpl     :-
        ldx     gc_old
gc_fits_p:
        lda     $FF00,x
gc_t5 = * - 1
        cpx     #$FF
        beq     gc_fits_top
        cmp     gc_th
        beq     gc_fits_ev
        bcs     gc_fits_keep
gc_fits_ev:
        clc                     ; to move
        adc     gc_nd
        sta     gc_nd
        bcc     gc_fits_n
        inc     gc_nd+1
        bra     gc_fits_n
gc_fits_keep:
        eor     #$FF            ; 256 less it (it is 1 or more here)
        inc     a
        bra     gc_fits_sl
gc_fits_top:
        eor     #$FF            ; page $FF: $FC less it, or none
        sec
        sbc     #255 - <MEMSIZ
        bcc     gc_fits_n
gc_fits_sl:
        sec
        sbc     gc_slk
        bcc     gc_fits_n
        clc
        adc     gc_rm
        sta     gc_rm
        bcc     gc_fits_n
        inc     gc_rm+1
gc_fits_n:
        inx
        bne     gc_fits_p
        lda     gc_rm
        cmp     gc_nd
        lda     gc_rm+1
        sbc     gc_nd+1
        rts

; The squeeze's windows, from the top down: gc_whi, the highest page
; still to squeeze at or below X, down to gc_wlo, 4 pages a map frame.
; A page's slot is gc_whi less the page: map frame slot/4, at 64 bytes
; a slot: 32 bytes of bits, one for each live byte (bit n of byte b is
; byte 8b+n), then 32 counts, the live bytes above each 8.
gc_win:
gc_win_fh:
        lda     $FF00,x
gc_t6 = * - 1
        cmp     #2
        beq     gc_win_fnd
        cpx     gc_old
        beq     gc_win_done
        dex
        bra     gc_win_fh
gc_win_fnd:
        stx     gc_whi
        lda     gc_nk
        asl     a
        asl     a
        sta     gc_q
        txa
        sec
        sbc     gc_q
        bcc     gc_win_lo
        inc     a
        cmp     gc_old
        bcs     :+
gc_win_lo:
        lda     gc_old
:       sta     gc_wlo
        ldx     gc_nk           ; the maps cleared
gc_win_mz:
        lda     gc_mf-1,x
        sta     gc_win_z+2
        ldy     #0
        tya
gc_win_z:
        sta     $FF00,y
        iny
        bne     gc_win_z
        dex
        bne     gc_win_mz
        lda     #<gc_mbit       ; a. the live bytes
        ldy     #>gc_mbit
        jsr     gc_walk
        ldx     gc_whi          ; b. each page slides
gc_win_sl:
        lda     $FF00,x
gc_t7 = * - 1
        cmp     #2
        bne     :+
        phx
        jsr     gc_slide
        plx
:       cpx     gc_wlo
        beq     :+
        dex
        bra     gc_win_sl
:       lda     #<gc_fix        ; c. the descriptors follow
        ldy     #>gc_fix
        jsr     gc_walk
        ldx     gc_wlo
        cpx     gc_old
        beq     gc_win_done
        dex
        bra     gc_win
gc_win_done:
        ldx     gc_nk           ; the maps given back
:       lda     gc_mf-1,x
        phx
        jsr     pg_give
        plx
        dex
        bne     :-
        ; on into gc_num

        ; 4. Number the pages: those kept from $FF down, in their old
        ; order; one to empty gets 0, and F = 0, so nothing goes in it.
        ; SPG then as F, the hint at the top: the moves use GETSPA's
        ; search (by the old numbers).
gc_num:
        ldy     #$FF
        ldx     #$FF
gc_num_nm:
        lda     $FF00,x
gc_t8 = * - 1
        bne     gc_num_kp
        stz     SPFREE,x
        bra     :+
gc_num_kp:
        tya
        sta     $FF00,x
gc_t9 = * - 1
        dey
:       cpx     gc_old
        beq     :+
        dex
        bra     gc_num_nm
:       iny
        sty     gc_kf           ; the lowest kept number
        jsr     sp_spg

        ; 5. Relocate (the last walk).
        lda     #<gc_move
        ldy     #>gc_move
        jsr     gc_walk

        ; 6. The emptied pages (still 0) get the numbers gc_old up, in
        ; order, below the pages that failed to empty (gc_kf up); then
        ; each page's rows go to its new number in the tables, swapped
        ; (nothing is copied: a frame keeps its RAM).
        ldy     gc_old
        ldx     gc_old
gc_num_em:
        lda     $FF00,x
gc_t10 = * - 1
        bne     :+
        tya
        sta     $FF00,x
gc_t11 = * - 1
        iny
:       inx
        bne     gc_num_em
        ldx     gc_old
gc_num_sw:
        txa
        cmp     $FF00,x
gc_t12 = * - 1
        beq     :+
        ldy     $FF00,x
gc_t13 = * - 1
        jsr     gc_swap
        bra     gc_num_sw
:       inx
        bne     gc_num_sw

        ; 7. The emptied pages given up, at the bottom; 8. the bounds,
        ; and what was kept back.
        lda     gc_old
        ldx     gc_kf
        jsr     pg_rel
        lda     gc_kf
        sta     sp_lo
        jsr     sp_spg
.if PAGER_TEST
        jsr     pgt_gchk1       ; (the walk's bytes are not kept yet)
        beq     :+
        jmp     pgt_gc_bad
:
.endif
        lda     gc_tabs+5
        jsr     pg_give
        ldx     #1
:       lda     gc_sv,x
        sta     INDEX,x
        lda     gc_sv+2,x
        sta     HIGHDS,x
        dex
        bpl     :-
        lda     gc_sv+4
        sta     DSCLEN
        lda     gc_sv+6
        sta     ap_t
        lda     gc_sv+5
        sta     gc_pg
        jmp     tm_wait

; sp_spg — SPG exact, from F over sp_lo up to $FF; the hint at the top,
; and no bound above it. A, X and Y changed.
sp_spg:
        ldx     #15
:       stz     SPG,x
        dex
        bpl     :-
        ldx     sp_lo
sp_spg_p:
        txa
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tay
        lda     SPFREE,x
        cmp     SPG,y
        bcc     :+
        sta     SPG,y
:       inx
        bne     sp_spg_p
        lda     #$FF
        sta     sp_hint
        stz     sp_bound
        rts

; gc_slot — page A in the window, to be squeezed (T = 2)? C=1: yes, and
; the map's operands point at its slot. A changed; X and Y kept.
gc_slot:
        cmp     gc_wlo
        bcc     gc_slot_no
        cmp     gc_whi
        beq     :+
        bcs     gc_slot_no
:       phx
        tax
        lda     $FF00,x
gc_t14 = * - 1
        cmp     #2
        bne     gc_slot_no1
        txa
        eor     #$FF            ; the slot: gc_whi less the page
        sec
        adc     gc_whi
        pha
        lsr     a
        lsr     a
        tax
        lda     gc_mf,x
        sta     gc_b2+2
        sta     gc_b3+2
        sta     gc_b4+2
        sta     gc_b5+2
        sta     gc_c1+2
        sta     gc_c2+2
        pla
        and     #3              ; 64 bytes a slot
        lsr     a
        ror     a
        ror     a
        sta     gc_b2+1
        sta     gc_b3+1
        sta     gc_b4+1
        sta     gc_b5+1
        ora     #32
        sta     gc_c1+1
        sta     gc_c2+1
        plx
        sec
        rts
gc_slot_no1:
        plx
gc_slot_no:
        clc
        rts

; gc_mbit — the squeeze's mark (dsc_fn): a string in a page of the
; window to squeeze sets its bytes' bits.
gc_mbit:
        stx     gc_x
        jsr     gc_slot
        bcc     gc_mbit_rts
        ldy     gc_len
gc_mbit_b:
        lda     gc_x
        and     #7
        tax
        lda     gc_bit,x
        pha
        lda     gc_x
        lsr     a
        lsr     a
        lsr     a
        tax
        pla
gc_b2:  ora     $FFFF,x
gc_b3:  sta     $FFFF,x
        inc     gc_x
        dey
        bne     gc_mbit_b
gc_mbit_rts:
        jmp     CHECK_BUMP

; gc_slide — page X's live bytes slide up to its top, from the top down
; (each goes no lower than it was, so nothing is overwritten before it
; is read), and each 8's count above it is kept. F is then exact. The
; page is the only one looked up while it slides.
gc_slide:
        stx     gc_p
        txa
        jsr     gc_slot
        lda     gc_p
        jsr     pg_w
        sta     gc_s1+2
        sta     gc_s2+2
        lda     #0              ; the top: 256 (0), or $FC
        cpx     #$FF
        bne     :+
        lda     #<MEMSIZ
:       sta     gc_d
        stz     gc_w
        ldx     #31
gc_slide_c:
        lda     gc_w
gc_c1:  sta     $FFFF,x
gc_b4:  lda     $FFFF,x
        beq     gc_slide_nc
        sta     gc_bm
        txa
        asl     a
        asl     a
        asl     a
        ora     #7
        sta     gc_x            ; the byte of bit 7
gc_slide_bit:
        asl     gc_bm
        bcc     gc_slide_nb
        ldy     gc_x
gc_s1:  lda     $FF00,y
        dec     gc_d
        ldy     gc_d
gc_s2:  sta     $FF00,y
        inc     gc_w
gc_slide_nb:
        dec     gc_x
        lda     gc_bm
        bne     gc_slide_bit
gc_slide_nc:
        dex
        bpl     gc_slide_c
        lda     gc_d
        ldx     gc_p
        sta     SPFREE,x
        rts

; gc_fix — the squeeze's fix (dsc_fn): a string in a page of the window
; that slid gets its new place, the top less the live bytes from its
; first up.
gc_fix:
        sty     gc_y
        stx     gc_x
        sta     gc_p
        jsr     gc_slot
        bcc     gc_fix_rts
        lda     gc_x
        lsr     a
        lsr     a
        lsr     a
        tax
        lda     gc_x
        and     #7
        tay
gc_b5:  lda     $FFFF,x
        and     gc_ge,y
        sta     gc_bm
gc_c2:  lda     $FFFF,x
gc_fix_pc:
        asl     gc_bm
        adc     #0
        ldy     gc_bm
        bne     gc_fix_pc
        sta     gc_bm
        lda     #0
        ldx     gc_p
        cpx     #$FF
        bne     :+
        lda     #<MEMSIZ
:       sec
        sbc     gc_bm
        ldy     gc_y
        dey
        jsr     gc_put
gc_fix_rts:
        jmp     CHECK_BUMP

; gc_put — A to the descriptor's byte Y, in the walk's page (gc_pg),
; looked up again to be written (other pages may have been looked up
; since); INDEX+1 its frame, for the walk. X changed.
gc_put:
        pha
        lda     gc_pg
        jsr     pg_vw
        sta     INDEX+1
        pla
        sta     (INDEX),y
        rts

; gc_move — walk 5 (dsc_fn): a string in a page kept takes the page's
; new number; one in a page to empty is copied to the highest page with
; room (GETSPA's search, gs_seek), or, with none, stays: its page is
; then kept, numbered from gc_kf down.
gc_move_fail:
        dec     gc_kf           ; no room: it stays, and its page is kept
        lda     gc_kf
        ldx     gc_p
        sta     $FF00,x
gc_t17 = * - 1
gc_move_num:
        cmp     gc_p
        beq     gc_move_rts
        ldy     gc_y
        jsr     gc_put
gc_move_rts:
        jmp     CHECK_BUMP
gc_move:
        cmp     gc_old
        bcc     gc_move_rts
        sta     gc_p
        stx     gc_x
        sty     gc_y
        tax
        lda     $FF00,x
gc_t15 = * - 1
        bne     gc_move_num
        lda     gc_len
        sta     sp_len
.if PAGER_TEST
        bit     pgt_nofit
        bmi     gc_move_fail
.endif
        jsr     gs_seek
        bcc     gc_move_fail
        lda     SPFREE,y
        sbc     gc_len          ; (C=1)
        sta     SPFREE,y
        sta     gc_d
        sty     gc_dp
        sta     gc_move_to+1
        lda     gc_x
        sta     gc_move_fr+1
        lda     gc_p
        jsr     pg_r
        sta     gc_move_fr+2
        sta     PIN1
        lda     gc_dp
        jsr     pg_w
        sta     gc_move_to+2
        sta     PIN2
        ldy     gc_len
gc_move_cp:
        dey
gc_move_fr:
        lda     $FFFF,y
gc_move_to:
        sta     $FFFF,y
        tya
        bne     gc_move_cp
        stz     PIN1
        stz     PIN2
        ldx     gc_dp
        lda     $FF00,x         ; its new page
gc_t16 = * - 1
        ldy     gc_y
        jsr     gc_put
        dey
        lda     gc_d
        sta     (INDEX),y
        jmp     CHECK_BUMP

; gc_swap — pages X and Y's rows swap in PG2FR, PGUSED, PGSLOT, PGSTATE,
; SPFREE and T (gc_tabs), and FR2PG follows. X kept; A and Y changed.
gc_swap:
        stx     gc_p
        sty     gc_q
        ldx     #5
gc_swap_t:
        lda     gc_tabs,x
        sta     gc_swap_l1+2
        sta     gc_swap_l2+2
        sta     gc_swap_s1+2
        sta     gc_swap_s2+2
        phx
        ldx     gc_p
gc_swap_l1:
        lda     $FF00,x
        pha
gc_swap_l2:
        lda     $FF00,y
gc_swap_s1:
        sta     $FF00,x
        pla
gc_swap_s2:
        sta     $FF00,y
        plx
        dex
        bpl     gc_swap_t
        ldx     gc_q
        jsr     gc_swap_fr
        ldx     gc_p
gc_swap_fr:
        ldy     PG2FR,x
        beq     :+
        txa
        sta     FR2PG,y
:       rts

gc_tabs:
        .byte   >PG2FR, >PGUSED, >PGSLOT, >PGSTATE, >SPFREE, 0 ; (T's)
gc_bit: .byte   $01, $02, $04, $08, $10, $20, $40, $80
gc_ge:  .byte   $FF, $FE, $FC, $F8, $F0, $E0, $C0, $80

; The instructions that read or write T: their operands' high bytes
; (GARBAG patches them), and gc_swap's table.
gc_tp:  .addr   gc_ta, gc_t1, gc_t2, gc_t3, gc_t4, gc_t5, gc_t6, gc_t7
        .addr   gc_t8, gc_t9, gc_t10, gc_t11, gc_t12, gc_t13, gc_t14
        .addr   gc_t15, gc_t16, gc_t17, gc_t18, gc_t19, gc_tabs+5
gc_tn:

; ----------------------------------------------------------------------------
; String space's and the collector's RAM, here in the code beside them
; (as file.s's tables are): placed low, it moves none of the busy code
; (msbasic.s). Each is set before it is read.
; ----------------------------------------------------------------------------
dsc_fn:         .res 2  ; dsc_walk: what each descriptor goes to (string.s
                        ; CHECK_VARIABLE), with its length in gc_len
gc_len:         .res 1
; String space (string.s GETSPA and FRETMP, gc.s). sp_lo: the lowest
; string page (they are sp_lo up to $FF). sp_len: the length being
; placed. SPG: for each group of 16 pages, a bound on its string pages'
; free bytes. sp_stop, sp_seen, sp_gmax: sp_scan's lowest page, the most
; it passed, and a group's most.
sp_lo:          .res 1
sp_len:         .res 1
SPG:            .res 16
sp_stop:        .res 1
sp_seen:        .res 1
sp_gmax:        .res 1
; The collector's (gc.s): the walk's bytes kept (INDEX, HIGHDS, DSCLEN,
; gc_pg, ap_t), and its own.
gc_sv:          .res 7
gc_f:           .res 1  ; the clock's frames it may take
gc_old:         .res 1  ; sp_lo when it began
gc_cnt:         .res 2  ; the descriptors marked
gc_byt:         .res 2  ; and their bytes
gc_slk:         .res 1  ; the room left in a page for each kept, the
                        ; average length
gc_th:          .res 1  ; pages with this many live bytes or fewer empty
gc_bl:          .res 1  ; the search for it: the lowest and highest
gc_bh:          .res 1
gc_nd:          .res 2  ; the bytes to move, and the room for them
gc_rm:          .res 2
gc_ns:          .res 1  ; the pages to squeeze
gc_nk:          .res 1  ; the map frames, and their frames
gc_mf:          .res 16
gc_wlo:         .res 1  ; the window: its lowest and highest page
gc_whi:         .res 1
gc_kf:          .res 1  ; the next number for a page that fails to empty
gc_p:           .res 1  ; a descriptor's page, place and page byte
gc_x:           .res 1
gc_y:           .res 1
gc_d:           .res 1  ; a place, and its page
gc_dp:          .res 1
gc_q:           .res 1
gc_w:           .res 1  ; the squeeze: live bytes so far, and a map byte
gc_bm:          .res 1
