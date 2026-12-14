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
;   VARTAB .. VAREND    the simple variables and FN entries (var.s);
;                       dialect 5's 32 bucket heads come first
;   ARYPG .. ARYEND     the arrays (array.s): ARYTAB the first, STREND
;                       the end of the last, ARYLAST the last
;   ... free pages ...
;   FRETOP .. MEMSIZ    the strings, growing down (string.s)
; RBTAB, VARTAB, ARYPG and ARYEND are page starts. Only the text and
; the strings cross pages: a simple variable or an array's header is
; placed so that it does not, and an array's elements are on multiples
; of their size (2, 4 or 8), so no element does either.
;
; A region grows by whole pages, and everything above it moves up to
; make room (rg_mv): a simple variable that does not fit moves the
; arrays (rg_grow); a random file opened moves the simple variables and
; the arrays (file.s rb_take), and one closed moves them back down; a
; program line that needs a page moves all three (rg_to). The pages are
; moved whole (pg_shift), so nothing in them changes place in its page.
; What points at them is put right: the region pointers, dialect 5's
; links (var_fixk), the FOR frames' variables (rg_for), the record
; buffers' pages (f_bufhi) and the strings FIELD put in them (rb_walk).
; Nothing else that points into them is kept across a move: a simple
; variable is made only at a statement's level (in an expression a
; name not there reads as 0, var.s NAMENOTFOUND), with no array's
; address held, and OPEN and CLOSE are statements.
;
; A RAM address from a lookup (MAPR, MAPW) is good only until the next
; lookup, unless its frame is pinned: a variable's address (PTRGET's
; VARPNT, FORPNT and the like) is kept as a 64 KB address and looked up
; where it is read or written. A value's or a string descriptor's
; address may be in zero page or the stack (a temporary, an FN
; parameter): pg_vr and pg_vw (paging.s) leave those as they are.
; ----------------------------------------------------------------------------

; rg_init — the regions empty, after an empty program (COLD_START;
; prog_empty and var_clear then lay them out). A changed.
rg_init:
        lda     #<(TXTTAB+3)
        sta     TXTEND
        lda     #>(TXTTAB+3)
        sta     TXTEND+1
        lda     #<MEMSIZ
        sta     FRETOP
        lda     #>MEMSIZ
        sta     FRETOP+1
        lda     #(>TXTTAB)+1
        sta     RBTAB
        sta     VARTAB+1
        sta     VAREND+1
        sta     ARYPG
        sta     ARYTAB+1
        sta     STREND+1
        sta     ARYEND
        stz     VARTAB
        stz     VAREND
        stz     ARYTAB
        stz     STREND
        rts

; ----------------------------------------------------------------------------
; rg_room — room for A pages more above the arrays (ARYEND), below the
; strings (FRETOP's page). Too few: the garbage is collected and they
; are counted again; still too few is Out of memory. GARBAG's walk
; changes TEMP1 to FAC-1 (LOWTR, HIGHDS, HIGHTR among them), which are
; kept round it, as the 6502 source's REASON (this routine's byte-wise
; forerunner) kept them; but a RAM pointer from a lookup must be looked
; up again after (GARBAG looks pages up). A, X and Y changed.
; ----------------------------------------------------------------------------
rg_room:
        sta     rg_need
        jsr     @free
        bcs     @rts
        ldx     #FAC-TEMP1-1
:       lda     TEMP1,x
        pha
        dex
        bpl     :-
        jsr     GARBAG
        ldx     #<(TEMP1-FAC)
:       pla
        sta     FAC,x
        inx
        bmi     :-
        jsr     @free
        bcs     @rts
        jmp     MEMERR
@free:  lda     FRETOP+1        ; C=1: the pages free are enough
        sec
        sbc     ARYEND
        cmp     rg_need
@rts:   rts

; ----------------------------------------------------------------------------
; rg_grow — the simple variables need a page more (var.s vs_place): the
; arrays move up one page into a free one. Out of memory when there is
; none. A, X and Y changed.
; ----------------------------------------------------------------------------
rg_grow:
        lda     #1
        jsr     rg_room
        lda     #1
        sta     rg_k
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
; variables' (VARTAB, VAREND) too, and with bit 6 RBTAB; dialect 5's
; heads and links into them (var_fixk); with bit 5, the FOR frames'
; variables (rg_for: only at a statement's level, where SAVSTK is the
; statement's). The record buffers are the caller's (rg_to, file.s).
; A, X and Y changed.
; ----------------------------------------------------------------------------
rg_mv:
        lda     rg_from
        ldx     ARYEND
        jsr     pg_shift
        bit     rg_k
        bpl     @ptr
        lda     ARYEND          ; a move down: the top pages are given up
        tax
        clc
        adc     rg_k
        jsr     pg_rel
@ptr:   lda     rg_k
        tax
        clc
        adc     ARYPG
        sta     ARYPG
        txa
        clc
        adc     ARYEND
        sta     ARYEND
        txa
        clc
        adc     ARYTAB+1
        sta     ARYTAB+1
        txa
        clc
        adc     STREND+1
        sta     STREND+1
        txa
        clc
        adc     ARYLAST+1
        sta     ARYLAST+1
        bit     rg_what
        bpl     @fix
        txa
        clc
        adc     VARTAB+1
        sta     VARTAB+1
        txa
        clc
        adc     VAREND+1
        sta     VAREND+1
        bit     rg_what         ; (the ADCs set V)
        bvc     @fix
        txa
        clc
        adc     RBTAB
        sta     RBTAB
@fix:
.if DIALECT = 5
        jsr     var_fixk
.endif
        lda     rg_what
        and     #$20
        beq     :+
        jsr     rg_for
:       rts

; ----------------------------------------------------------------------------
; rg_to — the record buffers start at page A: they, the simple
; variables and the arrays move there, by whole pages, with their
; fix-ups (rg_mv; the record buffers' pages in f_bufhi, and the strings
; FIELD put in them, rb_walk). A move up needs the room (rg_room: Out of
; memory). rg_fit: to the page after the program's text, rounded up
; (var_clear; CHAIN's end). rg_k is signed, so a move of more than 128
; pages (a long program gone) is made in steps of 128. A, X and Y
; changed.
; ----------------------------------------------------------------------------
rg_fit:
        lda     TXTEND          ; TXTEND's page, rounded up
        cmp     #1
        lda     TXTEND+1
        adc     #0
rg_to:
        sta     rg_dst
@step:  lda     rg_dst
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
@go:    lda     VARTAB+1        ; record buffers to move?
        cmp     RBTAB
        beq     @move
        sta     rl_hi           ; the strings FIELD put in them: by the
        lda     RBTAB           ; same pages (file.s rb_desc)
        sta     rl_lo
        lda     rg_k
        sta     rl_d
        stz     rl_e
        jsr     rb_walk
        jsr     rb_each         ; each open random file's buffer page
@move:  lda     RBTAB
        sta     rg_from
        lda     #$C0            ; all three regions
        sta     rg_what
        jsr     rg_mv
        bra     @step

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
@f:     lda     STACK+1,x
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
        cmp     #EV_FRAME
        bcc     @rts
        cmp     #EV_FRAME+EV_N
        bcs     @rts
@sub:   txa                     ; the frame and the return under it
        clc
        adc     #5+2
@on:    tax
        bcc     @f              ; (past the stack's top: the end)
@rts:   rts

.if DIALECT = 5
; ----------------------------------------------------------------------------
; var_fixk — dialect 5: every head and link whose page is rg_from or
; above gains rg_k pages: the entries there have moved (rg_mv). Run
; after the move: the heads are at VARTAB, and each link is followed at
; its new value, where its entry is now. A, X, Y and INDEX changed.
; ----------------------------------------------------------------------------
var_fixk:
        ldx     #0              ; the head's offset at VARTAB
@head:  phx
        stx     fx_lo
        lda     VARTAB+1
        sta     fx_pg
@link:  lda     fx_lo
        sta     INDEX
        lda     fx_pg
        MAPW
        sta     INDEX+1
        ldy     #1
        lda     (INDEX),y       ; the link's page: 0, the chain's end
        beq     @next
        cmp     rg_from
        bcc     :+              ; below the move: as it is
        clc
        adc     rg_k
        sta     (INDEX),y
:       sta     fx_pg
        lda     (INDEX)
        sta     fx_lo
        bra     @link
@next:  plx
        inx
        inx
        cpx     #VAR_HEADS
        bcc     @head
        rts
.endif

; ----------------------------------------------------------------------------
; THE ENTRIES, ONE BY ONE: ent_first and ent_next walk DEST over every
; simple variable and FN entry (from VARTAB, past the heads, to VAREND
; as it was at ent_first: ds_end), then every array (ARYTAB to STREND).
; DEST is a RAM pointer to the entry, its page in ds_pg; bit 7 of
; ent_ary is set among the arrays. Dialect 5's simple entries leave a
; gap at a page's end when the next does not fit there (var.s
; vs_place): its key, at +2, is 0, or the gap is under 3 bytes; the
; walk goes on at the next page. A caller may look other pages up
; between steps: ent_next and ent_map look DEST up again (to be
; written: CHAIN changes what it walks). C=1: no entry left. A, X and Y
; changed.
; ----------------------------------------------------------------------------
ent_first:
        stz     ent_ary
        lda     VAREND          ; (var_pack moves VAREND as it goes)
        sta     ds_end
        lda     VAREND+1
        sta     ds_end+1
        lda     VARTAB+1
        sta     ds_pg
        lda     #VAR_H
        sta     DEST
        bra     ent_at
ent_next:
        jsr     ent_map
        jsr     ent_size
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
        cmp     ds_end
        bne     @s
        lda     ds_pg
        cmp     ds_end+1
        beq     @toary
@s:
.if DIALECT = 5
        lda     DEST            ; a gap to the page's end?
        cmp     #$FE
        bcs     @np
        jsr     ent_map
        ldy     #2
        lda     (DEST),y
        bne     @ok
@np:    stz     DEST
        inc     ds_pg
        bra     ent_at
.endif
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
ent_map:
        lda     ds_pg
        MAPW
        sta     DEST+1
        rts

; ent_size — A (low), X (high) = the size of the entry at DEST: a simple
; variable's or an FN's from its name or key, an array's from its size
; field (ent_ary). Y changed.
ent_size:
        bit     ent_ary
        bmi     @ary
.if DIALECT = 5
        ldy     #2              ; var_end (3 + its length) + its value's
        lda     (DEST),y
        pha
        and     #$3F
        clc
        adc     #3
        sta     ap_t
        pla
        jsr     val_size
        clc
        adc     ap_t
.elseif DOUBLES
        lda     (DEST)
        jsr     o3_vsize
.else
        lda     #BYTES_PER_VARIABLE
.endif
        ldx     #0
        rts
@ary:
.if DIALECT = 5
        ldy     #2              ; the size at var_end
        lda     (DEST),y
        and     #$3F
        clc
        adc     #3
        tay
.else
        ldy     #2
.endif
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
        adc     ap_h            ; its header's last byte, on this page?
        bcs     @next
        sta     ap_t
        eor     #$FF            ; the gap to the next multiple: that
        and     ap_m            ; byte + 1 + the gap is one
        pha
        clc
        adc     ap_t
        pla
        bcs     @next           ; (the header then crosses)
        adc     STREND          ; (C=0) no carry: on this page
        rts
@next:  inx                     ; at the next page's start, past a gap
        lda     ap_h            ; that makes the header's end a multiple
        eor     #$FF
        and     ap_m
        rts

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
        MAPW
        sta     INDEX+1
.if DIALECT = 5
        ldy     #2              ; its size at var_end
        lda     (INDEX),y
        and     #$3F
        clc
        adc     #4
        tay
.else
        ldy     #3
.endif
        pla
        sta     (INDEX),y
        dey
        pla
        sta     (INDEX),y
        rts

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


; ary_gap — the gap from STREND up to ap_s, where the next array goes
; (ary_place), zeroed: the walks over a string array's elements go on
; to the next array (string.s GARBAG, chain.s chn_liftent), and read
; the gap as empty strings. HIGHDS and ap_e changed; A, X and Y too.
ary_gap:
        lda     STREND
        sta     HIGHDS
        lda     STREND+1
        sta     HIGHDS+1
        lda     ap_s
        sta     ap_e
        lda     ap_s+1
        sta     ap_e+1
        ; on into ary_zero

; ary_zero — the new array's elements zeroed, from HIGHDS up to ap_e
; (MAKE_NEW_ARRAY), a page at a time (looked up, written). A, X and Y
; changed.
ary_zero:
        ldx     HIGHDS+1
        ldy     HIGHDS
@page:  cpx     ap_e+1          ; the last page: to ap_e's low byte
        bne     :+
        cpy     ap_e
        bcs     @rts
:       txa
        MAPW                    ; (X: the page)
        sta     @full+2
        sta     @part+2
        lda     #0
        cpx     ap_e+1
        beq     @part
@full:  sta     $FF00,y         ; (the frame, set above)
        iny
        bne     @full
        inx
        bra     @page
@part:  sta     $FF00,y         ; (the frame, set above)
        iny
        cpy     ap_e
        bne     @part
@rts:   rts

; ----------------------------------------------------------------------------
; ary_pack — the arrays laid out again: each one kept goes, copied down
; (text.s mv_down), to the lowest place after the one before
; (ary_place), from ARYPG's start; those dropped go. ERASE: pk_mode 0,
; the one at pk_drop is dropped. CHAIN's COMMON: pk_mode bit 7, the
; ones marked are kept (bit 7 of their number of dimensions, chain.s),
; and the mark comes off. Every array was placed so, so one that need
; not move stays. ARYTAB, STREND, ARYLAST and ARYEND are set again, and
; the pages past the arrays given up. Dialect 5's chains must then be
; linked again (var_relink): links to the arrays that moved, or went,
; are wrong. A, X, Y, INDEX, DEST, LOWTR, STRNG2, EOLPNTR and the pk_
; bytes (in_u) changed.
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
        jcs     @done
        jsr     pk_read         ; C=1: dropped
        jcs     @on
        jsr     pk_own_len
        bit     pk_mode         ; COMMON: the mark off (then copied)
        bpl     :+
        lda     lowtr_pg
        MAPW
        sta     LOWTR+1
        ldy     #4
        lda     (LOWTR),y
        and     #$7F
        sta     (LOWTR),y
:       jsr     ary_place       ; where it goes: A, X
        sta     ap_s
        stx     ap_s+1
        jsr     ary_gap         ; the gap before it, zeroed
        lda     ap_s
        ldx     ap_s+1
        pha
        phx
        lda     ARYTAB          ; the first kept is ARYTAB; else the one
        cmp     STREND          ; before reaches it
        bne     @prev
        lda     ARYTAB+1
        cmp     STREND+1
        bne     @prev
        plx
        pla
        sta     ARYTAB
        stx     ARYTAB+1
        bra     @put
@prev:  plx
        pla
        pha
        phx
        jsr     ary_tail
        plx
        pla
@put:   sta     ARYLAST         ; DEST: its new place, INDEX its old
        stx     ARYLAST+1
        sta     DEST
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
        jmp     @next
@done:  lda     ARYTAB          ; the last one's size: its own bytes
        cmp     STREND
        bne     :+
        lda     ARYTAB+1
        cmp     STREND+1
        beq     :++
:       lda     STREND
        ldx     STREND+1
        jsr     ary_tail
:       jmp     ary_end

; pk_read — the array at pk_src (ary_pack): LOWTR at its header part (as
; find_array leaves it, dialect 5 ary_at's: its size at (LOWTR),2, its
; number of dimensions at (LOWTR),4), lowtr_pg its page; pk_nx: the next
; array; ap_h and ap_m: its header's size and its element's, less 1;
; pk_ve: dialect 5's var_end. C=1 when it is dropped. A, X, Y changed.
pk_read:
        lda     pk_src
        sta     LOWTR
        lda     pk_src+1
        sta     lowtr_pg
        MAPR
        sta     LOWTR+1
.if DIALECT = 5
        ldy     #2              ; the key: var_end, and the element size
        lda     (LOWTR),y
        pha
        and     #$3F
        clc
        adc     #3
        sta     pk_ve
        pla
        jsr     el_size         ; var.s
        dec     a
        sta     ap_m
        lda     pk_ve           ; LOWTR + var_end - 2 (ary_at)
        sec
        sbc     #2
        clc
        adc     LOWTR
        sta     LOWTR
.else
        lda     (LOWTR)         ; the element size, by its name
        jsr     el_size4        ; array.s
        dec     a
        sta     ap_m
.endif
        clc                     ; pk_nx: past its size
        ldy     #2
        lda     (LOWTR),y
        adc     pk_src
        sta     pk_nx
        iny
        lda     (LOWTR),y
        adc     pk_src+1
        sta     pk_nx+1
        iny                     ; its header's size less 1: dialect 4
        lda     (LOWTR),y       ; 4 + 2n, dialect 5 var_end + 2 + 2n
        and     #$7F            ; (the mark: COMMON's)
        asl     a
.if DIALECT = 5
        adc     pk_ve
        adc     #2
.else
        adc     #4
.endif
        sta     ap_h
        bit     pk_mode
        bmi     @common
        lda     pk_src          ; ERASE: the one named goes
        cmp     pk_drop
        bne     @kept
        lda     pk_src+1
        cmp     pk_drop+1
        bne     @kept
        sec
        rts
@kept:  clc
        rts
@common:
        lda     (LOWTR),y       ; COMMON: the unmarked go (C = not the
        eor     #$80            ; mark)
        asl     a
        rts

; pk_own_len — pk_own: the bytes of the array at LOWTR (pk_read's), its
; header and its elements: ap_h + 1 + (ap_m + 1) times each dimension.
; A, X, Y, INDEX, STRNG2 and EOLPNTR changed.
pk_own_len:
        lda     ap_m
        inc     a
        sta     STRNG2
        stz     STRNG2+1
        ldy     #4
        lda     (LOWTR),y
        and     #$7F
        sta     EOLPNTR
        ldy     #6              ; the first dimension's low byte
:       jsr     MULTIPLY_SUBSCRIPT ; array.s: STRNG2 times it, X,A
        stx     STRNG2
        sta     STRNG2+1
        ldy     INDEX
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
; chn_mark) copied down in order, each where a new one would go
; (vs_place, var.s), the mark taken off; the rest go. VAREND is set
; again, and ARYPG to the page after it, rounded up (ary_pack then lays
; the arrays out again). Dialect 5's chains must be linked again after
; (var_relink). A, X, Y, DEST, LOWTR and INDEX changed.
; ----------------------------------------------------------------------------
var_pack:
        jsr     ent_first
        lda     VARTAB+1        ; the kept ones from the start
        sta     VAREND+1
        lda     #VAR_H
        sta     VAREND
@e:     bcs     @done
        bit     ent_ary
        bmi     @done
        jsr     ent_size
        sta     var_new
.if DIALECT = 5
        ldy     #1              ; marked: its link $FFxx (var_unlink)
        lda     (DEST),y
        inc     a
        bne     @skip
.else
        tay                     ; marked: its last byte $FF
        dey
        lda     (DEST),y
        inc     a
        bne     @skip
        sta     (DEST),y        ; the mark off (A = 0)
.endif
        lda     DEST            ; its place: (DEST, ds_pg) kept
        pha
        lda     ds_pg
        pha
        jsr     vs_place        ; LOWTR: where it goes
        lda     LOWTR+1
        sta     PIN1            ; (kept while the source is looked up)
        pla
        sta     ds_pg
        pla
        sta     DEST
        jsr     ent_map
        ldy     #0              ; copied up from its start: the place is
:       lda     (DEST),y        ; at or below it
        sta     (LOWTR),y
        iny
        cpy     var_new
        bne     :-
        stz     PIN1
@skip:  lda     var_new         ; on past it (its bytes may be written
        clc                     ; over now)
        adc     DEST
        sta     DEST
        lda     ds_pg
        adc     #0
        sta     ds_pg
        jsr     ent_at
        bra     @e
@done:  lda     VAREND          ; the arrays from the page after
        cmp     #1
        lda     VAREND+1
        adc     #0
        sta     ARYPG
        rts

.if DIALECT = 5
; ----------------------------------------------------------------------------
; var_relink — dialect 5: the 32 chains made again from the entries,
; each put first in its bucket's chain: the bucket is the sum of its
; name's characters (its first letter less var_kind's bits, which a
; letter never has) AND $1F, as the cruncher works it out (program.s).
; After ERASE and CHAIN have moved entries (ary_pack, var_pack). A, X,
; Y, DEST and INDEX changed.
; ----------------------------------------------------------------------------
var_relink:
        lda     VARTAB+1        ; the heads empty (their high bytes, as
        MAPW                    ; var_clear)
        sta     INDEX+1
        stz     INDEX
        lda     #0
        ldy     #VAR_HEADS-1
:       sta     (INDEX),y
        dey
        dey
        bpl     :-
        jsr     ent_first
@e:     bcs     @rts
        ldy     #2
        lda     (DEST),y        ; var_end: 3 + its length
        and     #$3F
        adc     #3              ; (C=0 from ent_first or ent_next)
        sta     ap_t
        iny
        lda     (DEST),y
        and     #$5F            ; the first letter, no var_kind
@sum:   iny
        cpy     ap_t
        bcs     @head
        clc
        adc     (DEST),y
        bra     @sum
@head:  and     #$1F
        asl     a
        tax
        lda     ds_pg
        jsr     ent_link        ; var.s
        jsr     ent_next
        bra     @e
@rts:   rts

; var_unlink — dialect 5: the entry at LOWTR (lowtr_pg; var_find's, of
; the name in NAMBUF) taken out of its chain, its link made $FFxx:
; CHAIN's COMMON mark, which var_pack looks for. A, X, Y and INDEX
; changed.
var_unlink:
        ldy     #2              ; the holder: from the head
        lda     (VARNAM),y
        and     #$1F
        asl     a
        sta     fx_lo
        lda     VARTAB+1
        sta     fx_pg
@hold:  lda     fx_lo
        sta     INDEX
        lda     fx_pg
        MAPW
        sta     INDEX+1
        ldy     #1
        lda     (INDEX),y
        tax
        lda     (INDEX)
        cpx     lowtr_pg
        bne     @on
        cmp     LOWTR
        beq     @found
@on:    sta     fx_lo
        stx     fx_pg
        bra     @hold
@found: lda     lowtr_pg        ; the entry's link to the holder; the
        MAPW                    ; mark in it
        sta     LOWTR+1
        lda     (LOWTR),y
        pha
        lda     (LOWTR)
        pha
        lda     #$FF
        sta     (LOWTR),y
        lda     fx_pg
        MAPW
        sta     INDEX+1
        pla
        sta     (INDEX)
        pla
        sta     (INDEX),y
        rts
.endif
