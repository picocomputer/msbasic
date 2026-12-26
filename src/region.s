.segment "CODE"

; ----------------------------------------------------------------------------
; THE REGIONS OF THE 64 KB (the paged working memory, paging.s).
;
; From the bottom up:
;   TXTTAB .. TXTEND    the program's text (text.s), the end marker's
;                       link last; TXTEND is the byte after it
;   RBTAB ..            the record buffers, a page each for every open
;                       random file (file.s); its first page is the one
;                       after TXTEND's, rounded up (a CHAIN, or LOAD ,R,
;                       may leave a gap while its file is read)
;   VARPG .. VAREND     the simple variables and FN entries (var.s)
;   ARYPG .. ARYEND     the arrays (array.s): ARYTAB the first, STREND
;                       the end of the last, ARYLAST the last
;   ... free pages ...
;   sp_lo .. MEMSIZ     the strings, growing down a page at a time
;                       (gc.s)
; RBTAB, VARPG, ARYPG and ARYEND are page starts. Only the text and
; the strings cross pages: a simple variable or an array's header is
; placed so that it does not, and an array's elements are on multiples
; of their size (2, 4 or 8), so no element does either.
;
; A region grows by whole pages, and everything above it moves up to
; make room (rg_mv): a simple variable that does not fit moves the
; arrays (rg_grow); a random file opened moves the simple variables and
; the arrays (file.s rb_take), and one closed moves them back down; a
; program line that needs a page moves all three (rg_step). The pages are
; moved whole (pg_shift), so nothing in them changes place in its page.
; What points at them is put right: the region pointers, the chains
; (linked again, var_relink), the FOR frames' variables (rg_for), the record
; buffers' pages (f_bufhi) and the strings FIELD put in them (rb_walk).
; Nothing else that points into them is kept across a move: a simple
; variable is made only at a statement's level (in an expression a
; name not there reads as 0, var.s NAMENOTFOUND), with no array's
; address held but SWAP's first, which it puts right, and OPEN and CLOSE are statements.
;
; A RAM address from a lookup (MAPR, MAPW) is good only until the next
; lookup, unless its frame is pinned: a variable's address (PTRGET's
; result, FORPNT and the like) is kept as a 64 KB address and looked up
; where it is read or written. A value's or a string descriptor's
; address may be in zero page or the stack (a temporary, an FN
; parameter): pg_vr and pg_vw (paging.s) leave those as they are.
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; rg_room — room for A pages more above the arrays (ARYEND), below the
; strings (sp_lo); too few, the string pages are merged (gc.s sp_merge),
; which gives up the pages it empties, then too few is Out of memory.
; Not while CHAIN reads its file (lsav_chain), as GW-BASIC's REASON:
; CHAIN has just merged. A, X and Y changed.
; ----------------------------------------------------------------------------
rg_room:
        sta     rg_need
        jsr     rg_test
        bcs     rg_rts
        lda     lsav_chain
        bne     @mem
        jsr     sp_merge
        jsr     rg_test
        bcs     rg_rts
@mem:   jmp     MEMERR
; rg_test — A = the pages free (ARYEND up to sp_lo); C=1 when they are
; rg_need or more.
rg_test:
        lda     sp_lo
        sec
        sbc     ARYEND
        cmp     #$00            ; self-modified: rg_need
rg_need = * - 1
rg_rts: rts

; ----------------------------------------------------------------------------
; rg_grow — the simple variables need a page more (var.s vs_place): the
; arrays move up one page into a free one. Out of memory when there is
; none. A, X and Y changed.
; ----------------------------------------------------------------------------
rg_grow:
        lda     #1
        sta     rg_k            ; (rg_room keeps it)
        jsr     rg_room
        lda     ARYPG
        sta     rg_from
        stz     rg_what
        ; on into rg_mv

; ----------------------------------------------------------------------------
; rg_mv — the pages from rg_from up to ARYEND (not included) move rg_k
; pages, up or down (signed, not 0; the room above is the caller's to
; find, and below are pages given up), by pg_shift; the pages left at
; the top by a move down are given up. Then everything that pointed
; into them gains rg_k pages: the arrays' pointers (ARYPG, ARYTAB,
; STREND, ARYEND, ARYLAST); with bit 7 of rg_what, the simple
; variables' (VARPG, VAREND) too, and with bit 6 RBTAB; the chains,
; linked again (var_relink); with bit 5, the FOR frames'
; variables (rg_for: only at a statement's level, where SAVSTK is the
; statement's). The record buffers are the caller's (rg_step, file.s).
; A, X, Y, INDEX, DEST and the entry walk's (ent_first) changed.
; ----------------------------------------------------------------------------
rg_mv:
        lda     #$00            ; self-modified: rg_from
rg_from = * - 1
        ldx     ARYEND
        jsr     pg_shift
        bit     rg_k
        bpl     @ptr
        lda     ARYEND          ; a move down: the top pages are given up
        tax
        clc
        adc     rg_k
        jsr     pg_rel
@ptr:   ldx     #5              ; ARYTAB's and ARYLAST's (and RBTAB's,
        bit     rg_what         ; bit 6) page bytes: ARYTAB+5 down to +1
        bvs     @ary            ; (ram.s)
        ldx     #3
@ary:   lda     ARYTAB,x
        clc
        adc     rg_k
        sta     ARYTAB,x
        dex
        dex
        bpl     @ary
        ldx     #VARPG-STREND   ; with bit 7 VARPG and VAREND's; ARYEND,
        bit     rg_what         ; ARYPG and STREND's: STREND+9 down to
        bmi     @var            ; +1 (ram.s)
        ldx     #ARYEND-STREND
@var:   lda     STREND,x
        clc
        adc     rg_k
        sta     STREND,x
        dex
        dex
        bpl     @var
        jsr     var_relink
        lda     rg_what
        and     #$20
        beq     rg_rts
        ; on into rg_for

; ----------------------------------------------------------------------------
; rg_for — every FOR frame on the stack: its variable (FR_VAR, a 64 KB
; address in the simple variables) gains rg_k pages. The frames are
; from SAVSTK up (the running statement's): FOR, WHILE, GOSUB and an
; event's GOSUB frames; anything else ends them. A GOSUB frame (5
; bytes) has the return to NEWSTT under it (2 bytes: flow2.s RETURN,
; events.s), and the frames of the code that called it are under that.
; A and X changed.
; ----------------------------------------------------------------------------
rg_for:
        ldx     SAVSTK
@f:     cpx     #STACK_TOP      ; the stack's top: $0200's byte is no
        beq     @rts            ; frame (defines.s)
        lda     STACK+1,x
        cmp     #TOKEN_FOR
        bne     @w
        lda     STACK+FR_VAR+1,x
        clc
        adc     rg_k
        sta     STACK+FR_VAR+1,x
        txa
        clc
        adc     #BYTES_PER_FRAME
        bra     @on
@w:     cmp     #TOKEN_WHILE
        bne     @g
        txa
        clc
        adc     #WH_FRAME
        bra     @on
@g:     cmp     #TOKEN_GOSUB
        beq     @sub
        dec     a               ; an event's: EV_FRAME (1) to EV_N
        cmp     #EV_N           ; (events.s)
        bcs     @rts
@sub:   txa                     ; the frame and the return under it
        clc
        adc     #5+2
@on:    tax
        bcc     @f              ; (past the stack's top: the end)
@rts:   rts

; ----------------------------------------------------------------------------
; rg_step — the record buffers start at page rg_dst: they, the simple
; variables and the arrays move there, by whole pages, with their
; fix-ups (rg_mv; the record buffers' pages in f_bufhi, and the strings
; FIELD put in them, rb_walk). A move up needs the room (rg_room: Out of
; memory). rg_step is for a line entered (program.s). rg_fit: rg_dst is
; the page after the program's text, rounded up (var_clear; CHAIN's
; end). rg_k is signed, so a move of more than 128
; pages (a long program gone) is made in steps of 128. LOWTR and HIGHDS
; kept; A, X and Y changed.
; ----------------------------------------------------------------------------
rg_fit:
        lda     TXTEND          ; TXTEND's page, rounded up
        cmp     #1
        lda     TXTEND+1
        adc     #0
        sta     rg_dst
rg_step:
        lda     LOWTR+1         ; LOWTR and HIGHDS kept (the walks take
        pha                     ; them): NUMBERED_LINE's, var_clear's
        lda     LOWTR
        pha
        lda     HIGHDS+1
        pha
        lda     HIGHDS
        pha
        jsr     rg_stp
        pla
        sta     HIGHDS
        pla
        sta     HIGHDS+1
        pla
        sta     LOWTR
        pla
        sta     LOWTR+1
        rts
rg_stp:
        lda     #$00            ; self-modified: rg_dst
rg_dst = * - 1
        sec
        sbc     RBTAB
        bne     :+
        rts
:       bcc     @down
        cmp     #$80            ; up 128 pages or more: 127 at a time
        bcc     :+
        lda     #$7F
:       sta     rg_k
        jsr     rg_room
        bra     @go
@down:  cmp     #$80            ; down more than 128: 128 at a time
        bcs     :+
        lda     #$80
:       sta     rg_k
@go:    lda     VARPG           ; record buffers to move?
        cmp     RBTAB
        beq     @move
        scr_take SC_RL, rl_lo, 5
        sta     rl_hi           ; the strings FIELD put in them: by the
        lda     RBTAB           ; same pages (file.s rb_desc)
        sta     rl_lo
        lda     rg_k
        sta     rl_d
        stz     rl_e
        jsr     rb_walk
        jsr     rb_each         ; each open random file's buffer page
@move:  scr_drop SC_RL, rl_lo, 5
        lda     RBTAB
        sta     rg_from
        lda     #$C0            ; all three regions
        sta     rg_what
        jsr     rg_mv
        bra     rg_stp

; rb_each — every open random file's buffer page (f_bufhi) in pages
; rl_lo up to rl_hi (not included) gains rg_k. A and X changed.
rb_each:
        ldx     #F_MAX
@f:     lda     f_mode,x
        and     #$7F
        cmp     #FM_RANDOM
        bne     @n
        lda     f_bufhi,x
        cmp     rl_lo
        bcc     @n
        cmp     rl_hi
        bcs     @n
        clc
        adc     rg_k
        sta     f_bufhi,x
@n:     dex
        bne     @f
        rts

; ----------------------------------------------------------------------------
; THE ENTRIES, ONE BY ONE: ent_first and ent_next walk DEST over every
; simple variable and FN entry (from VARPG to VAREND
; as it was at ent_first: ds_end, ds_endpg), then every array (ARYTAB to
; STREND).
; DEST is a RAM pointer to the entry, its page in ds_pg; bit 7 of
; ent_ary is set among the arrays. The simple entries leave a gap at a
; page's end when the next does not fit there (var.s vs_place): its
; key, at +2, is 0, or the gap is under 3 bytes; the walk goes on at the
; next page. A caller may look other pages up
; between steps: ent_next and ent_map look DEST up again (to be
; written: CHAIN changes what it walks). C=1: no entry left. A, X and Y
; changed.
; ----------------------------------------------------------------------------
ent_first:
        stz     ent_ary
        lda     VAREND          ; (var_pack moves VAREND as it goes)
        sta     ds_end
        lda     VAREND+1
        sta     ds_endpg
        lda     VARPG
        sta     ds_pg
        stz     DEST
        bra     ent_at
ent_next:
        jsr     ent_map
        jsr     ent_size
ent_adv:                        ; (DEST, ds_pg on by X,A: var_pack)
        clc
        adc     DEST
        sta     DEST
        txa
        adc     ds_pg
        sta     ds_pg
ent_at:
        bit     ent_ary
        bmi     @ary
        lda     DEST            ; the simple variables' end?
        cmp     #$00            ; self-modified: ds_end
@end = * - 1
        bne     @s
        lda     ds_pg
        cmp     #$00            ; self-modified: ds_endpg
        .assert * - 1 = @end + 6, error, "ent_at: ds_endpg"
        beq     @toary
@s:     lda     DEST            ; a gap to the page's end?
        cmp     #$FE
        bcs     @np
        jsr     ent_map
        ldy     #2
        lda     (DEST),y
        bne     @ok
@np:    stz     DEST
        inc     ds_pg
        bra     ent_at
@map:   jsr     ent_map
@ok:    clc
        rts
@toary: dec     ent_ary
        lda     ARYTAB
        sta     DEST
        lda     ARYTAB+1
        sta     ds_pg
@ary:   lda     DEST
        cmp     STREND
        lda     ds_pg
        sbc     STREND+1
        bcc     @map
        rts
ds_end = @end                   ; (ent_at's operands)
ds_endpg = ds_end + 6
ent_map:
        lda     ds_pg
        jsr     pg_w
        sta     DEST+1
        rts

; ent_ve — A = var_end of the entry at DEST: 3 + its name's length, from
; its key (at +2). Y = 2, C=0. key_ve: from the key in A.
ent_ve:
        ldy     #2
        lda     (DEST),y
key_ve:
        and     #$3F
        clc
        adc     #3
        rts

; ent_size — A (low), X (high) = the size of the entry at DEST: a simple
; variable's or an FN's from its name or key, an array's from its size
; field (ent_ary). Y changed.
ent_size:
        bit     ent_ary
        bmi     @ary
        jsr     ent_ve          ; var_end (3 + its length) + its value's
        sta     @t
        lda     (DEST),y
        jsr     val_size
        clc
        adc     #$00            ; self-modified: var_end
@t = * - 1
        ldx     #0
        rts
@ary:   jsr     ent_ve          ; the size at var_end
        tay
        lda     (DEST),y
        pha
        iny
        lda     (DEST),y
        tax
        pla
        rts

; ----------------------------------------------------------------------------
; THE ARRAYS' PLACES (array.s MAKE_NEW_ARRAY, ary_pack below).
;
; An array's header (its name or entry, size, dimensions) must not
; cross a page, and ends where its elements start, on a multiple of
; their size, so no element crosses one either. A header is at most 256
; bytes (more is Subscript out of range, at DIM). The gap left before an
; array is its predecessor's: that one's size (to the next array)
; takes it in, so the walks over the arrays are as they were; the first
; array is ARYTAB, past ARYPG's start by its gap.
; ----------------------------------------------------------------------------

; ary_place — where an array goes at STREND or past it: ap_h is its
; header's size less 1, ap_m its element size less 1 (1, 3 or 7). Out:
; A = its low byte, X = its page. Y kept.
ary_place:
        ldx     STREND+1
        lda     STREND
        clc
        adc     #$00            ; (ap_h) its header's last byte, on
ap_h = * - 1                    ; this page?
        bcs     @next
        sta     @t
        eor     #$FF            ; the gap to the next multiple: that
        and     #$00            ; (ap_m) byte + 1 + the gap is one
@m = * - 1
        pha
        clc
        adc     #$00            ; self-modified: that last byte
@t = * - 1
        pla
        bcs     @next           ; (the header then crosses)
        adc     STREND          ; (C=0) no carry: on this page
        rts
@next:  inx                     ; at the next page's start, past a gap
        lda     ap_h            ; that makes the header's end a multiple
        eor     #$FF
        and     ap_m
        rts
ap_m = @m                       ; (ary_place's operand)

; ary_tail — the array at ARYLAST reaches to A (low), X (page): its size
; field takes the gap before the next (or, at the end, is its own
; bytes). A, X and Y changed; INDEX is used.
ary_tail:
        sec
        sbc     ARYLAST
        pha
        txa
        sbc     ARYLAST+1
        pha
        lda     ARYLAST
        sta     INDEX
        lda     ARYLAST+1
        jsr     pg_w
        sta     INDEX+1
        ldy     #2              ; its size at var_end
        lda     (INDEX),y
        jsr     key_ve
        tay
        iny
        pla
        sta     (INDEX),y
        dey
        pla
        sta     (INDEX),y
        rts


; ary_gap — the gap from STREND up to ap_s, where the next array goes
; (ary_place), zeroed: the walks over a string array's elements go on
; to the next array (string.s dsc_walk, chain.s chn_liftent), and read
; the gap as empty strings. ary_zero — the new array's elements zeroed,
; from HIGHDS up to ap_e (MAKE_NEW_ARRAY). Both by text.s mv_fill. A,
; X, Y, DEST, mv_cnt and mv_k changed.
ary_gap:
        lda     ap_s
        ldy     ap_s+1
        ldx     #STREND
        bra     ary_zr
ary_zero:
        lda     ap_e
        ldy     ap_e+1
        ldx     #HIGHDS
ary_zr: sec                     ; the bytes: A,Y less the start at 0,X
        sbc     0,x
        sta     mv_cnt
        tya
        sbc     1,x
        sta     mv_cnt+1
        lda     0,x
        sta     DEST
        lda     1,x
        sta     DEST+1
        lda     #0
        jmp     mv_fill

; ----------------------------------------------------------------------------
; ary_pack — the arrays laid out again: each one kept goes, copied down
; (text.s mv_down), to the lowest place after the one before
; (ary_place), from ARYPG's start; those dropped go. ERASE: pk_mode 0,
; the one at pk_drop is dropped. CHAIN's COMMON: pk_mode bit 7, the
; ones marked are kept (bit 7 of their number of dimensions, chain.s),
; and the mark comes off. Every array was placed so, so one that need
; not move stays. ARYTAB, STREND, ARYLAST and ARYEND are set again, and
; the pages past the arrays given up. The chains must then be
; linked again (var_relink): links to the arrays that moved, or went,
; are wrong. A, X, Y, INDEX, DEST, LOWTR, STRNG2, EOLPNTR and the pk_
; bytes (ram.s: the scratch run) changed.
; ----------------------------------------------------------------------------
ary_pack:
        lda     ARYTAB          ; from the first array to the end, as
        sta     pk_src          ; they are
        lda     ARYTAB+1
        sta     pk_src+1
        lda     STREND
        sta     pk_end
        lda     STREND+1
        sta     pk_end+1
        stz     STREND          ; none yet: ARYTAB and STREND at ARYPG
        stz     ARYTAB
        lda     ARYPG
        sta     STREND+1
        sta     ARYTAB+1
@next:  lda     pk_src          ; past the end?
        cmp     pk_end
        lda     pk_src+1
        sbc     pk_end+1
        bcs     @done
        jsr     pk_read         ; C=1: dropped
        bcs     @on
        jsr     pk_own_len
        jsr     ary_place       ; where it goes: A, X
        scr_take SC_AP, ap_s, 2
        sta     ap_s
        stx     ap_s+1
        jsr     ary_gap         ; the gap before it, zeroed
        lda     ap_s
        ldx     ap_s+1
        scr_drop SC_AP, ap_s, 2
        jsr     ary_put
        sta     DEST            ; DEST: its new place, INDEX its old
        stx     DEST+1
        lda     pk_src
        sta     INDEX
        lda     pk_src+1
        sta     INDEX+1
        lda     pk_own
        sta     mv_cnt
        lda     pk_own+1
        sta     mv_cnt+1
        lda     DEST            ; moved, unless it stays where it is
        cmp     INDEX
        bne     :+
        lda     DEST+1
        cmp     INDEX+1
        beq     :++
:       jsr     mv_down
:       clc                     ; STREND: its end
        lda     ARYLAST
        adc     pk_own
        sta     STREND
        lda     ARYLAST+1
        adc     pk_own+1
        sta     STREND+1
@on:    lda     pk_nx           ; on to the next
        sta     pk_src
        lda     pk_nx+1
        sta     pk_src+1
        bra     @next
@done:  jsr     ary_none        ; the last one's size: its own bytes
        beq     ary_end
; ary_fin — the last array (ARYLAST) reaches to STREND (ary_tail); then
; ary_end. (MAKE_NEW_ARRAY's too.)
ary_fin:
        lda     STREND
        ldx     STREND+1
        jsr     ary_tail
; ary_end — ARYEND = STREND's page, rounded up; the pages from there to
; the old ARYEND are given up (pg_rel). A and X changed.
ary_end:
        ldx     ARYEND
        lda     STREND
        cmp     #1
        lda     STREND+1
        adc     #0
        sta     ARYEND
        jmp     pg_rel

; ary_put — the array placed at A (low), X (page) is the last
; (ARYLAST): with no arrays it is the first (ARYTAB), else the one
; before reaches it (ary_tail). A and X kept; Y and INDEX changed.
ary_put:
        jsr     ary_none
        bne     @prev
        sta     ARYTAB
        stx     ARYTAB+1
        bra     @last
@prev:  pha
        phx
        jsr     ary_tail
        plx
        pla
@last:  sta     ARYLAST
        stx     ARYLAST+1
        rts

; ary_none — Z=1 when there are no arrays (ARYTAB is STREND). A and X
; kept; Y changed.
ary_none:
        ldy     ARYTAB
        cpy     STREND
        bne     :+
        ldy     ARYTAB+1
        cpy     STREND+1
:       rts

; pk_read — the array at pk_src (ary_pack): LOWTR at its header part (as
; ary_at has it: its size at (LOWTR),2, its
; number of dimensions at (LOWTR),4), lowtr_pg its page; pk_nx: the next
; array; ap_h and ap_m: its header's size and its element's, less 1;
; pk_ve: its var_end. C=1 when it is dropped. A, X, Y changed.
pk_read:
        lda     pk_src
        sta     LOWTR
        lda     pk_src+1
        sta     lowtr_pg
        jsr     pg_w            ; (written: COMMON's mark comes off)
        sta     LOWTR+1
        ldy     #2              ; the key: var_end, and the element size
        lda     (LOWTR),y
        pha
        jsr     key_ve
        sta     pk_ve
        pla
        jsr     el_size         ; var.s
        dec     a
        sta     ap_m
        lda     pk_ve           ; LOWTR + var_end - 2 (ary_at)
        sec
        sbc     #3              ; (var_end is 3 or more: C=1, the third)
        adc     LOWTR
        sta     LOWTR           ; pk_nx: past its size (C=0: still on the
                                ; page)
        ldy     #2
        lda     (LOWTR),y
        adc     pk_src
        sta     pk_nx
        iny
        lda     (LOWTR),y
        adc     pk_src+1
        sta     pk_nx+1
        iny                     ; its header's size less 1: var_end +
        lda     (LOWTR),y       ; 2 + 2n
        and     #$7F            ; (the mark: COMMON's)
        asl     a
        adc     pk_ve
        adc     #2
        sta     ap_h
        bit     pk_mode
        bmi     @common
        lda     pk_src          ; ERASE: the one named goes
        cmp     pk_drop
        bne     @kept
        lda     pk_src+1
        cmp     pk_drop+1
        bne     @kept           ; (C=1: the CMP's)
        rts
@kept:  clc
        rts
@common:
        lda     (LOWTR),y       ; COMMON: the unmarked go (C = not the
        eor     #$80            ; mark), and the mark comes off (the
        asl     a               ; number of dimensions is then as
        php                     ; pk_own_len and the copy want it)
        lsr     a
        sta     (LOWTR),y
        plp
        rts

; pk_own_len — pk_own: the bytes of the array at LOWTR (pk_read's), its
; header and its elements: ap_h + 1 + (ap_m + 1) times each dimension.
; A, X, Y, INDEX, STRNG2 and EOLPNTR changed.
pk_own_len:
        lda     ap_m
        inc     a
        sta     STRNG2
        stz     STRNG2+1
        ldy     #4              ; (no mark: pk_read took it off)
        lda     (LOWTR),y
        sta     EOLPNTR
        ldy     #6              ; the first dimension's low byte
:       jsr     MULTIPLY_SUBSCRIPT ; array.s: STRNG2 times it, X,A
        stx     STRNG2
        sta     STRNG2+1
        iny
        iny
        dec     EOLPNTR
        bne     :-
        lda     STRNG2
        sec
        adc     ap_h
        sta     pk_own
        lda     STRNG2+1
        adc     #0
        sta     pk_own+1
        rts

; ----------------------------------------------------------------------------
; var_pack — CHAIN's COMMON: the simple variables marked kept (chain.s
; chn_one: bit 6 of the first letter clear) copied down in order, each
; where a new one would go (vs_place, var.s); the rest go. VAREND is set
; again, and ARYPG to the page after it, rounded up (ary_pack then lays
; the arrays out again). The chains must be linked again after
; (var_relink). Each kept entry goes at or below where it was, so
; vs_place never moves the arrays here. A, X, Y, DEST, LOWTR and INDEX
; changed. OVA's (CHAIN: chain.s).
; ----------------------------------------------------------------------------
.segment "OVA"
var_pack:
        jsr     ent_first
        lda     VARPG           ; the kept ones from the start
        sta     VAREND+1
        stz     VAREND
@e:     bcs     @done
        bit     ent_ary
        bmi     @done
        jsr     ent_size
        sta     var_new
        ldy     #3              ; marked: bit 6 of its first letter
        lda     (DEST),y        ; clear (chain.s chn_one)
        asl     a
        bmi     @skip
        jsr     vs_place        ; LOWTR: where it goes (DEST and ds_pg
        lda     LOWTR+1         ; kept: it never moves the arrays here)
        sta     PIN1            ; (kept while the source is looked up)
        jsr     ent_map
        ldy     #0              ; copied up from its start: the place is
:       lda     (DEST),y        ; at or below it
        sta     (LOWTR),y
        iny
        cpy     var_new
        bne     :-
        ldy     #3              ; the mark off
        lda     (LOWTR),y
        ora     #$40
        sta     (LOWTR),y
        stz     PIN1
@skip:  lda     var_new         ; on past it (its bytes may be written
        ldx     #0              ; over now)
        jsr     ent_adv
        bra     @e
@done:  lda     VAREND          ; the arrays from the page after
        cmp     #1
        lda     VAREND+1
        adc     #0
        sta     ARYPG
        rts
.segment "CODE"

; ----------------------------------------------------------------------------
; var_relink — the 32 chains made again from the entries,
; each put first in its bucket's chain: the bucket is the sum of its
; name's characters (its first letter less var_kind's bits, which a
; letter never has) AND $1F, as name_scan has it (var.s; dialect 5's
; cruncher keeps it in the text, program.s).
; After ERASE and CHAIN have moved entries (ary_pack, var_pack). A, X,
; Y and DEST changed.
; ----------------------------------------------------------------------------
var_relink:
        jsr     var_heads       ; the heads empty (var.s)
        jsr     ent_first
@e:     bcs     @rts
        jsr     ent_ve          ; var_end: 3 + its length (Y = 2)
        sta     @end
        iny
        lda     (DEST),y
        and     #$5F            ; the first letter, no var_kind
@sum:   iny
        cpy     #$00            ; self-modified: var_end
@end = * - 1
        bcs     @head
        clc
        adc     (DEST),y
        bra     @sum
@head:  ldy     ds_pg
        jsr     ent_link        ; var.s
        jsr     ent_next
        bra     @e
@rts:   rts
