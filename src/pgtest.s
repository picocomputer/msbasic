.segment "CODE"

; ----------------------------------------------------------------------------
; PGT — the test build's statement (PAGER_TEST, defines.s): it drives the
; pager (paging.s) for the cases in tests/pager. PGT op[,a[,b[,c]]], each
; a byte; the answer, if any, goes to pgt_res (ram.s), for PEEK. The
; cases read and write frames with PEEK and POKE.
;   0,lo,hi    a sandbox: the clock takes only frames lo to hi. Those
;              must be free memory (between the variables and the
;              strings), as the identity map holds program memory.
;   1,p        pgt_res = pg_r(p), the frame        2,p  the same, pg_w
;   3,p        pgt_res = pg_vr(p)
;   4,n,f      pin frame f as PIN0, PIN1 or PIN2 (n 0-2; f 0: none)
;   5          pgt_res = pg_borrow                  6,f  pg_give(f)
;   7,lo,hi,k  pg_up                                8,lo,hi,k  pg_down
;   9,p        pg_free(p)
;   10         the sandbox ends: each of its frames holds its own page
;              again (read back from basic.tmp), no pins, and the clock
;              has its own frames again.
;   11         close basic.tmp, so the next read, write or seek fails.
;   12,f       f 128: text.s ln_ram copies every line that crosses a
;              page into a borrowed frame, as if the next page's frame
;              did not follow (under the identity map it always does);
;              f 0: as it is. With a sandbox, the frame comes from it.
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
        .addr   pgt_copy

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

; Every frame of the sandbox gives up what it holds (pages written out
; when stale; lent frames back), then takes its own page back.
pgt_end:
        ldx     pg_lo
@out:   phx
        lda     FR2PG,x
        cmp     #2
        bcc     @empty
        tay
        txa
        phy
        plx
        jsr     pg_drop           ; frame A, page X
@empty: plx
        stz     FR2PG,x
        inx
        cpx     pg_hi
        bne     @out
        ldx     pg_lo
@in:    txa
        phx
        jsr     pg_load           ; frame A, page X
        plx
        inx
        cpx     pg_hi
        bne     @in
        stz     PIN0
        stz     PIN1
        stz     PIN2
        lda     pgt_lo
        sta     pg_lo
        sta     pg_hand
        lda     pgt_hi
        sta     pg_hi
        stz     pgt_lo
        rts
