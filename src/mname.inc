; mname.inc — a name in a macro string (mread.inc, which it reads with):
; DRAW's (gset.s) and PLAY's, SFX's and INSTRUMENT's (snd.s). The
; includer gives, in dialect 5, two bytes: mr_ng and mr_nb (with MR_ZP,
; mread.inc, they are in zero page's scratch run: ram.s). It ends
; with mr_om (Out of memory) and mr_nfc (Illegal function call), which
; the includer's code near it may branch to.

; mr_name — name; in the string: a letter, then anything to the ";",
; put in INBUF (idle while a statement runs) and read there as an
; expression (FRMEVL): its value in FAC, TXTPTR as it was. Dialect 5
; puts each name in as its cruncher does (program.s: NAMPFX, its
; bucket, its letters), so an array's subscripts may be names too.
; Untokenized, the text can only be a name, with subscripts (names,
; numbers, parentheses), as GW-BASIC's SCNVAR (MACLNG.ASM) reads one: a
; byte of 128 up, which FRMEVL would take for a word (an operator, a
; function: a string built), is Illegal function call. An array it makes
; (auto-DIM: array.s, region.s rg_room) may merge the string pages,
; which moves the texts being read (mr_ptr, those X commands came from,
; and PLAY's other parts': snd.s SV_PTRL, pt_xpl): then it is Out of
; memory (a merge that gives pages up raises sp_lo; one that gives none
; is Out of memory already). Nothing else it reads makes a string.
mr_name:
        scr_mrin
.ifdef MR_ZP
.if ::DIALECT = 5
        scr_take SC_MRN, mr_ng, 2
.endif
.endif
        jsr     mr_fetchz
        jsr     ISLETC          ; (var.s)
        bcc     mr_nfc
        ldx     #0
.if ::DIALECT = 5
        stz     mr_ng           ; bit 7: in a name
.endif
@cp:    tay                     ; a word's byte: none
        bmi     mr_nfc
        cmp     #';'
        beq     @end
.if ::DIALECT = 5
        jsr     is_namech       ; (var.s)
        bcs     :+
        stz     mr_ng
        bra     @put
:       bit     mr_ng
        bmi     @in
        jsr     ISLETC
        bcc     @put            ; a digit outside a name
        dec     mr_ng
        pha
        lda     #NAMPFX
        sta     INBUF,x
        inx
        stx     mr_nb           ; (its bucket's place)
        stz     INBUF,x
        inx
        pla
@in:    sta     INBUF,x
        inx
        ldy     mr_nb           ; the bucket: the letters' sum's low 5
        clc                     ; bits
        adc     INBUF,y
        and     #$1F
        sta     INBUF,y
        bra     @nx
.endif
@put:   sta     INBUF,x
        inx
@nx:    cpx     #80
        bcs     mr_nfc
        jsr     mr_fetchz       ; (X kept)
        bra     @cp
@end:
.ifdef MR_ZP
.if ::DIALECT = 5
        scr_drop SC_MRN, mr_ng, 2
.endif
.endif
        stz     INBUF,x
        lda     TXTPTR
        pha
        lda     TXTPG
        pha
        ldx     #0
        jsr     inbuf_set       ; (program.s)
        lda     sp_lo           ; (gc.s)
        pha
        jsr     FRMEVL
        scr_mrout
        pla
        cmp     sp_lo
        bne     mr_om
        jsr     CHRGOT
        jne     SYNERR
        ply
        pla
        jmp     txt_set         ; (text.s)
mr_om:  jmp     MEMERR
mr_nfc: jmp     IQERR
