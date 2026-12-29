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
; must name this dialect (Bad file mode otherwise);
; after it, as after any error while the file is
; read, the kept variables are gone (without MERGE, the program too).
; COMMON is passed over when it runs; CHAIN reads it, and reports its
; errors in its line, as GW-BASIC does: a name that is no variable yet
; is made (it passes 0 or "", as none would); an array that is not
; there is passed over; ( n ) is read and must be a number.
;
; How: first everything that can fail: each kept variable is made, and
; every string the kept ones hold that still lies in the program's text
; is copied into string space. Then each kept one is marked (chn_name,
; chn_one), the kept ones are packed down in their regions and the rest
; dropped (region.asm var_pack, ary_pack), and the 32 chains are linked
; again (var_relink). The variables, the strings and the DEF table stay
; where they are while the file is read (lsav_chain: CLEARC and prog_empty keep
; them, program.asm): the program's text grows past the record buffers'
; page by moving them, the variables and the arrays up (region.asm
; rg_step). At the file's end (INLIN, inline.asm) chn_ret moves
; them down to just after the new program.
; ============================================================

.segment CODE

; Kept from CHAIN to the file's end (chn_low and chn_drp in the image:
; 0 at a start; lsav_chain in zero page's zp_clr, ram.asm: 0 at a start
; too; chn_line in LOWBSS, ram.asm: CHAIN sets it, and it is read only at
; its file's end).
; lsav_chain is read by close_all_files (file.asm: the files stay open),
; CLEARC and prog_empty (program.asm: the variables stay),
; dialect_load_line (dialect.asm: another dialect is Bad file mode),
; INLIN at the file's end (inline.asm: on to chn_ret) and
; lsav_panic (loadsave.asm: an error drops the kept variables and
; strings); each load of the dialect clears it.
.segment LOWBSS
chn_line:       .bss    2       ; the line to start at; 0: the first
.segment CODE
chn_low:        .word   0       ; DEF FN text from here on is gone
chn_drp:        .byte   0       ; bit 7: chn_lift1 frees (chn_dropent)

; ------------------------------------------------------------
; CHAIN — an overlay (overlay.asm, group OVA): CHAIN, chn_scan to
; chn_dims, chn_drop and var_pack (region.asm) are in XRAM, copied to
; the window to run, with DELETE (typed.asm), whose dl_range and dl_do
; CHAIN's DELETE uses. chn_ret, at the file's end, is OVB's (loadsave.asm).
; Nothing resident may jump, branch or fall into them: their labels
; are private to the group (msbasic.asm).
; ------------------------------------------------------------
.segment OVA
; (OVA's entry, overlay.asm ova_go, comes here with A, Z and C from CHRGOT.)
ov_chain:
        ldx     #$01            ; 1: CHAIN; $81: CHAIN MERGE
        cmp     #TOKEN_MERGE
        bne     :+
        ldx     #$81
        jsr     CHRGET
:       stx     chn_mode
        stz     chn_all
        stz     chn_dl+1        ; no DELETE
        jsr     fs_eval         ; the file, open, lsav_fd: OVB's
        lda     #O_RDONLY       ; lsav_ropen and lsav_fopen (loadsave.asm),
        jsr     f_open          ; copied: from here an error closes it
        sta     lsav_fd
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
        ldx     #mw_all-mw_words ; ALL (file.asm), a word, not a keyword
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
@del:   lda     TXTPTR          ; DELETE's place, to read its range
        sta     chn_dl          ; again before the lines go (a text
        lda     TXTPG           ; page is never 0: INBUF's)
        sta     chn_dl+1
        jsr     CHRGET
        jsr     dl_range        ; typed.asm: checked now
@parsed:
        ; Everything that can fail comes first: the COMMON statements
        ; read, each kept variable made and its program-text strings
        ; copied (chn_one).
        stz     chn_ph
        bit     chn_all
        bpl     @scan
        jsr     ent_first       ; ALL: every variable (region.asm)
@all:   bcs     @kept
        jsr     chn_liftsv
        jsr     ent_next
        bra     @all
@scan:  jsr     chn_scan
        ; Nothing fails from here on: the COMMON variables marked, the
        ; rest dropped.
        dec     chn_ph
        jsr     chn_scan
        jsr     chn_drop        ; the strings of the rest die (gc.asm)
        jsr     var_pack        ; region.asm
        scr_take SC_PK, pk_src, 12
        lda     #$80
        sta     pk_mode
        jsr     ary_pack
        scr_drop SC_PK, pk_src, 12
        jsr     var_relink
        jsr     sp_rebp         ; the kept strings' headers (gc.asm: the
                                ; descriptors moved)
@kept:  jsr     sp_merge        ; (gc.asm; the COMMON marks are off)
        bit     chn_mode        ; the DEF table's letters single
        bmi     :+              ; precision again, but with MERGE
        ldx     #25             ; (the loop clears only the 26 letters)
@dt:    stz     DEFTBL,x
        dex
        bpl     @dt
:
        lda     chn_mode
        sta     lsav_chain      ; CLEARC keeps the variables and files
        ldx     #$FF            ; DEF FN text from chn_low on goes: with
        bit     chn_mode        ; MERGE, the first place changed (DELETE
        bmi     :+              ; here, a line entered: program.asm), else
        inx                     ; all of it
:       stx     chn_low
        stx     chn_low+1
        jsr     CLEARC          ; (keeps them: lsav_chain)
        ldy     chn_dl+1        ; DELETE: its range read again (the
        beq     @load           ; text is as it was): LOWTR, HIGHTR
        lda     chn_dl
        jsr     txt_set
        jsr     CHRGET
        jsr     dl_range
        jsr     chn_lowtr
        jsr     dl_do           ; typed.asm (its CLEARC keeps the files)
@load:  lda     #$01            ; MERGE: as MERGE reads; else the
        bit     chn_mode        ; program goes (SCRTCH), as LOAD reads
        bmi     @go
        jsr     SCRTCH
        lda     #$80
@go:    sta     lsav_mode
        stz     auto_run
        stz     lsav_keep
        jmp     lsav_go         ; loadsave.asm: the lines, as LOAD's
.segment CODE

; chn_lowtr — chn_low = LOWTR, if that is lower (DELETE's first line;
; a line entered, program.asm NUMBERED_LINE). A lost.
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
; chn_ret — INLIN (inline.asm) at the end of a CHAIN's file,
; the file closed: the record buffers, the variables and the arrays
; down to just after the new program (region.asm rg_fit), and the DEF FN
; definitions whose text has gone dropped; then the program runs, from
; chn_line. An overlay (overlay.asm, group OVB: INLIN jumps to its stub):
; it gives the window back itself, at its end (overlay.asm ov_give).
; ------------------------------------------------------------
.segment OVB
ov_chnret:
        ldx     #STACK_TOP
        txs
        stx     SAVSTK
        jsr     rg_fit
        jsr     ent_first       ; DEF FN text no longer there: 0, so a
@fn:    bcs     @fndone         ; call is Undefined user function
        bit     ent_ary         ; (the simple entries only)
        bmi     @fndone
        ldy     #3              ; an FN entry: $80 in its first letter
        lda     (DEST),y
        bpl     @fnext
        jsr     ent_ve          ; its value at var_end, 3 + its length
        tay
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
        jsr     stk_clean       ; program.asm
        stz     OLDTEXTH        ; no CONT
        jsr     STXTPT          ; from the start (the 0 before it)
        lda     chn_line
        ldy     chn_line+1
        sta     LINNUM
        sty     LINNUM+1
        ora     LINNUM+1
        beq     :+
        jsr     FNDLIN          ; the line: Illegal function call if
        jcc     IQERR           ; it is not there (GW-BASIC 3.23)
        jsr     o6_lowm1        ; flow1.asm: C=1 from FNDLIN
        jsr     txt_set
:       jsr     ov_give         ; the window back: nothing pages from
        jmp     NEWSTT          ; here to this JMP (overlay.asm)
.segment OVA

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
@line:  jsr     ln_next         ; (flow1.asm) the next line, if any
        beq     @done
        sta     CURLIN
        stx     CURLIN+1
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
; the second time). The second pass finds a simple variable only if it
; is not marked yet (chn_one: its first letter no longer matches), so a
; name given twice is marked once. Returns A and Z as CHRGOT after it
; all.
chn_name:
        jsr     PTRNAM          ; the name only (var.asm); A: the byte
        stz     ent_ary         ; ($FF for an array, below)
        cmp     #'('
        beq     @arr
        bit     chn_ph
        bpl     :+
        stz     var_kind        ; found (made in the first pass), unless
        jsr     var_find        ; marked already
        scr_drop SC_VAR, var_end, 1, var_key, 2
        bcs     @one
        bra     @done
:       jsr     ptr_simple      ; var.asm: found or made, LOWTR at it
@one:   jsr     chn_one
@done:  jmp     CHRGOT
@arr:   jsr     find_array      ; array.asm: C=1, LOWTR at it
        scr_drop SC_VAR, var_end, 1, var_key, 2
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
; A scan (text.asm), from TXTPTR.
chn_paren:
        ldx     #0              ; the depth
        jsr     scn_txt
@n:     lda     (SCN),y
        beq     @done           ; (never: the line was read)
        jsr     scn_iny
        cmp     #'"'
        bne     @np
@q:     lda     (SCN),y
        beq     @done
        jsr     scn_iny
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
; the program's text (chn_liftent); the second marks it kept: an
; array by bit 7 of its number of dimensions (never 128 or more:
; array.asm), a simple variable by bit 6 of its first letter, cleared (a
; letter always has it, so no name matches a marked one). ary_pack and
; var_pack (region.asm) keep the marked; var_pack takes the mark off.
chn_one:
        lda     LOWTR
        sta     DEST
        lda     lowtr_pg
        sta     ds_pg
        bit     chn_ph
        bmi     :+
        jmp     chn_liftent     ; (resident)
:       jsr     ent_map         ; (region.asm: written)
        bit     ent_ary
        bpl     @var
        jsr     chn_dims
        ora     #$80
        bra     @put
@var:   ldy     #3              ; the first letter's bit 6 off
        lda     (DEST),y
        and     #$BF
@put:   sta     (DEST),y
        rts

; chn_dims — A = the number of dimensions of the array at DEST, Y its
; place (var_end + 2); N its bit 7, CHAIN's mark.
chn_dims:
        jsr     ent_ve
        tay
        iny
        iny
        lda     (DEST),y
        rts
.segment CODE

; chn_liftent — each string of the entry at DEST (ds_pg; bit 7 of
; ent_ary for an array) that is still in the program's text (below
; TXTEND: a constant, or READ's DATA) gets its own copy in string space
; (GW-BASIC's step 4): the program goes. DEST is lost (past an array's
; last element).
chn_liftent:
        jsr     ent_map
        bit     ent_ary
        bmi     @arr
        ldy     #2              ; a string variable: key $C0 up, and
        lda     (DEST),y        ; no FN ($80 in the first letter)
        cmp     #$C0
        bcc     @rts
        iny
        lda     (DEST),y
        bmi     @rts
        jsr     ent_ve          ; its descriptor at var_end
        tay
        bra     chn_lift1
@arr:   jsr     ent_size        ; chn_ae: the array's end
        clc
        adc     DEST
        sta     chn_ae
        txa
        adc     ds_pg
        sta     chn_ae+1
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
; its own copy if it lies in the program's text (string.asm str_own: DEST
; must be looked up again after). With bit 7 of chn_drp (chn_dropent)
; the string dies instead (chn_kill).
chn_lift1:
        bit     chn_drp
        bmi     chn_kill
        tya                     ; the descriptor's 64 KB address (it
        clc                     ; never crosses a page)
        adc     DEST
        ldy     ds_pg
        jmp     str_own

; chn_kill — chn_lift1's other work: the string whose descriptor is at
; (DEST),Y dies (gc.asm sp_free), its length made 0 first. DEST is looked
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
; OVA's (CHAIN).
.segment OVA
chn_drop:
        jsr     ent_first
@e:     bcs     @rts
        bit     ent_ary
        bmi     @arr
        ldy     #3              ; marked: bit 6 of its first letter
        lda     (DEST),y        ; clear (chn_one)
        asl     a
        bpl     @next
        bra     @drop
@arr:   jsr     chn_dims        ; marked: bit 7 of its dimensions
        bmi     @next
@drop:  jsr     chn_dropent
@next:  jsr     ent_next
        bra     @e
@rts:   rts
.segment CODE

; chn_drop1 — ERASE (var.asm): the array at LOWTR (lowtr_pg) has its
; strings die. chn_dropent — the entry at DEST (ds_pg; bit 7 of ent_ary
; for an array) has its strings die (chn_liftent with chn_drp). A, X
; and Y changed; DEST and ds_pg kept.
chn_drop1:
        lda     LOWTR
        sta     DEST
        lda     lowtr_pg
        sta     ds_pg
        lda     #$80
        sta     ent_ary
chn_dropent:
        dec     chn_drp
        jsr     chn_liftsv
        stz     chn_drp
        rts

; chn_liftsv — chn_liftent with DEST and ds_pg kept (it moves DEST
; through an array's elements).
chn_liftsv:
        lda     DEST
        pha
        lda     ds_pg
        pha
        jsr     chn_liftent
        pla
        sta     ds_pg
        pla
        sta     DEST
        rts
