.segment "CODE"

; ----------------------------------------------------------------------------
; PROGRAM TEXT IN THE 64 KB (the paged working memory, paging.s).
;
; The program's text lives in the 64 KB, which is in RAM only a page at a
; time, each page in some frame. A text address is a 64 KB address. The
; typed line (KBUF) and a line being read (INBUF) are pages 1 and 0,
; always in frames $03 and $02.
;
; CHRGET's cursor, TXTPTR, is a RAM address (the operand of its lda): in
; the frame that holds page TXTPG. So (TXTPTR's low byte, TXTPG) is the
; cursor's 64 KB address. Two rules keep this true:
; - TXTPTR+1 is always TXTPG's frame. Only chr_page, txt_prev, txt_set
;   (txt_pg, and the TXT_SET macro) and scn_go change TXTPTR+1 or
;   TXTPG; but numout.s's LIST read-back points TXTPTR at FOUTBUF,
;   plain RAM, with txt_raw set, and puts it back as it was before
;   anything looks up a page.
; - That frame is pinned (PIN0), so no lookup takes it. The same four
;   write PIN0, always with TXTPTR+1 (paging.s pg_init clears it at the
;   start; the test build's PGT 4 and 10 set it on purpose).
; Every text place that is kept (SAVTXT, a GOSUB's, a FOR's and the
; like) is a 64 KB address: TXTPTR's low byte and TXTPG. txt_set puts
; one back.
;
; Reading ahead of the cursor: a byte a few places on (Y up to 8) may be
; on the next page: txt_pk reads it there. A scan of unknown length (to
; the statement's end, the line's end) runs in SCN, a page's base, with Y
; the place in the page: "iny / bne / jsr scn_next" (SCN_INY) moves to
; the next page. Its end is (Y, SCNPG); scn_go moves the cursor there.
;
; A line's address (FNDLIN's LOWTR and the like) is a 64 KB address too.
; Its 4-byte header (link, number) may cross a page: hdr_rd and hdr_wr
; copy it to and from ln_h. ln_ram gives a RAM pointer to a whole line,
; for LIST and RENUM: where it is, or a copy in a borrowed frame when it
; crosses a page into a frame that does not follow.
; ----------------------------------------------------------------------------

; chr_page — CHRGET's cursor has run off its page (TXTPTR's low byte is
; 0): on to the next page. A changed; X and Y kept. While txt_raw's bit
; 7 is set (numout.s no_check: CHRGET reads FOUTBUF, plain RAM) it is on
; to the next RAM page, and TXTPG stays as it is.
chr_page:
        bit     txt_raw
        bmi     @raw
        phy
        inc     TXTPG
        ldy     TXTPG
        lda     PG2FR,y         ; (txt_pg's lookup, by Y)
        bne     :+
        jsr     txt_miss
:       sta     PGUSED,y
        sta     TXTPTR+1
        sta     PIN0
        ply
        rts
@raw:   inc     TXTPTR+1
        rts

; txt_prev — the cursor steps back from a page's first byte: to the page
; before (its low byte is still 0; the caller's dec makes it $FF). A, X
; and Y kept.
txt_prev:
        pha
        phx
        dec     TXTPG
        lda     TXTPG
        MAPR
        sta     TXTPTR+1
        sta     PIN0
        plx
        pla
        rts

; txt_set — TXTPTR = the 64 KB text address A (low), Y (page). Quick when
; it is on TXTPG's page already. A changed; X and Y kept (the flags
; differ by the way taken: no caller reads them). The TXT_SET macro
; (macros.s) is the same inline, for the busiest places.
; txt_pg — the same when page Y is not TXTPG's (TXTPTR's low byte set):
; TXTPG = Y, TXTPTR+1 = its frame, pinned (MAPR's lookup, by Y).
txt_set:
        sta     TXTPTR
        cpy     TXTPG
        bne     txt_pg
        rts
txt_pg:
        sty     TXTPG
        lda     PG2FR,y
        bne     :+
        jsr     txt_miss
:       sta     PGUSED,y
        sta     TXTPTR+1
        sta     PIN0
        rts
; txt_miss — pg_miss for page Y (txt_pg, chr_page). A = the frame; X and
; Y kept.
txt_miss:
        phx
        tya
        tax
        jsr     pg_miss                 ; (Y kept)
        plx
        rts

; txt_inc — TXTPTR on by one, onto the next page as need be. A, X, Y
; and C kept (match_word's C goes on to token_name).
txt_inc:
        inc     TXTPTR
        bne     :+
        php
        pha
        jsr     chr_page
        pla
        plp
:       rts

; txt_pk — A = the text byte Y places past the cursor, which may be on
; the next page. N and Z from A; X and Y kept.
txt_pk:
        tya
        clc
        adc     TXTPTR
        bcs     @next
        lda     (TXTPTR),y
        rts
@next:  bit     txt_raw                 ; plain RAM (chr_page)
        bpl     :+
        lda     (TXTPTR),y
        rts
:       phx
        phy
        tay                             ; its place in the next page
        lda     TXTPG
        inc     a
        MAPR
        sta     @ld+2
@ld:    lda     $FF00,y                 ; (the frame, set above)
        ply
        plx
        ora     #0
        rts

; fn_pk — A = the text byte at fn_p, an FN definition's 64 KB place
; (misc2.s). N and Z from A; X and Y changed.
fn_pk:
        lda     fn_p+1
        jsr     scn_at
        ldy     fn_p
        lda     (SCN),y
        rts

; scn_txt — a scan from the cursor: SCN at its page, Y at its place. A
; changed; X kept.
scn_txt:
        lda     TXTPTR+1
        sta     SCN+1
        lda     TXTPG
        sta     SCNPG
        ldy     TXTPTR
        rts

; scn_at — SCN at page A of the 64 KB, to be read (scn_atw: written). X
; = the page; Y kept.
scn_atw:
        sta     SCNPG
        MAPW
        bra     scn_set
scn_at:
        sta     SCNPG
        MAPR
scn_set:
        sta     SCN+1
        rts

; scn_next — Y has run off SCN's page (SCN_INY): SCN at the next one, to
; be read (scn_nextw: written). A, X and Y kept.
scn_nextw:
        pha
        phx
        inc     SCNPG
        lda     SCNPG
        MAPW
        bra     scn_nset
scn_next:
        pha
        phx
        inc     SCNPG
        lda     SCNPG
        MAPR
scn_nset:
        sta     SCN+1
        plx
        pla
        rts

; scn_go — the cursor to the scan's place Y (DATA, REM, IF's ELSE).
; SCN is SCNPG's frame (looked up by scn_next or taken from TXTPTR+1),
; so it needs no lookup: no caller looks a page up between the scan's
; last SCN and here (the test build checks it: pgtest.s pgt_scnchk).
; A changed; X and Y kept.
scn_go:
        sty     TXTPTR
        lda     SCNPG
        cmp     TXTPG
        bne     @pg
        rts
@pg:
.if PAGER_TEST
        jsr     pgt_scnchk
.endif
        sta     TXTPG
        lda     SCN+1
        sta     TXTPTR+1
        sta     PIN0
        rts

; scn_end — A (low), Y (page) = the scan's place Y (FOR's end of
; statement). X kept.
scn_end:
        tya
        ldy     SCNPG
        rts

; ----------------------------------------------------------------------------
; LINE HEADERS
; ----------------------------------------------------------------------------

; hdr_rd — ln_h = the 4 header bytes (link, number) of the line at the 64
; KB address A (low), X (page). The link's high byte is 0 at the end of
; the program, where there is no number (what is read there is not
; used). SCN is left at the last byte's page, Y at its place. A and X
; changed.
hdr_rd:
        pha
        txa
        jsr     scn_at
        ply
        ldx     #0
@b:     lda     (SCN),y
        sta     ln_h,x
        inx
        cpx     #4
        beq     hdr_rts
        SCN_INY
        bra     @b
hdr_rts:
        rts

; hdr_wr — the 4 header bytes in ln_h to the line at A (low), X (page).
; A, X and Y changed.
hdr_wr:
        pha
        txa
        jsr     scn_atw
        ply
        ldx     #0
@b:     lda     ln_h,x
        sta     (SCN),y
        inx
        cpx     #4
        beq     hdr_rts
        SCN_INYW
        bra     @b

; ----------------------------------------------------------------------------
; ln_ram — a RAM pointer to the whole line at the 64 KB address A (low),
; X (page), in LOWTRX, good until ln_done: in place, its frame pinned
; (PIN1, and PIN2 for a second page whose frame follows the first), or
; else copied into a borrowed frame (bnc_fr), which no lookup takes.
; ln_ramw: the same for a line to be changed: in place its pages are
; marked written; a copy is written back by ln_done. The header is read
; first (hdr_rd): ln_h holds it, and the line's length is its link less
; its address (a line is under 256 bytes). Uses LOWTRX, SCN; A, X and Y
; changed.
; ----------------------------------------------------------------------------
ln_ramw:
        ldy     #$80
        bra     ln_rams
ln_ram:
        ldy     #0
ln_rams:
        sty     bnc_w
        sta     bnc_at
        stx     bnc_at+1
        stz     PIN2
        jsr     hdr_rd                  ; ln_h: the link, for the length
        lda     ln_h
        sec
        sbc     bnc_at
        sta     bnc_len
        lda     bnc_at+1
        jsr     @map                    ; its first page
        sta     PIN1
        sta     LOWTRX+1
        lda     bnc_at
        sta     LOWTRX
        clc
        adc     bnc_len
        bcc     @done                   ; all in one page (the byte after
        beq     @done                   ; it may be past the page)
        lda     bnc_at+1                ; its second page: in place when
        inc     a                       ; its frame follows the first
        jsr     @map
        sta     PIN2
.if PAGER_TEST
        bit     pgt_cross               ; (the test build: copy it anyway)
        bmi     @copy
.endif
        dec     a
        cmp     PIN1
        beq     @two
@copy:  lda     bnc_fr                  ; else a copy in a borrowed frame
        bne     :+
        jsr     pg_borrow
        sta     bnc_fr
:       sta     @put+2
        sta     LOWTRX+1
        stz     LOWTRX
        lda     PIN1
        sta     @get+2
        ldx     bnc_at
        ldy     #0
@b:
@get:   lda     $FF00,x                 ; (the line's frame, set above)
@put:   sta     $FF00,y                 ; (the bounce frame, set above)
        iny
        cpy     bnc_len
        beq     @copied
        inx
        bne     @b
        lda     PIN2                    ; on in the second page
        sta     @get+2
        bra     @b
@copied:
        stz     PIN1                    ; a copy needs no pins
        stz     PIN2
        inc     bnc_w                   ; bit 0: a copy
@done:  rts
@two:   lda     bnc_fr                  ; in place on two pages: a frame
        beq     @done                   ; borrowed for an earlier line goes
        stz     bnc_fr                  ; back, or with PIN0 too a 4-frame
        jmp     pg_give                 ; cache would have none left for
                                        ; the lookups while the line is held
                                        ; (RENUM's ren_find, LIST's next
                                        ; header)
@map:   bit     bnc_w                   ; page A's frame, to be read or
        bmi     :+                      ; written
        MAPR
        rts
:       MAPW
        rts

; ln_done — the line from ln_ram is done with: a copy to be changed
; (ln_ramw) is written back to the 64 KB, and the pins go. A, X and Y
; changed.
ln_done:
        lda     bnc_w
        cmp     #$81                    ; a copy, to be written back
        bne     @unpin
        lda     bnc_fr
        sta     @get+2
        lda     bnc_at+1
        jsr     scn_atw
        ldx     #0
        ldy     bnc_at
@b:
@get:   lda     $FF00,x                 ; (the bounce frame, set above)
        sta     (SCN),y
        inx
        cpx     bnc_len
        beq     @unpin
        SCN_INYW
        bra     @b
@unpin: stz     PIN1
        stz     PIN2
        stz     bnc_w
        rts

; ln_free — ln_ram's pins go, and the bounce frame, if one is borrowed,
; goes back to the cache. At the end of LIST and RENUM, and on every way
; back to the prompt (L2351) or to a trap (err_clean), so a Break or an
; error part-way leaves none. A and X changed.
ln_free:
        stz     PIN1
        stz     PIN2
        stz     bnc_w
        lda     bnc_fr
        beq     :+
        stz     bnc_fr
        jmp     pg_give
:       rts

; ln_put — a new line into the program at LOWTR (a 64 KB address): its
; header from ln_h, then its text from KBUF, EOLPNTR bytes in all
; (NUMBERED_LINE). It may cross a page. A, X and Y changed.
ln_put:
        lda     LOWTR+1
        jsr     scn_atw
        ldy     LOWTR
        ldx     #0
@b:     cpx     #4
        bcs     :+
        lda     ln_h,x
        bra     :++
:       lda     KBUF-4,x
:       sta     (SCN),y
        inx
        cpx     EOLPNTR
        beq     @rts
        SCN_INYW
        bra     @b
@rts:   rts

; ----------------------------------------------------------------------------
; BLOCK MOVES IN THE 64 KB, a part at a time: each part lies in one page
; of the source and one of the destination, which are looked up (the
; source pinned in PIN1 while the destination is looked up; PIN2 the
; destination), and copied through patched absolute operands. Up to 256
; bytes a part. mv_k: the part's size less 1; mv_cnt: the bytes left.
; ----------------------------------------------------------------------------

; mv_up — a block moved up in the 64 KB, for program text
; (NUMBERED_LINE): the block from LOWTR up to HIGHTR (not included) is
; copied up, so that it ends at HIGHDS (not included), from its top
; down; the two may overlap.
; At the end HIGHTR is LOWTR (the block's old start) and HIGHDS its new
; start, where LOWTR's byte went. A, X and Y changed.
mv_up:
        sec
        lda     HIGHTR
        sbc     LOWTR
        sta     mv_cnt
        lda     HIGHTR+1
        sbc     LOWTR+1
        sta     mv_cnt+1
mv_uprt:
        lda     mv_cnt
        ora     mv_cnt+1
        jeq     mv_end
        lda     HIGHTR                  ; the part: to the start of the
        dec     a                       ; source's last page, of the
        sta     mv_k                    ; destination's, or the block's
        lda     HIGHDS
        dec     a
        jsr     mv_less
        clc                             ; both ends down by the part
        lda     HIGHTR
        sbc     mv_k
        sta     HIGHTR
        bcs     :+
        dec     HIGHTR+1
:       clc
        lda     HIGHDS
        sbc     mv_k
        sta     HIGHDS
        bcs     :+
        dec     HIGHDS+1
:       ldx     #HIGHTR
        ldy     #HIGHDS
        jsr     mv_map
        ldy     mv_k
mv_ul:  lda     $FFFF,y                 ; (patched: the source)
mv_us:  sta     $FFFF,y                 ; (patched: the destination)
        dey
        cpy     #$FF
        bne     mv_ul
        bra     mv_uprt

; mv_down — the block of mv_cnt bytes at INDEX copied down to DEST, from
; its bottom up, a byte at a time; the two may overlap, DEST at or below
; INDEX. (With DEST above INDEX the first bytes repeat: MID$=, string.s.)
; INDEX and DEST end past the block and the copy. A, X and Y changed.
mv_down:
mv_dnpt:
        lda     mv_cnt
        ora     mv_cnt+1
        beq     mv_end
        lda     INDEX                   ; the part: to the end of the
        eor     #$FF                    ; source's page, of the
        sta     mv_k                    ; destination's, or the block
        lda     DEST
        eor     #$FF
        jsr     mv_less
        ldx     #INDEX
        ldy     #DEST
        jsr     mv_map
        ldy     #0
mv_dl:  lda     $FFFF,y                 ; (patched: the source)
mv_ds:  sta     $FFFF,y                 ; (patched: the destination)
        cpy     mv_k
        iny
        bcc     mv_dl
        sec                             ; both on by the part
        lda     INDEX
        adc     mv_k
        sta     INDEX
        bcc     :+
        inc     INDEX+1
:       sec
        lda     DEST
        adc     mv_k
        sta     DEST
        bcc     mv_dnpt
        inc     DEST+1
        bra     mv_dnpt
mv_end: stz     PIN1
        stz     PIN2
        rts

; mv_less — mv_k = the least of mv_k, A and the bytes left less 1; then
; mv_cnt less the part (mv_k + 1). A changed.
mv_less:
        cmp     mv_k
        bcs     :+
        sta     mv_k
:       lda     mv_cnt+1
        bne     :+                      ; 256 or more left
        lda     mv_cnt
        dec     a
        cmp     mv_k
        bcs     :+
        sta     mv_k
:       clc
        lda     mv_cnt
        sbc     mv_k
        sta     mv_cnt
        bcs     :+
        dec     mv_cnt+1
:       rts

; mv_map — the part's source at the zero-page pointer X, read, pinned
; (PIN1), or as it is with bit 7 of mv_ram (plain RAM); its destination
; at the pointer Y, written (PIN2): their RAM addresses patched into
; both loops (mv_up's, mv_down's). A, X and Y changed.
mv_map:
        lda     0,x
        sta     mv_ul+1
        sta     mv_dl+1
        lda     0,y
        sta     mv_us+1
        sta     mv_ds+1
        lda     1,y
        pha
        lda     1,x
        bit     mv_ram
        bmi     :+
        MAPR
        sta     PIN1
:       sta     mv_ul+2
        sta     mv_dl+2
        pla
        MAPW
        sta     mv_us+2
        sta     mv_ds+2
        sta     PIN2
        rts

; mv_fill — mv_cnt bytes at DEST set to A, a part (one page) at a time;
; DEST ends past them. A, X and Y changed.
mv_fill:
        sta     mv_fb+1
mv_fpt: lda     mv_cnt
        ora     mv_cnt+1
        beq     mv_frts
        lda     #$FF                    ; the part: to the end of DEST's
        sta     mv_k                    ; page, or the bytes left
        lda     DEST
        eor     #$FF
        jsr     mv_less
        lda     DEST
        sta     mv_fs+1
        lda     DEST+1
        MAPW
        sta     mv_fs+2
        ldy     #0
mv_fb:  lda     #$FF                    ; (patched: the byte)
mv_fs:  sta     $FFFF,y                 ; (patched: the place)
        cpy     mv_k
        iny
        bcc     mv_fs
        sec                             ; on by the part
        lda     DEST
        adc     mv_k
        sta     DEST
        bcc     mv_fpt
        inc     DEST+1
        bra     mv_fpt
mv_frts:   rts

; fake_put — the fake end of program (GW-BASIC's ENDPRG, program.s) at
; FAKE_END in the 64 KB: ":", then a line's end and a zero link. Put
; there once basic.tmp is opened (swap_open); string space is below it.
; A, X and Y changed.
fake_put:
        lda     #>FAKE_END
        jsr     scn_atw
        ldy     #<FAKE_END
        lda     #':'
        ldx     #3
:       sta     (SCN),y
        dex
        bmi     :+                      ; (no step past the last: the
        SCN_INYW                        ; page after may be no page)
        lda     #0
        bra     :-
:       rts
