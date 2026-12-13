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
; How: the kept variables are moved together (simple ones to the start
; of theirs, arrays to the start of theirs), only once nothing that can
; fail is left (each of them, and every string they hold that still
; lies in the program's text, copied into string space first), then the
; rest dropped, and the kept block moved up to just below the strings,
; with the DEF table above it; string space (strtop) ends below it while
; the file is read, so nothing there is touched. At the file's end
; (lsav_load_chrin, loadsave.s) chn_ret moves it down after the new
; program, and dialect 5 links its 32 chains again (var.s).
; ============================================================

.segment "CODE"

; Kept from CHAIN to the file's end (in the image: 0 at a start).
; lsav_chain is read by close_all_files (file.s: the files stay open),
; dialect_load_line (dialect.s: another dialect is Bad file mode),
; lsav_load_chrin at the file's end (loadsave.s: on to chn_ret) and
; lsav_panic (loadsave.s: an error puts string space back, the kept
; variables lost); a warm start clears it (header.s; ria_init_io puts
; strtop back).
lsav_chain:     .byte   0       ; not 0 while a CHAIN reads its file;
                                ; bit 7: CHAIN MERGE
chn_line:       .word   0       ; the line to start at; 0: the first
chn_low:        .word   0       ; DEF FN text from here on is gone
chn_strtop:     .word   0       ; strtop before the CHAIN
chn_fretop:     .word   0       ; the strings' start; the DEF table and
                                ; the block are just below it
chn_simple:     .word   0       ; the block's simple variables' bytes
chn_size:       .word   0       ; and all its bytes

DT_SIZE         = DEFTBL_END-DEFTBL ; the DEF table, and OPTION BASE's
                                    ; bytes after it (var.s)
.if DIALECT = 5
VAR_H           = VAR_HEADS     ; the bytes before the first entry
.else
VAR_H           = 0
.endif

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
        ; copied (chn_one), and room for the DEF table.
        stz     chn_ph
        bit     chn_all
        bpl     @scan
        jsr     chn_vstart      ; ALL: every variable
@all:   jsr     chn_end
        bcs     @room
        jsr     chn_esize
        jsr     chn_next        ; chn_nx: the entry after it
        jsr     chn_liftent
        jsr     chn_tonx
        bra     @all
@scan:  jsr     chn_scan
@room:  lda     #DT_SIZE
        ldy     #0
        jsr     o5_room_om      ; file.s: garbage collected if need be
        ; Nothing fails from here on.
        inc     var_busy        ; (var_clear, in CLEARC below, ends it)
        bit     chn_all         ; ALL: every one is kept
        bmi     @up
        jsr     chn_vstart      ; the kept: [VARTAB+H, chn_k), and
        lda     DEST            ; arrays [ARYTAB, chn_ka)
        sta     chn_k
        lda     DEST+1
        sta     chn_k+1
        lda     ARYTAB
        sta     chn_ka
        lda     ARYTAB+1
        sta     chn_ka+1
        dec     chn_ph          ; the COMMON variables to the front
        jsr     chn_scan
        lda     chn_k           ; the kept arrays down to chn_k, over
        sta     LOWTR           ; what is dropped
        lda     chn_k+1
        sta     LOWTR+1
        lda     ARYTAB
        sta     INDEX
        lda     ARYTAB+1
        sta     INDEX+1
        lda     chn_ka
        sta     STREND
        lda     chn_ka+1
        sta     STREND+1
        ldx     #STREND
        jsr     mem_move        ; typed.s: STREND their new end
        lda     chn_k
        sta     ARYTAB
        lda     chn_k+1
        sta     ARYTAB+1
        jsr     GARBAG          ; the dropped variables' strings go
        ; The block [VARTAB+H, STREND) up, to end DT_SIZE below FRETOP.
@up:    jsr     chn_vstart
        lda     DEST
        sta     LOWTR
        lda     DEST+1
        sta     LOWTR+1
        lda     ARYTAB          ; chn_simple, chn_size: from the start
        sec
        sbc     DEST
        sta     chn_simple
        lda     ARYTAB+1
        sbc     DEST+1
        sta     chn_simple+1
        lda     STREND
        sta     HIGHTR
        sec
        sbc     DEST
        sta     chn_size
        lda     STREND+1
        sta     HIGHTR+1
        sbc     DEST+1
        sta     chn_size+1
        lda     FRETOP
        sta     chn_fretop
        sec
        sbc     #DT_SIZE
        sta     HIGHDS
        sta     DEST            ; DEST: the DEF table's place
        lda     FRETOP+1
        sta     chn_fretop+1
        sbc     #0
        sta     HIGHDS+1
        sta     DEST+1
        ldy     #DT_SIZE-1
:       lda     DEFTBL,y
        sta     (DEST),y
        dey
        bpl     :-
        jsr     BLTU2           ; memory.s
        lda     strtop          ; string space ends below the block
        sta     chn_strtop      ; while the file is read
        lda     strtop+1
        sta     chn_strtop+1
        lda     DEST
        sec
        sbc     chn_size
        sta     strtop
        lda     DEST+1
        sbc     chn_size+1
        sta     strtop+1
        lda     chn_mode
        sta     lsav_chain      ; CLEARC keeps the files (file.s)
        ldx     #$FF            ; DEF FN text from chn_low on goes: with
        bit     chn_mode        ; MERGE, the first place changed (DELETE
        bmi     :+              ; here, a line entered: program.s), else
        inx                     ; all of it
:       stx     chn_low
        stx     chn_low+1
        jsr     CLEARC          ; no variables here: FRETOP = strtop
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
; the file closed: the block back after the program, then the program
; runs, from chn_line.
; ------------------------------------------------------------
chn_ret:
        ldx     #STACK_TOP
        txs
        stx     SAVSTK
        jsr     o5_getln_tty    ; loadsave.s
        inc     var_busy
        jsr     chn_vstart      ; the block to VARTAB+H
        lda     DEST
        sta     LOWTR
        lda     DEST+1
        sta     LOWTR+1
        lda     strtop
        sta     INDEX
        clc
        adc     chn_size
        sta     STREND
        lda     strtop+1
        sta     INDEX+1
        adc     chn_size+1
        sta     STREND+1
        ldx     #STREND
        jsr     mem_move        ; typed.s: STREND its new end
        lda     LOWTR
        clc
        adc     chn_simple
        sta     ARYTAB
        lda     LOWTR+1
        adc     chn_simple+1
        sta     ARYTAB+1
        lda     chn_fretop      ; the DEF table, from DT_SIZE below the
        sec                     ; strings (MERGE: all of it; else only
        sbc     #DT_SIZE        ; OPTION BASE, after the 26 letters)
        sta     DEST
        lda     chn_fretop+1
        sbc     #0
        sta     DEST+1
        ldy     #DT_SIZE-1
@dt:    cpy     #26
        bcs     :+
        bit     lsav_chain
        bpl     @dtend
:       lda     (DEST),y
        sta     DEFTBL,y
        dey
        bpl     @dt
@dtend: lda     chn_strtop      ; string space as it was
        sta     strtop
        lda     chn_strtop+1
        sta     strtop+1
        lda     chn_fretop
        sta     FRETOP
        lda     chn_fretop+1
        sta     FRETOP+1
.if DIALECT = 5
        jsr     var_relink      ; the chains again (below)
.endif
        jsr     chn_vstart      ; DEF FN text no longer there: 0, so a
@fn:    lda     DEST            ; call is Undefined user function
        cmp     ARYTAB
        lda     DEST+1
        sbc     ARYTAB+1
        bcs     @fndone
.if DIALECT = 5
        ldy     #3              ; an FN entry: $80 in its first letter
        lda     (DEST),y
        bpl     @fnext
        dey
        lda     (DEST),y        ; its value at var_end, 3 + its length
        and     #$3F
        adc     #3              ; (C=0 from the compare above)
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
@fnext: jsr     chn_esize
        jsr     chn_dadd
        bra     @fn
@fndone:
        stz     var_busy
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
        sta     TXTPTR
        sty     TXTPTR+1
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
@line:  ldy     #2
        lda     (TXTPTR),y      ; the link's high byte: 0 at the end
        beq     @done
        iny
        lda     (TXTPTR),y
        sta     CURLIN
        iny
        lda     (TXTPTR),y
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
; the second time). Returns A and Z as CHRGOT after it all.
chn_name:
        lda     #$01            ; PTRGET: the name only (var.s)
        sta     SUBFLG
        jsr     PTRGET          ; A: the byte after it
        stz     SUBFLG
        cmp     #'('
        beq     @arr
        jsr     L2F05           ; var.s: found or made, LOWTR at it
        jsr     chn_one
        jmp     CHRGOT
@arr:   jsr     find_array      ; array.s: C=1, LOWTR at it
        bcc     :+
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
chn_paren:
        ldx     #0              ; the depth
        ldy     #0
@n:     lda     (TXTPTR),y
        beq     @done           ; (never: the line was read)
        iny
        cmp     #'"'
        bne     @np
@q:     lda     (TXTPTR),y
        beq     @done
        iny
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
:       jsr     cn_skip         ; program.s: over a number's bytes
        bra     @n
@done:  jsr     ADDON
        jmp     CHRGOT

; chn_one — a kept variable's entry at LOWTR. The first pass (chn_ph 0)
; copies its strings out of the program's text (chn_liftent); the second
; moves it to the end of the kept ones of its kind (chn_k, chn_ka)
; unless it is among them already.
chn_one:
        lda     LOWTR
        sta     DEST
        lda     LOWTR+1
        sta     DEST+1
        bit     chn_ph
        jpl     chn_liftent
        ldy     #0              ; Y: chn_k, a simple variable
        jsr     chn_end2        ; C=1: an array, past ARYTAB
        bcc     :+
        ldy     #2              ; chn_ka
:       lda     DEST
        cmp     chn_k,y
        lda     DEST+1
        sbc     chn_k+1,y
        bcc     @rts            ; kept already
        phy
        jsr     chn_esize       ; A, X: its size (Y lost)
        ply
        phy
        jsr     chn_rot
        ply
        clc
        lda     chn_k,y
        adc     rot_s
        sta     chn_k,y
        lda     chn_k+1,y
        adc     rot_s+1
        sta     chn_k+1,y
@rts:   rts

; chn_rot — bring the entry at DEST (A, X bytes) to the place at
; chn_k,Y, the entries between moving up after it: the region from that
; place to the entry's end is turned round in three reversals. Dialect
; 5 then links the chains again. CHAIN has made the table busy (a warm
; start clears it) for all its moves.
chn_rot:
        sta     rot_s
        stx     rot_s+1
        clc
        adc     DEST
        sta     rot_c           ; the entry's end
        txa
        adc     DEST+1
        sta     rot_c+1
        lda     chn_k,y
        sta     rot_p
        lda     chn_k+1,y
        sta     rot_p+1
        lda     DEST            ; [place, entry)
        sta     rot_e
        ldx     DEST+1
        stx     rot_e+1
        jsr     @pi
        jsr     chn_rev
        lda     rot_e           ; [entry, end)
        sta     INDEX
        lda     rot_e+1
        sta     INDEX+1
        jsr     @ce
        jsr     @pi             ; [place, end)
        jsr     @ce
.if DIALECT = 5
        jmp     var_relink
.else
        rts
.endif
@pi:    ldx     rot_p           ; INDEX = the place
        stx     INDEX
        ldx     rot_p+1
        stx     INDEX+1
        rts
@ce:    lda     rot_c           ; DEST = the end, and reverse
        sta     DEST
        lda     rot_c+1
        sta     DEST+1
; chn_rev — the bytes from INDEX up to DEST, not DEST, in reverse order.
chn_rev:
        lda     DEST
        bne     :+
        dec     DEST+1
:       dec     DEST
        lda     INDEX
        cmp     DEST
        lda     INDEX+1
        sbc     DEST+1
        bcs     @rts
        lda     (INDEX)
        tax
        lda     (DEST)
        sta     (INDEX)
        txa
        sta     (DEST)
        inc     INDEX
        bne     chn_rev
        inc     INDEX+1
        bra     chn_rev
@rts:   rts

; chn_liftent — each string of the entry at DEST that is still in the
; program's text (below VARTAB: a constant, or READ's DATA) gets its
; own copy in string space (GW-BASIC's step 4): the program goes. DEST
; is lost (past an array's last element).
chn_liftent:
        jsr     chn_end2
        bcs     @arr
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
@arr:   jsr     chn_esize       ; chn_ae: the array's end
        clc
        adc     DEST
        sta     chn_ae
        txa
        adc     DEST+1
        sta     chn_ae+1
.if DIALECT = 5
        ldy     #2              ; a string array: key $C0 up
        lda     (DEST),y
        cmp     #$C0
        bcc     @rts
        and     #$3F            ; its dimensions at var_end+2, the
        adc     #4              ; elements after them (C=1: + 5)
        tay
        lda     (DEST),y        ; (the dimensions)
        asl     a
        sty     chn_t
        sec
        adc     chn_t           ; Y + 1 + 2 * them: the first element
.else
        lda     (DEST)          ; a string array: as a string variable
        bmi     @rts
        ldy     #1
        lda     (DEST),y
        bpl     @rts
        ldy     #4
        lda     (DEST),y        ; the dimensions
        asl     a
        adc     #5              ; the first element (C=0 from the ASL:
.endif                          ; at most 255 dimensions... 127)
        ldx     #0
        jsr     chn_dadd
@el:    lda     DEST
        cmp     chn_ae
        lda     DEST+1
        sbc     chn_ae+1
        bcs     @rts
        ldy     #0
        jsr     chn_lift1
        lda     #3
        ldx     #0
        jsr     chn_dadd
        bra     @el
@rts:   rts

; chn_lift1 — the string whose descriptor is at (DEST),Y: a copy in
; string space if it lies below VARTAB (o3_strcpy, string.s; a garbage
; collection there moves no entry, and leaves DEST alone).
chn_lift1:
        lda     (DEST),y        ; its length: 0, nothing to copy
        beq     @rts
        iny
        iny
        lda     (DEST),y
        cmp     VARTAB+1
        bcc     @copy
        bne     @rts
        dey
        lda     (DEST),y
        cmp     VARTAB
        bcs     @rts
        iny
@copy:  dey
        dey
        tya
        clc
        adc     DEST
        sta     FAC_LAST-1
        lda     DEST+1
        adc     #0
        sta     FAC_LAST
        lda     (FAC_LAST-1)
        jsr     o3_strcpy       ; FAC: the copy; DSCPTR: the variable's
        ldy     #1
        lda     FAC+1
        sta     (DSCPTR),y
        iny
        lda     FAC+2
        sta     (DSCPTR),y
@rts:   rts

; chn_vstart — DEST = the first entry, VARTAB+H. A lost.
chn_vstart:
        lda     VARTAB
        clc
        adc     #VAR_H
        sta     DEST
        lda     VARTAB+1
        adc     #0
        sta     DEST+1
        rts

; chn_end — C=1 when DEST is at STREND, the table's end. chn_end2: C=1
; when it is at or past ARYTAB, among the arrays. A lost.
chn_end:
        lda     DEST
        cmp     STREND
        lda     DEST+1
        sbc     STREND+1
        rts
chn_end2:
        lda     DEST
        cmp     ARYTAB
        lda     DEST+1
        sbc     ARYTAB+1
        rts

; chn_esize — A, X (low, high): the size of the entry at DEST, a simple
; variable's or an FN's below ARYTAB, an array's from there. Y lost.
chn_esize:
        jsr     chn_end2
        bcs     @arr
.if DIALECT = 5
        ldy     #2              ; var_end + the value's bytes
        lda     (DEST),y
        pha
        and     #$3F
        adc     #3              ; (C=0)
        sta     chn_t
        pla
        jsr     val_size        ; var.s
        clc
        adc     chn_t
.elseif DOUBLES
        lda     (DEST)
        jsr     o3_vsize        ; var.s
.else
        lda     #BYTES_PER_VARIABLE
.endif
        ldx     #0
        rts
@arr:
.if DIALECT = 5
        ldy     #2              ; the size at var_end
        lda     (DEST),y
        and     #$3F
        adc     #2              ; (C=1)
        tay
.else
        ldy     #2              ; the size at 2
.endif
        lda     (DEST),y
        pha
        iny
        lda     (DEST),y
        tax
        pla
        rts

; chn_next — chn_nx = DEST + A, X. chn_tonx — DEST = chn_nx.
chn_next:
        clc
        adc     DEST
        sta     chn_nx
        txa
        adc     DEST+1
        sta     chn_nx+1
        rts
chn_tonx:
        lda     chn_nx
        sta     DEST
        lda     chn_nx+1
        sta     DEST+1
        rts

; chn_dadd — DEST += A, X.
chn_dadd:
        clc
        adc     DEST
        sta     DEST
        txa
        adc     DEST+1
        sta     DEST+1
        rts

.if DIALECT = 5
; ----------------------------------------------------------------------------
; var_relink — the 32 chains made again from the entries, each put in
; its bucket's chain, first: the bucket is the sum of its name's
; characters (its first letter less var_kind's bits, which a letter
; never has) AND $1F, as the cruncher works it out (program.s). CHAIN's
; moves (chain.s) leave the links wrong; this puts them right. DEST,
; INDEX, A, X, Y lost.
; ----------------------------------------------------------------------------
var_relink:
        lda     #0              ; the heads empty (their high bytes, as
        ldy     #VAR_HEADS-1    ; var_clear)
:       sta     (VARTAB),y
        dey
        dey
        bpl     :-
        jsr     chn_vstart      ; chain.s: DEST, the first entry
@e:     jsr     chn_end
        bcs     @rts
        ldy     #2
        lda     (DEST),y        ; var_end: 3 + its length
        and     #$3F
        adc     #3              ; (C=0)
        sta     chn_t
        iny
        lda     (DEST),y
        and     #$5F            ; the first letter, no var_kind
@sum:   iny
        cpy     chn_t
        bcs     @head
        clc
        adc     (DEST),y
        bra     @sum
@head:  and     #$1F
        asl     a               ; INDEX: the head (C=0: 62 at most)
        adc     VARTAB
        sta     INDEX
        lda     VARTAB+1
        adc     #0
        sta     INDEX+1
        ldy     #1              ; the entry's link: the head's; the head:
        lda     (INDEX),y       ; the entry
        sta     (DEST),y
        lda     (INDEX)
        sta     (DEST)
        lda     DEST
        sta     (INDEX)
        lda     DEST+1
        sta     (INDEX),y
        jsr     chn_esize
        jsr     chn_dadd
        bra     @e
@rts:   rts
.endif
