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
; nam_key, as does a copy into NAMBUF (var.s nam_copy). A name in a
; typed line (pages 0 and 1) is never kept.
; It is cold code, so it sits low in CODE (msbasic.s), where its size
; moves none of the busy code; its bytes are operands here, not in
; BUFFERS (ram.s), for the same reason (a dialect's start loads them as
; 0).
; ----------------------------------------------------------------------------
; The name across a page end that NAMBUF keeps: its place (nam_key and
; its page, nk_pg, as nam_at; the page 0, none), and nk_new, bit 7 while
; one is being copied; nk_end, its var_end, nk_y, the place of its end
; (past any suffix) and nk_x, its suffix's type ($FF: none).
nam_syn:
        jmp     SYNERR
; nam_long — the fast reader stopped past NAMLEN or wrapped (the first
; letter is on the stack): with TXTPTR at its page's first byte the name
; is all on the page before, and too long; else it is read on
; (nam_copy finds one too long there).
nam_long:
        pla
        lda     VARNAM
        inc     a
        beq     nam_syn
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
        lda     #$00            ; self-modified: nk_new
nk_new = * - 1
        bpl     @go
        stz     nk_new
        lda     nam_at+1
        cmp     #2
        bcc     @go             ; a typed line's: not kept
        sta     nk_pg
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
; NAMBUF holds it, if nam_key says so; else nam_copy (var.s) copies it
; there, reading on into the next page, and it is typed again.
nam_first:
        lda     TXTPG
        cmp     #$00            ; self-modified: nk_pg
nk_pg = * - 1
        bne     nam_new
        cmp     #2              ; (pages 0 and 1: nam_key holds none)
        bcc     nam_new
        lda     VARNAM
        cmp     #$00            ; self-modified: nam_key
nam_key = * - 1
        bne     nam_new
        sta     nam_at          ; NAMBUF holds it: typed again from the
        lda     TXTPG           ; nk_ bytes, its end on the next page
        sta     nam_at+1
        jsr     nam_buf
        lda     #$00            ; self-modified: nk_end
nk_end = * - 1
        sta     var_end
        ldx     #$00            ; (nk_x) its suffix's type, or the first
nk_x = * - 1
        bpl     :+              ; letter's in the DEF table now
        ldx     NAMBUF+3
        lda     DEFTBL-'A',x
        tax
:       ldy     #$00            ; self-modified: nk_y
nk_y = * - 1
        jmp     nam_typed
nam_new:
        lda     #$80            ; a copy: nam_next keeps it
        sta     nk_new
        lda     VARNAM          ; its 64 KB place (TXTPTR is past its
        sta     nam_at          ; page's first byte, so VARNAM is in
        lda     TXTPG           ; TXTPG's frame)
        sta     nam_at+1
        jsr     nam_copy        ; (var.s) Y at the byte after the letters
; nam_again — the name typed again from NAMBUF, VARNAM there (nam_end),
; Y at the byte after its letters.
nam_again:
        lda     NAMBUF+3        ; (the first letter, pushed as name_scan
        pha                     ; pushes it)
        lda     NAMBUF,y
        jmp     nam_end
; nam_buf — VARNAM at NAMBUF. A changed.
nam_buf:
        lda     #<NAMBUF
        sta     VARNAM
        lda     #>NAMBUF
        sta     VARNAM+1
        rts
.endif
