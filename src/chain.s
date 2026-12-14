; CHAIN and COMMON (batch M), both dialects, as GW-BASIC 3.23's (FIVEO.ASM
; 163-712: CHAIN, COMMON; DSKCOM.ASM CHNENT; checked against the real
; GW-BASIC 3.23):
;
;   CHAIN [MERGE] file$ [,[line] [,ALL] [,DELETE range]]
;   COMMON name [, name ...]     a name, or an array's name and ( [n] )
;
; CHAIN reads file$ as LOAD does (MERGE: as MERGE does, into the program
; there) and runs it from line (an expression, read as an address is;
; none or 0: from the start), the files left open. The variables kept
; are those every COMMON statement in the program names (CHAIN looks for
; them before anything changes), or with ALL every one. The rest go, as
; do the DEF FN definitions whose text the new program does not keep
; (all of them without MERGE; with MERGE those at or past the first line
; the merge or DELETE changes): such a function is "Undefined user
; function" until its DEF runs again. Without MERGE the DEF table goes
; back to single precision, as NEW sets it; with MERGE it is kept.
; OPTION BASE is kept in both, as GW-BASIC 3.23's CHAIN keeps it. ON
; ERROR is off, CONT can't continue, READ starts again, and FOR and
; GOSUB are gone. DELETE removes the range from the program before the
; file is read, as the DELETE statement does (its range is checked
; first). A line that is not in the new program is Illegal function call,
; as in GW-BASIC 3.23, once the file is read. The file's dialect line
; must name this dialect (Bad file mode otherwise, decision "Dialect
; line in saved files"); after it, as after any error while the file is
; read, the kept variables are gone (without MERGE, the program too).
; COMMON is passed over when it runs; CHAIN reads it, and reports its
; errors in its line, as GW-BASIC does: a name that is no variable yet
; is made (it passes 0 or "", as none would); an array that is not
; there is passed over; ( n ) is read and must be a number.
;
; How: first everything that can fail: each kept variable is made, and
; every string the kept ones hold that still lies in the program's text
; is copied into string space. Then each kept one is marked (chn_mark),
; the kept ones are packed down in their regions and the rest dropped
; (region.s var_pack, ary_pack), and dialect 5 links its 32 chains
; again. The variables, the strings and the DEF table stay where they
; are while the file is read (lsav_chain: CLEARC and prog_empty keep
; them, program.s): the program's text grows past the record buffers'
; page by moving them, the variables and the arrays up (region.s
; rg_to). At the file's end (lsav_load_chrin, loadsave.s) chn_ret moves
; them down to just after the new program.
; ============================================================

.segment "CODE"

; Kept from CHAIN to the file's end (in the image: 0 at a start).
; lsav_chain is read by close_all_files (file.s: the files stay open),
; CLEARC and prog_empty (program.s: the variables stay),
; dialect_load_line (dialect.s: another dialect is Bad file mode),
; lsav_load_chrin at the file's end (loadsave.s: on to chn_ret) and
; lsav_panic (loadsave.s: an error drops the kept variables and
; strings); each load of the dialect clears it.
lsav_chain:     .byte   0       ; not 0 while a CHAIN reads its file;
                                ; bit 7: CHAIN MERGE
chn_line:       .word   0       ; the line to start at; 0: the first
chn_low:        .word   0       ; DEF FN text from here on is gone
chn_drp:        .byte   0       ; bit 7: chn_lift1 frees (chn_dropent)

; ------------------------------------------------------------
; CHAIN
; ------------------------------------------------------------
CHAIN:
        ldx     #$01            ; 1: CHAIN; $81: CHAIN MERGE
        cmp     #TOKEN_MERGE
        bne     :+
        ldx     #$81
        jsr     CHRGET
:       stx     chn_mode
        stz     chn_all
        stz     chn_del
        jsr     lsav_ropen      ; the file, open (loadsave.s): from here
        sta     lsav_fd         ; an error closes it (lsav_panic)
        stz     chn_line
        stz     chn_line+1
        jsr     CHRGOT
        beq     @parsed
        jsr     CHKCOM
        cmp     #','
        beq     @opt            ; no line
        jsr     FRMADR          ; the line: LINNUM (as an address)
        lda     LINNUM
        sta     chn_line
        lda     LINNUM+1
        sta     chn_line+1
        jsr     CHRGOT
        beq     @parsed
@opt:   jsr     CHKCOM
        cmp     #TOKEN_DELETE
        beq     @del
        ldx     #mw_all-mw_words ; ALL (file.s), a word, not a keyword
        jsr     match_word
        bcs     @to_SYNERR
        dec     chn_all
        jsr     CHRGOT
        beq     @parsed
        jsr     CHKCOM
        cmp     #TOKEN_DELETE
        beq     @past_SYNERR
@to_SYNERR:
        jmp     SYNERR
@past_SYNERR:
@del:   jsr     CHRGET
        jsr     dl_range        ; typed.s: LOWTR, HIGHTR; the end
        dec     chn_del
        ldx     #1
:       lda     LOWTR,x
        sta     chn_dl,x
        lda     HIGHTR,x
        sta     chn_dh,x
        dex
        bpl     :-
@parsed:
        ; Everything that can fail comes first: the COMMON statements
        ; read, each kept variable made and its program-text strings
        ; copied (chn_one).
        stz     chn_ph
        bit     chn_all
        bpl     @scan
        jsr     ent_first       ; ALL: every variable (region.s)
@all:   bcs     @kept
        lda     DEST            ; (chn_liftent moves DEST through an
        pha                     ; array's elements)
        lda     ds_pg
        pha
        jsr     chn_liftent
        pla
        sta     ds_pg
        pla
        sta     DEST
        jsr     ent_next
        bra     @all
@scan:  jsr     chn_scan
        ; Nothing fails from here on: the COMMON variables marked, the
        ; rest dropped.
        dec     chn_ph
        jsr     chn_scan
        jsr     chn_drop        ; the strings of the rest die (gc.s)
        jsr     var_pack        ; region.s
        lda     #$80
        sta     pk_mode
        jsr     ary_pack
.if DIALECT = 5
        jsr     var_relink
.endif
        jsr     sp_rebp         ; the kept strings' headers (gc.s: the
                                ; descriptors moved)
@kept:  jsr     sp_merge        ; (gc.s; the COMMON marks are off)
        bit     chn_mode        ; the DEF table's letters single
        bmi     :+              ; precision again, but with MERGE
        ldx     #25             ; (OPTION BASE stays: it follows them)
@dt:    stz     DEFTBL,x
        dex
        bpl     @dt
:
        lda     chn_mode
        sta     lsav_chain      ; CLEARC keeps the variables and files
        ldx     #$FF            ; DEF FN text from chn_low on goes: with
        bit     chn_mode        ; MERGE, the first place changed (DELETE
        bmi     :+              ; here, a line entered: program.s), else
        inx                     ; all of it
:       stx     chn_low
        stx     chn_low+1
        jsr     CLEARC          ; (keeps them: lsav_chain)
        bit     chn_del
        bpl     @load
        ldx     #1
:       lda     chn_dl,x
        sta     LOWTR,x
        lda     chn_dh,x
        sta     HIGHTR,x
        dex
        bpl     :-
        jsr     chn_lowtr
        jsr     dl_do           ; typed.s (its CLEARC keeps the files)
@load:  stz     lsav_merge      ; MERGE: lsav_merge 1; else the
        bit     chn_mode        ; program goes, as for LOAD (SCRTCH)
        bpl     @new
        inc     lsav_merge
        bra     @go
@new:   jsr     SCRTCH
@go:    stz     auto_run
        stz     auto_on
        stz     lsav_keep
        jmp     lsav_go         ; loadsave.s: the lines, as LOAD's

; chn_lowtr — chn_low = LOWTR, if that is lower (DELETE's first line;
; a line entered, program.s NUMBERED_LINE). A lost.
chn_lowtr:
        lda     LOWTR
        cmp     chn_low
        lda     LOWTR+1
        sbc     chn_low+1
        bcs     :+
        lda     LOWTR
        sta     chn_low
        lda     LOWTR+1
        sta     chn_low+1
:       rts

; ------------------------------------------------------------
; chn_ret — lsav_load_chrin (loadsave.s) at the end of a CHAIN's file,
; the file closed: the record buffers, the variables and the arrays
; down to just after the new program (region.s rg_fit), and the DEF FN
; definitions whose text has gone dropped; then the program runs, from
; chn_line.
; ------------------------------------------------------------
chn_ret:
        ldx     #STACK_TOP
        txs
        stx     SAVSTK
        jsr     o5_getln_tty    ; loadsave.s
        jsr     rg_fit
        jsr     ent_first       ; DEF FN text no longer there: 0, so a
@fn:    bcs     @fndone         ; call is Undefined user function
        bit     ent_ary         ; (the simple entries only)
        bmi     @fndone
.if DIALECT = 5
        ldy     #3              ; an FN entry: $80 in its first letter
        lda     (DEST),y
        bpl     @fnext
        dey
        lda     (DEST),y        ; its value at var_end, 3 + its length
        and     #$3F
        clc
        adc     #3
        tay
.else
        lda     (DEST)          ; an FN name: bit 7 in the first byte,
        bpl     @fnext          ; and not an integer's (bit 7 in both;
        ldy     #1              ; an integer or string FN has bit 5 in
        lda     (DEST),y        ; the first, a double FN bit 6 clear
        bpl     :+              ; there: var.s)
        lda     (DEST)
        and     #$60
        cmp     #$40            ; bit 6 alone: an integer variable
        beq     @fnext
:       ldy     #2
.endif
        lda     (DEST),y        ; its text, at or past chn_low: gone
        cmp     chn_low
        iny
        lda     (DEST),y
        sbc     chn_low+1
        bcc     @fnext
        lda     #0
        sta     (DEST),y
        dey
        sta     (DEST),y
@fnext: jsr     ent_next
        bra     @fn
@fndone:
        stz     lsav_chain
        jsr     RESTORE_ALL
        jsr     stk_clean       ; program.s
        stz     OLDTEXT+1       ; no CONT
        jsr     STXTPT          ; from the start (the 0 before it)
        lda     chn_line
        ldy     chn_line+1
        sta     LINNUM
        sty     LINNUM+1
        ora     chn_line+1
        beq     :+
        jsr     FNDLIN          ; the line: Illegal function call if
        jcc     IQERR           ; it is not there (GW-BASIC 3.23)
        jsr     o6_lowm1        ; flow1.s: C=1 from FNDLIN
        jsr     txt_set
:       jmp     NEWSTT

; ------------------------------------------------------------
; chn_scan — every COMMON statement in the program, CURLIN its line (for
; errors, as GW-BASIC's scan), each name given to chn_name. Other
; statements are passed over as DATA passes over them; REM and ' end
; the line.
; ------------------------------------------------------------
chn_scan:
        lda     CURLIN
        pha
        lda     CURLIN+1
        pha
        jsr     STXTPT          ; the 0 before the first line
@line:  ldy     #2              ; (bytes that may be on the next page:
        jsr     txt_pk          ; text.s)
        beq     @done           ; the link's high byte: 0 at the end
        iny
        jsr     txt_pk
        sta     CURLIN
        iny
        jsr     txt_pk
        sta     CURLIN+1
        jsr     ADDON           ; flow2.s: at the number's last byte
@stmt:  jsr     CHRGET
        beq     @term
        cmp     #TOKEN_COMMON
        beq     @common
        cmp     #TOKEN_REM
        beq     @rem
        cmp     #TOKEN_SQUOTE
        beq     @rem
        jsr     DATA            ; to the ":" or the line's end
        bra     @term
@rem:   jsr     REM             ; to the line's end
@term:  lda     (TXTPTR)        ; a ":", or the line's end
        bne     @stmt
        bra     @line
@common:
        jsr     CHRGET
        beq     @term
@name:  jsr     chn_name
        beq     @term
        jsr     CHKCOM          ; else Syntax error
        bra     @name
@done:  pla
        sta     CURLIN+1
        pla
        sta     CURLIN
        rts

; chn_name — a COMMON's name at TXTPTR, given to chn_one: a simple
; variable (made if it is not there), or an array, if it is there,
; with its ( [n] ) after it (read only once: chn_paren passes over it
; the second time). Dialect 5's second pass marks a simple variable
; itself: it takes it out of its chain (region.s var_unlink), so a name
; given twice is found once. Returns A and Z as CHRGOT after it all.
chn_name:
        lda     #$01            ; PTRGET: the name only (var.s)
        sta     SUBFLG
        jsr     PTRGET          ; A: the byte after it
        stz     SUBFLG
        cmp     #'('
        beq     @arr
        stz     ent_ary
.if DIALECT = 5
        bit     chn_ph
        bpl     :+
        stz     var_kind        ; found (made in the first pass), unless
        jsr     var_find        ; marked already
        bcc     @done
        jsr     var_unlink
        bra     @done
:
.endif
        jsr     L2F05           ; var.s: found or made, LOWTR at it
        jsr     chn_one
@done:  jmp     CHRGOT
@arr:   jsr     find_array      ; array.s: C=1, LOWTR at it
        bcc     :+
        dec     ent_ary
        jsr     chn_one
:       bit     chn_ph
        bmi     chn_paren
        jsr     CHRGET          ; ( n ): a number, or nothing
        cmp     #')'
        beq     :+
        jsr     FRMEVL
        bit     VALTYP
        jmi     IQERR           ; a string: Illegal function call
:       jmp     CHKCLS

; chn_paren — TXTPTR at a "(" read once already: past its ")". A and Z
; as CHRGOT.
; A scan (text.s), from TXTPTR.
chn_paren:
        ldx     #0              ; the depth
        jsr     scn_txt
@n:     lda     (SCN),y
        beq     @done           ; (never: the line was read)
        SCN_INY
        cmp     #'"'
        bne     @np
@q:     lda     (SCN),y
        beq     @done
        SCN_INY
        cmp     #'"'
        bne     @q
        bra     @n
@np:    cmp     #'('
        bne     :+
        inx
:       cmp     #')'
        bne     :+
        dex
        beq     @done
:       jsr     cn_skip         ; over a number's bytes
        bcc     @n
        jsr     scn_next        ; (C: they ran onto the next page)
        bra     @n
@done:  jsr     scn_go
        jmp     CHRGOT

; chn_one — a kept variable's entry at LOWTR (lowtr_pg; bit 7 of ent_ary
; for an array). The first pass (chn_ph 0) copies its strings out of
; the program's text (chn_liftent); the second marks it kept: dialect
; 4's simple variable by its last byte, $FF (a spare byte, 0 till then:
; var.s), an array by bit 7 of its number of dimensions (never 128 or
; more: array.s). var_pack and ary_pack (region.s) keep the marked.
chn_one:
        lda     LOWTR
        sta     DEST
        lda     lowtr_pg
        sta     ds_pg
        bit     chn_ph
        bpl     chn_liftent
        jsr     ent_map         ; (region.s: written)
        bit     ent_ary
        bmi     @ary
        jsr     ent_size
        tay
        dey
        lda     #$FF
        sta     (DEST),y
        rts
@ary:
.if DIALECT = 5
        ldy     #2              ; its dimensions at var_end + 2
        lda     (DEST),y
        and     #$3F
        clc
        adc     #5
        tay
.else
        ldy     #4
.endif
        lda     (DEST),y
        ora     #$80
        sta     (DEST),y
        rts

; chn_liftent — each string of the entry at DEST (ds_pg; bit 7 of
; ent_ary for an array) that is still in the program's text (below
; TXTEND: a constant, or READ's DATA) gets its own copy in string space
; (GW-BASIC's step 4): the program goes. DEST is lost (past an array's
; last element).
chn_liftent:
        jsr     ent_map
        bit     ent_ary
        bmi     @arr
.if DIALECT = 5
        ldy     #2              ; a string variable: key $C0 up, and
        lda     (DEST),y        ; no FN ($80 in the first letter)
        cmp     #$C0
        bcc     @rts
        iny
        lda     (DEST),y
        bmi     @rts
        dey
        lda     (DEST),y
        and     #$3F            ; its descriptor at var_end
        adc     #2              ; (C=1 from the CMP: 3 + its length)
        tay
.else
        lda     (DEST)          ; a string variable: no bit 7 in the
        bmi     @rts            ; first byte, bit 7 in the second
        ldy     #1
        lda     (DEST),y
        bpl     @rts
        iny
.endif
        bra     chn_lift1
@arr:   jsr     ent_size        ; chn_ae: the array's end
        clc
        adc     DEST
        sta     chn_ae
        txa
        adc     ds_pg
        sta     chn_ae+1
.if DIALECT = 5
        ldy     #2              ; a string array: key $C0 up
        lda     (DEST),y
        cmp     #$C0
        bcc     @rts
        and     #$3F            ; its dimensions at var_end+2, the
        adc     #4              ; elements after them (C=1: + 5)
        tay
        lda     (DEST),y        ; the header's size less 1: Y + 2n
        asl     a
        sty     chn_t
        adc     chn_t
.else
        lda     (DEST)          ; a string array: as a string variable
        bmi     @rts
        ldy     #1
        lda     (DEST),y
        bpl     @rts
        ldy     #4
        lda     (DEST),y        ; the header's size less 1: 4 + 2n
        asl     a
        adc     #4
.endif
        sec                     ; DEST at the first element
        adc     DEST
        sta     DEST
        bcc     @el
        inc     ds_pg
@el:    lda     DEST
        cmp     chn_ae
        lda     ds_pg
        sbc     chn_ae+1
        bcs     @rts
        jsr     ent_map
        ldy     #0
        jsr     chn_lift1
        lda     DEST            ; on 4 (the elements never cross a page)
        clc
        adc     #4
        sta     DEST
        bcc     @el
        inc     ds_pg
        bra     @el
@rts:   rts

; chn_lift1 — the string whose descriptor is at (DEST),Y (page ds_pg):
; a copy in string space if it lies in the program's text, below TXTEND
; (o3_strcpy, string.s, which looks pages up and keeps DEST's value:
; DEST must be looked up again after). A FIELD string's text is in a
; record buffer, past TXTEND: it stays. With bit 7 of chn_drp
; (chn_dropent) the string dies instead (chn_kill).
chn_lift1:
        bit     chn_drp
        bmi     chn_kill
        lda     (DEST),y        ; its length: 0, nothing to copy
        beq     @rts
        iny
        iny
        lda     (DEST),y
        cmp     TXTEND+1
        bcc     @copy
        bne     @rts
        dey
        lda     (DEST),y
        cmp     TXTEND
        bcs     @rts
        iny
@copy:  dey
        dey
        lda     (DEST),y        ; its length
        pha
        tya                     ; FAC_LAST-1: the descriptor's 64 KB
        clc                     ; address (it never crosses a page)
        adc     DEST
        sta     FAC_LAST-1
        lda     ds_pg
        sta     FAC_LAST
        pla
        jsr     o3_strcpy       ; FAC: the copy; DSCPTR: the variable's
        lda     DSCPTR          ; (kept for the header)
        pha
        lda     DSCPTR+1
        pha
        jsr     pg_vw           ; (written)
        sta     DSCPTR+1
        ldy     #1
        lda     FAC+1
        sta     (DSCPTR),y
        iny
        lda     FAC+2
        sta     (DSCPTR),y
        ply                     ; the copy's header names the variable
        pla                     ; (gc.s)
        jmp     bp_set
@rts:   rts

; chn_kill — chn_lift1's other work: the string whose descriptor is at
; (DEST),Y dies (gc.s sp_free), its length made 0 first. DEST is looked
; up again after (ent_map). A, X and Y changed.
chn_kill:
        lda     (DEST),y
        beq     @rts
        pha
        lda     #0
        sta     (DEST),y
        iny
        lda     (DEST),y
        tax
        iny
        lda     (DEST),y
        tay
        pla
        jsr     sp_free
        jmp     ent_map
@rts:   rts

; chn_drop — CHAIN's COMMON: every entry not marked kept (chn_one), a
; simple variable or an array, has its strings die (chn_dropent), before
; var_pack and ary_pack drop it. A, X, Y, DEST and ds_pg changed.
chn_drop:
        jsr     ent_first
@e:     bcs     @rts
        bit     ent_ary
        bmi     @arr
.if DIALECT = 5
        ldy     #1              ; marked: its link $FFxx (var_unlink)
        lda     (DEST),y
.else
        jsr     ent_size        ; marked: its last byte $FF
        tay
        dey
        lda     (DEST),y
.endif
        cmp     #$FF
        beq     @next
        bra     @drop
@arr:
.if DIALECT = 5
        ldy     #2              ; marked: bit 7 of its dimensions
        lda     (DEST),y
        and     #$3F
        clc
        adc     #5
        tay
.else
        ldy     #4
.endif
        lda     (DEST),y
        bmi     @next
@drop:  lda     DEST
        pha
        lda     ds_pg
        pha
        jsr     chn_dropent
        pla
        sta     ds_pg
        pla
        sta     DEST
@next:  jsr     ent_next
        bra     @e
@rts:   rts

; chn_drop1 — ERASE (var.s): the array at LOWTR (lowtr_pg) has its
; strings die. chn_dropent — the entry at DEST (ds_pg; bit 7 of ent_ary
; for an array) has its strings die (chn_liftent with chn_drp). A, X, Y
; and DEST changed.
chn_drop1:
        lda     LOWTR
        sta     DEST
        lda     lowtr_pg
        sta     ds_pg
        lda     #$80
        sta     ent_ary
chn_dropent:
        dec     chn_drp
        jsr     chn_liftent
        stz     chn_drp
        rts
