.segment "CODE"

; ----------------------------------------------------------------------------
; PGT — the test build's statement (PAGER_TEST, defines.s): it drives the
; pager (paging.s) for the cases in tests/pager. PGT op[,a[,b[,c]]], each
; a byte; the answer, if any, goes to pgt_res (ram.s), for PEEK. The
; cases read and write frames with PEEK and POKE.
;   0,lo,hi    a sandbox: the clock takes only frames lo to hi, which
;              give up their pages first (written out when stale; a
;              pinned or lent frame is left as it is). They may be
;              frames of the clock's or RAM it does not use (a build
;              with CACHE_FRAMES).
;   1,p        pgt_res = pg_r(p), the frame        2,p  the same, pg_w
;   3,p        pgt_res = pg_vr(p)
;   4,n,f      pin frame f as PIN0, PIN1 or PIN2 (n 0-2; f 0: none)
;   5          pgt_res = pg_borrow                  6,f  pg_give(f)
;   7,lo,hi,k  pages lo to hi turn up k             8,lo,hi,k  down k
;   9,p        pg_free(p)
;   10         the sandbox ends: its lent frames come back, PIN1 and
;              PIN2 go, PIN0 is CHRGET's frame again, and the clock has
;              its own frames again. The pages in the
;              sandbox's frames stay there.
;   11         close basic.tmp, so the next read, write or seek fails.
;   12,f       f 128: text.s ln_ram copies every line that crosses a
;              page into a borrowed frame, as if the next page's frame
;              did not follow; f 0: as it is. With a sandbox, the frame
;              comes from it.
;   13,p       page p leaves its frame (written to basic.tmp), and the
;              frame is filled with $EE: what reads it without a lookup
;              sees $EE, and a lookup brings the page back (into the
;              sandbox, when there is one). A pinned page stays.
;   14         (not used)
;   15,lo,hi   pgt_res = the length string.s STRLIT finds for the text at
;              the 64 KB address hi*256+lo, to a 0 or a quote (it may
;              cross a page); the temporary it makes is dropped.
;   16,n       pgt_res = string space's state (gc.s): n 0 sp_lo, 1
;              sp_hint, 2 sp_bound, 3 to 18 SPG, 19 to 18+SP_LOCKS the
;              locks' pages, then their F (each page's F is SPFREE, RAM
;              at 2304, for PEEK).
;   17,p       pgt_res = page p's F, a locked page's from its lock.
;   18,f       f 128: a merge's moves find no page with room, so no
;              page empties; f 0: as it is.
;   19         pgt_res = pgt_spchk's answer: 0 when the page tables and
;              string space are right.
; In this build every free and every merge ends with pgt_spchk, and
; stops BASIC ("Internal error: sp n") when it finds something wrong; a
; merge that starts with PIN1 or PIN2 held stops it too ("Internal
; error: gc pins").
; ----------------------------------------------------------------------------
PGT:
        jsr     GETBYT
        stx     pgt_op
        ldy     #0
@arg:   jsr     CHRGOT
        beq     @go
        phy
        jsr     COMBYTE
        ply
        txa
        sta     pgt_a,y
        iny
        cpy     #3
        bne     @arg
@go:    lda     pgt_op
        asl     a
        tax
        lda     pgt_a
        jmp     (pgt_ops,x)

pgt_ops:
        .addr   pgt_box, pgt_r, pgt_w, pgt_vr, pgt_pin, pgt_borrow
        .addr   pgt_give, pgt_up, pgt_down, pgt_free, pgt_end, pgt_close
        .addr   pgt_copy, pgt_evict, pgt_rts, pgt_lit, pgt_sp, pgt_getf
        .addr   pgt_nofitset, pgt_chk

pgt_box:
        ldx     pgt_lo
        bne     :+                ; one sandbox at a time: keep the first
        ldx     pg_lo
        stx     pgt_lo
        ldx     pg_hi
        stx     pgt_hi
:       sta     pg_lo
        sta     pg_hand
        ldx     pgt_a+1
        inx
        stx     pg_hi
        ldx     pg_lo             ; empty its frames
@frame: cpx     PIN0
        beq     @next
        cpx     PIN1
        beq     @next
        cpx     PIN2
        beq     @next
        lda     FR2PG,x
        cmp     #2
        bcc     @next             ; empty or lent
        phx
        tay                       ; frame A, page X
        txa
        phy
        plx
        jsr     pg_drop
        plx
@next:  inx
        cpx     pg_hi
        bne     @frame
        rts

pgt_r:  jsr     pg_r
        bra     pgt_set
pgt_w:  jsr     pg_w
        bra     pgt_set
pgt_vr: jsr     pg_vr
        bra     pgt_set
pgt_borrow:
        jsr     pg_borrow
pgt_set:
        sta     pgt_res
        rts

pgt_pin:
        tax
        lda     pgt_a+1
        sta     PIN0,x
        rts

pgt_give:
        jmp     pg_give

; PGT 7 and 8: the run lo to hi (hi included) turns by k (paging.s
; pm_rot): up, its top k pages go to its bottom; down, its bottom k go
; to its top.
pgt_up: jsr     pgt_run
        sec
        sbc     pgt_a+2
        bra     pgt_rot
pgt_down:
        jsr     pgt_run
        lda     pgt_a+2
        clc
        adc     pm_p
pgt_rot:
        sta     pm_q
        jmp     pm_rot
pgt_run:
        sta     pm_p
        lda     pgt_a+1
        inc     a
        sta     pm_r
        rts

pgt_free:
        tax
        jmp     pg_free

pgt_close:
        lda     swap_fd
        jmp     ria_close

pgt_copy:
        sta     pgt_cross
        rts

pgt_evict:
        tax
        lda     PG2FR,x
        beq     pgt_rts
        cmp     PIN0              ; a pinned frame is left as it is
        beq     pgt_rts
        cmp     PIN1
        beq     pgt_rts
        cmp     PIN2
        beq     pgt_rts
        pha
        jsr     pg_drop           ; frame A, page X
        pla
        sta     @put+2
        lda     #$EE
        ldy     #0
@put:   sta     $FF00,y           ; (the frame, set above)
        iny
        bne     @put
pgt_rts:
        rts

pgt_sp: tax
        lda     sp_lo
        dex
        bmi     pgt_set1
        lda     sp_hint
        dex
        bmi     pgt_set1
        lda     sp_bound
        dex
        bmi     pgt_set1
        cpx     #16
        bcs     :+
        lda     SPG,x
        bra     pgt_set1
:       lda     lk_pg-16,x      ; the locks' pages, then their F
pgt_set1:
        sta     pgt_res
        rts
pgt_getf:
        tay
        jsr     sp_getf
        bra     pgt_set1
pgt_nofitset:
        sta     pgt_nofit
        rts
pgt_chk:
        jsr     pgt_spchk
        bra     pgt_set1

; pgt_spck — gc.s: after every free and every merge, the check; on a
; fault BASIC says so and ends. A, X, Y and the flags kept.
pgt_spck:
        php
        pha
        phx
        phy
        jsr     pgt_spchk
        bne     pgt_sp_bad
        ply
        plx
        pla
        plp
        rts
; pgt_fixbad — gc.s sp_fix's walk did not land on its end.
pgt_fixbad:
        lda     #8
pgt_sp_bad:
        pha
        jsr     CRDONZ
        lda     #<@msg
        ldy     #>@msg
        jsr     STROUT
        pla
        ora     #'0'
        jsr     OUTDO
        ldx     #0              ; the page, place and code it stopped at
:       phx
        lda     #' '
        jsr     OUTDO
        plx
        phx
        lda     pgt_bits,x
        tax
        lda     #0
        jsr     LINPRT
        plx
        inx
        cpx     #4
        bne     :-
        jmp     fatal_end
@msg:   .byte   "Internal error: sp ", 0

; pgt_spchk — the page tables and string space checked (gc.s): PGSLOT a
; permutation (1); every page's frame (pages 2 up) has that page in
; FR2PG (2); every page of string space is packed: from its F, each
; string's header names a descriptor that points back at it, with its
; length, and the last ends at the page's top (3); every descriptor
; whose text is in string space is named by its header, and its text is
; at or past its page's F, in a page that is not empty (4); each lock's
; page is in string space, shows 0, and is not empty (5); SPG and
; sp_bound cover every F, the hint is a string page, and sp_lo is not
; empty (6). The temporaries' headers are written first (tmp_bp), as
; any move does. Out: A = the first wrong, or 0; Z from A. pgt_bits to
; +3: where. The walks' bytes (INDEX, HIGHDS, DSCLEN, gc_pg, ap_t,
; dsc_fn, gc_len; DEST, ds_pg, ent_ary, ds_end) are kept. X and Y
; changed.
pgt_spchk:
        ldx     #1
:       lda     INDEX,x
        sta     ck_sv,x
        lda     HIGHDS,x
        sta     ck_sv+2,x
        lda     dsc_fn,x
        sta     ck_sv+4,x
        dex
        bpl     :-
        lda     DSCLEN
        sta     ck_sv+6
        lda     gc_pg
        sta     ck_sv+7
        lda     ap_t
        sta     ck_sv+8
        lda     gc_len
        sta     ck_sv+9
        .assert ds_end = ds_pg + 2 && ent_ary = ds_pg + 1, error, "pgt_spchk: ds_pg, ent_ary, ds_end"
        ldx     #3
:       lda     DEST,x          ; (DEST, then ds_pg, ent_ary, ds_end:
        pha                     ; the entry walk's, region.s)
        lda     ds_pg,x
        pha
        dex
        bpl     :-
        jsr     pgt_ck
        tay
        ldx     #0
:       pla
        sta     ds_pg,x
        pla
        sta     DEST,x
        inx
        cpx     #4
        bne     :-
        tya
        pha
        ldx     #1
:       lda     ck_sv,x
        sta     INDEX,x
        lda     ck_sv+2,x
        sta     HIGHDS,x
        lda     ck_sv+4,x
        sta     dsc_fn,x
        dex
        bpl     :-
        lda     ck_sv+6
        sta     DSCLEN
        lda     ck_sv+7
        sta     gc_pg
        lda     ck_sv+8
        sta     ap_t
        lda     ck_sv+9
        sta     gc_len
        lda     gc_pg           ; the walk's page, looked up again
        jsr     pg_vr
        sta     INDEX+1
        pla
        rts
ck_bit: .byte   $01, $02, $04, $08, $10, $20, $40, $80
pgt_ck:
        lda     #0
        jsr     tmp_bp
        ldx     #31             ; 1: PGSLOT
:       stz     pgt_sl,x
        dex
        bpl     :-
        inx
@sl:    lda     PGSLOT,x
        and     #7
        tay
        lda     PGSLOT,x
        lsr     a
        lsr     a
        lsr     a
        phx
        tax
        lda     ck_bit,y
        and     pgt_sl,x
        jne     @bad1
        lda     ck_bit,y
        ora     pgt_sl,x
        sta     pgt_sl,x
        plx
        inx
        bne     @sl
        ldx     #2              ; 2: FR2PG
@fr:    ldy     PG2FR,x
        beq     :+
        txa
        cmp     FR2PG,y
        jne     @bad2
:       inx
        bne     @fr
        ldx     sp_lo           ; 3: each page packed
@pg:    stx     ck_p
        txa
        tay
        jsr     sp_getf
        cmp     #255
        bne     @walk
        cpy     sp_lo           ; empty: not the lowest
        jeq     @bad6
        bra     @npg
@walk:  sta     ck_x
        cmp     #<MEMSIZ        ; page $FF: F may be its top, $FC
        bne     @s
        cpy     #$FF
        beq     @npg
@s:     lda     ck_p
        jsr     pg_r
        sta     @h0+2
        sta     @h1+2
        ldy     ck_x
@h0:    lda     $FF00,y
        sta     bp_dl
        iny
@h1:    lda     $FF00,y
        sta     pgt_bits+3
        jsr     bp_desc
        sta     ck_dp
        ldy     ck_dp
        lda     bp_dl
        jsr     dsc_get         ; A: the length, Y,X: the text
        cmp     #0
        beq     @to_bad3
        cpy     ck_p
        beq     @past_bad3
@to_bad3:
        jmp     @bad3
@past_bad3:
        sta     ck_l
        txa
        sec
        sbc     #2
        cmp     ck_x
        bne     @to_bad3
        lda     ck_x            ; on past it: to the top exactly
        sec
        adc     ck_l
        bcs     @to_bad3
        inc     a
        sta     ck_x
        beq     @end256
        ldy     ck_p
        cpy     #$FF
        bne     @s
        cmp     #<MEMSIZ
        beq     @npg
        bcc     @s
        bra     @bad3
@end256:
        ldy     ck_p
        cpy     #$FF
        beq     @bad3
@npg:   ldx     ck_p
        inx
        jne     @pg
        lda     #<@desc         ; 4: each descriptor named by its header
        sta     dsc_fn
        lda     #>@desc
        sta     dsc_fn+1
        stz     ck_bad
        jsr     dsc_walk
        lda     ck_bad
        bne     @rts
        ldx     #SP_LOCKS-1     ; 5: the locks
@lk:    ldy     lk_pg,x
        beq     @lkn
        cpy     sp_lo
        bcc     @bad5
        lda     SPFREE,y
        bne     @bad5
        lda     lk_f,x
        cmp     #255
        beq     @bad5
@lkn:   dex
        bpl     @lk
        lda     sp_hint         ; 6: the bounds
        cmp     sp_lo
        bcc     @bad6
        ldx     sp_lo
@b:     txa
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tay
        lda     SPFREE,x
        cmp     SPG,y
        beq     :+
        bcs     @bad6
:       cpx     sp_hint
        beq     :+
        bcc     :+
        cmp     sp_bound
        beq     :+
        bcs     @bad6
:       inx
        bne     @b
        lda     #0
@rts:   rts
@bad1:  plx
        lda     #1
        rts
@bad2:  lda     #2
        rts
@bad3:  lda     ck_p
        sta     pgt_bits
        lda     ck_x
        sta     pgt_bits+1
        lda     bp_dl
        sta     pgt_bits+2
        lda     #3
        rts
@bad5:  stx     pgt_bits
        lda     #5
        rts
@bad6:  stx     pgt_bits
        lda     #6
        rts
@desc:  cmp     sp_lo           ; (dsc_fn) A: the page, X: the place
        bcc     @dok
        sta     ck_p
        stx     ck_x
        tya                     ; the descriptor: INDEX + Y - 2, gc_pg
        sec
        sbc     #2
        clc
        adc     INDEX
        sta     ck_dl
        ldy     ck_p
        jsr     sp_getf         ; not an empty page; at or past its F
        cmp     #255
        beq     @dbad
        sta     ck_l
        lda     ck_x
        sec
        sbc     #2
        cmp     ck_l
        bcc     @dbad
        tay
        lda     ck_p
        jsr     pg_r
        sta     @d0+2
        sta     @d1+2
@d0:    lda     $FF00,y
        sta     bp_dl
        iny
@d1:    lda     $FF00,y
        sta     pgt_bits+3
        jsr     bp_desc
        cmp     gc_pg
        bne     @dbad
        lda     bp_dl
        cmp     ck_dl
        beq     @dre
@dbad:  lda     ck_bad
        bne     @dre
        lda     #4
        sta     ck_bad
        lda     ck_p
        sta     pgt_bits
        lda     ck_x
        sta     pgt_bits+1
        lda     ck_dl
        sta     pgt_bits+2
@dre:   lda     gc_pg           ; the walk's page again
        jsr     pg_vr
        sta     INDEX+1
@dok:   jmp     CHECK_BUMP

; pgt_gc_pin — a merge began with PIN1 or PIN2 held: BASIC says so and
; ends.
pgt_gc_pin:
        jsr     CRDONZ
        lda     #<@msg
        ldy     #>@msg
        jsr     STROUT
        jmp     fatal_end
@msg:   .byte   "Internal error: gc pins", 0

; The check's own (the test build's).
ck_sv:          .res 10
ck_p:           .res 1
ck_x:           .res 1
ck_l:           .res 1
ck_dl:          .res 1
ck_dp:          .res 1
ck_bad:         .res 1
pgt_sl:         .res 32

pgt_lit:
        ldy     pgt_a+1
        jsr     STRLIT
        lda     FAC
        sta     pgt_res
        ldx     FAC_LAST-1        ; the temporary it made dropped: the
        ldy     2,x               ; text is not its own, so it is not
        lda     1,x               ; freed, but a lock on its page goes
        tax                       ; (gc.s)
        jsr     sp_unlock
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jmp     FRETMS

; The sandbox's lent frames come back; the clock has its own frames.
pgt_end:
        ldx     pg_lo
@frame: lda     FR2PG,x
        dec     a
        bne     :+
        stz     FR2PG,x           ; lent: back, empty
:       inx
        cpx     pg_hi
        bne     @frame
        lda     TXTPTR+1          ; PIN0 back on CHRGET's frame (text.s
        sta     PIN0              ; keeps them together): the program
        stz     PIN1              ; runs on in the page it is in
        stz     PIN2
        lda     pgt_lo
        sta     pg_lo
        sta     pg_hand
        lda     pgt_hi
        sta     pg_hi
        stz     pgt_lo
        rts

; pgt_vchk — eval.s FRM_VARIABLE reads a value in LOWTR+1, taken as
; lowtr_pg's frame: if it is not, BASIC says so and ends (as pg_stuck).
; A, X and Y kept.
pgt_vchk:
        pha
        phx
        ldx     lowtr_pg
        lda     PG2FR,x
        cmp     LOWTR+1
        bne     @bad
        plx
        pla
        rts
@bad:   jsr     CRDONZ
        lda     #<@msg
        ldy     #>@msg
        jsr     STROUT
        jmp     fatal_end
@msg:   .byte   "Internal error: value frame", 0

; pgt_scnchk — text.s scn_go moves the cursor to page SCNPG in SCN+1,
; taken as its frame with no lookup: if it is not, BASIC says so and
; ends (as pg_stuck). A, X and Y kept.
pgt_scnchk:
        pha
        phx
        ldx     SCNPG
        lda     PG2FR,x
        cmp     SCN+1
        bne     @bad
        plx
        pla
        rts
@bad:   jsr     CRDONZ
        lda     #<@msg
        ldy     #>@msg
        jsr     STROUT
        jmp     fatal_end
@msg:   .byte   "Internal error: scn_go", 0
