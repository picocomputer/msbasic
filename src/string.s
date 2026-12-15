.segment "CODE"

; ----------------------------------------------------------------------------
; "STR$" FUNCTION
; ----------------------------------------------------------------------------
; (UNARY has checked the argument is a number.)
STR:
        ldy     #$00
        jsr     FOUT1V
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
        MAPR
        sta     sl_ld+2
        lda     STRNG1          ; the place where it leaves its page:
        eor     #$FF            ; 256 less its low byte (0: never, as Y
        inc     a               ; is 0 only at the start)
        sta     sl_n
        ldy     #$FF
L3298:
        iny
        cpy     sl_n
        bne     sl_ld
        tya
        beq     sl_ld
        lda     STRNG1+1        ; on in the next page
        inc     a
        MAPR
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
        stz     FACEXTENSION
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
        cpy     sp_avoid
        beq     gs_alt
        lda     SPFREE,y
        cmp     sp_len
        bcs     gs_take
gs_alt: ldy     sp_alt          ; the page before: when it is still a
        cpy     sp_avoid        ; string page, not avoided, with room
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
        MAPW                    ; (Y kept: the page)
        sta     gs_h0+2
        sta     gs_h1+2
        ldx     FRESPC
        lda     #<FAC
gs_h0:  sta     $FF00,x
gs_h1:  stz     $FF01,x
        inx
        inx
        stx     FRESPC
        lda     sp_l
        rts

; ----------------------------------------------------------------------------
; "HEX$" AND "OCT$" FUNCTIONS: the number in hexadecimal or octal, as an
; unsigned 16-bit value (Altair 4.0 manual, HEX$ and OCT$). The argument
; is -32768 to 65535, a negative one taken as 65536 more (GW-BASIC's
; FOUTH and FOUTO, MATH1.ASM 2541-2545, FRQINT); outside it, Overflow.
; Read as an address is (GETADR): dialect 4 floors, dialect 5 rounds.
; ----------------------------------------------------------------------------
HEX_FN:
        ldy     #4              ; bits a digit
        .byte   $2C             ; BIT abs: skip the next ldy
OCT_FN:
        ldy     #3
        phy                     ; (UNARY has checked it is a number)
        lda     LINNUM+1        ; LINNUM kept, as PEEK keeps it: POKE and
        pha                     ; WAIT hold their address there while
        lda     LINNUM          ; their next number is worked out
        pha                     ; (POKE A,LEN(HEX$(B)))
        jsr     GETADR          ; FAC_LAST-1 and FAC_LAST: the 16 bits
        pla
        sta     LINNUM
        pla
        sta     LINNUM+1
        ply
        jsr     fout_base
        jmp     LD353

; ----------------------------------------------------------------------------
; dsc_walk — every string descriptor in turn: each one whose length is
; not 0 goes to dsc_fn, which may fix it up and goes on with CHECK_BUMP:
; file.s's rb_desc (rb_walk), gc.s's sp_rebp and the test build's
; check (pgtest.s pgt_spchk). It follows the
; regions' rules (region.s): the temporaries, the FN entries on the
; stack, the simple variables to VAREND, past dialect 5's gaps; each
; array by its size; a string array's elements 4 apart. INDEX is a
; RAM pointer to the descriptors walked, gc_pg its page (0: TEMPST in
; zero page; 1: FN entries on the stack: those are read as they are,
; paging.s pg_vr); a step onto a new page looks it up.
; ----------------------------------------------------------------------------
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
        beq     L333D           ; (always: CHECK_BUMP's Z=1)
L3346:
        ldx     FNSTK           ; FN calls' string arguments and
        beq     @fndone         ; parameters, on the stack (misc2.s)
.if DIALECT = 5
@fn:    lda     $0104,x         ; the key: $C0 up, a string
        cmp     #$C0
        bcc     @next
        txa                     ; its value at $0105,X
        adc     #$04            ; (C=1 from the CMP)
.else
@fn:    lda     $0102,x         ; the name
        bmi     @next           ; an integer
        lda     $0103,x
        bpl     @next           ; a number
        txa
        clc
        adc     #$04
.endif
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
        ; The simple variables and FN entries, from VARTAB (past dialect
        ; 5's heads) to VAREND.
        lda     #VAR_H
        ldx     VARTAB+1
        jsr     gc_set
L3352:
        cmp     VAREND          ; (A, X: INDEX's place)
        bne     L335A
        cpx     VAREND+1
        beq     L335F
L335A:
.if DIALECT = 5
        ; Dialect 5: each entry's size from its key; a string variable's
        ; descriptor is at var_end; an FN entry's value is no string. A
        ; key of 0, or under 3 bytes left, is a gap to the page's end.
        cmp     #$FE
        bcs     @np
        ldy     #2
        lda     (INDEX),y       ; the key
        beq     @np
        pha
        and     #$3F            ; var_end: 3 + its length
        clc
        adc     #3
        tay
        pla
        pha
        jsr     val_size        ; (Y kept)
        sty     DSCLEN
        clc
        adc     DSCLEN
        sta     DSCLEN          ; the entry's size
        pla
        cmp     #$C0
        bcc     :+              ; not a string
        ldy     #3
        lda     (INDEX),y
        bmi     :+              ; an FN's name ($80 in its first letter)
        lda     DSCLEN          ; Y: var_end, the size less the
        sbc     #3              ; descriptor's 3 (C=1 from the CMP)
        tay
        jsr     CHECK_VARIABLE
        beq     L3352           ; (always: CHECK_BUMP's Z=1)
:       jsr     CHECK_BUMP
        beq     L3352           ; (always)
@np:    lda     #0              ; on at the next page
        inx
        jsr     gc_set
        bra     L3352
.else
.if DOUBLES
        lda     (INDEX)         ; this one's size: a double's is 16
        jsr     o3_vsize
.else
        lda     #BYTES_PER_VARIABLE
.endif
        sta     DSCLEN
        jsr     CHECK_SIMPLE_VARIABLE
        beq     L3352
.endif
L335F:
        lda     #$04            ; a string array's elements: 4 apart
        sta     DSCLEN
        lda     ARYTAB          ; HIGHDS: the next array
        sta     HIGHDS
        lda     ARYTAB+1
        sta     HIGHDS+1
L3367:
        lda     HIGHDS
        ldx     HIGHDS+1
L336B:
        cpx     STREND+1
        bne     L3376
        cmp     STREND
        bne     L3376
        rts
L3376:
        jsr     gc_set          ; INDEX at the array
.if DIALECT = 5
        ; Dialect 5's array entry (var.s, array.s): its size at var_end,
        ; from its start; a string array's key is $C0 up; its number of
        ; dimensions at var_end+2, its elements after the dimensions.
        ldy     #$02
        lda     (INDEX),y       ; the key
        pha
        and     #$3F
        clc
        adc     #$03
        tay
        lda     (INDEX),y
        clc
        adc     HIGHDS          ; HIGHDS: the next array
        sta     HIGHDS
        iny
        lda     (INDEX),y
        adc     HIGHDS+1
        sta     HIGHDS+1
        pla
        cmp     #$C0
        bcc     L3367           ; not a string array
        iny
        lda     (INDEX),y       ; the dimensions: the header's size less
        asl     a               ; 1 is Y (var_end+2) + 2n
        sty     ap_t
        adc     ap_t            ; (C=0: the header is 256 bytes at most)
.else
        ldy     #$00            ; a string array: a string variable's
        lda     (INDEX),y       ; name bits
        tax
        iny
        lda     (INDEX),y
        php
        iny
        lda     (INDEX),y       ; HIGHDS: the next array
        clc
        adc     HIGHDS
        sta     HIGHDS
        iny
        lda     (INDEX),y
        adc     HIGHDS+1
        sta     HIGHDS+1
        plp
        bpl     L3367
        txa
        bmi     L3367
        iny
        lda     (INDEX),y       ; the dimensions: the header's size less
        asl     a               ; 1 is 4 + 2n
        adc     #$04
.endif
        sec                     ; INDEX at the first element
        adc     INDEX
        sta     INDEX
        bcc     L33A7
        lda     gc_pg
        inc     a
        tax
        lda     INDEX
        jsr     gc_set
L33A7:                          ; each element, to the next array: the
        lda     INDEX           ; gap before it (region.s) is zeros,
        cmp     HIGHDS          ; read as empty strings, and the last
        lda     gc_pg           ; step may go past it
        sbc     HIGHDS+1
        bcs     L3367
        ldy     #0
        jsr     CHECK_VARIABLE
        bra     L33A7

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
; PROCESS A SIMPLE VARIABLE
; ----------------------------------------------------------------------------
.if DIALECT = 4
CHECK_SIMPLE_VARIABLE:
        lda     (INDEX),y
        bmi     CHECK_BUMP
        iny
        lda     (INDEX),y
        bpl     CHECK_BUMP
        iny
.endif

; ----------------------------------------------------------------------------
; A DESCRIPTOR AT (INDEX),Y: not empty, to dsc_fn, with A its text's
; page, X its low byte, Y at the page byte and gc_len its length.
; ----------------------------------------------------------------------------
CHECK_VARIABLE:
        lda     (INDEX),y
        beq     CHECK_BUMP
        sta     gc_len
        iny
        lda     (INDEX),y
        tax
        iny
        lda     (INDEX),y
        jmp     (dsc_fn)

; ----------------------------------------------------------------------------
; ADD (DSCLEN) TO PNTR IN INDEX, onto the next page as need be
; RETURN WITH Y=0, PNTR'S PLACE IN X (gc_pg), A (low)
; FLAG: and Z=1 (the ldy), so every "jsr CHECK_...; beq loop" in
; dsc_walk is a jump.
; ----------------------------------------------------------------------------
CHECK_BUMP:
        lda     DSCLEN
        clc
        adc     INDEX
        sta     INDEX
        bcc     L33FA
        inc     gc_pg
        lda     gc_pg
        jsr     pg_vr
        sta     INDEX+1
        lda     INDEX
L33FA:
        ldx     gc_pg
        ldy     #$00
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
        beq     cat_mismatch    ; -"Y" is a Type mismatch (owner decision)
        cmp     #TOKEN_NOT      ; NOT gives a number
        beq     cat_mismatch
        stz     VALTYP
        jsr     CHRGOT
        jsr     FRM_ELEMENT_GOT
        jsr     CHKSTR
        lda     FAC_LAST-1      ; the two lengths, from their
        ldy     FAC_LAST        ; descriptors
        jsr     dsc_get
        sta     ss_len
        pla
        sta     STRNG1
        ply
        sty     STRNG1+1
        jsr     dsc_get
        clc
        adc     ss_len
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
        jsr     dsc_get         ; free may slide its page's newer
        stx     INDEX           ; strings over it (gc.s sp_free)
        sty     INDEX+1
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

; o3_strcpy — a copy of the string whose descriptor is at FAC_LAST-1 and
; whose length is A, in new string space; its descriptor in FAC (STRINI),
; DSCPTR = STRNG1 = the old descriptor's address. MID$=, FN results and
; PUTSTR (misc1.s).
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
        MAPW                    ; is 2 at least: a header is below it)
        sta     PIN2
        sta     cp_d1+2
        sta     cp_d2+2
        ldx     FRESPC
        dex
        stx     cp_d1+1
        stx     cp_d2+1
        bit     cp_ram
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
        MAPR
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
        MAPR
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
        lda     cp_n            ; FRESPC on past the copy
        clc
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
        ldy     2,x
        lda     1,x
        pha
        lda     0,x
        plx
        rts
dg_stk: tax                     ; the stack: an FN entry
        ldy     $0102,x
        lda     $0101,x
        pha
        lda     $0100,x
        plx
        rts
dg_64k: pha                     ; a variable's or an element's
        tya
        MAPR
        sta     dg_0+2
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
        MAPR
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
        MAPW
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
        MAPR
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
        MAPR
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
        cpy     sb_n
        bcs     sb_2
sb_1:   lda     $FFFF,y         ; (patched: the first page)
        rts
sb_2:   lda     $FFFF,y         ; (patched: the second, its frame less 1)
        rts

; str_unpin — str_map's pins go. A, X and Y kept.
str_unpin:
        stz     PIN1
        stz     PIN2
        rts

; str_cmp — compare the sc_n bytes (0 to 255) at the 64 KB addresses sc_a
; and sc_b, a part at a time: each part in one page of each, both looked
; up, pinned (PIN1, PIN2) while the other is. Out: Z=1 when they are the
; same; else C=1 when sc_a's byte is the larger. sc_a, sc_b, sc_n and the
; pins changed; A, X and Y changed.
str_cmp:
@part:  lda     sc_n
        jeq     @same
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
:       lda     sc_a
        sta     @la+1
        lda     sc_a+1
        MAPR
        sta     @la+2
        sta     PIN1
        lda     sc_b
        sta     @lb+1
        lda     sc_b+1
        MAPR
        sta     @lb+2
        sta     PIN2
        ldy     #0
@la:    lda     $FFFF,y         ; (patched: sc_a's place)
@lb:    cmp     $FFFF,y         ; (patched: sc_b's place)
        bne     @diff
        cpy     sc_k
        iny
        bcc     @la
        tya                     ; on by the part (Y: its size)
        clc
        adc     sc_a
        sta     sc_a
        bcc     :+
        inc     sc_a+1
:       tya
        clc
        adc     sc_b
        sta     sc_b
        bcc     :+
        inc     sc_b+1
:       sty     sc_k
        lda     sc_n
        sec
        sbc     sc_k
        sta     sc_n
        jmp     @part
@diff:  stz     PIN1            ; (STZ keeps the flags)
        stz     PIN2
        rts
@same:  stz     PIN1
        stz     PIN2
        lda     #0              ; Z=1
        rts

; ----------------------------------------------------------------------------
; IF (FAC) IS A TEMPORARY STRING, RELEASE DESCRIPTOR
; ----------------------------------------------------------------------------
; FRMSTR — the same for a string expression evaluated first: A = its
; length, INDEX = its text (SAVE, LIST to a file, PRINT USING, the OS
; names through ria_push_string).
FRMSTR:
        jsr     FRMEVL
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
        bne     :+
        jsr     tmp_free
        bra     fr_idx
:       jsr     dsc_get         ; A: the length, Y,X: the text
fr_idx: stx     INDEX
        sty     INDEX+1
        rts

; tmp_free — the temporary FRETMS has just popped (its slot is TEMPPT's)
; dies: its string is freed (gc.s sp_free: its page's newer strings
; slide up over it). Out: A = its length, Y,X = its text, as dsc_get.
tmp_free:
        ldx     TEMPPT
        ldy     2,x
        lda     1,x
        pha
        lda     0,x
        plx
        jmp     sp_free

; FRESTK, FRMSTK, GETSTK — FRESTR, FRMSTR and GETSTR, but the temporary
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
        sty     fr_dsc+1
        jsr     dsc_get
        stx     INDEX
        sty     INDEX+1
        rts
GETSTK:
        jsr     FRESTK
        stz     VALTYP
        tay                     ; (Z: a null string)
        rts
; fr_late — FRESTK's temporary freed now, if it is the newest (FRETMS).
; A, X, Y, INDEX and the flags kept.
fr_late:
        php
        pha
        phx
        phy
        lda     fr_dsc
        ldy     fr_dsc+1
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
        cpy     LASTPT+1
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
; "CHR$" FUNCTION
; ----------------------------------------------------------------------------
CHRSTR:
        jsr     CONINT          ; X: the code
        lda     #$01            ; one of it
        jmp     str_fill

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
        pha
        jsr     STRSPA
        lda     DSCPTR
        ldy     DSCPTR+1
        jsr     dsc_get
        stx     INDEX
        sty     INDEX+1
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
        pla                     ; UNARY's return (to its rts): the
        pla                     ; function goes straight back past it
        plx
        pla
        sta     DSCPTR
        pla
        sta     DSCPTR+1
        lda     Z52
        pha
        phy
        phx
        lda     DSCPTR
        ldy     DSCPTR+1
        jsr     dsc_get
        sta     ss_len
        plx
        ldy     #$00
        txa                     ; FLAG: Z for 0 (MID$'s beq GOIQ)
        rts

; ----------------------------------------------------------------------------
; "LEN" FUNCTION
; ----------------------------------------------------------------------------
LEN:
        jsr     GETSTR
        jmp     SNGFLT

; ----------------------------------------------------------------------------
; IF LAST RESULT IS A TEMPORARY STRING, FREE IT
; MAKE VALTYP NUMERIC, RETURN LENGTH IN Y-REG
; ----------------------------------------------------------------------------
GETSTR:
        jsr     FRESTR
        stz     VALTYP
        tay                     ; (Z: a null string)
        rts

; ----------------------------------------------------------------------------
; "ASC" FUNCTION
; ----------------------------------------------------------------------------
ASC:
        jsr     GETSTK
        beq     GOIQ
        ldy     #0
        jsr     idx_rd
        jsr     fr_late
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
        ldx     TXTPTR          ; TXTPTR's 64 KB place, kept
        ldy     TXTPG
        stx     STRNG2
        sty     STRNG2+1
        clc                     ; DEST: the byte after the string (a 64
        adc     INDEX           ; KB address)
        sta     DEST
        ldx     INDEX+1
        bcc     L35C4
        inx
L35C4:
        stx     DEST+1
        ldx     #DEST           ; it is 0 while FIN reads, and kept
        ldy     #0              ; where ERROR can put it back
        jsr     rd64
        sta     val_byte
        lda     #$00
        jsr     wr64
        lda     DEST
        sta     val_end
        lda     DEST+1
        sta     val_end+1
        lda     INDEX           ; TXTPTR at the string (a 64 KB
        ldy     INDEX+1         ; address)
        jsr     txt_set
        jsr     CHRGOT
        ldx     #FM_VAL|FM_DBL  ; a double in the D builds, unless it has
        jsr     FIN             ; a "!" (GW-BASIC 3.23's VAL)
        jsr     val_back
        lda     STRNG2          ; TXTPTR back
        ldy     STRNG2+1
        jsr     txt_set
        jmp     fr_late

; val_back — the byte VAL zeroed put back, if one is (val_end, a 64 KB
; address; its high byte is 0 when none is): VAL, and ERROR when FIN
; failed. A and Y changed; X kept.
val_back:
        lda     val_end+1
        beq     @rts
        phx
        lda     val_byte
        ldx     #val_end
        ldy     #0
        jsr     wr64
        stz     val_end+1
        plx
@rts:   rts

; ----------------------------------------------------------------------------
; COPY STRNG2 INTO TXTPTR: after STRLIT or STRLT2 (STRTXT, INPUT's and
; READ's INSTART) read a string in the text from TXTPTR, STRNG2 is the
; 64 KB address of its end (text.s txt_set). X and Y kept.
; ----------------------------------------------------------------------------
POINT:
        phy
        lda     STRNG2
        ldy     STRNG2+1
        jsr     txt_set
        ply
        rts

; ----------------------------------------------------------------------------
; "SPACE$" FUNCTION: SPACE$(I), I spaces, 0 <= I <= 255 (Altair 4.0
; manual, SPACE$; GW-BASIC's SPACE$, BISTRS.ASM 683-701, CONINT).
; ----------------------------------------------------------------------------
SPACE_FN:
        jsr     CONINT
        cpx     #255            ; 254 at most (gc.s)
        beq     :+
        txa
        ldx     #' '
        bra     str_fill

; ----------------------------------------------------------------------------
; "STRING$" FUNCTION: STRING$(I,J) is I characters of code J; STRING$(I,
; X$) I of the first character of X$. I and J 0 to 255, X$ not null,
; else Illegal function call (Altair 4.0 manual, STRING$; decision "Small
; shared forms confirmed" for X$; GW-BASIC's STRNG$, BISTRS.ASM 659-681:
; I is read first, then the second argument, then its kind).
; A: the character after the name.
; ----------------------------------------------------------------------------
STRING_FN:
        jsr     CHKOPN
        jsr     GETBYT
        cpx     #255            ; 254 at most (gc.s)
        bne     :++
:
        jmp     IQERR
:
        phx
        jsr     CHKCOM
        jsr     FRMEVL
        jsr     CHKCLS
        bit     VALTYP
        bmi     @str
        jsr     CONINT
        bra     @make
@str:   jsr     GETSTK          ; as ASC
        beq     :--
        ldy     #0
        jsr     idx_rd
        jsr     fr_late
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
        MAPW
        sta     fl_st+2
        ldx     FAC+1           ; less 1 (2 at least: past its header)
        dex
        stx     fl_st+1
        pla
fl_st:  sta     $FFFF,y         ; (patched: the string, less 1)
        dey
        bne     fl_st
        jmp     PUTNEW
fl_none:
        pla
        jmp     PUTNEW

; fout_base — the 16 bits in FAC_LAST-1 (high) and FAC_LAST (low) as
; digits of Y bits each (4 hexadecimal, 3 octal), upper case, with no
; leading zeros (0 is "0"), at FOUTBUF, ending in a 0: HEX$, OCT$, and
; LIST's &H and &O constants. INDEX and DEST are changed.
fout_base:
        stz     INDEX           ; INDEX, FAC_LAST-1, FAC_LAST: the
                                ; value, shifted so its top digit's
        ldx     #8              ; bits come out first: 16 bits as 4
        cpy     #4              ; digits of 4, or as 6 digits of 3
        beq     :+
        ldx     #6
:       asl     FAC_LAST
        rol     FAC_LAST-1
        rol     INDEX
        dex
        bne     :-
        lda     #16             ; the digits: 4 or 6
        cpy     #4
        beq     :+
        lda     #18
:       sta     DEST+1          ; bits left
        sty     DEST            ; bits a digit
        ldx     #0              ; FOUTBUF index
@digit: lda     #0
        ldy     DEST
:       asl     FAC_LAST
        rol     FAC_LAST-1
        rol     INDEX
        rol     a
        dey
        bne     :-
        pha
        lda     DEST+1
        sec
        sbc     DEST
        sta     DEST+1
        pla
        bne     @put
        cpx     #0              ; no leading zeros, but 0 is "0"
        bne     @put
        ldy     DEST+1
        bne     @digit
@put:   ora     #'0'
        cmp     #'9'+1
        bcc     :+
        adc     #'A'-'9'-2      ; C=1
:       sta     FOUTBUF,x
        inx
        lda     DEST+1
        bne     @digit
        stz     FOUTBUF,x
        rts

; ----------------------------------------------------------------------------
; "INSTR" FUNCTION: INSTR([I,]X$,Y$), where Y$ is in X$ from character I
; on (1 when I is left out); 0 when I > LEN(X$), X$ is null or Y$ is not
; there; I when Y$ is null (Altair 4.0 manual, INSTR). I is 1 to 255,
; else Illegal function call, in both dialects (GW-BASIC's INSTR,
; BISTRS.ASM 855-866; for dialect 4 an owner decision: strings count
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
        sta     in_x
        sty     in_x+1
        jsr     dsc_get         ; X$; INDEX: its text
        stx     INDEX
        sty     INDEX+1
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
:       sty     in_p            ; X$ from Y, and Y$: the same? (both
        tya                     ; 64 KB addresses, str_cmp)
        clc
        adc     INDEX
        sta     sc_a
        lda     INDEX+1
        adc     #0
        sta     sc_a+1
        lda     STRNG2
        sta     sc_b
        lda     STRNG2+1
        sta     sc_b+1
        lda     DEST+1
        sta     sc_n
        jsr     str_cmp
        bne     @next
        ldx     in_p
        inx                     ; found: the position from 1
@retx:  txa
        bra     @ret
@next:  ldy     in_p
        iny
        bra     @try
@zero:  lda     #0
@ret:   pha                     ; Y$ freed, then X$
        jsr     fr_late
        lda     in_x
        ldy     in_x+1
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
        jne     TIMER_STMT      ; TIMER ON/OFF/STOP (events.s), DATE$=,
                                ; TIME$= (clock.s), else Syntax error
        jsr     CHRGET
        jsr     CHRGET
        jsr     CHKOPN
        jsr     PTRGET          ; X$'s descriptor: a 64 KB address
        sta     FAC_LAST-1
        sty     FAC_LAST
        jsr     CHKSTR          ; (A and Y kept)
        pha
        phy
        tya                     ; its text in the program?
        jsr     pg_vr
        sta     INDEX+1
        lda     FAC_LAST-1
        sta     INDEX
        ldy     #$02
        lda     (INDEX),y
        cmp     TXTEND+1
        bcc     @copy
        bne     @in
        dey
        lda     (INDEX),y
        cmp     TXTEND
        bcs     @in
@copy:  lda     (INDEX)
        beq     @in             ; a null string has no text
        jsr     o3_strcpy       ; FAC: a copy; DSCPTR: X$
        lda     DSCPTR+1        ; (written)
        jsr     pg_vw
        sta     DSCPTR+1
        ldy     #$02
:       lda     FAC,y
        sta     (DSCPTR),y
        dey
        bne     :-
        tsx                     ; the copy's header names X$ (gc.s)
        lda     $0102,x
        ldy     $0101,x
        jsr     bp_set
@in:    jsr     COMBYTE         ; I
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
:       tya                     ; STRNG2: where they go
        clc
        ldy     #$01
        adc     (STRNG1),y
        sta     STRNG2
        iny
        lda     (STRNG1),y
        adc     #0
        sta     STRNG2+1
        lda     DEST
        beq     @done
        sta     mv_cnt          ; forward from Y$'s start (INDEX), a
        stz     mv_cnt+1        ; byte at a time, as GW-BASIC (MID$(A$,2)
        lda     STRNG2          ; =A$ repeats A$'s first): text.s mv_down
        sta     DEST            ; copies a part's bytes forward, its parts
        lda     STRNG2+1        ; in order
        sta     DEST+1
        jsr     mv_down
@done:  jmp     fr_late
