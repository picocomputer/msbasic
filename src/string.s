.segment "CODE"

; ----------------------------------------------------------------------------
; "STR$" FUNCTION
; ----------------------------------------------------------------------------
; (UNARY has checked the argument is a number.)
STR:
        ldy     #$00
        jsr     FOUT1V
LD353:
        lda     #<FOUTBUF
        ldy     #>FOUTBUF
        bra     STRLIT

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
STRLT2:
        sta     STRNG1
        sty     STRNG1+1
        sta     FAC+1
        sty     FAC+2
        ldy     #$FF
L3298:
        iny
        lda     (STRNG1),y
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
        lda     (STRNG1),y
        cmp     #' '
        beq     @trim
        iny
@trimd: sty     FAC
@keep:
        ; A string in a buffer is copied to string space, as the next line
        ; read or number printed changes it: anything outside program
        ; memory (TXTTAB to MEMTOP). Below it are zero page, INBUF and
        ; KBUF (the next typed line replaces a typed line's text); above
        ; it, in the image, FOUTBUF (STR$ builds its text there). In
        ; program memory the string is in the program's text: kept there.
        ldx     STRNG1
        lda     STRNG1+1
        cmp     #>TXTTAB                ; TXTTAB is on a page boundary
        bcc     LD399
        cpx     #<(MEMTOP+1)
        sbc     #>(MEMTOP+1)
        bcc     PUTNEW                  ; in program memory
LD399:
        tya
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
        rts

; ----------------------------------------------------------------------------
; MAKE SPACE FOR STRING AT BOTTOM OF STRING SPACE
; (A)=# BYTES SPACE TO MAKE
;
; RETURN WITH (A) SAME,
;    AND Y,X = ADDRESS OF SPACE ALLOCATED
; ----------------------------------------------------------------------------
GETSPA:
        lsr     DATAFLG
L32F1:
        pha
        eor     #$FF
        sec
        adc     FRETOP
        ldy     FRETOP+1
        bcs     L32FC
        dey
L32FC:
        cpy     ARYEND          ; strings go no lower than the arrays'
        bcc     L3311           ; last page's end (region.s)
L3306:
        sta     FRETOP
        sty     FRETOP+1
        sta     FRESPC
        sty     FRESPC+1
        tax
        pla
        rts
L3311:
        ldx     #ERR_STRSPACE
        lda     DATAFLG
        bmi     JERR
        jsr     GARBAG
        lda     #$80
        sta     DATAFLG
        pla
        bne     L32F1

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
; SHOVE ALL REFERENCED STRINGS AS HIGH AS POSSIBLE
; IN MEMORY (AGAINST HIMEM), FREEING UP SPACE
; BELOW STRING AREA DOWN TO ARYEND (the arrays' last page's end).
; ----------------------------------------------------------------------------
; String space is from FRETOP up to MEMSIZ; the record buffers lie below
; the variables (region.s), so the collector never moves or frees a
; FIELD string. The walk over the descriptors (FINDHIGHESTSTRING to
; CHECK_BUMP) is file.s's rb_walk too, with gc_reloc set. It follows
; the regions' rules (region.s): the simple variables to VAREND, past
; dialect 5's gaps; each array by its size; a string array's elements
; 4 apart. INDEX is a RAM pointer to the descriptors walked, gc_pg its
; page (0: TEMPST in zero page; 1: FN entries on the stack: those are
; read as they are, paging.s pg_vr); a step onto a new page looks it
; up. FNCNAM: the highest string's descriptor so far, a 64 KB address,
; Z52 its offset there.
; ----------------------------------------------------------------------------
GARBAG:
        ldx     #<MEMSIZ
        lda     #>MEMSIZ
FINDHIGHESTSTRING:
        stx     FRETOP
        sta     FRETOP+1
        ldy     #$03            ; descriptors 3 apart: the temporaries
        sty     DSCLEN          ; and FN entries come first
        ldy     #$00
        sty     FNCNAM+1
        sty     FNCNAM    ; GC bugfix!
        sty     LOWTR           ; LOWTR: the highest string's text so
        lda     ARYEND          ; far; none is below ARYEND's start
        sta     LOWTR+1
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
        jmp     MOVE_HIGHEST_STRING_TO_TOP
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
; IF STRING IS NOT EMPTY, CHECK IF IT IS HIGHEST
; ----------------------------------------------------------------------------
CHECK_VARIABLE:
        lda     (INDEX),y
        beq     CHECK_BUMP
        iny
        lda     (INDEX),y
        tax
        iny
        lda     (INDEX),y
        bit     gc_reloc                ; file.s: record buffers moved or
        jmi     rb_desc                 ; closed: this one fixed up
        cmp     FRETOP+1
        bcc     L33D5
        bne     CHECK_BUMP
        cpx     FRETOP
        bcs     CHECK_BUMP
L33D5:
        cmp     LOWTR+1
        bcc     CHECK_BUMP
        bne     L33DF
        cpx     LOWTR
        bcc     CHECK_BUMP
L33DF:
        stx     LOWTR
        sta     LOWTR+1
        lda     INDEX           ; FNCNAM: the descriptor's place, 64 KB
        sta     FNCNAM
        lda     gc_pg
        sta     FNCNAM+1
        dey                     ; Z52: the descriptor's offset at INDEX
        dey                     ; (Y is 2 past it)
        sty     Z52

; ----------------------------------------------------------------------------
; ADD (DSCLEN) TO PNTR IN INDEX, onto the next page as need be
; RETURN WITH Y=0, PNTR'S PLACE IN X (gc_pg), A (low)
; FLAG: and Z=1 (the ldy), so every "jsr CHECK_...; beq loop" in GARBAG
; is a jump.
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
; FOUND HIGHEST NON-EMPTY STRING, SO MOVE IT
; TO TOP AND GO BACK FOR ANOTHER
; ----------------------------------------------------------------------------
MOVE_HIGHEST_STRING_TO_TOP:
        lda     FNCNAM+1    ; GC bugfix
        ora     FNCNAM
        beq     L33FA
        lda     FNCNAM+1        ; its descriptor, looked up (written)
        jsr     pg_vw
        sta     FNCNAM+1
        ldy     Z52
        clc
        lda     (FNCNAM),y
        adc     LOWTR
        sta     HIGHTR
        lda     LOWTR+1
        adc     #$00
        sta     HIGHTR+1
        lda     FRETOP
        ldx     FRETOP+1
        sta     HIGHDS
        stx     HIGHDS+1
        jsr     BLTU2
        ldy     Z52
        iny
        lda     HIGHDS
        sta     (FNCNAM),y
        tax
        inc     HIGHDS+1
        lda     HIGHDS+1
        iny
        sta     (FNCNAM),y
        jmp     FINDHIGHESTSTRING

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
        pla
        sta     STRNG1
        pla
        sta     STRNG1+1
        lda     (STRNG1)
        clc
        adc     (FAC_LAST-1)
        ldx     #ERR_STRLONG
        bcs     o3_caterr
L3454:
        jsr     STRINI
        jsr     MOVINS
        lda     DSCPTR
        ldy     DSCPTR+1
        jsr     FRETMP
        jsr     MOVSTR1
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
        lda     (STRNG1)
        pha
        ldy     #$01
        lda     (STRNG1),y
        tax
        iny
        lda     (STRNG1),y
        tay
        pla

; ----------------------------------------------------------------------------
; MOVE STRING AT (Y,X) WITH LENGTH (A)
; TO DESTINATION WHOSE ADDRESS IS IN FRESPC,FRESPC+1
; ----------------------------------------------------------------------------
MOVSTR:
        stx     INDEX
        sty     INDEX+1
MOVSTR1:
        tay
        beq     L3490
        pha
L3487:
        dey
        lda     (INDEX),y
        sta     (FRESPC),y
        tya
        bne     L3487
        pla
L3490:
        clc
        adc     FRESPC
        sta     FRESPC
        bcc     L3499
        inc     FRESPC+1
L3499:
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
        sta     INDEX
        sty     INDEX+1
        jsr     FRETMS          ; FLAG: Z=1 when it freed the descriptor
        php
        lda     (INDEX)
        pha
        ldy     #$01
        lda     (INDEX),y
        tax
        iny
        lda     (INDEX),y
        tay
        pla
        plp
        bne     L34CD
        cpy     FRETOP+1
        bne     L34CD
        cpx     FRETOP
        bne     L34CD
        pha
        clc
        adc     FRETOP
        sta     FRETOP
        bcc     L34CC
        inc     FRETOP+1
L34CC:
        pla
L34CD:
        stx     INDEX
        sty     INDEX+1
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
        cmp     (DSCPTR),y
        tya
SUBSTRING1:                     ; FLAG: C=0 when the count is less than
        bcc     L3503           ; the length (LEFTSTR's cmp, RIGHTSTR's sbc)
        lda     (DSCPTR),y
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
        jsr     FRETMP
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
        jmp     PUTNEW

; ----------------------------------------------------------------------------
; "RIGHT$" FUNCTION
; ----------------------------------------------------------------------------
RIGHTSTR:
        jsr     SUBSTRING_SETUP
        clc
        sbc     (DSCPTR),y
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
        sbc     (DSCPTR),y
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
        jsr     GETSTR
        beq     GOIQ
        lda     (INDEX)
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
        jsr     GETSTR
        bne     L35AC
        jmp     ZERO_FAC
L35AC:
        ldx     TXTPTR          ; TXTPTR's 64 KB place, kept
        ldy     TXTPG
        stx     STRNG2
        sty     STRNG2+1
        clc                     ; DEST: the byte after the string
        adc     INDEX
        sta     DEST
        ldx     INDEX+1
        bcc     L35C4
        inx
L35C4:
        stx     DEST+1
        lda     INDEX           ; TXTPTR at the string (a 64 KB
        ldy     INDEX+1         ; address)
        jsr     txt_set
        lda     (DEST)
        sta     val_byte        ; kept where ERROR can put it back
        lda     #$00
        sta     (DEST)
        lda     DEST
        sta     val_end
        lda     DEST+1
        sta     val_end+1
        jsr     CHRGOT
        ldx     #FM_VAL|FM_DBL  ; a double in the D builds, unless it has
        jsr     FIN             ; a "!" (GW-BASIC 3.23's VAL)
        lda     val_byte
        sta     (val_end)
        stz     val_end+1
        lda     STRNG2          ; TXTPTR back
        ldy     STRNG2+1
        jmp     txt_set

; ----------------------------------------------------------------------------
; COPY STRNG2 INTO TXTPTR: after STRLIT or STRLT2 (STRTXT, INPUT's and
; READ's INSTART) read a string in the text from TXTPTR, STRNG2 is the
; RAM address of its end; on TXTPTR's page, or, past its end, on the
; next one (chr_page). X and Y kept.
; ----------------------------------------------------------------------------
POINT:
        lda     STRNG2
        sta     TXTPTR
        lda     STRNG2+1
        cmp     TXTPTR+1
        beq     :+
        jmp     chr_page
:       rts

; ----------------------------------------------------------------------------
; "SPACE$" FUNCTION: SPACE$(I), I spaces, 0 <= I <= 255 (Altair 4.0
; manual, SPACE$; GW-BASIC's SPACE$, BISTRS.ASM 683-701, CONINT).
; ----------------------------------------------------------------------------
SPACE_FN:
        jsr     CONINT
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
        phx
        jsr     CHKCOM
        jsr     FRMEVL
        jsr     CHKCLS
        bit     VALTYP
        bmi     @str
        jsr     CONINT
        bra     @make
@str:   jsr     GETSTR          ; as ASC
        jeq     IQERR
        lda     (INDEX)
        tax
@make:  pla

; str_fill — a new string of A copies of X, made a temporary (PUTNEW):
; CHR$, SPACE$ and STRING$ end here.
str_fill:
        phx
        jsr     STRSPA
        pla
        ldy     FAC
        beq     @done
:       dey
        sta     (FAC+1),y
        bne     :-
@done:  jmp     PUTNEW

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
        jsr     FRESTR          ; Y$ (a temporary is freed; its text
        sta     DEST+1          ; stays until something new is made)
        lda     INDEX
        sta     STRNG2
        lda     INDEX+1
        sta     STRNG2+1
        pla
        ply
        jsr     FRETMP          ; X$; INDEX: its text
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
:       tya
        tax
        clc
        adc     INDEX
        sta     STRNG1
        lda     INDEX+1
        adc     #0
        sta     STRNG1+1
        ldy     #0
:       lda     (STRNG1),y
        cmp     (STRNG2),y
        bne     @next
        iny
        cpy     DEST+1
        bne     :-
        inx                     ; found: the position from 1
@retx:  txa
        bra     @ret
@next:  txa
        tay
        iny
        bra     @try
@zero:  lda     #0
@ret:   tay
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
        jsr     FRMSTR          ; Y$: A its length, INDEX its text
        sta     DEST+1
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
        ldy     #0
        ldx     DEST
        beq     @done
:       lda     (INDEX),y       ; forward, a byte at a time, as GW-BASIC
        sta     (STRNG2),y      ; (MID$(A$,2)=A$ repeats A$'s first)
        iny
        dex
        bne     :-
@done:  rts
