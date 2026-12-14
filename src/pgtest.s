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
;   7,lo,hi,k  pg_up                                8,lo,hi,k  pg_down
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
;              sp_hint, 2 sp_bound, 3 to 18 SPG (each page's F is
;              SPFREE, RAM at 2304, for PEEK).
;   17,f       f 128: a collection squeezes with one map frame (a window
;              of 4 pages), as in the 4-frame build; f 0: as it is.
;   18,f       f 128: a collection's moves find no page with room, so no
;              page empties; f 0: as it is.
;   19         pgt_res = pgt_gchk's answer: 0 when the page tables and
;              string space are right.
; Every collection in this build ends with pgt_gchk, and stops BASIC
; ("Internal error: gc n") when it finds something wrong; one that
; starts with PIN1 or PIN2 held stops it too ("Internal error: gc pins").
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
        .addr   pgt_copy, pgt_evict, pgt_rts, pgt_lit, pgt_sp, pgt_k1set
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

pgt_up: jsr     pgt_run
        jmp     pg_up
pgt_down:
        jsr     pgt_run
        jmp     pg_down
pgt_run:
        ldx     pgt_a+1
        ldy     pgt_a+2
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
        lda     SPG,x
pgt_set1:
        sta     pgt_res
        rts
pgt_k1set:
        sta     pgt_k1
        rts
pgt_nofitset:
        sta     pgt_nofit
        rts
pgt_chk:
        jsr     pgt_gchk
        bra     pgt_set1

; pgt_gchk — the page tables and string space checked (gc.s): PGSLOT a
; permutation (1); every page's frame (pages 2 up) has that page in
; FR2PG (2); each page a collection gave up (gc_old up to sp_lo, from
; GARBAG only: pgt_gchk1) has no frame (3); every string in string space
; lies in [F, top) of its page (4: pgt_bits+1 to +4 say which); SPG and
; sp_bound cover every F (5). Out: A = the first wrong, or 0; Z from A.
; INDEX, DSCLEN, HIGHDS, gc_pg and ap_t changed (dsc_walk).
pgt_gchk1:
        ldx     gc_old
@rel:   cpx     sp_lo
        bcs     pgt_gchk
        lda     PG2FR,x
        beq     :+
        lda     #3
        rts
:       inx
        bra     @rel
pgt_gchk:
        ldx     #31
:       stz     pgt_bits,x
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
        lda     gc_bit,y
        and     pgt_bits,x
        bne     @bad1
        lda     gc_bit,y
        ora     pgt_bits,x
        sta     pgt_bits,x
        plx
        inx
        bne     @sl
        ldx     #2
@fr:    ldy     PG2FR,x
        beq     :+
        txa
        cmp     FR2PG,y
        bne     @bad2
:       inx
        bne     @fr
        ldx     sp_lo           ; the bounds
@b:     txa
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        tay
        lda     SPFREE,x
        cmp     SPG,y
        beq     :+
        bcs     @bad5
:       cpx     sp_hint
        beq     :+
        bcc     :+
        cmp     sp_bound
        beq     :+
        bcs     @bad5
:       inx
        bne     @b
        stz     pgt_bits        ; the strings
        lda     #<@desc
        sta     dsc_fn
        lda     #>@desc
        sta     dsc_fn+1
        jsr     dsc_walk
        lda     pgt_bits
        rts
@bad1:  plx
        lda     #1
        rts
@bad2:  lda     #2
        rts
@bad5:  lda     #5
        rts
@desc:  cmp     sp_lo           ; (dsc_fn) A: the page, X: the place
        bcc     @ok
        tay
        txa
        cmp     SPFREE,y
        bcc     @bad4
        clc
        adc     gc_len
        bcs     @top            ; to 256 or past
        cpy     #$FF
        bne     @ok
        cmp     #<MEMSIZ+1
        bcc     @ok
        bra     @bad4
@top:   bne     @bad4           ; past 256
        cpy     #$FF
        bne     @ok
@bad4:  lda     #4
        sta     pgt_bits
        sty     pgt_bits+1
        stx     pgt_bits+2
        lda     gc_len
        sta     pgt_bits+3
        lda     SPFREE,y
        sta     pgt_bits+4
@ok:    jmp     CHECK_BUMP

; pgt_gc_pin, pgt_gc_bad — a collection began with PIN1 or PIN2 held, or
; ended with pgt_gchk's answer A not 0: BASIC says so and ends (for 4,
; with the string's page, place and length and the page's F).
pgt_gc_pin:
        lda     #'P'
pgt_gc_bad:
        pha
        jsr     CRDONZ
        lda     #<@msg
        ldy     #>@msg
        jsr     STROUT
        pla
        cmp     #'P'
        bne     :+
        lda     #<@pins
        ldy     #>@pins
        jsr     STROUT
        jmp     fatal_end
:       pha
        ora     #'0'
        jsr     OUTDO
        pla
        cmp     #4              ; a string out of place: its page, place,
        bne     @end            ; length and the page's F
        ldx     #1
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
        cpx     #5
        bne     :-
@end:   jmp     fatal_end
@msg:   .byte   "Internal error: gc ", 0
@pins:  .byte   "pins", 0

pgt_lit:
        ldy     pgt_a+1
        jsr     STRLIT
        lda     FAC
        sta     pgt_res
        lda     FAC_LAST-1        ; the temporary, if it made one (its
        ldy     FAC_LAST          ; text stays)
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
