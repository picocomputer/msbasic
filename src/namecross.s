.segment "CODE"

.if DIALECT = 5
; ----------------------------------------------------------------------------
; A NAME ACROSS A PAGE END (dialect 5): name_scan's slow path (var.s).
; The fast reader reads a name in place, in TXTPTR's frame; when the
; name, its suffix or the byte after them is on the next page, its
; end's add carries, and nam_slow is called (or nam_long, if the reader
; ran on past NAMLEN or wrapped). By then the reader has read past its
; frame's end and typed the name from what it found there. The name is
; had whole in NAMBUF, VARNAM is pointed there (the first page's frame
; is not pinned once TXTPTR has moved on), it is typed again from there
; (nam_end), and its end's add then carries again: the second time,
; with VARNAM at NAMBUF, TXTPTR goes to the next page (nam_next).
; NAMBUF keeps the last name so read, with nam_key (its place, as
; nam_at; a page under 2, none) and the nk_ bytes: what nam_typed needs
; to type it again. A hot loop's name across a page end is so read from
; NAMBUF each time, and not copied again. The place stands for the name
; till the text changes: ptr_off and prog_empty (program.s) clear
; nam_key, as does a copy into NAMBUF (nam_cp1, nam_copy). A name in a
; typed line (pages 0 and 1) is never kept.
; It is cold code, so it sits low in CODE (msbasic.s), where its size
; moves none of the busy code; its bytes sit here too, not in BUFFERS
; (ram.s), for the same reason (a dialect's start loads them as 0).
; ----------------------------------------------------------------------------
; The name across a page end that NAMBUF keeps: its place (as nam_at;
; the page 0, none), and nk_new, bit 7 while one is being copied; its
; var_end, the place of its end (past any suffix) and its suffix's type
; ($FF: none).
nam_key:        .word   0
nk_new:         .byte   0
nk_end:         .byte   0
nk_y:           .byte   0
nk_x:           .byte   0
nam_syn:
        jmp     SYNERR
; nam_long — the fast reader stopped past NAMLEN or wrapped (the first
; letter is on the stack): a name too long on its own page is a Syntax
; error; one that reaches the page's end is read on.
nam_long:
        pla
        lda     VARNAM          ; the bytes on its page: 255 less
        eor     #$FF            ; VARNAM's low byte (0: TXTPTR at the
        beq     nam_syn         ; page's start, the name all on it)
        cmp     #3+NAMLEN+1
        bcs     nam_syn         ; it is too long, there
        lda     #$FF            ; (its letters run on: see nam_first)
        sta     var_end
        bra     nam_first
; nam_slow — the end's add carried: A is the end's low byte on the next
; page, C=1, X the type, Y the end's place less 1.
nam_slow:
        pha
        lda     VARNAM+1        ; (NAMBUF's page is above every frame's:
        cmp     #>NAMBUF        ; ram.s)
        beq     nam_next
        pla
        bra     nam_first
; nam_next — the name is in NAMBUF and its end on the next page (its
; low byte on the stack): TXTPTR goes there. A name just copied
; (nk_new) is kept for next time (nam_key, nk_): its place, its length,
; the end's place (Y, less 1) and its suffix's type, X (none when the
; end is at var_end).
nam_next:
        bit     nk_new
        bpl     @go
        stz     nk_new
        lda     nam_at+1
        cmp     #2
        bcc     @go             ; a typed line's: not kept
        sta     nam_key+1
        lda     nam_at
        sta     nam_key
        lda     var_end
        sta     nk_end
        iny
        sty     nk_y
        txa
        cpy     var_end
        bne     :+              ; a suffix: its type
        lda     #$FF            ; none
:       sta     nk_x
@go:    pla
        ldy     TXTPG
        iny
        jsr     txt_set         ; (X kept)
        jmp     CHRGOT

; nam_first — the name in the text at VARNAM, across its page's end: as
; NAMBUF holds it, if nam_key says so; else nam_cp1 copies its bytes on
; its own page, and nam_more the rest, unless the name and its suffix
; are all on that page (var_end, the place of the byte after the
; letters, not past it), when they are typed again as they are.
nam_first:
        lda     TXTPG
        cmp     nam_key+1
        bne     @copy
        cmp     #2              ; (pages 0 and 1: nam_key holds none)
        bcc     @copy
        lda     VARNAM
        cmp     nam_key
        bne     @copy
        jsr     nam_buf         ; NAMBUF holds it: typed again from the
        lda     nam_key         ; nk_ bytes, its end on the next page
        sta     nam_at
        lda     TXTPG
        sta     nam_at+1
        lda     nk_end
        sta     var_end
        ldx     nk_x            ; its suffix's type, or the first
        bpl     :+              ; letter's in the DEF table now
        ldx     NAMBUF+3
        lda     DEFTBL-'A',x
        tax
:       ldy     nk_y
        jmp     nam_typed
@copy:  jsr     nam_cp1         ; Y: the first index on the next page
        cpy     var_end
        bcc     nam_more
        beq     nam_more
        ldy     var_end         ; all on its page, a suffix at its end
        bra     nam_again
; nam_more — the name's bytes from Y (the next page's first) on, read
; from that page's start and copied to NAMBUF after the first page's:
; NAMPFX, the bucket and the first letter as they are, then letters,
; digits and "." to the byte after them; past NAMLEN, a Syntax error.
; VARNAM is pointed (for the reads) so that (VARNAM),Y is that page's
; first byte: its low byte is the text's VARNAM's, kept by nam_cp1 in
; nam_at; its high byte the page's frame less 1.
nam_more:
        phy
        lda     TXTPG
        inc     a
        MAPR                    ; (read: TXTPTR goes there after)
        dec     a
        sta     VARNAM+1
        lda     nam_at
        sta     VARNAM
        ply
@c:     lda     (VARNAM),y
        sta     NAMBUF,y
        cpy     #4              ; NAMPFX, the bucket, the first letter
        bcc     @on
        cmp     #'.'            ; then name_scan's letters
        bcc     nam_again
        cmp     #'Z'+1
        bcs     nam_again
        cmp     #':'
        bcc     :+
        cmp     #'A'
        bcc     nam_again
:       cpy     #3+NAMLEN
        jcs     nam_syn         ; a letter past the 40th
@on:    iny
        bra     @c
; nam_again — the name typed again from NAMBUF (nam_end), Y at the byte
; after its letters.
nam_again:
        lda     NAMBUF+3        ; (the first letter, pushed as name_scan
        pha                     ; pushes it)
        jsr     nam_buf
        lda     NAMBUF,y
        jmp     nam_end
; nam_cp1 — the name at VARNAM in the text, which reaches its page's
; end: its bytes on that page (from 1: NAMPFX on) copied to NAMBUF
; (nam_key cleared first: NAMBUF no longer holds its name, and nk_new
; set: nam_next keeps this one); nam_at its 64 KB place (TXTPTR is past
; its page's first byte, so VARNAM is in TXTPG's frame). Out: Y = the
; first index on the next page. A changed; X kept.
nam_cp1:
        stz     nam_key+1
        lda     #$80
        sta     nk_new
        lda     VARNAM
        sta     nam_at
        lda     TXTPG
        sta     nam_at+1
        lda     VARNAM          ; the last index on the page: 255 less
        eor     #$FF            ; VARNAM's low byte (not 0)
        tay
:       lda     (VARNAM),y
        sta     NAMBUF,y
        dey
        bne     :-
        lda     VARNAM
        eor     #$FF
        tay
        iny
        rts
; nam_buf — VARNAM at NAMBUF. A changed.
nam_buf:
        lda     #<NAMBUF
        sta     VARNAM
        lda     #>NAMBUF
        sta     VARNAM+1
        rts
.endif
