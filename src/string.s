.segment "CODE"

; ----------------------------------------------------------------------------
; "STR$" FUNCTION
; ----------------------------------------------------------------------------
; (UNARY has checked the argument is a number.)
STR:
        ldy     #$00
        jsr     FOUT1
; LD353 — the text at FOUTBUF, plain RAM, up to its 0, made a new string
; (a copy, as FOUTBUF changes with the next number): STR$, HEX$, OCT$.
LD353:
        lda     #<FOUTBUF
        ldy     #>FOUTBUF
        jsr     str_len         ; (print.s) INDEX: FOUTBUF; A: its length
        jsr     STRSPA          ; FAC: the new string (INDEX kept)
        ldx     #$80            ; from plain RAM
        jsr     str_copy
        jmp     PUTNEW

; ----------------------------------------------------------------------------
; GET SPACE AND MAKE DESCRIPTOR FOR STRING WHOSE
; ADDRESS IS IN FAC_LAST-1,FAC_LAST AND WHOSE LENGTH IS IN A-REG
; ----------------------------------------------------------------------------
STRINI:
        ldx     FAC_LAST-1
        ldy     FAC_LAST
        stx     DSCPTR
        sty     DSCPTR+1

; ----------------------------------------------------------------------------
; GET SPACE AND MAKE DESCRIPTOR FOR STRING WHOSE
; ADDRESS IS IN Y,X AND WHOSE LENGTH IS IN A-REG
; ----------------------------------------------------------------------------
STRSPA:
        jsr     GETSPA
        stx     FAC+1
        sty     FAC+2
        sta     FAC
        rts

; ----------------------------------------------------------------------------
; BUILD A DESCRIPTOR FOR STRING STARTING AT Y,A
; AND TERMINATED BY $00 OR QUOTATION MARK
; RETURN WITH DESCRIPTOR IN A TEMPORARY
; AND ADDRESS OF DESCRIPTOR IN FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
STRLIT:
        ldx     #$22
        stx     CHARAC
        stx     ENDCHR

; ----------------------------------------------------------------------------
; BUILD A DESCRIPTOR FOR STRING STARTING AT Y,A
; AND TERMINATED BY $00, (CHARAC), OR (ENDCHR)
;
; RETURN WITH DESCRIPTOR IN A TEMPORARY
; AND ADDRESS OF DESCRIPTOR IN FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
; The text is in the 64 KB: the program's (a constant, a DATA item), or
; INBUF's or KBUF's (pages 0 and 1: an INPUT reply, a line read from a
; file, a typed line's constant). Y,A is its 64 KB address, and STRNG2
; its end's (a 64 KB address: POINT puts TXTPTR there). The scan reads
; it in up to two pieces: its page, then the next from the place where
; it runs off the first (sl_n), with the same Y (the second page's frame
; less 1 in the operand's high byte).
STRLT2:
        sta     STRNG1
        sty     STRNG1+1
        sta     FAC+1
        sty     FAC+2
        sta     sl_ld+1
        tya
        jsr     pg_r
        sta     sl_ld+2
        lda     STRNG1          ; the place where it leaves its page:
        eor     #$FF            ; 256 less its low byte (0: never, as Y
        inc     a               ; is 0 only at the start)
        sta     sl_n
        ldy     #$FF
L3298:
        iny
        cpy     #$00            ; self-modified: sl_n
sl_n = * - 1
        bne     sl_ld
        tya
        beq     sl_ld
        lda     STRNG1+1        ; on in the next page
        inc     a
        jsr     pg_r
        dec     a
        sta     sl_ld+2
sl_ld:    lda     $FFFF,y         ; (patched: the text's frame and place)
        beq     L32A9
        cmp     CHARAC
        beq     L32A5
        cmp     ENDCHR
        bne     L3298
L32A5:
        cmp     #$22            ; FLAG: a quote leaves C=1, so STRNG2 is
        beq     L32AA           ; past it
L32A9:
        clc
L32AA:
        sty     FAC
        tya
        adc     STRNG1
        sta     STRNG2
        ldx     STRNG1+1
        bcc     L32B6
        inx
L32B6:
        stx     STRNG2+1
        ; An unquoted INPUT or DATA item (ENDCHR ","): drop its trailing
        ; spaces, as GW-BASIC's STRLT2 does ("SUPPRESS TRAILING SPACES"),
        ; and as the Altair manual says. STRNG2 stays at the terminator.
        lda     ENDCHR
        cmp     #','
        bne     @keep
@trim:  tya
        beq     @trimd
        dey
        ldx     #STRNG1
        jsr     rd64
        cmp     #' '
        beq     @trim
        iny
@trimd: sty     FAC
@keep:
        ; A string in INBUF or KBUF (pages 0 and 1) is copied to string
        ; space, as the next line read or typed replaces it. In the
        ; program's text it stays where it is.
        lda     STRNG1+1
        cmp     #2
        bcs     PUTNEW
        lda     FAC
        jsr     STRINI
        ldx     STRNG1
        ldy     STRNG1+1
        jsr     MOVSTR

; ----------------------------------------------------------------------------
; STORE DESCRIPTOR IN TEMPORARY DESCRIPTOR STACK
;
; THE DESCRIPTOR IS NOW IN FAC, FAC+1, FAC+2
; PUT ADDRESS OF TEMP DESCRIPTOR IN FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
PUTNEW:
        ldx     TEMPPT
        cpx     #TEMPST+3*NUMTMP
        bne     PUTEMP
        lda     FAC             ; no slot: the new string dies first
        ldx     FAC+1           ; (gc.s; nothing if it is not in string
        ldy     FAC+2           ; space)
        jsr     sp_free
        ldx     #ERR_FRMCPX
JERR:
        jmp     ERROR
PUTEMP:
        lda     FAC
        sta     0,x
        lda     FAC+1
        sta     1,x
        lda     FAC+2
        sta     2,x
        stx     FAC_LAST-1
        stz     FAC_LAST
        ldy     #$FF
        sty     VALTYP
        stx     LASTPT
        inx
        inx
        inx
        stx     TEMPPT
        jmp     sp_lock         ; (gc.s) its page locked, when it can be

; ----------------------------------------------------------------------------
; GETSPA — room for a new string of A bytes in string space (gc.s), with
; its header before it, in one page, so a string never crosses a page.
; The header names FAC as its owner (STRSPA puts the string there):
; every header in a page is always well formed. Out: Y,X = the text's
; 64 KB address, FRESPC the same, A kept. A = 0 takes nothing, and gives
; the address 0 (no page of string space: nothing frees it or writes a
; header for it). The common case is here: the hint page, while it has
; room, else the page before it (sp_alt: a temporary's lock on the hint
; page sends the string made from it there), with no search; but never
; the page sp_avoid, when another one will do (CAT: its first string's
; page, whose string the join usually replaces). The rest is gs_slow's
; (gc.s): the highest page with room, a new page, or a merge. 255 is
; String too long (gs_slow).
; ----------------------------------------------------------------------------
gs_zero:
        stz     FRESPC
        stz     FRESPC+1
        tay
        rts
gs_far: jmp     gs_slow
GETSPA:
        sta     sp_l
        tax
        beq     gs_zero
        clc
        adc     #2
        bcs     gs_far          ; 254 or 255
        sta     sp_len
        ldy     sp_hint
        cpy     #$00            ; self-modified: sp_avoid (0: none)
sp_avoid = * - 1
        beq     gs_alt
        lda     SPFREE,y
        cmp     sp_len
        bcs     gs_take
gs_alt: ldy     #$00            ; self-modified: sp_alt, the page
sp_alt = * - 1                  ; before: when it is still a string
        cpy     sp_avoid        ; page, not avoided, with room
        beq     gs_far
        cpy     sp_lo
        bcc     gs_far
        lda     SPFREE,y
        cmp     sp_len
        bcc     gs_far
        lda     sp_hint         ; it becomes the hint, and the hint the
        sta     sp_alt          ; page before
        sty     sp_hint
        cmp     sp_hint
        bcc     :+              ; a step up: sp_bound still holds
        lda     #255            ; a step down: the pages passed are not
        sta     sp_bound        ; known (gs_seek looks)
:       lda     SPFREE,y
gs_take:                        ; A: F (255: empty, 256)
        cmp     #255            ; F less the size: C=1 for 255 makes it
        sbc     sp_len          ; 255 less it, else one less; then one
        inc     a               ; more
        sta     SPFREE,y
; gs_put — the header at A in page Y: FAC its owner, (FAC, 0).
gs_put: sta     FRESPC
        sty     FRESPC+1
        tya
        jsr     pg_w            ; (Y kept: the page)
        sta     gs_h0+2
        sta     gs_h1+2
        ldx     FRESPC
        lda     #<FAC
gs_h0:  sta     $FF00,x
gs_h1:  stz     $FF01,x
        inx
        inx
        stx     FRESPC
        lda     #$00            ; self-modified: sp_l
sp_l = * - 1
        rts

; ----------------------------------------------------------------------------
; "HEX$" AND "OCT$" FUNCTIONS: the number in hexadecimal or octal. An integer
; is its 16 bits, unsigned (Altair 4.0 manual, HEX$ and OCT$): -1 is
; FFFF. Any other whole number of a double's is its bits too (GW-BASIC's
; FOUTH and FOUTO, MATH1.ASM 2541-2545, take -32768 to 65535), a negative
; one as 32 bits when it fits in them, else 64. Dialect 4 floors a fraction,
; dialect 5 rounds it (whole_int).
; ----------------------------------------------------------------------------
HEX_FN:
        ldy     #4              ; bits a digit
        .byte   $2C             ; BIT abs: skip the next ldy
OCT_FN:
        ldy     #3
        phy                     ; (UNARY has checked it is a number)
        jsr     whole_int       ; (eval.s)
        cmp     #VT_INT
        bne     @wide
        ply
        jsr     fout_16
        bra     @str
@wide:  jsr     wide_dbl        ; (eval.s)
        lda     FACM+4          ; -2^31 or more: the upper 32 bits go
        bpl     :+
        lda     FACM
        and     FACM+1
        and     FACM+2
        and     FACM+3
        inc     a
        bne     :+
        sta     FACM            ; (A = 0)
        sta     FACM+1
        sta     FACM+2
        sta     FACM+3
:       ply
        jsr     fout_base
@str:   jmp     LD353

; ----------------------------------------------------------------------------
; dsc_walk — every string descriptor in turn: each one whose length is
; not 0 goes to dsc_fn, which may fix it up and goes on with CHECK_BUMP:
; file.s's rb_desc (rb_walk), gc.s's sp_rebp and the test build's
; check (pgtest.s pgt_spchk). It follows the
; regions' rules (region.s): the temporaries, the FN entries on the
; stack, the simple variables to VAREND, past the gaps; each
; array by its size; a string array's elements 4 apart. INDEX is a
; RAM pointer to the descriptors walked, gc_pg its page (0: TEMPST in
; zero page; 1: FN entries on the stack: those are read as they are,
; paging.s pg_vr); a step onto a new page looks it up. dsc_each: with
; dsc_fn = A (low), X (high) first.
; ----------------------------------------------------------------------------
dsc_each:
        sta     dsc_fn
        stx     dsc_fn+1
dsc_walk:
        ldy     #$03            ; descriptors 3 apart: the temporaries
        sty     DSCLEN          ; and FN entries come first
        ldy     #$00            ; (Y: 0 at each descriptor, CHECK_BUMP's)
        lda     #TEMPST
        ldx     #0
        jsr     gc_set
L333D:
        cmp     TEMPPT
        beq     L3346
        jsr     CHECK_VARIABLE
        bra     L333D
L3346:
        ldx     FNSTK           ; FN calls' string arguments and
        beq     @fndone         ; parameters, on the stack (misc2.s)
@fn:    lda     $0104,x         ; the key: $C0 up, a string
        cmp     #$C0
        bcc     @next
        txa                     ; its value at $0105,X
        adc     #$04            ; (C=1 from the CMP)
        phx
        ldx     #>STACK
        jsr     gc_set
        ldy     #$00
        jsr     CHECK_VARIABLE
        plx
@next:  lda     $0101,x
        tax
        bne     @fn
@fndone:
        ; Then every entry (region.s ent_first, ent_next): a simple
        ; string variable's descriptor at var_end (INDEX at the entry, Y
        ; at it); an FN entry's value is no string; a string array's
        ; elements, 4 apart, from its header's end to the next array
        ; (HIGHDS): the gap before that one (region.s) is zeros, read as
        ; empty strings, and the last step may go past it.
        lda     #$04
        sta     DSCLEN
        jsr     ent_first
@e:     bcs     @rts
        ldy     #3              ; an FN's name: $80 in its first letter
        lda     (DEST),y
        bmi     @n
        dey
        lda     (DEST),y        ; the key: a string's is $C0 up
        cmp     #$C0
        bcc     @n
        and     #$3F            ; var_end: 3 + its length
        adc     #2              ; (C=1 from the CMP)
        tay
        bit     ent_ary
        bmi     @ary
        lda     DEST            ; INDEX at the entry
        ldx     ds_pg
        jsr     gc_set
        jsr     CHECK_VARIABLE
@n:     jsr     ent_next
        bra     @e
@ary:   clc                     ; HIGHDS: the next array, from its size
        lda     (DEST),y
        adc     DEST
        sta     HIGHDS
        iny
        lda     (DEST),y
        adc     ds_pg
        sta     HIGHDS+1
        iny
        lda     (DEST),y        ; the dimensions: the header's size less
        asl     a               ; 1 is Y (var_end+2) + 2n
        sty     @y
        adc     #$00            ; self-modified: Y (C=0: the header is
@y = * - 1                      ; 256 bytes at most)
        sec                     ; INDEX at the first element
        adc     DEST
        ldx     ds_pg
        bcc     :+
        inx
:       jsr     gc_set
@el:    lda     INDEX           ; each element, to the next array
        cmp     HIGHDS
        lda     gc_pg
        sbc     HIGHDS+1
        bcs     @n
        ldy     #0
        jsr     CHECK_VARIABLE
        bra     @el
@rts:   rts

; ----------------------------------------------------------------------------
; A DESCRIPTOR AT (INDEX),Y: not empty, to dsc_fn, with A its text's
; page, X its low byte and Y at the page byte.
; ----------------------------------------------------------------------------
CHECK_VARIABLE:
        lda     (INDEX),y
        beq     CHECK_BUMP
        iny
        lda     (INDEX),y
        tax
        iny
        lda     (INDEX),y
        jmp     $FFFF           ; self-modified: dsc_fn
dsc_fn = * - 2

; ----------------------------------------------------------------------------
; ADD (DSCLEN) TO PNTR IN INDEX, onto the next page as need be
; RETURN WITH Y=0, PNTR'S PLACE IN X (gc_pg), A (low). Its page is
; looked up each time (gc_set), so a dsc_fn may move its frame.
; ----------------------------------------------------------------------------
CHECK_BUMP:
        ldy     #$00
        lda     #$03            ; self-modified: DSCLEN
DSCLEN = * - 1
        clc
        adc     INDEX
        ldx     gc_pg
        bcc     gc_set
        inx
; gc_set — INDEX at A (low), page X, looked up (pages 0 and 1, zero
; page and the stack, as they are), gc_pg = X. Out: A, X as they came;
; Y kept.
gc_set:
        sta     INDEX
        stx     gc_pg
        txa
        jsr     pg_vr
        sta     INDEX+1
        lda     INDEX
        ldx     gc_pg
        rts

; ----------------------------------------------------------------------------
; CONCATENATE TWO STRINGS
; ----------------------------------------------------------------------------
CAT:
        lda     FAC_LAST
        pha
        lda     FAC_LAST-1
        pha
@sign:  jsr     CHRGET          ; the second operand is an element, as
        cmp     #TOKEN_PLUS     ; GW-BASIC's EVAL: its unary signs are
        beq     @sign           ; taken here, not by FRM_ELEMENT (whose
        cmp     #TOKEN_MINUS    ; MIN and NOT carry on in FRMEVL's frame)
        beq     cat_mismatch    ; -"Y" is a Type mismatch
        cmp     #TOKEN_NOT      ; NOT gives a number
        beq     cat_mismatch
        stz     VALTYP
        jsr     CHRGOT
        jsr     FRM_ELEMENT_GOT
        jsr     CHKSTR
        lda     FAC_LAST-1      ; the two lengths, from their
        ldy     FAC_LAST        ; descriptors
        jsr     dsc_get
        scr_take SC_SS, ss_len, 1
        sta     ss_len
        pla
        sta     STRNG1
        ply
        sty     STRNG1+1
        jsr     dsc_get
        clc
        adc     ss_len
        scr_drop SC_SS, ss_len, 1
        ldx     #ERR_STRLONG
        bcs     o3_caterr
        cmp     #255            ; 254 at most (gc.s)
        beq     o3_caterr
L3454:
        sty     sp_avoid        ; the join goes in another page than the
        jsr     STRINI          ; first string's, when one will do: in
        stz     sp_avoid        ; S$=S$+X$ the old S$ dies next (GETSPA)
        jsr     MOVINS          ; the first's bytes, then the second's,
        lda     DSCPTR          ; and only then are they freed (the
        ldy     DSCPTR+1        ; second first: the later temporary): a
        jsr     fr_get          ; free may slide its page's newer
                                ; strings over it (gc.s sp_free)
        jsr     MOVSTR1
        lda     DSCPTR
        ldy     DSCPTR+1
        jsr     FRETMP
        lda     STRNG1
        ldy     STRNG1+1
        jsr     FRETMP
        jsr     PUTNEW
        jmp     FRMEVL2
cat_mismatch:
        ldx     #ERR_BADTYPE
o3_caterr:
        jmp     ERROR

; str_own — the string variable whose descriptor is at the 64 KB address
; Y (page), A (low): when its text lies in the program (below TXTEND: a
; constant, or READ's DATA) it gets its own copy in string space, whose
; header names the descriptor (gc.s). A FIELD string's text is in a
; record buffer, past TXTEND, and stays; so does an empty string. CHAIN,
; LSET and RSET, MID$=. A, X, Y and FAC changed; DEST kept.
str_own:
        sta     FAC_LAST-1
        sty     FAC_LAST
        jsr     dsc_get         ; A: its length, Y,X: its text
        cpx     TXTEND          ; in the program?
        pha
        tya
        sbc     TXTEND+1
        pla                     ; (Z: empty)
        bcs     @rts
        beq     @rts
        jsr     o3_strcpy       ; FAC: the copy; DSCPTR: the variable's
        lda     DSCPTR          ; (kept for the header)
        pha
        lda     DSCPTR+1
        pha
        jsr     pg_vw           ; (written)
        sta     DSCPTR+1
        ldy     #2
:       lda     FAC,y
        sta     (DSCPTR),y
        dey
        bne     :-
        ply
        pla
        jmp     bp_set
@rts:   rts

; o3_strcpy — a copy of the string whose descriptor is at FAC_LAST-1 and
; whose length is A, in new string space; its descriptor in FAC (STRINI),
; DSCPTR = STRNG1 = the old descriptor's address. str_own, FN results
; and PUTSTR (misc1.s).
o3_strcpy:
        jsr     STRINI
        lda     DSCPTR
        ldy     DSCPTR+1
        sta     STRNG1
        sty     STRNG1+1
        ; fall into MOVINS

; ----------------------------------------------------------------------------
; GET STRING DESCRIPTOR POINTED AT BY (STRNG1)
; AND MOVE DESCRIBED STRING TO (FRESPC)
; ----------------------------------------------------------------------------
MOVINS:
        lda     STRNG1
        ldy     STRNG1+1
        jsr     dsc_get

; ----------------------------------------------------------------------------
; MOVE STRING AT (Y,X) WITH LENGTH (A)
; TO DESTINATION WHOSE ADDRESS IS IN FRESPC,FRESPC+1
; ----------------------------------------------------------------------------
; MOVSTR1 — the same for the string at INDEX. str_copy — MOVSTR1, with
; X = $80 for a source in plain RAM (FOUTBUF, DATE$'s text), not in the
; 64 KB. The destination is always a new string (GETSPA), in one page:
; it is looked up once, and pinned (PIN2) while the source is. A source
; in string space is in one page too; one in the program's text or a
; record buffer may cross into the next: then its second part is copied
; first, from that page. Each part is one loop, from the end down.
; INDEX and DEST are kept; A, X and Y changed.
MOVSTR:
        stx     INDEX
        sty     INDEX+1
MOVSTR1:
        ldx     #0
str_copy:
        tay                     ; Y: the count
        bne     :+
        rts
:       sty     cp_n
        stx     cp_ram
        lda     FRESPC+1        ; the destination, less 1 (its low byte
        jsr     pg_w            ; is 2 at least: a header is below it)
        sta     PIN2
        sta     cp_d1+2
        sta     cp_d2+2
        ldx     FRESPC
        dex
        stx     cp_d1+1
        stx     cp_d2+1
        lda     #$00            ; self-modified: cp_ram (bit 7)
cp_ram = * - 1
        bmi     cp_first        ; plain RAM: one part
        lda     INDEX           ; does the source cross a page?
        clc
        adc     cp_n
        bcc     cp_first
        beq     cp_first        ; it ends at its page's end
        lda     INDEX           ; the bytes in its first page: the last
        eor     #$FF            ; place the second part stops at
        inc     a
        sta     cp_k+1
        lda     INDEX+1         ; the second page, its frame less 1, so
        inc     a               ; the same Y goes on into it
        jsr     pg_r
        dec     a
        sta     cp_s2+2
        ldx     INDEX
        dex
        stx     cp_s2+1
cp_s2:  lda     $FFFF,y         ; (patched: the second page's part)
cp_d2:  sta     $FFFF,y         ; (patched: the destination, less 1)
        dey
cp_k:   cpy     #$FF            ; (patched: the first page's bytes)
        bne     cp_s2
cp_first:                       ; Y: the first part's bytes
        lda     INDEX+1         ; the first page (Y kept)
        bit     cp_ram
        bmi     :+
        jsr     pg_r
:       ldx     INDEX           ; less 1
        bne     :+
        dec     a
:       dex
        stx     cp_s1+1
        sta     cp_s1+2
cp_s1:  lda     $FFFF,y         ; (patched: the source, less 1)
cp_d1:  sta     $FFFF,y         ; (patched: the destination, less 1)
        dey
        bne     cp_s1
        stz     PIN2
        lda     #$00            ; self-modified: cp_n, the count
cp_n = * - 1
        clc                     ; FRESPC on past the copy
        adc     FRESPC
        sta     FRESPC
        bcc     :+
        inc     FRESPC+1
:       rts

; ----------------------------------------------------------------------------
; STRING TEXT IN THE 64 KB
;
; A string's text is in the 64 KB (paging.s): the program's text, a
; record buffer, or string space. One in string space never crosses a
; page; one in the program or a record buffer may. A descriptor
; is in the 64 KB too (a variable's, an array element's), or in RAM: a
; temporary in zero page (TEMPST), an FN entry's on the stack; its
; address's high byte is then 0 or 1, never a text page's: text is
; never in INBUF or KBUF (pages 0 and 1: STRLT2 copies what is there).
; ----------------------------------------------------------------------------

; dsc_get — the descriptor at Y,A (A low): A = the length, X and Y = the
; text's address (low, high). A descriptor never crosses a page. The
; flags mean nothing.
dsc_get:
        cpy     #1
        beq     dg_stk
        bcs     dg_64k
        tax                     ; zero page: a temporary, FAC, fn_sdsc
dg_zpx: ldy     2,x
        lda     1,x
        pha
        lda     0,x
        plx
        rts
dg_stk: pha                     ; the stack: an FN entry, frame 1 (A)
        tya
        bra     dg_fr
dg_64k: pha                     ; a variable's or an element's
        tya
        MAPR
dg_fr:  sta     dg_0+2
        sta     dg_1+2
        sta     dg_2+2
        plx
dg_2:   ldy     $FF02,x         ; (patched: the descriptor's frame)
dg_1:   lda     $FF01,x
        pha
dg_0:   lda     $FF00,x
        plx
        rts

; rd64 — A = the byte at the 64 KB address in the zero-page pointer X,
; plus Y. X and Y kept; N and Z from A.
rd64:
        tya
        clc
        adc     0,x
        sta     @ld+1
        lda     1,x
        adc     #0
        phx
        jsr     pg_r
        plx
        sta     @ld+2
@ld:    lda     $FFFF           ; (patched: the byte)
        rts

; wr64 — A to the 64 KB address in the zero-page pointer X, plus Y. A, X
; and Y kept.
wr64:
        pha
        tya
        clc
        adc     0,x
        sta     @st+1
        lda     1,x
        adc     #0
        phx
        jsr     pg_w
        plx
        sta     @st+2
        pla
@st:    sta     $FFFF           ; (patched: the byte)
        rts

; idx_rd — A = the byte at INDEX (a 64 KB address) plus Y. X and Y kept;
; N and Z from A.
idx_rd:
        phx
        ldx     #INDEX
        jsr     rd64
        plx
        ora     #0
        rts

; str_map — the A bytes at INDEX (a 64 KB address), to be read byte Y
; at a time by str_byte, which may also go back: both its pages looked
; up, and pinned (PIN1, PIN2) till str_unpin. A, X and Y kept.
; str_ram — the same for A bytes at INDEX in plain RAM (FOUTBUF), with
; no lookup and no pin. A, X and Y kept.
str_map:
        phx
        phy
        pha
        stz     PIN2
        ldy     #$FF            ; sb_n: no second page
        sty     sb_n
        tay
        beq     @done           ; none: no page to look up
        lda     INDEX
        sta     sb_1+1
        sta     sb_2+1
        lda     INDEX+1
        jsr     pg_r
        sta     sb_1+2
        sta     PIN1
        tya                     ; a second page: the low byte and the
        clc                     ; length pass 256
        adc     INDEX
        bcc     @done
        beq     @done
        lda     INDEX           ; it starts at Y = 256 less the low byte
        eor     #$FF
        inc     a
        sta     sb_n
        lda     INDEX+1
        inc     a
        jsr     pg_r
        sta     PIN2
        dec     a
        sta     sb_2+2          ; its frame less 1: the same Y goes on
@done:  pla
        ply
        plx
        rts
str_ram:
        pha
        lda     INDEX
        sta     sb_1+1
        lda     INDEX+1
        sta     sb_1+2
        lda     #$FF
        sta     sb_n
        pla
        rts

; str_byte — A = byte Y of the string str_map or str_ram set up. X and Y
; kept; N and Z from A.
str_byte:
        cpy     #$FF            ; self-modified: sb_n
sb_n = * - 1
        bcs     sb_2
sb_1:   lda     $FFFF,y         ; (patched: the first page)
        rts
sb_2:   lda     $FFFF,y         ; (patched: the second, its frame less 1)
        rts

; str_cmp — compare the sc_n bytes (0 to 255) at the 64 KB addresses sc_a
; and sc_b (their pages in sc_ah and sc_bh), a part at a time: each part
; in one page of each, both looked up, pinned (PIN1, PIN2) while the
; other is. Out: Z=1 when they are the same; else C=1 when sc_a's byte
; is the larger. sc_a, sc_b, sc_n and the pins changed; A, X and Y
; changed. sc_k: the part's size less 1. All of them are operands here.
str_cmp:
sc_part:
        lda     #$00            ; self-modified: sc_n
sc_n = * - 1
        beq     sc_same
        dec     a               ; sc_k: the part less 1, the least of the
        sta     sc_k            ; bytes left and each to its page's end
        lda     sc_a
        eor     #$FF
        cmp     sc_k
        bcs     :+
        sta     sc_k
:       lda     sc_b
        eor     #$FF
        cmp     sc_k
        bcs     :+
        sta     sc_k
:       lda     #$00            ; self-modified: sc_ah
sc_ah = * - 1
        jsr     pg_r
        sta     sc_la+2
        sta     PIN1
        lda     #$00            ; self-modified: sc_bh
sc_bh = * - 1
        jsr     pg_r
        sta     sc_lb+2
        sta     PIN2
        ldy     #0
sc_la:  lda     $FFFF,y         ; (patched: its frame; the low byte is
sc_a = * - 2                    ; sc_a)
sc_lb:  cmp     $FFFF,y         ; (patched: its frame; the low byte is
sc_b = * - 2                    ; sc_b)
        bne     sc_diff
        cpy     #$00            ; self-modified: sc_k
sc_k = * - 1
        iny
        bcc     sc_la
        tya                     ; on by the part (Y: its size)
        clc
        adc     sc_a
        sta     sc_a
        bcc     :+
        inc     sc_ah
:       tya
        clc
        adc     sc_b
        sta     sc_b
        bcc     :+
        inc     sc_bh
:       sty     sc_k
        lda     sc_n
        sec
        sbc     sc_k
        sta     sc_n
        bra     sc_part
sc_same:
        lda     #0              ; Z=1
sc_diff:                        ; (str_unpin's STZs keep the flags)
; str_unpin — str_map's pins go. A, X, Y and the flags kept.
str_unpin:
        stz     PIN1
        stz     PIN2
        rts

; ----------------------------------------------------------------------------
; IF (FAC) IS A TEMPORARY STRING, RELEASE DESCRIPTOR
; ----------------------------------------------------------------------------
FRESTR:
        jsr     CHKSTR

; ----------------------------------------------------------------------------
; IF STRING DESCRIPTOR POINTED TO BY FAC_LAST-1,FAC_LAST IS
; A TEMPORARY STRING, RELEASE IT.
; ----------------------------------------------------------------------------
FREFAC:
        lda     FAC_LAST-1
        ldy     FAC_LAST

; ----------------------------------------------------------------------------
; IF STRING DESCRIPTOR WHOSE ADDRESS IS IN Y,A IS
; A TEMPORARY STRING, RELEASE IT.
; ----------------------------------------------------------------------------
FRETMP:
        jsr     FRETMS          ; (Z=1: it popped it; else A, Y kept)
        bne     fr_get
        jsr     tmp_free
        bra     fr_idx

; FRESTK, FRMSTK, GETSTK — FRESTR (FRMSTK: a string expression
; evaluated first; GETSTK: with VALTYP numeric, Y the length), but the
; temporary
; stays till fr_late frees it, once its text has been read: a free may
; slide strings over it (gc.s sp_free). fr_dsc: its descriptor's
; address. Nothing between may use fr_dsc: each caller reads its string
; and frees it before it works out anything else. FREFAK: FRESTK for a
; string in FAC already (no CHKSTR).
FRMSTK:
        jsr     FRMEVL
FRESTK:
        jsr     CHKSTR
FREFAK:
        lda     FAC_LAST-1
        ldy     FAC_LAST
        sta     fr_dsc
        sty     fr_dsch
; fr_get — dsc_get, and INDEX = the text: A = the length.
fr_get: jsr     dsc_get         ; A: the length, Y,X: the text
fr_idx: stx     INDEX
        sty     INDEX+1
        rts

; tmp_free — the temporary FRETMS has just popped (its slot is TEMPPT's)
; dies: its string is freed (gc.s sp_free: its page's newer strings
; slide up over it). Out: A = its length, Y,X = its text, as dsc_get.
tmp_free:
        ldx     TEMPPT
        jsr     dg_zpx
        jmp     sp_free
GETSTK:
        jsr     FRESTK
        stz     VALTYP
        tay                     ; (Z: a null string)
        rts
; str_first — A = the first byte of the string at INDEX (a 64 KB
; address), then fr_late. Y = 0; X kept.
str_first:
        ldy     #0
        jsr     idx_rd
; fr_late — FRESTK's temporary freed now, if it is the newest (FRETMS).
; A, X, Y, INDEX and the flags kept.
fr_late:
        php
        pha
        phx
        phy
        lda     #$00            ; self-modified: fr_dsc, fr_dsch
fr_dsc = * - 1
        ldy     #$00
fr_dsch = * - 1
        jsr     FRETMS
        bne     :+
        jsr     tmp_free
:       ply
        plx
        pla
        plp
        rts

; ----------------------------------------------------------------------------
; RELEASE TEMPORARY DESCRIPTOR IF Y,A = LASTPT
; FLAG: returns Z=1 when it did (the ldy #0), Z=0 when not: FRETMP frees
; the text too only then.
; ----------------------------------------------------------------------------
FRETMS:
        cpy     #0              ; (a zero-page address)
        bne     L34E2
        cmp     LASTPT
        bne     L34E2
        sta     TEMPPT
        sbc     #$03
        sta     LASTPT
        ldy     #$00
L34E2:
        rts

; ----------------------------------------------------------------------------
; "LEFT$" FUNCTION
; ----------------------------------------------------------------------------
LEFTSTR:
        jsr     SUBSTRING_SETUP
        cmp     ss_len
        tya
SUBSTRING1:                     ; FLAG: C=0 when the count is less than
        bcc     L3503           ; the length (LEFTSTR's cmp, RIGHTSTR's sbc)
        lda     ss_len
        tax
        tya
L3503:
        pha
SUBSTRING2:
        txa
SUBSTRING3:
        scr_drop SC_SS, ss_len, 1
        pha
        jsr     STRSPA
        lda     DSCPTR
        ldy     DSCPTR+1
        jsr     fr_get
        ply
        pla
        clc
        adc     INDEX
        sta     INDEX
        bcc     L351C
        inc     INDEX+1
L351C:
        tya
        jsr     MOVSTR1
        lda     DSCPTR          ; the source freed once it is copied
        ldy     DSCPTR+1
        jsr     FRETMP
        jmp     PUTNEW

; ----------------------------------------------------------------------------
; "RIGHT$" FUNCTION
; ----------------------------------------------------------------------------
RIGHTSTR:
        jsr     SUBSTRING_SETUP
        clc
        sbc     ss_len
        eor     #$FF
        bra     SUBSTRING1

; ----------------------------------------------------------------------------
; "MID$" FUNCTION
; ----------------------------------------------------------------------------
MIDSTR:
        lda     #$FF
        sta     FAC_LAST
        jsr     CHRGOT
        cmp     #$29
        beq     L353F
        jsr     COMBYTE
L353F:
        jsr     SUBSTRING_SETUP
        beq     GOIQ            ; FLAG: Z from SUBSTRING_SETUP's txa: I = 0
        dex
        txa
        pha
        clc
        ldx     #$00
        sbc     ss_len
        bcs     SUBSTRING2
        eor     #$FF
        cmp     FAC_LAST
        bcc     SUBSTRING3
        lda     FAC_LAST
        bcs     SUBSTRING3

; ----------------------------------------------------------------------------
; COMMON SETUP ROUTINE FOR LEFT$, RIGHT$, MID$:
; REQUIRE ")"; POP RETURN ADRS, GET DESCRIPTOR
; ADDRESS, GET 1ST PARAMETER OF COMMAND
; ----------------------------------------------------------------------------
; The string's length goes to ss_len (its descriptor may be in the 64
; KB). Out: X and A the number, Y = 0.
SUBSTRING_SETUP:
        jsr     CHKCLS
        ply
        pla
        sta     Z52
        plx
        pla
        sta     DSCPTR
        pla
        sta     DSCPTR+1
        lda     #$00            ; self-modified: Z52
Z52 = * - 1
        pha
        phy
        phx
        lda     DSCPTR
        ldy     DSCPTR+1
        jsr     dsc_get
        scr_take SC_SS, ss_len, 1
        sta     ss_len
        plx
        ldy     #$00
        txa                     ; FLAG: Z for 0 (MID$'s beq GOIQ)
        rts

; ----------------------------------------------------------------------------
; "LEN" FUNCTION
; ----------------------------------------------------------------------------
LEN:
        jsr     FRESTR
        tay
        jmp     SNGFLT          ; (GIVINT sets VALTYP)

; ----------------------------------------------------------------------------
; "ASC" FUNCTION
; ----------------------------------------------------------------------------
ASC:
        jsr     GETSTK
        beq     GOIQ
        jsr     str_first
        tay
        jmp     SNGFLT
; ----------------------------------------------------------------------------
GOIQ:
        jmp     IQERR

; ----------------------------------------------------------------------------
; SCAN TO NEXT CHARACTER AND CONVERT EXPRESSION
; TO SINGLE BYTE IN X-REG
; ----------------------------------------------------------------------------
GTBYTC:
        jsr     CHRGET

; ----------------------------------------------------------------------------
; EVALUATE EXPRESSION AT TXTPTR, AND
; CONVERT IT TO SINGLE BYTE IN X-REG
; ----------------------------------------------------------------------------
GETBYT:
        jsr     FRMNUMT

; ----------------------------------------------------------------------------
; CONVERT (FAC) TO SINGLE BYTE INTEGER IN X-REG
; ----------------------------------------------------------------------------
CONINT:
        jsr     MKINT
        ldx     FAC_LAST-1
        bne     GOIQ
        ldx     FAC_LAST
        jmp     CHRGOT

; ----------------------------------------------------------------------------
; "VAL" FUNCTION
; ----------------------------------------------------------------------------
VAL:
        jsr     GETSTK          ; (freed at the end: fr_late)
        bne     L35AC
        jsr     fr_late
        jmp     ZERO_FAC
L35AC:
        clc                     ; val_end: the byte after the string (a
        adc     INDEX           ; 64 KB address)
        sta     val_end
        ldx     INDEX+1
        bcc     L35C4
        inx
L35C4:
        stx     val_end+1
        ldx     #val_end        ; it is 0 while FIN reads, and kept
        ldy     #0              ; where ERROR can put it back (nothing
        jsr     rd64            ; here raises one before val_byte is set)
        sta     val_byte
        lda     #$00
        jsr     wr64
        lda     INDEX           ; TXTPTR at the string (a 64 KB
        ldy     INDEX+1         ; address)
        jsr     txt_from        ; (text.s: TXTPTR kept in STRNG2)
        jsr     CHRGOT
        ldx     #FM_VAL|FM_DBL  ; a double, unless it has
        jsr     FIN             ; a "!" (GW-BASIC 3.23's VAL)
        jsr     val_back
        jsr     txt_s2          ; TXTPTR back
        jmp     fr_late

; val_back — the byte VAL zeroed put back, if one is (val_end, a 64 KB
; address; its high byte is 0 when none is): VAL, and ERROR when FIN
; failed. A and Y changed; X kept.
val_back:
        lda     val_end+1
        beq     @rts
        phx
        lda     #$00            ; self-modified: val_byte
@byte = * - 1
        ldx     #val_end
        ldy     #0
        jsr     wr64
        stz     val_end+1
        plx
@rts:   rts
val_byte = @byte

; ----------------------------------------------------------------------------
; COPY STRNG2 INTO TXTPTR: after STRLIT or STRLT2 (STRTXT, INPUT's and
; READ's INSTART) read a string in the text from TXTPTR, STRNG2 is the
; 64 KB address of its end (text.s txt_set). X and Y kept.
; ----------------------------------------------------------------------------
POINT:
        phy
        jsr     txt_s2
        ply
        rts

; ----------------------------------------------------------------------------
; "CHR$" FUNCTION
; ----------------------------------------------------------------------------
CHRSTR:
        jsr     CONINT          ; X: the code
        lda     #$01            ; one of it
        bra     str_fill

; ----------------------------------------------------------------------------
; "SPACE$" FUNCTION: SPACE$(I), I spaces, 0 <= I <= 255 (Altair 4.0
; manual, SPACE$; GW-BASIC's SPACE$, BISTRS.ASM 683-701, CONINT).
; ----------------------------------------------------------------------------
SPACE_FN:
        jsr     CONINT
        cpx     #255            ; 254 at most (gc.s)
        beq     str_iq
        txa
        ldx     #' '
        bra     str_fill

; ----------------------------------------------------------------------------
; "STRING$" FUNCTION: STRING$(I,J) is I characters of code J; STRING$(I,
; X$) I of the first character of X$. I and J 0 to 255, X$ not null,
; else Illegal function call (Altair 4.0 manual, STRING$; GW-BASIC's STRNG$, BISTRS.ASM 659-681:
; I is read first, then the second argument, then its kind).
; A: the character after the name.
; ----------------------------------------------------------------------------
STRING_FN:
        jsr     CHKOPN
        jsr     GETBYT
        cpx     #255            ; 254 at most (gc.s)
        bne     :+
str_iq: jmp     IQERR
:       phx
        jsr     CHKCOM
        jsr     FRMEVL
        jsr     CHKCLS
        bit     VALTYP
        bmi     @str
        jsr     CONINT
        bra     @make
@str:   jsr     GETSTK          ; as ASC
        beq     str_iq
        jsr     str_first
        tax
@make:  pla

; str_fill — a new string of A copies of X, made a temporary (PUTNEW):
; CHR$, SPACE$ and STRING$ end here. The string is in one page: one
; lookup, one loop. DEST and INDEX are kept.
str_fill:
        phx
        jsr     STRSPA          ; A: the count; Y,X: its place
        tay
        beq     fl_none
        lda     FAC+2
        jsr     pg_w
        sta     fl_st+2
        ldx     FAC+1           ; less 1 (2 at least: past its header)
        dex
        stx     fl_st+1
        pla
fl_st:  sta     $FFFF,y         ; (patched: the string, less 1)
        dey
        bne     fl_st
fl_put: jmp     PUTNEW
fl_none:
        pla
        bra     fl_put

; fout_base — the 64 bits in FACM, high byte first, as digits of Y bits each
; (4 hexadecimal, 3 octal), upper case, with no leading zeros (0 is "0"), at
; FOUTBUF, ending in a 0: HEX$, OCT$. fout_16: the 16 bits in FAC_LAST-1
; (high) and FAC_LAST (low), put at FACM's top, for those and LIST's &H and
; &O constants. FAC and DEST are changed.
fout_16:
        lda     FAC_LAST-1
        ldx     FAC_LAST
        sta     FACM
        stx     FACM+1
        lda     #16             ; bits: 16, or 64
        .byte   $2C             ; BIT abs: skip the next lda
fout_base:
        lda     #64
        sta     DEST+1          ; bits left
        sty     DEST            ; bits a digit
        ldx     #0              ; FOUTBUF index
        cpy     #4
        beq     @digit
        ldy     #1              ; (64 = 21*3 + 1, 16 = 5*3 + 1: the first
                                ; octal digit)
@digit: lda     #0
:       asl     FACM+7
        rol     FACM+6
        rol     FACM+5
        rol     FACM+4
        rol     FACM+3
        rol     FACM+2
        rol     FACM+1
        rol     FACM
        rol     a
        dec     DEST+1
        dey
        bne     :-
        tay
        bne     @put
        cpx     #0              ; no leading zeros, but 0 is "0"
        bne     @put
        ldy     DEST+1
        bne     @next
@put:   ora     #'0'
        cmp     #'9'+1
        bcc     :+
        adc     #'A'-'9'-2      ; C=1
:       sta     FOUTBUF,x
        inx
@next:  ldy     DEST
        lda     DEST+1
        bne     @digit
        stz     FOUTBUF,x
        rts

; ----------------------------------------------------------------------------
; "INSTR" FUNCTION: INSTR([I,]X$,Y$), where Y$ is in X$ from character I
; on (1 when I is left out); 0 when I > LEN(X$), X$ is null or Y$ is not
; there; I when Y$ is null (Altair 4.0 manual, INSTR). I is 1 to 255,
; else Illegal function call, in both dialects (GW-BASIC's INSTR,
; BISTRS.ASM 855-866; in dialect 4 too: strings count
; from 1, so I = 0 means nothing, though the Altair manual has 0<=I).
; A: the character after the name.
; ----------------------------------------------------------------------------
INSTR_FN:
        jsr     CHKOPN
        jsr     FRMEVL
        lda     #1
        bit     VALTYP
        bmi     @x              ; no I
        jsr     CONINT
        txa
        jeq     IQERR
        phx
        jsr     CHKCOM
        jsr     FRMEVL
        jsr     CHKSTR
        pla
@x:     pha
        lda     FAC_LAST        ; X$'s descriptor
        pha
        lda     FAC_LAST-1
        pha
        jsr     CHKCOM
        jsr     FRMEVL
        jsr     CHKCLS
        jsr     FRESTK          ; Y$ (both are freed once the search is
        sta     DEST+1          ; done: fr_dsc, in_x)
        lda     INDEX
        sta     STRNG2
        lda     INDEX+1
        sta     STRNG2+1
        pla
        ply
        scr_take SC_INX, in_x, 2
        sta     in_x
        sty     in_xh
        jsr     fr_get          ; X$; INDEX: its text
        sta     DEST            ; DEST: LEN(X$), DEST+1: LEN(Y$)
        plx                     ; I
        dex                     ; I-1: where the search starts
        cpx     DEST
        bcs     @zero
        txa
        tay
        inx                     ; Y$ null: I
        lda     DEST+1
        beq     @retx
@try:   tya                     ; does Y$ still fit from Y?
        clc
        adc     DEST+1
        bcs     @zero
        cmp     DEST
        beq     :+
        bcs     @zero
:       sty     @in_p           ; X$ from Y, and Y$: the same? (both
        tya                     ; 64 KB addresses, str_cmp)
        clc
        adc     INDEX
        sta     sc_a
        lda     INDEX+1
        adc     #0
        sta     sc_ah
        lda     STRNG2
        sta     sc_b
        lda     STRNG2+1
        sta     sc_bh
        lda     DEST+1
        sta     sc_n
        jsr     str_cmp
        bne     @next
        ldx     @in_p
        inx                     ; found: the position from 1
@retx:  txa
        bra     @ret
@next:  ldy     #$00            ; self-modified: @in_p
@in_p = * - 1
        iny
        bra     @try
@zero:  lda     #0
@ret:   pha                     ; Y$ freed, then X$
        jsr     fr_late
        lda     in_x
        ldy     in_xh
        scr_drop SC_INX, in_x, 2
        jsr     FRETMP
        ply
        jmp     SNGFLT

; ----------------------------------------------------------------------------
; "MID$" STATEMENT: MID$(X$,I[,J])=Y$ puts Y$ over X$ from character I,
; until Y$ or X$ ends or J characters are done; X$ keeps its length
; (Altair 4.0 manual, MID$; GW-BASIC's LHSMID, BISTRS.ASM 974-1080, in
; its order: I = 0 is Illegal function call at once; J = 0 changes
; nothing; I > LEN(X$) is Illegal function call after Y$ is read).
; X$ is changed where it is. Its text may still be in the program
; (A$="HELLO" points there: below TXTEND), so it is copied into string
; space first; a FIELD variable's record buffer stays.
; TXTPTR: at the $FF of a function's token.
; ----------------------------------------------------------------------------
MIDSTMT:
        ldy     #$01
        jsr     txt_pk          ; (the next page's when it crosses)
        cmp     #TOKEN_MIDSTR
        jne     TIMER_STMT      ; TIMER ON/OFF/STOP (events.s), else
                                ; Syntax error
        jsr     CHRGET
        jsr     CHRGET
        jsr     CHKOPN
        jsr     PTRGET          ; X$'s descriptor: a 64 KB address
        jsr     CHKSTR          ; (A and Y kept)
        pha
        phy
        jsr     str_own         ; its text in the program: a copy
        jsr     COMBYTE         ; I
        txa
        beq     @to_iqerr
        pha
        ldx     #255            ; J
        jsr     CHRGOT
        cmp     #')'
        beq     :+
        jsr     COMBYTE
:       phx
        jsr     CHKCLS
        jsr     CHKEQ
        jsr     FRMSTK          ; Y$: A its length, INDEX its text (freed
        sta     DEST+1          ; once it is put: fr_late)
        plx                     ; J
        ply                     ; I
        pla                     ; X$'s descriptor, looked up
        phx
        jsr     pg_vr           ; (Y kept)
        plx
        sta     STRNG1+1
        pla
        sta     STRNG1
        txa
        beq     @done           ; J = 0
        stx     DEST            ; DEST: the characters to put
        dey                     ; I-1
        tya
        cmp     (STRNG1)
        bcc     @past_iqerr
@to_iqerr: jmp     IQERR        ; I > LEN(X$)
@past_iqerr:
        eor     #$FF            ; LEN(X$)-(I-1): the characters there
        sec
        adc     (STRNG1)
        cmp     DEST
        bcs     :+
        sta     DEST
:       lda     DEST+1          ; and Y$'s
        cmp     DEST
        bcs     :+
        sta     DEST
:       lda     DEST
        beq     @done
        sta     mv_cnt          ; forward from Y$'s start (INDEX), a
        stz     mv_cnt+1        ; byte at a time, as GW-BASIC (MID$(A$,2)
        tya                     ; =A$ repeats A$'s first): text.s mv_down
        clc                     ; copies a part's bytes forward, its parts
        ldy     #$01            ; in order. DEST: where they go
        adc     (STRNG1),y
        sta     DEST
        iny
        lda     (STRNG1),y
        adc     #0
        sta     DEST+1
        jsr     mv_down
@done:  jmp     fr_late
