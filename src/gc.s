.segment "CODE"

; ----------------------------------------------------------------------------
; STRING SPACE (strings with
; back-pointers, every page packed).
;
; String space is the pages sp_lo up to $FF, at the top of the 64 KB. A
; string never crosses a page; strings of different lengths share a
; page, and fill it from its top down. Each string has a 2-byte header
; just before its text, its back-pointer: the code of the descriptor that
; owns it (bp_code). The descriptor still holds the length and the
; text's address, so nothing that reads a string changes; only string
; space's own code reads a header. The longest string is 254 (254 and
; its header are one page); page $FF's top is $FC (FAKE_END is above),
; so its strings are 250 at most.
;
; SPFREE (ram.s, RAM, read with no lookup) holds each page's free bytes,
; F. Every page is packed at all times: its strings fill [F, top) with
; no hole, so F is also where its newest string's header is, and where
; the next string goes, at F less its size. Two values are not counts:
;   255  the page is empty (256 free, which a byte cannot hold; a page
;        with a string in it has 3 bytes or more in use, so 254 and 255
;        never happen). Its bytes are junk (PG_JUNK, paging.s): never
;        written out, not read or zeroed when it is next used.
;   0    the page is full, or locked: a temporary string (TEMPST) holds
;        it, the page's newest, and no string goes in after it, so that
;        it dies with no slide. Its F is then in the lock (lk_pg, lk_f).
;        At most SP_LOCKS pages are locked (defines.s); a temporary made
;        when every lock is taken is not locked. A lock goes when its
;        temporary dies or a variable takes it over (sp_unlock), and
;        every lock goes when a new string finds no other page with
;        room and no free page, and before a merge (sp_unlock_all).
;
; A new string (GETSPA, string.s) goes in the hint page, sp_hint, while
; it has room, else in the hint page before it, sp_alt, with no search.
; The two take turns in the common loops: a temporary's lock closes the
; hint page, so the string made from the temporary goes in the other
; page, and a join (CAT) passes by the page of its first string, whose
; old value usually dies next (S$=S$+X$), so that it dies its page's
; newest, with no slide. Else the new string goes in the highest page
; with room, which becomes the hint (but a join takes a new page rather
; than the page it passes by, while there is a free one). If none has
; room, string space grows down a page into the free pages above the
; arrays (ARYEND up to sp_lo).
; Only when there is none either are the pages merged (sp_merge), once;
; then it is Out of string space. sp_bound is a bound on F over every
; page above the hint, so a search above it looks only when one may
; have room.
;
; A string is freed the moment it dies (sp_free): when it is its page's
; newest, F just rises past it; else the strings newer than it in its
; page slide up over it at once, and each one's descriptor is put right
; through its header. A page that empties is junk (sp_junk). A merge
; (sp_merge: FRE(""), CHAIN, GETSPA and rg_room when short) moves the
; strings of the lowest pages up into the pages above with room, then
; turns the pages so that the empty ones are at the bottom, and gives
; them up for the arrays and variables.
; ----------------------------------------------------------------------------

; sp_reset — string space empty: page $FF only, all of it free, no page
; locked and no temporary (their strings are gone).
; sp_clear — the same, after the old string pages but $FF are given up:
; they lose their frames unwritten (CLEARC, lsav_panic). A, X and Y
; changed.
sp_clear:
        lda     sp_lo
        ldx     #$FF
        jsr     pg_rel
sp_reset:
        jsr     sp_unlock_all   ; (its F's go to pages given up, or to
        lda     #$FF            ; $FF, set next; sp_spg sets the bounds)
        sta     sp_lo
        stz     sp_avoid
        lda     #<MEMSIZ
        sta     SPFREE+$FF
        ldx     #TEMPST
        stx     TEMPPT
        jmp     sp_spg

; fre_sum — FRE(0)'s bytes: what strings can take, the free pages whole
; and each string page's free bytes (an empty page's 256, a locked one's
; in its lock). Out: A = the high byte, Y = the low. X changed.
fre_sum:
        jsr     rg_test         ; (region.s) the free pages
        sta     sp_seen
        ldy     #0
        ldx     sp_lo
fre_sum_p:
        lda     SPFREE,x
        cmp     #255            ; C=1: empty, one more (256)
        tya
        adc     SPFREE,x
        tay
        bcc     :+
        inc     sp_seen
:       inx
        bne     fre_sum_p
        ldx     #SP_LOCKS-1
fre_sum_l:
        lda     lk_pg,x
        beq     :+
        tya
        clc
        adc     lk_f,x
        tay
        bcc     :+
        inc     sp_seen
:       dex
        bpl     fre_sum_l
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
:       rts

; ----------------------------------------------------------------------------
; gs_slow — GETSPA's other cases (string.s), sp_l not 0: the highest page
; with room, or a new page, or a merge and then again; else Out of string
; space. 255 is String too long. Then on to gs_put (string.s): the header.
; ----------------------------------------------------------------------------
gs_slow:
        lda     sp_l
        cmp     #255
        bne     :+
        ldx     #ERR_STRLONG
        jmp     ERROR
:       clc                     ; sp_len: the size, 255 at most (a 253 or
        adc     #2              ; 254 needs an empty page, 255)
        bcc     :+
        lda     #255
:       sta     sp_len
        jsr     gs_place
        bcs     gs_slow_put
        stz     sp_avoid        ; (only the first look avoids a page)
        jsr     sp_unlock_all   ; no other page: the locked ones take
        jsr     gs_place        ; it too (their temporaries may slide)
        bcs     gs_slow_put
        lda     sp_l            ; (the merge uses them)
        pha
        lda     sp_len
        pha
        jsr     sp_merge
        pla
        sta     sp_len
        pla
        sta     sp_l
        jsr     gs_place
        bcs     gs_slow_put
        ldx     #ERR_STRSPACE
        jmp     ERROR
gs_slow_put:
        jmp     gs_put

; gs_place — sp_l and its header taken in the highest page with room
; (gs_seek), or in a new page below the lowest, when the regions leave a
; free page; the new page too when the page found is sp_avoid (GETSPA),
; and else that page. Out: C=1, Y = the page, A = the header's place
; (its new F); C=0: no room. X changed.
gs_place:
        jsr     gs_seek
        bcc     gs_place_new
        cpy     sp_avoid
        bne     gs_place_take
        lda     sp_lo           ; the avoided page: a new one instead,
        cmp     ARYEND          ; if there is one
        beq     gs_place_take
        lda     #255            ; (the pages above the new hint, the
        sta     sp_bound        ; avoided one among them, not known)
gs_place_new:
        lda     sp_lo           ; a free page above the arrays?
        cmp     ARYEND
        beq     gs_place_none
        dec     a
        sta     sp_lo
        tax
        jsr     gs_hint         ; (Y = X: the page)
        lda     #PG_JUNK        ; its old bytes are not read: strings
                                ; will cover what is used (paging.s)
        sta     PGSTATE,x
        lda     #0              ; empty: 256 less the size
        jsr     gs_less
        jsr     sp_freed
        sec
        rts
gs_place_take:
        lda     SPFREE,y
        cmp     #255
        bne     :+
        lda     #0              ; empty: 256
:       jsr     gs_less
        sta     SPFREE,y        ; (C=1 from gs_less)
        rts
gs_place_none:
        clc
        rts
; gs_less — A less the size, sp_l + 2 (a byte: 256 less 256 is 0). C=1.
gs_less:
        clc
        sbc     sp_l
        dec     a
        sec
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
        bra     gs_hint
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
; gs_hint — page X becomes the hint, the hint the page before (sp_alt).
; Out: A = Y = X; C=1.
gs_hint:
        lda     sp_hint
        sta     sp_alt
        stx     sp_hint
        txa
        tay
        sec
gs_seek_rts:
        rts

; sp_scan — pages X down to sp_stop (at least 2): the first with sp_len
; bytes free. Out: C=1, X = the page; C=0: none. sp_seen: the most free
; bytes of the pages passed. A changed; Y kept.
sp_scan:
        stz     sp_seen
sp_scan_loop:
        cpx     #$00            ; self-modified: sp_stop
sp_stop = * - 1
        bcc     sp_scan_none
        lda     SPFREE,x
        cmp     sp_len
        bcs     sp_scan_found
        cmp     #$00            ; self-modified: sp_seen
sp_seen = * - 1
        bcc     :+
        sta     sp_seen
:       dex
        bra     sp_scan_loop
sp_scan_none:
        clc
sp_scan_found:
        rts

; sp_spg — the hint at the top, and no bound above it. A changed.
sp_spg:
        lda     #$FF
        sta     sp_hint
        sta     sp_alt
        stz     sp_bound
        rts

; ----------------------------------------------------------------------------
; LOCKS
; ----------------------------------------------------------------------------

; sp_lock — PUTNEW (string.s) has made a string a temporary, in the
; slot LASTPT (FAC's bytes are its no more: FAC_LAST-1 may be FAC+2):
; when it is in string space and its page's newest, and a lock is free,
; its page is locked (SPFREE 0, F kept in the lock). A, X and Y kept.
sp_lock:
        pha
        phx
        phy
        ldx     LASTPT
        ldy     2,x
        cpy     sp_lo
        bcc     sp_lock_out
        lda     0,x
        beq     sp_lock_out
        lda     SPFREE,y
        beq     sp_lock_out     ; full: nothing can go in after it
        clc                     ; its newest? (its header at F)
        adc     #2
        cmp     1,x
        bne     sp_lock_out
        ldx     #SP_LOCKS-1
:       lda     lk_pg,x
        beq     sp_lock_take
        dex
        bpl     :-
        bra     sp_lock_out     ; every lock is taken: not locked
sp_lock_take:
        tya
        sta     lk_pg,x
        lda     SPFREE,y
        sta     lk_f,x
        lda     #0
        sta     SPFREE,y
sp_lock_out:
        ply
        plx
        pla
        rts

; sp_unlock — the string whose text is at Y (page), X (low) is taken
; over by a variable (misc1.s PUTSTR): if it holds its page's lock, the
; lock goes. A changed; X and Y kept.
sp_unlock:
        lda     SPFREE,y
        bne     sp_unlock_rts   ; not locked
        phx
        txa
        sec
        sbc     #2
        sta     bp_t            ; its header
        jsr     sp_getl         ; A: F, X: the lock ($FF: none)
        cpx     #$FF
        beq     sp_unlock_x
        cmp     bp_t
        bne     sp_unlock_x     ; another's lock (it is not the newest)
        stz     lk_pg,x
        jsr     sp_freed
sp_unlock_x:
        plx
sp_unlock_rts:
        rts

; sp_unlock_all — every lock goes (gs_slow, when no other page has room;
; sp_merge). A, X and Y changed.
sp_unlock_all:
        ldx     #SP_LOCKS-1
sp_unlock_a:
        ldy     lk_pg,x
        beq     :+
        stz     lk_pg,x
        lda     lk_f,x
        jsr     sp_freed
:       dex
        bpl     sp_unlock_a
        rts

; sp_getf — page Y's F, a locked page's from its lock. Out: A = F (255:
; empty), X = the lock or $FF. Y kept. sp_getl — the same for a page
; whose SPFREE is 0.
sp_getf:
        ldx     #$FF
        lda     SPFREE,y
        bne     sp_getf_rts
sp_getl:
        ldx     #SP_LOCKS-1
        tya
:       cmp     lk_pg,x
        beq     sp_getf_lk
        dex
        bpl     :-
        lda     #0              ; full (X = $FF)
sp_getf_rts:
        rts
sp_getf_lk:
        lda     lk_f,x
        rts

; ----------------------------------------------------------------------------
; sp_free — the string of A bytes whose text is at Y (page), X (low)
; dies: nothing, if it is empty or not in string space (the program's
; text, a record buffer). Its page's newer strings slide up over it, and
; their descriptors follow; F rises past it. Its descriptor is the
; caller's: dead or written over already, or about to be. A, X and Y
; kept.
; ----------------------------------------------------------------------------
sp_free:
        cpy     #$00            ; self-modified: sp_lo
sp_lo = * - 1
        bcc     sf_rts0
        ora     #0
        beq     sf_rts0
        pha
        phx
        phy
        sta     sf_l
        stx     sf_t
        sty     sf_p
        jsr     sp_getf
        sta     sf_f
        stx     sf_k
        lda     #$00            ; self-modified: sf_t
sf_t = * - 1
        sec                     ; its header
        sbc     #2
        sta     sf_o
        cmp     sf_f
        beq     :+              ; the page's newest: nothing moves
        bcc     sf_bad          ; below F: free already (never)
        jsr     sf_slide
:       lda     #$00            ; self-modified: sf_f
sf_f = * - 1
        sec                     ; F + L + 2: 0 when it reaches 256
        adc     #$00            ; self-modified: sf_l
sf_l = * - 1
        inc     a
        ldx     #$00            ; self-modified: sf_k
sf_k = * - 1
        bmi     sf_set          ; not locked
        ldy     #$00            ; self-modified: sf_o
sf_o = * - 1
        cpy     sf_f
        beq     :+
        sta     lk_f,x          ; another string: the lock stays
        bra     sf_done
:       stz     lk_pg,x         ; the lock's own: it goes
sf_set: ldy     #$00            ; self-modified: sf_p
sf_p = * - 1
        cmp     #0
        beq     sf_empty        ; (page $FF's top is $FC: never 0)
        jsr     sp_freed
        bra     sf_done
sf_empty:
        lda     #255
        jsr     sp_freed
        tya
        tax
        jsr     sp_junk
        cpx     sp_lo
        bne     sf_done
        jsr     sp_rise
sf_done:
.if PAGER_TEST
        jsr     pgt_spck
.endif
sf_out: ply
        plx
        pla
sf_rts0:
        rts
sf_bad:
.if PAGER_TEST
        lda     #9              ; (the test build stops: pgt_sp_bad)
        jmp     pgt_sp_bad
.else
        bra     sf_out          ; nothing is changed
.endif

; sf_slide — sp_free's slide: the bytes [F, o) of page sf_p up by the
; size s (L + 2), from the top down (each goes up, so none is written
; over before it is read), then the descriptors of the strings moved
; gain s (sp_fix). The temporaries' headers in the page are written
; first (tmp_bp).
sf_slide:
.if PAGER_TEST
        inc     pgt_sd
        bne     :+
        inc     pgt_sd+1
:
.endif
        lda     sf_p
        jsr     tmp_bp
        lda     sf_p
        jsr     pg_w
        sta     sf_s0+2
        sta     sf_s1+2
        sta     sf_s2+2
        sta     sf_d0+2
        sta     sf_d1+2
        sta     sf_d2+2
        ldx     sf_f            ; the source's base: F less 1 (from the
        dex                     ; frame less one when F is 0)
        stx     sf_s0+1
        stx     sf_s1+1
        stx     sf_s2+1
        cpx     #$FF
        bne     :+
        dec     sf_s0+2
        dec     sf_s1+2
        dec     sf_s2+2
:       lda     sf_f            ; the destination's: F + s less 1
        sec
        adc     sf_l
        sta     sf_d0+1
        sta     sf_d1+1
        sta     sf_d2+1
        inc     a               ; the strings will be from F + s
        sta     fx_x            ; (fx_x) to o + s
        lda     sf_o            ; the count, o less F: 1 up, two bytes
        sec                     ; a turn (an odd one first)
        sbc     sf_f
        tay
        lsr     a
        bcc     sf_s1
sf_s0:  lda     $FFFF,y
sf_d0:  sta     $FFFF,y
        dey
        beq     sf_moved
sf_s1:  lda     $FFFF,y
sf_d1:  sta     $FFFF,y
        dey
sf_s2:  lda     $FFFF,y
sf_d2:  sta     $FFFF,y
        dey
        bne     sf_s1
sf_moved:
        lda     sf_t
        clc
        adc     sf_l
        sta     fx_e
        lda     sf_l
        clc
        adc     #2
        sta     fx_d
        lda     sf_p
        sta     fx_p
        stz     fx_n
        ; on into sp_fix

; sp_fix — the strings of page fx_p from fx_x up to fx_e (0: 256; at
; least one string), one after another: each one's descriptor, found through its header, gains
; fx_d in its low byte, and its page becomes fx_n (when not 0). The page
; is looked up again for each (a descriptor's lookup may take its
; frame). A walk that does not land on fx_e stops (the test build stops
; BASIC: pgt_fixbad). A, X and Y changed.
sp_fix:
        lda     #$00            ; self-modified: fx_p
fx_p = * - 1
        ldy     #$00            ; self-modified: fx_x
fx_x = * - 1
        jsr     hd_get
        jsr     pg_vw
        sta     sp_fix_d0+2
        sta     sp_fix_d1+2
        sta     sp_fix_d2+2
        sta     sp_fix_d3+2
        lda     bp_dl
        sta     sp_fix_d0+1
        sta     sp_fix_d1+1
        sta     sp_fix_d2+1
        sta     sp_fix_d3+1
        ldy     #1
sp_fix_d1:
        lda     $FFFF,y
        clc
        adc     #$00            ; self-modified: fx_d
fx_d = * - 1
sp_fix_d2:
        sta     $FFFF,y
        lda     #$00            ; self-modified: fx_n
fx_n = * - 1
        beq     :+
        iny
sp_fix_d3:
        sta     $FFFF,y
:
sp_fix_d0:
        lda     $FFFF           ; its length: on past it
        sec
        adc     fx_x
        bcs     sp_fix_bad      ; past the page's end
        inc     a
        sta     fx_x
        bne     :+
        lda     fx_e            ; at 256: that must be the end
        bne     sp_fix_bad
sp_fix_rts:
        rts
:       lda     #$00            ; self-modified: fx_e
fx_e = * - 1
        beq     sp_fix          ; under 256: on to the end, not past it
        cmp     fx_x
        beq     sp_fix_rts
        bcs     sp_fix
sp_fix_bad:
.if PAGER_TEST
        jmp     pgt_fixbad
.else
        rts
.endif

; sp_junk — page X, empty: its bytes are junk (PG_JUNK). It keeps its
; frame, if it has one, till it is used again or the clock takes the
; frame, which writes nothing (paging.s pg_drop); brought in again, it
; is not read or zeroed. A and Y changed; X kept.
sp_junk:
        stz     PGUSED,x
        lda     #PG_JUNK
        sta     PGSTATE,x
        rts

; sp_rise — the empty pages at the bottom of string space (from sp_lo,
; never $FF) are given up to the free pages (pg_free: zeros again for
; the arrays). The hint stays a string page. A and Y changed; X kept.
sp_rise:
        phx
sp_rise_p:
        ldx     sp_lo
        cpx     #$FF
        beq     sp_rise_h
        lda     SPFREE,x
        cmp     #255
        bne     sp_rise_h
        jsr     pg_free
        inc     sp_lo
        bra     sp_rise_p
sp_rise_h:
        lda     sp_hint
        cmp     sp_lo
        bcs     :+
        lda     sp_lo
        sta     sp_hint
:       plx
        rts

; ----------------------------------------------------------------------------
; BACK-POINTERS. A header holds the code of its string's descriptor: the
; low byte is the descriptor's own; the high byte says where it is:
;   0, 1          zero page (a temporary, FAC, fn_sdsc) or the stack (an
;                 FN entry), the page itself
;   2 up          a simple variable: VARPG + (code - 2)
;   down from $FE an array's element: ARYPG + ($FE - code)
; A region move (region.s rg_mv) moves whole pages and moves VARPG or
; ARYPG with them, so it changes no code. The two ranges never meet: the
; variables and arrays are under 252 pages together.
; ----------------------------------------------------------------------------

; bp_code — the code's high byte for a descriptor in page A. A changed.
bp_code:
        cmp     #2
        bcc     bp_code_rts
        cmp     ARYPG
        bcs     bp_code_ary
        sec
        sbc     VARPG
        clc
        adc     #2
        rts
bp_code_ary:
        sbc     ARYPG           ; (C=1)
        eor     #$FF
        dec     a
bp_code_rts:
        rts

; hd_get — the header at Y in page A: bp_dl its code's low byte, A its
; descriptor's page (bp_desc). Y changed. sp_fix and sp_merge.
hd_get:
        jsr     pg_r
        sta     @h0+2
        sta     @h1+2
@h0:    lda     $FF00,y         ; (patched: the page's frame)
        sta     bp_dl
        iny
@h1:    lda     $FF00,y
        ; on into bp_desc

; bp_desc — the page of the descriptor whose code's high byte is A (its
; low byte is the descriptor's own). A changed.
bp_desc:
        cmp     #2
        bcc     bp_desc_rts
        sta     bp_h
        sec
        sbc     #2
        clc
        adc     VARPG           ; a simple variable's page, if it is one
        bcs     bp_desc_ary
        cmp     ARYPG
        bcc     bp_desc_rts
bp_desc_ary:
        lda     #$FE
        sec
        sbc     bp_h
        clc
        adc     ARYPG
bp_desc_rts:
        rts

; bp_set — the descriptor at the 64 KB address Y (page), A (low): its
; string, if it is in string space, gets the descriptor's code in its
; header. A, X and Y changed.
bp_set:
        sta     bp_dl
        sty     bp_dp
        jsr     dsc_get         ; (string.s) A: the length, Y,X: the text
        cmp     #0
        beq     bp_set_rts
        cpy     sp_lo
        bcc     bp_set_rts
        lda     #$00            ; self-modified: bp_dp
bp_dp = * - 1
        jsr     bp_code
        sta     bp_h
        bra     sp_whd
bp_set_rts:
        rts

; sp_whd — the code bp_dl, bp_h written in the header of the text at Y
; (page), X (low). A, X changed; Y kept.
sp_whd:
        dex
        dex
        tya
        phx
        jsr     pg_w            ; (Y kept)
        plx
        sta     sp_whd0+2
        sta     sp_whd1+2
        lda     bp_dl
sp_whd0:
        sta     $FF00,x
        lda     #$00            ; self-modified: bp_h
bp_h = * - 1
sp_whd1:
        sta     $FF01,x
        rts

; tmp_bp — every temporary (TEMPST up to TEMPPT) whose string is in page
; A (0: any page of string space) gets its slot's code in its header:
; PUTNEW writes none, so it is written here, before strings move. A, X
; and Y changed.
tmp_bp:
        sta     tb_p
        ldx     #TEMPST
tmp_bp_n:
        cpx     TEMPPT
        bcs     tmp_bp_rts
        lda     0,x
        beq     tmp_bp_x
        ldy     2,x
        cpy     sp_lo
        bcc     tmp_bp_x
        lda     #$00            ; self-modified: tb_p
tb_p = * - 1
        beq     :+
        cpy     tb_p
        bne     tmp_bp_x
:       stx     bp_dl
        stz     bp_h
        phx
        lda     1,x
        tax
        jsr     sp_whd
        plx
tmp_bp_x:
        inx
        inx
        inx
        bra     tmp_bp_n
tmp_bp_rts:
        rts

; tmp_drop — the temporaries from TEMPPT down to the slot X die: each
; one's slot goes, then its string (newest first). LASTPT is the one
; below. Every reset of TEMPST (STOP, END, errors, stk_clean, CLEARC, an
; FN call's) comes here, so no string is left with no owner. A, X and Y
; changed.
tmp_drop:
        stx     td_to
tmp_drop_n:
        lda     TEMPPT
        cmp     #$00            ; self-modified: td_to
td_to = * - 1
        beq     tmp_drop_d
        bcc     tmp_drop_d
        sbc     #3              ; (C=1)
        sta     TEMPPT
        jsr     tmp_free        ; (string.s)
        bra     tmp_drop_n
tmp_drop_d:
        lda     TEMPPT
        sec
        sbc     #3
        sta     LASTPT
        stz     LASTPT+1
        rts

; sp_rebp — every descriptor (string.s dsc_walk) whose string is in
; string space writes its code in its header: after ERASE and CHAIN have
; moved descriptors by bytes (region.s ary_pack, var_pack). A, X and Y
; changed, and dsc_walk's.
sp_rebp:
        lda     #<sp_rebp1
        ldx     #>sp_rebp1
        jmp     dsc_each
sp_rebp1:
        cmp     sp_lo           ; (dsc_fn: A its page, X its low byte)
        bcc     sp_rebp_x
        pha
        phx
        tya                     ; the descriptor: INDEX + Y - 2, gc_pg
        sec
        sbc     #2
        clc
        adc     INDEX
        sta     bp_dl
        lda     gc_pg
        jsr     bp_code
        sta     bp_h
        plx
        ply
        jsr     sp_whd          ; (CHECK_BUMP looks the walk's page up)
sp_rebp_x:
        jmp     CHECK_BUMP

; ----------------------------------------------------------------------------
; sp_merge — FRE(""), CHAIN, GETSPA and rg_room when short: each page
; from sp_lo up gives each of its strings that fits in a page above it
; to the highest such page (sp_free then slides the strings it passed up
; over the old copy); the rest stay. A locked page, a full one and page
; $FF give none. Then the empty pages are turned to the bottom and given up
; (sp_turn). Nothing is lost: a string is copied, then its descriptor
; written. Not run while PIN1 or PIN2 is held (the copies use them: the
; test build stops instead), or when fewer than 3 of the clock's frames
; are free (two pinned for a copy, one for a descriptor). No BASIC
; error can come from it. A, X and Y changed.
; ----------------------------------------------------------------------------
sp_merge:
        lda     PIN1
        ora     PIN2
.if PAGER_TEST
        beq     :+
        jmp     pgt_gc_pin
:
.else
        bne     mg_rts
.endif
        ldx     pg_lo           ; the clock's frames free to take: not
        ldy     #0              ; PIN0, not lent
mg_cnt: cpx     PIN0
        beq     mg_cnx
        lda     FR2PG,x
        cmp     #1
        beq     mg_cnx
        iny
mg_cnx: inx
        cpx     pg_hi
        bne     mg_cnt
        cpy     #3
        bcs     :+
mg_rts: rts
:
.if PAGER_TEST
        inc     pgt_mg
        bne     :+
        inc     pgt_mg+1
:
.endif
        jsr     sp_unlock_all   ; every page may give and take
        lda     #0              ; every temporary's header, before any
        jsr     tmp_bp          ; string moves
        lda     sp_lo
        sta     mg_s
mg_src: ldx     mg_s
        cpx     #$FF
        jeq     mg_turn
        lda     SPFREE,x
        beq     @to_mg_next     ; locked or full
        cmp     #255
        bne     @past_mg_next
@to_mg_next:
        jmp     mg_next         ; empty
@past_mg_next:
        sta     mg_x            ; its strings from the newest up
mg_str: lda     #$00            ; self-modified: mg_s, mg_x
mg_s = * - 1
        ldy     #$00            ; the string at mg_x: its descriptor
mg_x = * - 1                    ; through its header, then its length
        jsr     hd_get
        sta     mg_dp
        jsr     pg_vr
        sta     mg_l0+2
        lda     bp_dl
        sta     mg_l0+1
mg_l0:  lda     $FFFF
        sta     sp_l
        clc
        adc     #2
        bcc     :+
        lda     #255
:       sta     sp_len
.if PAGER_TEST
        bit     pgt_nofit
        bmi     @to_mg_on
.endif
        lda     mg_s            ; the highest page above with room
        inc     a
        sta     sp_stop
        ldx     #$FF
        jsr     sp_scan
        bcs     @past_mg_on
@to_mg_on:
        bra     mg_on           ; none: it stays
@past_mg_on:
        stx     mg_d
        txa
        tay
        jsr     gs_place_take   ; its room taken: A = its new F
        sta     mg_h
        lda     mg_s            ; the copy, header and text
        jsr     pg_r
        sta     PIN1
        sta     mg_cs+2
        lda     #$00            ; self-modified: mg_d
mg_d = * - 1
        jsr     pg_w
        sta     PIN2
        sta     mg_cd+2
        lda     mg_x
        sta     mg_cs+1
        lda     #$00            ; self-modified: mg_h
mg_h = * - 1
        sta     mg_cd+1
        ldy     sp_l
        iny
mg_cs:  lda     $FFFF,y
mg_cd:  sta     $FFFF,y
        dey
        cpy     #$FF
        bne     mg_cs
        stz     PIN1
        stz     PIN2
        lda     #$00            ; self-modified: mg_dp
mg_dp = * - 1
        jsr     pg_vw           ; the descriptor: its new place
        sta     mg_w1+2
        sta     mg_w2+2
        lda     bp_dl
        sta     mg_w1+1
        sta     mg_w2+1
        lda     mg_h
        clc
        adc     #2
        ldy     #1
mg_w1:  sta     $FFFF,y
        lda     mg_d
        iny
mg_w2:  sta     $FFFF,y
        lda     sp_l            ; the old copy goes: the newer strings
        ldx     mg_x            ; below it (already passed) slide up
        inx                     ; over it (sp_free)
        inx
        ldy     mg_s
        jsr     sp_free
mg_on:  lda     mg_x            ; on to the next older string, at the
        sec                     ; place past it (the moved ones below
        adc     sp_l            ; it slid up to it): to the top
        bcs     mg_next
        inc     a
        beq     mg_next
        sta     mg_x
        ldy     mg_s            ; (page $FF never gives: no $FC top)
        jmp     mg_str
mg_next:
        inc     mg_s
        jmp     mg_src
mg_turn:
        jsr     sp_turn
        jsr     sp_spg
.if PAGER_TEST
        jsr     pgt_spck
.endif
        jmp     tm_wait

; sp_turn — the empty pages of string space to its bottom, given up:
; each empty page above sp_lo, the highest first, swaps its rows in the
; page tables with sp_lo's (nothing is copied), and the strings that
; were at sp_lo get the page in their descriptors; sp_rise then gives
; the bottom up. A, X and Y changed.
sp_turn:
        jsr     sp_rise
        ldx     #$FE
sp_turn_f:
        cpx     sp_lo
        bcc     sp_turn_rts
        beq     sp_turn_rts
        lda     SPFREE,x
        cmp     #255
        beq     sp_turn_e
        dex
        bra     sp_turn_f
sp_turn_e:
        stx     mg_d
        ldy     sp_lo
        jsr     gc_swap
        ldx     #SP_LOCKS-1     ; a lock follows its page
:       lda     lk_pg,x
        cmp     sp_lo
        bne     :+
        lda     mg_d
        sta     lk_pg,x
:       dex
        bpl     :--
        ldy     mg_d
        jsr     sp_getf
        sta     fx_x
        lda     mg_d
        sta     fx_p
        sta     fx_n
        stz     fx_d
        stz     fx_e
        jsr     sp_fix
        bra     sp_turn
sp_turn_rts:
        rts

; gc_swap — pages X and Y's rows swap in PG2FR, PGUSED, PGSTATE and
; SPFREE (gc_tabs) and in PGSLOT (XRAM: paging.s pg_sl), and FR2PG
; follows. X kept; A and Y changed.
gc_swap:
        stx     mg_p
        sty     mg_q
        ldx     #3
gc_swap_t:
        lda     gc_tabs,x
        sta     gc_swap_l1+2
        sta     gc_swap_l2+2
        sta     gc_swap_s1+2
        sta     gc_swap_s2+2
        phx
        ldx     #$00            ; self-modified: mg_p
mg_p = * - 1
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
        ldx     mg_p            ; PGSLOT's: X's, then Y's
        jsr     pg_sl
        pha
        ldx     #$00            ; self-modified: mg_q
mg_q = * - 1
        jsr     pg_sl
        ldx     mg_p
        jsr     pg_sw
        pla
        ldx     mg_q
        jsr     pg_sw
        jsr     gc_swap_fr
        ldx     mg_p
gc_swap_fr:
        ldy     PG2FR,x
        beq     :+
        txa
        sta     FR2PG,y
:       rts

gc_tabs:
        .byte   >PG2FR, >PGUSED, >PGSTATE, >SPFREE

; ----------------------------------------------------------------------------
; String space's RAM. Most of it is operands of the code that reads it
; (here, and string.s's): each is set before it is read, but sp_avoid,
; assembled 0 (sp_reset). The rest is here: each is set before it is
; read (the locks, lk_pg and lk_f, are in ram.s, where they start at 0).
; sp_lo: the lowest string page (they are sp_lo up to $FF). sp_l: the
; length GETSPA places; sp_len: its size with its header (255 at most).
; sp_alt: the hint page before the last change (GETSPA tries it next).
; sp_avoid: a page GETSPA passes by (0: none; only CAT sets it, and
; clears it once STRINI has its room).
; sp_stop, sp_seen: sp_scan's lowest page and the most it passed.
; sp_free's: sf_l the length, sf_t and sf_p the text's low byte and
; page, sf_f F, sf_k the lock, sf_o the header.
; sp_fix's: fx_p the page, fx_x from, fx_e to, fx_d what the low byte
; gains, fx_n the new page.
; A code (bp_dl low, bp_h high), bp_dp a descriptor's page; tb_p and
; td_to, tmp_bp's and tmp_drop's. bp_t, sp_unlock's header, is bp_dp:
; never while bp_set runs.
; sp_merge's: mg_s the page that gives and mg_d the one that takes, mg_x
; and mg_h the header's place in each, mg_dp the descriptor's page; mg_p
; and mg_q, gc_swap's two pages.
; dsc_fn: dsc_walk's, what each descriptor goes to (string.s
; CHECK_VARIABLE).
; Callers' own: fr_dsc and fr_dsch, string.s FRESTK's temporary (fr_late
; frees it); in_x and in_xh, INSTR's and STRCMP's first string's
; descriptor (eval.s), and SWAP's second (var.s: it compares no
; strings); ps_old and ps_new, PUTSTR's and FIELD's old value (misc1.s,
; file.s) and PUTSTR's new one.
; ----------------------------------------------------------------------------
bp_t            = bp_dp
sw_b            = in_x
sw_bh           = in_xh
.if DIALECT = 5
.segment "LOWBSS"               ; (dialect 5's has the room)
.endif
ps_old:         .res 3
.segment "CODE"
ps_new:         .res 3
