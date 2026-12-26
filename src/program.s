.segment "CODE"

MEMERR:
        ldx     #ERR_MEMFULL

; ----------------------------------------------------------------------------
; HANDLE AN ERROR
;
; (X) = ERROR NUMBER, AS GW-BASIC NUMBERS THEM
;
; As GW-BASIC does it (GWMAIN.ASM, ERROR to ERRFIN): ERR = the number,
; ERL = the current line (65535 for a direct statement). With a trap set
; by ON ERROR GOTO, the error is trapped unless a handler is running
; already (a direct statement's error is trapped even then, as GW-BASIC
; has it): the stack goes back to where it was at the start of the
; failing statement, so FOR and GOSUB survive, and the handler line
; runs. Otherwise the message is printed and BASIC stops.
; No push or JSR may come before the trap's txs: a RETURN WITHOUT GOSUB
; has dropped the FOR frames above it from SP but not from memory.
; ----------------------------------------------------------------------------
ERROR:
        lda     #$00                    ; self-modified: crunch_sp, the
crunch_sp = * - 1                       ; stack while FIN reads for
        jne     crunch_unwind           ; crunch_num, 0: not. The number
                                        ; stays as typed, no error
        stx     ERRNUM
        stz     PIN1                    ; no primitive runs on (paging.s)
        stz     PIN2
        lda     FNSTK                   ; FN calls the error cut short:
        beq     :+                      ; their strings die (misc2.s
        ria_zxstack                     ; fn_err: the stack is whole, and
        jsr     fn_err                  ; the XSTACK emptied for the
:       stz     FNSTK                   ; lookups); their entries go with
                                        ; the stack (fn_cur: stk_clean)
        lda     CURLIN
        sta     ERRLIN
        lda     CURLIN+1
        sta     ERRLIN+1
        and     CURLIN                  ; an error in a program line makes
        inc     a                       ; it the current line, "." (GW-
        beq     ERRESM                  ; BASIC's DOT, GWMAIN.ASM 476-480)
        lda     CURLIN
        sta     dot
        lda     CURLIN+1
        sta     dot+1
; Enter here with X = ERRNUM to raise ERR again at ERL: ON ERROR GOTO 0
; in a handler stops with the error that ran it.
ERRESM:
        lda     ERRLIN                  ; an error in a program line: CONT
        and     ERRLIN+1                ; runs the failed statement again
        inc     a                       ; (GW-BASIC's ERRMOR, GWMAIN.ASM
        beq     :+                      ; 493-500; a direct line's error
        lda     SAVTXT                  ; leaves OLDTXT alone)
        sta     OLDTEXT
        lda     SAVTXT+1
        sta     OLDTEXTH
        lda     ERRLIN
        sta     OLDLIN
        lda     ERRLIN+1
        sta     OLDLINH
:
        ; The stack goes back to where the failed statement started, so
        ; FOR and GOSUB survive, for the handler, or for CONT or a direct
        ; GOTO, as GW-BASIC's ERESET does (GWMAIN.ASM 487-489; BIMISC.ASM
        ; 130: "versions where stack context survives other errors"); out
        ; of memory drops it all (OMERR, BIMISC.ASM 125-135), so a
        ; handler has room.
        ldx     SAVSTK
        lda     ERRNUM
        cmp     #ERR_MEMFULL
        bne     :+
        ldx     #STACK_TOP
:       txs
        jsr     err_clean
        jsr     val_back                ; (string.s) VAL's FIN failed: the
                                        ; byte after its string put back,
                                        ; once the stack is safe to use and
                                        ; the XSTACK empty (err_clean), as
                                        ; it may be looked up
        jsr     stk_clean               ; the string temporaries the failed
                                        ; statement left go (gc.s), once
                                        ; VAL's byte is back
        scr_all                         ; (and the scratch run's windows)
        lda     TRAPPTR+1
        beq     ERRFATAL                ; no trap
        lda     ERRLIN
        and     ERRLIN+1
        inc     a
        beq     @trap                   ; direct statement: trapped
        bit     ONEFLG
        bmi     ERRFATAL                ; in a handler already
@trap:
        stz     offer_len               ; a refused typed line is not
                                        ; offered again (line_lbo)
        dec     ONEFLG                  ; $FF: in the handler
        lda     SAVTXT
        sta     ERRTXT
        lda     SAVTXT+1
        sta     ERRTXTH
        lda     TRAPPTR
        ldy     TRAPPTR+1
        jsr     txt_set
        jmp     NEWSTT

; ----------------------------------------------------------------------------
; prog_empty — no program and no variables: the program's end at its
; start, and READ from the start. NEW's first step, and a LOAD that
; fails part-way (lsav_panic). While CHAIN reads its file (lsav_chain)
; the variables stay (chain.s).
; ----------------------------------------------------------------------------
prog_empty:
        stz     ln_hinth                ; no line: no hint (ln_find)
.if DIALECT = 5
        stz     nk_pg                   ; nor a name kept (namecross.s)
.endif
        stz     ptr_flg                 ; nor a line pointer (ptr_off)
        lda     #>TXTTAB                ; the 0 before line 1, and a zero
        jsr     scn_atw                 ; link: TXTTAB to TXTTAB+2, in
        ldy     #<TXTTAB                ; one page (ram.s)
        lda     #0
        sta     (SCN),y
        iny
        sta     (SCN),y
        iny
        sta     (SCN),y
        lda     #<(TXTTAB+3)
        ldy     #>(TXTTAB+3)
        sta     TXTEND
        sty     TXTEND+1
        lda     lsav_chain
        bne     :+
        jsr     var_clear               ; (a LOAD that fails part-way
                                        ; runs no CLEARC)
:       jmp     RESTORE_ALL

ERRFATAL:
        stz     ONEFLG
        jsr     prog_flush              ; a program's keys go:
                                        ; after err_clean, which
                                        ; empties the XSTACK its read needs
        ldx     ERRNUM                  ; (io_restore in err_clean put
        jsr     err_line                ; the terminal's column in POSX)
        ; A direct-mode error leaves CONT possible (Altair 4.0 manual,
        ; CONT: only 4K and 8K lose it; GW-BASIC's ERRMOR, GWMAIN.ASM
        ; 494-497). After an error in a program line, ERRESM has set
        ; CONT to run the failed statement again, in both dialects.
        jsr     erl_cur                 ; " in" the line ERL names
        bra     PRINT_LINNUM            ; (flow2.s)

; lsav_line — the last line that LOAD, MERGE or CHAIN put in; $FFFF: none.
lsav_line:
        .byte   $FF,$FF
lsav_none:
        lda     #$FF
        sta     lsav_line
        sta     lsav_line+1
        rts

; ----------------------------------------------------------------------------
; PRINT STRING AT (Y,A)
; PRINT CURRENT LINE # UNLESS IN DIRECT MODE; WHILE A FILE IS READ, " after"
; THE LAST LINE THAT WENT IN
; FALL INTO WARM RESTART
; ----------------------------------------------------------------------------
PRINT_ERROR_LINNUM:                     ; A: a message (msg_nl)
        jsr     msg_nl
PRINT_LINNUM:
        jsr     INPRT
        jsr     ev_typed                ; (events.s)
        bne     RESTART
        lda     lsav_line
        and     lsav_line+1
        inc     a
        beq     RESTART
        ldy     #QT_AFTER-msgs
        ldx     lsav_line
        lda     lsav_line+1
        jsr     msg_num

; ----------------------------------------------------------------------------
; WARM RESTART ENTRY
; ----------------------------------------------------------------------------
RESTART:
        jsr     tm_wait                 ; ON TIMER keeps counting (events.s)
        jsr     g_prompt                ; the console, for console 2 (gfx.s)
        jsr     scr_edit                ; the cursor shows (screen.s)
        jsr     lsav_none
        lda     auto_run                ; cold-boot auto-load suppresses
        bne     L2351                   ; the first "OK" so the program
                                        ; runs straight from the banner
        lda     #QT_OK-msgs
        jsr     msg_nl
        stz     more_height             ; disarms LIST's --More-- pager AFTER
                                        ; QT_OK so its CR LFs are counted
                                        ; (rather than scrolling unwatched).
L2351:
        tsx                             ; an error before a statement
        stx     SAVSTK                  ; runs (a line typed, a command)
                                        ; keeps the stack as it is here
        scr_all                         ; (the scratch run is dead: ram.s)
        jsr     close_raise             ; a close an edit's CLEARC kept
        jsr     ln_free                 ; no line held (text.s: a Break
                                        ; in LIST leaves its pins)
        jsr     auto_prompt             ; AUTO's next number (typed.s)
        jsr     tb_edit                 ; the mouse edits: the arrow and
                                        ; SHARED (tick.s)
        lda     hist_n                  ; the arrows start from the newest
        sta     hist_at                 ; (tabcomp.s)
        jsr     INLIN
        jsr     auto_typed              ; Ctrl-C ends AUTO
        lda     in_at                   ; the line in INBUF, page 0: the
        ldy     #PG_INBUF               ; place before it
        jsr     txt_set
        jsr     CHRGET                  ; C=0: a digit, read below at
        tax                             ; "bcc NUMBERED_LINE" (TAX, LDX
        bne     :+                      ; and STX keep C)
        stz     lsav_first              ; a blank line: a file's dialect
        bra     L2351                   ; line can't come after it
:       ldx     #$FF
        stx     CURLIN
        stx     CURLIN+1
        ldx     #<FAKE_END              ; an error before the line runs
        stx     SAVTXT                  ; (a bad numbered line) resumes
        ldx     #>FAKE_END              ; at an end of program, as
        stx     SAVTXT+1                ; GW-BASIC's MAIN sets ENDPRG
        bcc     NUMBERED_LINE           ; (C from the CHRGET above)
        ; First non-space char isn't a digit. If LOAD is feeding lines,
        ; only the dialect line may lack a number, and only as the first
        ; line; anything else is bad data. Without this guard, a stray
        ; non-numbered line would execute mid-LOAD as if typed.
        lda     lsav_fd
        jne     dialect_load_line
        jsr     hist_add                ; (tabcomp.s)
        jsr     dialect_new             ; NEW DIALECT is typed-only
        jsr     crunch_line             ; the line runs from KBUF, so an
                                        ; INPUT or LINE INPUT reply, read
                                        ; into INBUF, leaves it alone
                                        ; (GW-BASIC's KBUF and BUF)
        lda     #':'                    ; KBUF-1 is $0300, the page's
        sta     KBUF-1                  ; first byte (ram.s): page 1 of
        lda     #<(KBUF-1)              ; the 64 KB. The first statement
        sta     SAVTXT                  ; of a typed line skips NEWSTT,
        ldy     #PG_KBUF                ; so note its start here (see
        sty     SAVTXT+1                ; NEWSTT)
        jsr     txt_set
        jsr     tb_prog                 ; the program's cursor and status
        jsr     scr_prog                ; and LOCATE's cursor (screen.s)
        jmp     NEWSTT2                 ; (SAVSTK: L2351's)

; crunch_line — PARSE_INPUT_LINE; then, when the line has a number too big,
; which went in as the largest there is, "Overflow", and " in" its number
; when a file is being read. Y kept.
crunch_line:
        stz     cr_ovf
        jsr     PARSE_INPUT_LINE
        scr_drop SC_TOK, TEMP3, 2, TEMP2, 1
        lda     #$00                    ; self-modified: cr_ovf, not 0: the
cr_ovf = * - 1                          ; line had a number too big
        beq     @rts
        phy
.if DIALECT = 4
        lda     #QT_OVERFLOW-msgs
        jsr     msg_nl
.else
        ldx     #ERR_OVERFLOW           ; "Overflow", the error's words
        jsr     err_line
.endif
        lda     lsav_fd
        beq     :+
        ldx     LINNUM
        lda     LINNUM+1
        jsr     in_num
:       jsr     CRDO
        ply
@rts:   rts

; A fake end of program (GW-BASIC's ENDPRG) is at FAKE_END in the 64 KB
; (ram.s, init.s COLD_START): ":", then a line end and a zero link. RESUME
; and RESUME NEXT after a trapped error in a typed line that never ran
; come there, and the program ends.

; ----------------------------------------------------------------------------
; HANDLE NUMBERED LINE
; ----------------------------------------------------------------------------
; Its errors, such as a bad line number, are trapped by ON ERROR GOTO
; with ERL 65535, as GW-BASIC's are; the trap is cleared (CLEARC, in
; SETPTRS) only once the line goes in, before the memory move, so out
; of memory there is not trapped.
NUMBERED_LINE:
        stz     lsav_first              ; a file's dialect line comes first
        jsr     linget_digits
        jsr     num_space               ; (typed.s)
        jsr     crunch_line
        sty     EOLPNTR
        ldx     #$FF                    ; nothing but spaces: a bare
:       inx                             ; number, which deletes the line,
        lda     KBUF,x                  ; NEW = 0 (GW-BASIC's MAIN tests
        cmp     #' '                    ; the first character with CHRGTR,
        beq     :-                      ; which skips spaces, GWMAIN.ASM
        tax                             ; 677-681)
        bne     :+
        stz     EOLPNTR
:       jsr     kbuf_fits               ; it lists in LINE_MAX characters
        jsr     auto_next               ; the current line; AUTO's next
        jsr     ptr_off                 ; lines may move
        jsr     ln_find
        ldx     #0                      ; OLD, the old line's length: 0,
        bcc     @none                   ; no line has this number
        jsr     lowtr_hdr               ; else its link - LOWTR (a line is
                                        ; under 256 bytes: EOLPNTR is a
        lda     ln_h                    ; byte)
        sec
        sbc     LOWTR
        tax
        bra     @edit
@none:  lda     EOLPNTR                 ; a bare number for a line that
        bne     @edit                   ; does not exist: GW-BASIC's
        lda     auto_on                 ; USERR, except in AUTO (GWMAIN.ASM
        bne     @keep                   ; 700-712)
        jmp     UNDERR                  ; flow2.s: Undefined line number
@keep:  jsr     setptrs_edit            ; AUTO's bare number: no line
        jmp     L2351                   ; changes; the variables go
; The edit: the old line (OLD bytes at LOWTR, none for a new line) gives
; way to the new one (NEW = EOLPNTR bytes; none for a bare number, which
; deletes the line), with one move of the rest of the program by the
; size change NEW - OLD, none when the sizes are equal. The line's own
; link is LOWTR + NEW, and the links after it are shifted by the change
; (ln_shift walks the links, not the bytes). The line before still links
; to LOWTR. So a line added at the end touches only itself and the end
; marker, and LOAD and MERGE are linear.
@edit:  stx     ln_old                  ; (a patched operand: kept over
        jsr     chn_lowtr               ; setptrs_edit's stack reset);
                                        ; CHAIN MERGE's first change
                                        ; (chain.s)
        stz     ln_hinth                ; no hint while lines move (an Out
                                        ; of memory leaves none)
        jsr     setptrs_edit            ; (keeps LOWTR, LINNUM, EOLPNTR)
        jsr     ln_size                 ; FLAG: Z=1 when nothing more
        beq     @copy                   ; moves, else A = the growth
        clc                             ; it grows: the new end, TXTEND +
        adc     TXTEND                  ; the growth: HIGHDS
        sta     HIGHDS
        lda     TXTEND+1
        adc     #0
        bcs     @full                   ; past the 64 KB's end
        sta     HIGHDS+1
        lda     HIGHDS                  ; its page, rounded up, past the
        cmp     #1                      ; record buffers' first: they and
        lda     HIGHDS+1                ; the regions above move up that
        adc     #0                      ; many pages (region.s rg_step), if
        bcs     @full                   ; (page $100: past the end)
        sta     rg_dst                  ; (rg_step's)
        sec                             ; there is room (tested here, so
        sbc     RBTAB                   ; that no room can delete the old
        beq     @room                   ; line first, as GW-BASIC's DEL
        bcc     @room                   ; comes before its BLTU). After
        sta     rg_need                 ; CLEARC no string is left, so a
        jsr     rg_test                 ; merge of the string pages could
        bcc     @full                   ; free nothing. (CHAIN's strings
                                        ; stay; the room for its program is
                                        ; the same as for LOAD's.)
        jsr     rg_step                 ; (LOWTR and HIGHDS kept)
@room:  lda     TXTEND                  ; mv_up moves LOWTR up to the end
        sta     HIGHTR                  ; (the old line too, which the new
        lda     TXTEND+1                ; one then covers: it is longer)
        sta     HIGHTR+1
        lda     HIGHDS
        sta     TXTEND
        lda     HIGHDS+1
        sta     TXTEND+1
        jsr     mv_up                   ; text.s
        bra     @copy
@full:  ldx     ln_old                  ; no room: a new line changes
        beq     @oom                    ; nothing; a line replaced is
        stz     EOLPNTR                 ; deleted (NEW = 0), and then Out
        jsr     ln_size                 ; of memory, as GW-BASIC. No hint
        jsr     ln_tail                 ; is left.
@oom:   jmp     MEMERR
@copy:
; ---COPY LINE INTO PROGRAM-------
; Tokenized-line format at LOWTR (a 64 KB address; the line may cross a
; page: ln_put writes it in up to two pieces):
;   +0..+1   link to next line (LOWTR + EOLPNTR)
;   +2..+3   line number (LINNUM)
;   +4..     tokenized text plus trailing $00 terminator (KBUF's)
; EOLPNTR is the total length (header + text + null), 0 for none.
        ldy     EOLPNTR
        beq     @tail                   ; deleted: nothing to copy
        tya
        clc
        adc     LOWTR
        sta     ln_h                    ; the link: the line after it
        lda     LOWTR+1
        adc     #0
        sta     ln_h+1
        lda     LINNUM
        sta     ln_h+2
        lda     LINNUM+1
        sta     ln_h+3
        jsr     ln_put                  ; text.s
@tail:  jsr     ln_tail
        lda     LOWTR                   ; the next line entered searches
        sta     ln_hint                 ; from here (ln_find)
        lda     LOWTR+1
        sta     ln_hinth
        lda     lsav_fd                 ; from a file: the last line in
        beq     :+
        lda     LINNUM
        sta     lsav_line
        lda     LINNUM+1
        sta     lsav_line+1
:       jmp     L2351

; ln_size — the size change, NEW - OLD (NEW = EOLPNTR, OLD patched in
; at ln_old), into ln_shift. When the line shrinks, the rest of the
; program moves down by it at once: from LOWTR + OLD - NEW to LOWTR
; (mem_down), its first NEW bytes, the old line's, covered by the new
; one. FLAG: returns Z=1 when nothing more moves (no change, or it
; shrank: mem_down's Z=1), else Z=0 and A = the growth (NUMBERED_LINE).
ln_size:
        lda     EOLPNTR
        sec
ln_old := * + 1
        sbc     #$00                    ; OLD (patched by NUMBERED_LINE)
        sta     ln_dlo
        lda     #0
        sbc     #0                      ; $FF when the line shrinks
        sta     ln_dhi                  ; FLAG: N from the SBC (STA keeps
        bmi     :+                      ; it)
        lda     ln_dlo                  ; Z=1: the same size
        rts
:       sec                             ; INDEX = LOWTR - the change
        lda     LOWTR
        sbc     ln_dlo
        sta     INDEX
        lda     LOWTR+1
        sbc     ln_dhi
        sta     INDEX+1
        jmp     mem_down                ; FLAG: returns Z=1

; ln_tail — the end of an edit (NUMBERED_LINE, DELETE): the links after
; the line at LOWTR (NEW = EOLPNTR bytes) shifted by the change
; (ln_shift), then the variables cleared again for the program's new end
; (setptrs_edit, a tail call: its STKINI keeps only the return to
; ln_tail's caller, and resets the stack below it).
ln_tail:
        clc
        lda     LOWTR
        adc     EOLPNTR
        sta     INDEX
        lda     LOWTR+1
        adc     #0
        sta     INDEX+1
        jsr     ln_shift
        jmp     setptrs_edit

; ln_shift — every link from the line at INDEX (a 64 KB address) to the
; end gains the change at ln_dlo/ln_dhi (patched operands; -255 to 255
; for a line entered, any size for DELETE). Its lines have moved by that
; much, so each link, shifted, is where the next line now is. Nothing to
; do when the change is 0. The end is a link whose high byte is 0 (no
; line is in page 0 of the 64 KB). A header may cross a page: hdr_rd and
; hdr_wr (text.s). A, X and Y changed.
ln_shift:
        lda     ln_dlo
        ora     ln_dhi
        beq     ln_sh_rts
ln_sh_line:
        lda     INDEX
        ldx     INDEX+1
        jsr     hdr_rd
        lda     ln_h+1
        beq     ln_sh_rts               ; the end
        lda     ln_h
        clc
ln_dlo := * + 1
        adc     #$00                    ; (patched)
        sta     ln_h
        lda     ln_h+1
ln_dhi := * + 1
        adc     #$00                    ; (patched)
        sta     ln_h+1
        lda     INDEX
        ldx     INDEX+1
        jsr     hdr_wr
        lda     ln_h
        sta     INDEX
        lda     ln_h+1
        sta     INDEX+1
        bra     ln_sh_line
ln_sh_rts:
        rts

; ptr_off — every line pointer in the program (PTRCON, defines.s) back
; to LINCON and its line's number, in place (GW-BASIC's DEPTR, GWMAIN.ASM
; 3315-3320), before lines move or their numbers change: a line entered
; (NUMBERED_LINE), DELETE (dl_do) and RENUM (LIST reads them:
; list_num). Nothing when ptr_flg says there is none (NEW and LOAD clear
; it: prog_empty). Each line is scanned as REMN scans (a number's bytes
; stepped over: cn_skip); the target's number is in its header, at the
; pointer + 1 (ptr_num); the 3 bytes are written by lc_wr (misc1.s), and
; may cross a page's end. Dialect 5's name kept across a page end goes
; too (namecross.s): its place may hold another. A, X, Y, SCN, SCNPG,
; ln_h and lc_at changed.
ptr_off:
.if DIALECT = 5
        stz     nk_pg                   ; the text changes: no name kept
.endif                                  ; at its place (namecross.s)
        lda     #$00                    ; self-modified: ptr_flg
ptr_flg = * - 1
        bpl     @rts
        stz     ptr_flg
        lda     #<(TXTTAB+1)
        ldx     #>(TXTTAB+1)
@line:  jsr     hdr_rd                  ; SCN at its last byte, Y there
        lda     ln_h+1
        beq     @rts                    ; the end
        pha                             ; the next line
        lda     ln_h
        pha
@next:  SCN_INY
        lda     (SCN),y
        beq     @eol
        cmp     #PTRCON
        beq     @ptr
        jsr     cn_skip                 ; to a number's last byte, if one
        bcc     @next
        jsr     scn_next                ; (C: on the next page)
        bra     @next
@eol:   pla
        plx
        bra     @line
@rts:   rts
@ptr:   sty     lc_at                   ; the code's place
        lda     SCNPG
        sta     lc_ath
        jsr     scn_iny                 ; the pointer: its line at + 1
        lda     (SCN),y
        pha
        jsr     scn_iny
        lda     (SCN),y
        tax
        pla
        jsr     ptr_num                 ; ln_h+2, ln_h+3: its number
        lda     #LINCON
        jsr     lc_wr
        bra     @next

; ptr_num — ln_h = the header of the line whose pointer is A (low), X
; (page): the byte before it (hdr_rd at + 1). A and X changed.
ptr_num:
        inc     a
        bne     :+
        inx
:       jmp     hdr_rd

; ln_find — FNDLIN for a line being entered (NUMBERED_LINE), the same
; result, but started at ln_hint, the place of the last line entered,
; when that is a line numbered no higher (every line before it is lower,
; so FNDLIN from it finds what FNDLIN from the start does). LOAD, MERGE
; and lines typed in order so find their place in a step or two. The
; hint is a line's start or 0 (high byte, none): set after each line is
; entered, cleared by any other change to where lines are (prog_empty,
; DELETE, an edit until it is done); RENUM moves no line. It is kept in
; the operands here, ln_hinth and ln_hint (in the image: 0 when a
; dialect is loaded).
ln_hinth = ln_find + 1
ln_hint = ln_find + 5
ln_find:
        ldx     #$00                    ; self-modified: ln_hinth
        beq     @all
        lda     #$00                    ; self-modified: ln_hint
        .assert * - 1 = ln_hint, error, "ln_hint: not this operand"
        jsr     FL1                     ; from the hint: it stops there
        bcs     @rts                    ; (C=0) only when the line is below
        lda     LOWTR                   ; the hint's, or the hint is the
        eor     ln_hint                 ; end: then from the start (EOR
        bne     @rts                    ; keeps C)
        lda     LOWTR+1
        eor     ln_hinth
        bne     @rts
@all:   jmp     FNDLIN
@rts:   rts

; ----------------------------------------------------------------------------

.include "inline.s"

; inbuf_x — X = TXTPTR's place in INBUF, for TXTPTR in INBUF.
inbuf_x:
        lda     TXTPTR
        sec
        sbc     #<INBUF
        tax
        rts

; inbuf_set — TXTPTR = INBUF + X (X under 255: INBUF's page). A and Y
; changed; X kept.
inbuf_set:
        txa
        clc
        adc     #<INBUF
        ldy     #PG_INBUF
        jmp     txt_set

; ----------------------------------------------------------------------------
; TOKENIZE THE INPUT LINE
;
; Crunches the typed line in INBUF, from TXTPTR, into KBUF (GW-BASIC's
; KRUNCH, BUF to KBUF): keywords become tokens (macros.s), "?" becomes
; PRINT, numbers become binary (defines.s), and the rest is kept as
; typed, letters in upper case (but not DATA's items in dialect 5, as
; GW-BASIC 3.23 keeps them). Dialect 4: keywords are found wherever they
; start, as the Altair and 6502 releases do. Dialect 5: as GW-BASIC's,
; only at a run's start and only when no letter, digit or "." follows,
; and a name goes in as NAMPFX, its bucket and its letters (@search,
; @name5). Spaces are kept and never skipped inside a keyword. Taken as
; typed, with no search: spaces, ":" and ";"; a string to its closing
; quote; DATA's items to the next ":"; the rest of the line after REM
; or '; digits and "." in a name (A1, A.B). ELSE and
; ' get a hidden ":" before them (GW-BASIC's KRUNCH; LIST leaves it out).
; A line number after GOTO and the like becomes LINCON and its 2 bytes
; (@state, @linum); a constant becomes binary in GW-BASIC's forms
; (crunch_num), or stays as typed when it can't (crunch_typed). Entering
; a line never fails because of what is in it:
; only a line too long is refused.
; A byte with bit 7 set outside a string, DATA or a remark becomes $7F;
; one below 32 there a space (GW-BASIC's NOTRS5), so a number's code
; byte is found nowhere else. No control character reaches here: the
; line editor takes none, and LOAD refuses a line with one (but a tab,
; which it makes a space; loadsave.s), so this is only a guard.
;
; Returns Y = the crunched length + 5: 4 for a line's link and number,
; and its ending 0. Two more 0s follow it, so a typed line's end looks
; like the end of a program to NEWSTT. A crunched line longer than 250
; bytes, which would not fit in a program line, is error 23, Line buffer
; overflow (Altair 4.0 and GW-BASIC); a typed line comes back in the
; line editor (line_lbo).
; ----------------------------------------------------------------------------
PARSE_INPUT_LINE:
        jsr     inbuf_x                 ; X: the place in INBUF from here on
        ldy     #$04
        stz     DATAFLG                 ; bit 6: in DATA's items
.if DIALECT = 4
        stz     cr_name
.else
        stz     cr_prev                 ; LIST's spacing: the line's start
        stz     cr_pend
        stz     cr_ctx                  ; clause words: no statement yet
.endif
@loop:  lda     INBUF,x
        beq     @put                    ; the end
        cmp     #' '
        beq     @put
        bcs     @text
        lda     #' '                    ; a control character: a space
        bra     @put
@text:  sta     ENDCHR
        cmp     #'"'
        beq     @quote
        bit     DATAFLG
        bvs     @put
        cmp     #'?'
        bne     :+
        lda     #TOKEN_PRINT
        bra     @put
:       cmp     #'&'
        beq     @number
        cmp     #'.'
        beq     @dot
        cmp     #'0'
        bcs     :+
        ; No keyword starts with ! # $ % ( ) or ",": stored as they are,
        ; as a failed search would store them, without the walk through
        ; the whole table (LOAD's speed: A$, X(1), every comma).
        cmp     #'&'            ; (the space and the quote are taken above)
        bcc     @put
        cmp     #'('
        beq     @put
        cmp     #')'
        beq     @put
        cmp     #','
        beq     @put
        bra     @to_search
:
        cmp     #';'+1
        bcc     @past_search
@to_search:
        jmp     @search
@past_search:
        cmp     #'9'+1
        bcs     @put                    ; ":" and ";"
        bit     DATAFLG
        jmi     @linum                  ; a digit where a line number goes
.if DIALECT = 4
        bit     cr_name
        bpl     @number                 ; else a number, or in a name
.else
        bra     @number                 ; else a number (names are copied
                                        ; whole, digits and all: @name5)
.endif
@put:                                   ; store A; X is at its last byte
        inx
.if DIALECT = 5
        bit     DATAFLG                 ; DATA's items keep their case,
        bvs     @case                   ; as GW-BASIC's cruncher copies
.endif                                  ; them (dialect 4 types in caps)
        jsr     dialect_upper
@case:
.if DIALECT = 5
        jsr     cr_put                  ; (a space before it may go)
.else
        jsr     crunch_put
.endif
        cmp     #$00
        beq     @end
        cmp     #':'
        bne     :+
        stz     DATAFLG
:       bit     DATAFLG                 ; DATA's items hold no tokens
        bvs     @loop
        cmp     #TOKEN_DATA
        bne     :+
        lda     #$40
        sta     DATAFLG
        bra     @loop
:       cmp     #TOKEN_REM
        beq     @rem
        cmp     #TOKEN_SQUOTE
        bne     @state
@rem:
.if DIALECT = 5
        jsr     cr_rem                  ; (REM's one space)
.endif
        stz     ENDCHR                  ; the rest of the line
@lit:   lda     INBUF,x       ; as typed, to ENDCHR or the end
        beq     @put
        cmp     ENDCHR
        beq     @put
        inx
        jsr     crunch_put
        bra     @lit
@quote: inx
.if DIALECT = 5
        jsr     cr_put                  ; (the string's own bytes are not
.else                                   ; items: no space in it goes)
        jsr     crunch_put
.endif
        bra     @lit

; ---END OF LINE: the 0 is at KBUF[Y-5]. NEWSTT reads a typed line's end
; at (TXTPTR),2 as the next line's link: two more 0s, as GW-BASIC.
@end:   sta     KBUF-4,y
        sta     KBUF-3,y
        rts

; ---"." AND NUMBERS-----------------------------------------------------
; Where a line number goes, "." is the current line, kept as typed
; (GW-BASIC: "EDIT ."); in a name it is a letter (A.B). Elsewhere it
; starts a number, and "." alone is 0, as GW-BASIC reads it.
@dot:   bit     DATAFLG
        bmi     @put
.if DIALECT = 4
        bit     cr_name
        bmi     @put
.endif
@number:
        jsr     crunch_num              ; (dialect 5: cr_item runs there,
                                        ; on its code or as typed)
        lda     #$7F                    ; a list of line numbers goes on
        trb     DATAFLG                 ; (GOTO &H10 keeps it, as GW-BASIC)
.if DIALECT = 4
        stz     cr_name
.endif
        jmp     @loop

; ---WHERE A NUMBER IS A LINE NUMBER------------------------------------
; As GW-BASIC's cruncher (DONUM, LINRES: GWMAIN.ASM 1189-1213, 1243-
; 1290, 1396-1409): after GOTO, GOSUB, THEN, ELSE, RESTORE, RESUME, RUN,
; LIST, RETURN, RENUM, DELETE, AUTO and ERL, and on through a
; list (ON n
; GOTO a,b; LIST a-b; IF ERL=100) until a word, a name or a ":"; spaces,
; strings, punctuation and the operators + - * / ^ \ > = < keep it.
; DATAFLG holds the state between bytes: bit 7 a number is a line
; number, bit 6 DATA's items, bit 5 after GO (GO TO, GO SUB; dialect 4
; only: dialect 5 crunches them to GOTO and GOSUB, @go). Dialect 4:
; cr_name bit 7: in a name, where digits and "." are its letters.
; @state: A = the byte just stored, not in DATA or a remark.
.if DIALECT = 5
; Dialect 5: no letter is stored by @put outside DATA and remarks (a name
; goes in whole at @name5), so after the
; spaces, strings and words what is left is punctuation (@op). A space
; or a string keeps DATAFLG as it is.
@state: cmp     #' '
        beq     @stdone
        cmp     #'"'
        beq     @stdone
        cmp     #$80
        bcs     @sttok
.else
@state: cmp     #' '
        beq     @spc
        cmp     #'"'
        beq     @spc
        cmp     #$80
        bcs     @sttok
        cmp     #'A'
        bcc     @punct
        cmp     #'Z'+1
        bcs     @punct
        cmp     #'S'                    ; SUB after GO
        bne     @stname
        lda     DATAFLG
        and     #$20
        beq     @stname
        lda     INBUF,x
        jsr     dialect_upper
        cmp     #'U'
        bne     @stname
        lda     INBUF+1,x
        jsr     dialect_upper
        cmp     #'B'
        bne     @stname
        jsr     o4_cpup                 ; U and B, upper case
        jsr     o4_cpup
        lda     #$80                    ; a line number follows
        sta     DATAFLG
        jmp     @loop
@stname: lda    #$80                    ; a name
        sta     cr_name
        stz     DATAFLG
        jmp     @loop
@spc:   stz     cr_name                 ; a space or a string ends a name
        jmp     @loop
@punct: bit     cr_name                 ; a digit or "." in a name
        bpl     @op
        cmp     #'.'
        beq     @stdone
        cmp     #'0'
        bcc     @op
        cmp     #'9'+1
        bcc     @stdone
@op:    stz     cr_name                 ; keeps bit 7 alone
.endif
.if DIALECT = 5
@op:
.endif
        lda     #$7F
        trb     DATAFLG
@stdone:
        jmp     @loop
@sttok:
.if DIALECT = 4
        stz     cr_name
        cmp     #TOKEN_PLUS             ; + - * / ^
        bcc     @word
        cmp     #TOKEN_PLUS+5
        bcc     @op
        cmp     #TOKEN_BACKSLASH        ; \ > = <
        bcc     @word
        cmp     #TOKEN_LESS+1
        bcc     @op
.else
        pha                             ; FLAG: lst_cls's class 0 among
        jsr     lst_cls                 ; the keywords is + - * / ^ \ > =
        cmp     #1                      ; < and ' (not here: @rem), the
        pla                             ; operators (C=0; PLA keeps C)
        bcc     @op
.endif
@word:  phx
        tax                             ; X = the word
.if DIALECT = 4
        lda     DATAFLG
        and     #$20
        beq     :+
        cpx     #TOKEN_TO               ; TO after GO is GOTO
        bne     :+
        ldx     #TOKEN_GOTO
:       lda     #$00
        cpx     #TOKEN_GO
        bne     :+
        lda     #$20
:       sta     DATAFLG
.else
        stz     DATAFLG                 ; (no GO token: @go)
.endif
        txa
        ldx     #crunch_lintoks_end-crunch_lintoks-1
:       cmp     crunch_lintoks,x
        beq     @wlin
        dex
        bpl     :-
        bra     @wend
@wlin:  lda     #$80
        tsb     DATAFLG
@wend:  plx
        jmp     @loop

; ---A LINE NUMBER: LINCON AND ITS 2 BYTES------------------------------
; Its digits, 0 to 65534 (a space ends them, as it ends every number).
; One past 65534, or with a fraction (10.5), or after a "." (.5), is no
; line number: it stays as typed (crunch_typed), and a statement that
; wants a line number finds digits there, a Syntax error (LINGET), as
; GW-BASIC's LINGET (GWMAIN.ASM 1985-1992) intends; after ERL it is a
; number. Spaces after it are kept (GW-BASIC's BAKSP).
@linum: lda     KBUF-5,y                ; .5 is no line number
        cmp     #'.'
        beq     @ltyped
        phx                             ; the first digit
        stz     INDEX
        stz     INDEX+1
@ld:    lda     INBUF,x
        sec
        sbc     #'0'
        cmp     #10
        bcs     @lend
        phx                             ; INDEX = INDEX * 10 + the digit;
        ldx     #INDEX                  ; C=1: past 65534
        jsr     o4_xln
        plx
        bcs     @lbig
        inx
        bra     @ld
@lend:  lda     INBUF,x
        cmp     #'.'
        beq     @lbig                   ; a fraction
        pla                             ; (the first digit's place)
        lda     #3
        jsr     cn_room
        lda     #LINCON
.if DIALECT = 5
        jsr     cr_put                  ; (its class: LS_VAR, as a digit's)
.else
        jsr     crunch_put
.endif
        lda     INDEX
        jsr     crunch_put
        lda     INDEX+1
        jsr     crunch_put
        jmp     @loop                   ; more may follow: ON n GOTO a,b
@lbig:  plx                             ; back to the first digit
@ltyped:
        jsr     crunch_typed
        jmp     @loop

; ---SEARCH THE KEYWORD NAMES FOR ONE STARTING AT X----------------------
; The one-byte list, then the functions; the first match wins. TXTPTR
; keeps where the name would start, STRNG2 the output place, EOLPNTR the
; name's place in its list, TOKBASE the name, TOKBASE_TOKEN which list
; ($FF: the functions).
; Dialect 5 reads as GW-BASIC 3.23's KRUNCH (GWMAIN.ASM 1068-1136, 1376-
; 1395). Only at a run's
; start, and a run starts after anything that is no name: the first
; keyword that matches, which counts only when no letter,
; digit or "." follows it (FN, and the keywords that end in "(", TAB( and
; SPC(, excepted; the keywords that start with no letter, + - * / ^ \ >
; = < ', never wait); otherwise, and when no keyword matches a run that
; starts with a letter, the whole run is one name (@name5): nothing
; inside it is searched. FORI=1TO9 so holds the name FORI and is a Syntax
; error when it runs; TOTAL is a name.
@search:
        scr_hold SC_TOK, TEMP3, 2, TEMP2, 1
        stx     TXTPTR
        sty     STRNG2
        lda     #<TOKEN_NAME_TABLE
        sta     TOKBASE
        lda     #>TOKEN_NAME_TABLE
        sta     TOKBASE+1
        stz     EOLPNTR
        stz     TOKBASE_TOKEN
@name:  ldy     #$00
@char:  lda     INBUF,x
        bmi     @skip                   ; bit 7 set: matches no name
        jsr     dialect_upper
        sec
        sbc     (TOKBASE),y
        beq     @same
        cmp     #$80
        beq     @found                  ; the name's last letter
@skip:  lda     (TOKBASE),y             ; to the end of this name
        bmi     @next
        iny
        bra     @skip
@same:  inx
        iny
        bra     @char
@next:  tya                             ; TOKBASE += Y + 1
        sec
        adc     TOKBASE
        sta     TOKBASE
        bcc     :+
        inc     TOKBASE+1
:       inc     EOLPNTR
        ldx     TXTPTR
        lda     (TOKBASE)
        bne     @name
        bit     TOKBASE_TOKEN           ; the end of a list
        bmi     @none
        dec     TOKBASE_TOKEN           ; on to the functions
        stz     EOLPNTR
        inc     TOKBASE
        bne     @name
        inc     TOKBASE+1
        bra     @name
@none:  ldy     STRNG2
.if DIALECT = 5
        lda     INBUF,x
        jsr     dialect_upper
        jsr     ISLETC
        bcs     @name5          ; no keyword: a name
.endif
        lda     INBUF,x
        bpl     @put2
        lda     #$7F
        bra     @put2
@found:
.if DIALECT = 5
        lda     (TOKBASE),y     ; its last character
        cmp     #'(' | $80
        beq     @take
        lda     (TOKBASE)       ; its first: a letter, or no rule
        jsr     ISLETC
        bcc     @take
        bit     TOKBASE_TOKEN
        bmi     :+              ; a function: never FN or GO
        lda     EOLPNTR
        cmp     #TOKEN_FN & $7F
        beq     @take
        cmp     #TOKEN_GO & $7F
        jeq     @go
:       lda     INBUF+1,x       ; what follows it
        jsr     dialect_upper
        jsr     is_namech       ; (var.s)
        bcc     @take
        ldx     TXTPTR          ; a name, from the run's start
        ldy     STRNG2
        bra     @name5
@take:
.endif
        ldy     STRNG2
        lda     EOLPNTR
        ora     #$80
        bit     TOKBASE_TOKEN
        bpl     @one
        pha                             ; a function: $FF, then its token
        lda     #$FF                    ; (which the tests after @put must
.if DIALECT = 5
        jsr     cr_put                  ; not see: it can equal DATA's or
.else
        jsr     crunch_put
.endif
        pla                             ; REM's)
        inx
        jsr     crunch_put
.if DIALECT = 4
        stz     cr_name
.endif
        stz     DATAFLG                 ; ERL: line numbers after it
        cmp     #TOKEN_ERL
        bne     @to_loop
        ror     DATAFLG                 ; (C=1 from the CMP: $80)
@to_loop:
        jmp     @loop
@one:   cmp     #TOKEN_ELSE
        beq     @colon
        cmp     #TOKEN_SQUOTE
        bne     @put2
@colon:                                 ; a hidden ":" before ELSE and '
.if DIALECT = 5
        jsr     cr_item                 ; (a space before ELSE may go; LIST
        stz     cr_ctx                  ; does not see the ":", but it ends
.endif                                  ; the clause words, as any ":")
        pha
        lda     #':'
        jsr     crunch_put
        pla
@put2:  jmp     @put

.if DIALECT = 5
; ---A NAME: NAMPFX, ITS BUCKET, ITS CHARACTERS (defines.s)------------
; From INBUF+X, its letters, digits and "." in upper case, any number
; of them (one over 40 is the Syntax error when it runs: var.s); the
; bucket is their sum AND $1F, written in the place kept for it once
; they are in. A name ends a list of line numbers, as a word does. The
; bucket's place is kept with cn_room first: the bucket may be 0, which
; crunch_put near the limit takes for the line's end. cn_code and cn_tmp
; (cn_room's) are free: crunch_num is not under way.
@name5: lda     #2
        jsr     cn_room
        lda     cr_last         ; what came before it, for cl_word
        pha
        lda     #NAMPFX
        jsr     cr_put          ; (cr_last = NAMPFX: an operand ends)
        pla
        jsr     cl_word         ; cr_cut: a clause word's end, or 0
        jsr     crunch_put      ; (its place)
        sty     cn_code
        stz     cn_tmp          ; the sum
@nc:    lda     INBUF,x
        jsr     dialect_upper
        jsr     is_namech
        bcc     @ne
        inx
        jsr     crunch_put      ; (A kept)
        clc
        adc     cn_tmp
        sta     cn_tmp
        cpx     cr_cut          ; (never 0 here: X is past a letter)
        bne     @nc
@ne:    phy
        ldy     cn_code
        lda     cn_tmp
        and     #$1F
        sta     KBUF-5,y
        ply
        stz     DATAFLG
        cpx     cr_cut          ; cl_word cut it here (a name's own end
        beq     @name5          ; never is a cut): the rest is a name
        jmp     @loop           ; of its own, its bucket its own

        ; GO TO and GO SUB, as GW-BASIC's KRUNCH (GWMAIN.ASM 1043-1060):
        ; GO, a space and any more, then TO with no letter, digit or "."
        ; after it (GW-BASIC 3.23 takes GO TO20 for names), or SUB, are
        ; the one token GOTO or GOSUB, and LIST shows them so; the spaces
        ; between go. Any number of spaces before SUB too
        ; (GW-BASIC 3.23 takes one). Anything else: GO
        ; is a name, as GW-BASIC has no GO keyword. The GO token is never
        ; stored in dialect 5. X ends at the word's last letter, as @take
        ; wants it.
@goname:
        ldx     TXTPTR          ; GO is a name, from the run's start
        ldy     STRNG2
        bra     @name5
@go:    lda     INBUF+1,x
        cmp     #' '
        bne     @goname
:       inx
        lda     INBUF+1,x
        cmp     #' '
        beq     :-
        jsr     dialect_upper
        cmp     #'T'
        beq     @gto
        ldy     #0
@gsub:  lda     INBUF+1,x
        jsr     dialect_upper
        cmp     o6_sub,y        ; "SUB"
        bne     @goname
        inx
        iny
        cpy     #3
        bne     @gsub
        lda     #TOKEN_GOSUB & $7F
        bra     @gtok
@gto:   lda     INBUF+2,x
        jsr     dialect_upper
        cmp     #'O'
        bne     @goname
        lda     INBUF+3,x
        jsr     dialect_upper
        jsr     is_namech
        bcs     @goname
        inx
        inx
        lda     #TOKEN_GOTO & $7F
@gtok:  sta     EOLPNTR
        jmp     @take
.endif

; cr_name — bit 7: the cruncher is in a name (PARSE_INPUT_LINE); in zero
; page (ram.s).

.if DIALECT = 5
; ---LIST'S SPACES, AND THE ONES THAT GO
; ------------------------------------------
; LIST puts a space between two items as GW-BASIC's does (LS_VAR), so a
; space typed in just such a place is one LIST will print again: it goes
; when the line is crunched, and the listing is what was typed. Only a
; single space goes: with two or more, the item before is no longer
; beside the next, so LIST adds none, and all are kept as typed.
; cr_item — called with A = the first byte of an item about to go in at
; Y (a keyword, a character, a function's $FF, NAMPFX, a number's code,
; or its first character when it stays as typed, a quote), by every
; place that stores one but the bytes inside a string or a remark and a
; number's or a name's own.
; cr_prev is the last item's first byte: its class after it is LIST's
; (lst_cls; 0 after FN, TAB( and SPC(, lst_aft). For a number kept as
; typed (crunch_typed) its last character, as LIST sees it. 0 after a
; byte of DATA's own of $80 or more (LIST prints it as it is, and puts
; no space beside it). A space sets cr_pend, the class before
; it, which a second space makes 0. The item after it looks only when
; cr_pend is not 0: when LIST puts a space between that class and its
; own (their sum carries, LS_KW), the space, the byte at Y-1, goes (Y
; one less). So most items cost a few compares.
; Also the clause words' state (cl_word): cr_ctx, set in OPEN, FIELD
; and NAME, ended by ":"; cr_last, the last item but spaces and the
; type suffixes $ % ! #, which leave it as it was (A$ ends an operand as
; A does; FIELD #1's # does not).
; A and X kept; Y one less when the space goes. A second call for the
; same item drops nothing more (cr_pend is 0 after the first): cn_dbl
; relies on it.
cr_item:
        cmp     #' '
        beq     @sp
        bit     DATAFLG
        bvc     @nd
        cmp     #$80
        bcc     @nd
        stz     cr_prev                 ; DATA's own byte: no class
        stz     cr_pend
        rts
@nd:    sta     cr_prev
        cmp     #':'
        bne     :+
        stz     cr_ctx
:       cmp     #TOKEN_OPEN
        beq     @ctx
        cmp     #TOKEN_FIELD
        beq     @ctx
        cmp     #TOKEN_NAME
        bne     :+
@ctx:   sta     cr_ctx                  ; (not 0)
:       cmp     #'!'                    ; ! " # $ %: only the quote is
        bcc     @last                   ; kept as cr_last
        cmp     #'%'+1
        bcs     @last
        cmp     #'"'
        bne     :+
@last:  sta     cr_last
:       bit     cr_pend                 ; FLAG: V=1 for LS_VAR and LS_KW
        bvs     @one
        rts
@one:   pha                             ; one space before it
        phx
        jsr     lst_cls
        clc
        adc     cr_pend
        bcc     :+
        dey                             ; it goes: LIST puts it back
:       stz     cr_pend
        plx
        pla
        rts
@sp:    phx
        ldx     #0
        lda     cr_prev
        cmp     #' '
        beq     :+                      ; a second space: none goes
        jsr     lst_aft
        beq     :+                      ; (A kept)
        jsr     lst_cls
        tax
:       stx     cr_pend
        plx
        lda     #' '
        sta     cr_prev
        rts

; cr_rem — after REM or ': REM's one space before an upper-case letter,
; a digit or "." goes (X past it), as cr_item's rule has it; LIST puts
; it back. The text after them is copied as it is, past cr_item. ' is
; no letter keyword: no space comes after it, and none goes.
cr_rem:
        lda     cr_prev
        cmp     #TOKEN_REM
        bne     :+
        lda     INBUF,x
        cmp     #' '
        bne     :+
        lda     INBUF+1,x
        jsr     is_namech
        bcc     :+
        inx
:       rts

; cl_word — the clause word that starts a name, cut off it:
; where
; OPEN, FIELD or NAME reads AS (after an operand: a name, a number, a
; string, ")"), or OPEN its mode (after FOR: OUTPUT, APPEND, RANDOM; and
; AS, which there is the Syntax error it is either way), and the name at
; INBUF+X starts with that word and a letter follows it, cr_cut = X past
; the word, where @name5 ends the name: the word is a name of its own,
; which match_word reads (file.s), and the rest another. Else cr_cut = 0.
; As GW-BASIC's SYNCHR reads the letters of the word and its PTRGET the
; rest: FIELD #1,10 ASA$ is AS and A$; OUTPUTASF is OUTPUT, AS and F.
; After AS an expression starts, so the rest, or the next name, is never
; cut (cr_last = 0): NAME "A" AS ASX$ names ASX$. A = cr_last before
; the name. X and Y kept.
cl_word:
        phy
        phx
        stz     cr_cut
        ldy     cr_ctx
        beq     @out
        ldy     #3                      ; after FOR: the modes, then AS
        cmp     #TOKEN_FOR
        beq     @try
        ldy     #0                      ; AS, after an operand
        cmp     #'"'
        beq     @try
        cmp     #')'
        beq     @try
        cmp     #'&'                    ; (a & number kept as typed:
        beq     @try                    ; &H10000, &O8; else its code)
        jsr     lst_cls
        cmp     #LS_VAR
        bne     @out
@try:   lda     o5_mw_offs-1,y          ; the word's letters (file.s: AS
        phy                             ; first, then the modes)
        tay
@cmp:   lda     INBUF,x
        jsr     dialect_upper
        cmp     mw_words,y
        bne     @no
        inx
        iny
        lda     mw_words,y
        bne     @cmp
        ply                             ; the word is there; X past it
        bne     :+                      ; (Z from the PLY: word 0 is AS)
        stz     cr_last                 ; AS: an expression follows
:       lda     INBUF,x
        jsr     dialect_upper
        jsr     ISLETC
        bcc     @out                    ; no letter follows (AS2, AS)
        stx     cr_cut
        bra     @out
@no:    ply
        plx
        phx
        dey
        bpl     @try
@out:   plx
        ply
        rts
.endif

.if DIALECT = 5
; cr_put — cr_item, then crunch_put: an item's first byte, A, stored.
cr_put:
        jsr     cr_item
.endif
; crunch_put — store A at KBUF[Y-4], Y+1. Line buffer overflow when a
; byte that is not the line's ending 0 would not fit in a program line.
crunch_put:
        iny
        sta     KBUF-5,y
        cpy     #$FF
        bcc     @rts
        cmp     #$01
        bcs     :+
@rts:   rts

; cn_room — Line buffer overflow unless A more bytes fit in a program
; line before its ending 0: a number's bytes may hold a 0, which
; crunch_put would take for the end. Y kept.
cn_room:
        sta     cn_tmp
        tya
        clc
        adc     cn_tmp
        bcc     :++
:
        jmp     line_lbo
:
        inc     a               ; $FF: no room for the 0
        beq     :--
        rts


; ----------------------------------------------------------------------------
; crunch_num — the number at INBUF+X (a digit, "." or "&") into KBUF at Y
; in binary, in GW-BASIC's forms (GWMAIN.ASM 1292-1350): read by FIN as
; program text, so a space ends it; an integer 0 to 32767 with no ".",
; exponent or "!" (DIGCON+n, INT1CON, INTCON); &H and &O as HEXCON and
; OCTCON; a double as GW-BASIC 3.23 has one (more than 7
; digits with no exponent, a D exponent or a "#": DBLCON); anything else
; a single (SNGCON). Returns X past it and Y past what went in. Every number FIN
; reads goes in binary: one too big as the largest there is (cr_ovf; crunch_line
; says Overflow). It stays as typed
; (crunch_typed) only when FIN can't read it (&H10000 Overflow,
; &O8 Syntax error: FIN's error, through ERROR or OVERFLOW, comes back
; here by crunch_unwind, with nothing printed and ERR as it was).
crunch_num:
        phy
        phx
        jsr     inbuf_set               ; TXTPTR at the number
        tsx
        stx     crunch_sp               ; FIN's error comes back to cn_fail
        jsr     CHRGOT                  ; (not a space)
        ldx     #0
        jsr     FIN
        stz     crunch_sp
        jsr     inbuf_x
        stx     cn_end
        lda     fin_type
        bmi     @sng
        beq     @dec
        cmp     #VT_DBL
        beq     @dbl
        clc                             ; &H 4, &O 3: HEXCON, OCTCON
        adc     #OCTCON-3
        tax
        lda     INDEX
        sta     cn_val
        lda     INDEX+1
        sta     cn_val+1
        bra     @emit
@dec:   lda     FAC                     ; 32768 or more: a single
        cmp     #$90
        bcs     @sng
        jsr     FITRND
        lda     FAC_LAST
        sta     cn_val
        ldx     FAC_LAST-1
        stx     cn_val+1
        bne     @int2
        cmp     #10
        bcs     @int1
        adc     #DIGCON                 ; 0 to 9: the code alone
        tax
        bra     @emit
@int1:  ldx     #INT1CON
        bra     @emit
@int2:  ldx     #INTCON
        bra     @emit
@sng:   ldx     #<cn_val
        ldy     #>cn_val
        jsr     STORE_FAC_AT_YX
        ldx     #SNGCON
        bra     @emit
@dbl:   ldx     #<cn_val
        ldy     #>cn_val
        jsr     dstore
        ldx     #DBLCON
@emit:  stx     cn_code                 ; X: the code; its length, the
        lda     cn_size-OCTCON,x        ; code and its bytes (cn_size),
        inc     a                       ; then cn_val, to cn_room's cn_tmp
        plx
        ply
        jsr     cn_room
        lda     cn_code
.if DIALECT = 5
        jsr     cr_put                  ; the code: LS_VAR, as LIST has it
.else                                   ; (&H1F too, so a space beside it
        jsr     crunch_put              ; and a keyword goes)
.endif
        ldx     #0
:       dec     cn_tmp
        beq     :+
        lda     cn_val,x
        jsr     crunch_put
        inx
        bra     :-
:       ldx     cn_end
        rts

; crunch_unwind — ERROR or OVERFLOW while FIN reads for the cruncher: back
; to the stack crunch_sp holds; nothing is printed and the number stays as
; typed.
crunch_unwind:
        ldx     crunch_sp
        txs
        stz     crunch_sp
        scr_kill fp_u, 23               ; (FIN's and the arithmetic's
                                        ; windows end)
.if DIALECT = 5
        stz     ovf_mode
.endif
cn_fail:
        plx
        ply
; crunch_typed — the number at INBUF+X into KBUF at Y as typed, upper
; case, as FIN would read it: & then H and hex digits, or O and digits,
; or digits; else digits and points, then E or D and digits, with a sign
; before them or none, or a "#" after the digits. Returns X
; and Y past it.
crunch_typed:
        lda     INBUF,x
.if DIALECT = 5
        jsr     cr_item                 ; its first character's class, as
        jsr     @typed                  ; LIST's (& has none)
        lda     KBUF-5,y                ; its last character: LIST takes
        sta     cr_prev                 ; each as an item of its own, so
        rts                             ; the class after it is that one's
@typed:                                 ; (1D2: LS_VAR; 1#: 0)
.endif
        cmp     #'&'
        bne     @dec
        jsr     @cp
        lda     INBUF,x
        jsr     dialect_upper
        cmp     #'O'
        beq     @oct
        cmp     #'H'
        bne     @digits
        jsr     @cp
@hex:   lda     INBUF,x
        jsr     is_hexdig       ; (float.s)
        bcs     @rts
        jsr     @cp
        bra     @hex
@oct:   jsr     @cp
        bra     @digits
@dec:   lda     INBUF,x
        cmp     #'.'
        beq     :+
        cmp     #'0'
        bcc     @exp
        cmp     #'9'+1
        bcs     @exp
:       jsr     @cp
        bra     @dec
@exp:   jsr     dialect_upper
        cmp     #'#'
        beq     @cp
        cmp     #'D'
        beq     @ecp
        cmp     #'E'
        bne     @rts
@ecp:   lda     INBUF+1,x
        cmp     #'+'
        beq     :+
        cmp     #'-'
        bne     :++
:       lda     INBUF+2,x
:       eor     #'0'
        cmp     #10
        bcs     @rts                    ; no digit: E or D starts a name
        jsr     @cp
        jsr     @cp
@digits:
        lda     INBUF,x
        eor     #'0'                    ; 0 to 9 for a digit (@cp reads
        cmp     #10                     ; INBUF again)
        bcs     @rts
        jsr     @cp
        bra     @digits
@rts:   rts
@cp:
; o4_cpup — INBUF+X, in upper case, into KBUF at Y; X and Y + 1.
o4_cpup:
        lda     INBUF,x
        jsr     dialect_upper
        inx
        jmp     crunch_put

; crunch_sp is in ram.s. cn_end, cn_code, cn_tmp and cn_val lie
; over numout's digits, dfo_d (numout.s), and after them (float.s num_u): the
; cruncher runs no FOUT, and they are dead once the number is in KBUF.
cn_end          = dfo_d         ; past the number, in INBUF
cn_code         = cn_end+1      ; its code
cn_tmp          = cn_code+1
cn_val          = cn_tmp+1      ; its bytes, BYTES_VAL
.if DIALECT = 5
; The cruncher's own (cr_item, cl_word), live through the whole line.
; The cn_ above never touch them, nor does FIN (the conversions'
; bytes, TS_END, float.s): both asserted.
cr_prev         = cn_val+BYTES_VAL
cr_pend         = cr_prev+1
cr_ctx          = cr_pend+1
cr_last         = cr_ctx+1
cr_cut          = cr_last+1
.assert cr_cut < num_u+NUM_U_LEN, error, "cr_ past num_u"
.assert cr_prev >= num_u+TS_END, error, "cr_ over FIN's numbers"
.else
.assert cn_val+BYTES_VAL <= num_u+NUM_U_LEN, error, "cn_ past num_u"
.endif

; ----------------------------------------------------------------------------
; cn_skip — Y past the bytes of the number whose code is A, the byte
; before (Y): a program walker reads a byte, steps Y over it, and calls
; this, which leaves any other byte alone. A and X are kept; C=1 when Y
; went past $FF (a scan's next page: text.s scn_next), else C=0.
; ----------------------------------------------------------------------------
cn_skip:
        cmp     #OCTCON
        bcc     @no
        cmp     #CON_LAST+1
        bcs     @no
        phx
        tax
        tya
        clc
        adc     cn_size-OCTCON,x
        tay
        txa
        plx
        rts                             ; C=1: Y went past $FF
@no:    clc
        rts
cn_size:        ; the bytes after each code, OCTCON to CON_LAST
.if DIALECT = 5
        .byte   2, 2, 2, 2, 1, 1                ; OCTCON to NAMPFX ($10):
                                                ; a name's bucket byte
.else
        .byte   2, 2, 2, 2, 1, 0                ; OCTCON to $10
.endif
cn_nul: .byte   0                               ; DIGCON: 0 to 9 (cn_nul:
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0       ; auto_prompt's empty text)
        .assert cn_nul = cn_size + DIGCON - OCTCON, error, "cn_nul"
        .byte   0, 2, 4                         ; $1B, INTCON, SNGCON
        .byte   0, 8                            ; $1E, DBLCON
        .assert * - cn_size = CON_LAST + 1 - OCTCON, error, "cn_size: one per code"

; NUMGET — CHRGET that does not skip a space: the rest of a name, and a
; number in program text, end at one.
; NUMGOT: the byte at TXTPTR so. A and the flags as CHRGET's:
; Z=1 for a 0 or ":", C=0 for a digit. X and Y kept.
NUMGET:
        inc     TXTPTR
        bne     NUMGOT
        jsr     chr_page                ; on to the next page (text.s)
NUMGOT:
        lda     (TXTPTR)
        cmp     #':'
        bcs     @rts
        sec
        sbc     #'0'
        sec
        sbc     #$D0
@rts:   rts

; ----------------------------------------------------------------------------
; SEARCH FOR LINE
;
; (LINNUM) = LINE # TO FIND
; IF NOT FOUND:  CARRY = 0
;    LOWTR POINTS AT NEXT LINE
; IF FOUND:      CARRY = 1
;    LOWTR POINTS AT LINE
; FL1: FROM THE LINE AT A (LOW), X (PAGE).
; fl_walk: the same, with SCN already page LOWTR+1's frame (SCNPG the
; same page): GOTO's, from its scan to the line's end.
; LOWTR is a 64 KB address. Each line's header is read through SCN, its
; page's frame, looked up only when the walk reaches a new page; a header
; that crosses a page is read by hdr_rd (text.s). LOWTR+1 is the page SCN
; holds while the walk is on it (and SCNPG the same). A, X and Y
; changed.
; ----------------------------------------------------------------------------
FNDLIN:
        lda     #<(TXTTAB+1)
        ldx     #>(TXTTAB+1)
FL1:
        stz     LOWTR+1                 ; no page looked up yet (page 0
                                        ; holds no line)
fl_walk:
L2502:
        sta     LOWTR
        tay
        cpx     LOWTR+1
        bne     fl_pg
fl_same:
        cpy     #$FD                    ; the header on this page: LOWTR
        bcs     fl_far                  ; low $FC or less
        iny
        lda     (SCN),y
        beq     L251F
        iny
        iny
        lda     LINNUM+1
        cmp     (SCN),y
        bcc     L2520
        beq     L250D
        dey
        bne     L2516                   ; (always: Y is 2 or more)
L250D:
        lda     LINNUM
        dey
        cmp     (SCN),y
        bcc     L2520
        beq     L2520
L2516:
        dey
        lda     (SCN),y
        tax
        dey
        lda     (SCN),y
        bcs     L2502
L251F:
        clc
L2520:
        rts
fl_pg:  stx     LOWTR+1                 ; a new page: SCN at its frame
        txa
        jsr     scn_at                  ; (Y kept; X = the page still)
        bra     fl_same
fl_far: jsr     lowtr_hdr               ; a header that crosses a page
        beq     L251F
        lda     LINNUM+1
        cmp     ln_h+3
        bcc     L2520
        bne     :+
        lda     LINNUM
        cmp     ln_h+2
        bcc     L2520
        beq     L2520
:       ldy     SCNPG                   ; SCN holds the header's last page
        sty     LOWTR+1                 ; (hdr_rd): a next line there
        lda     ln_h                    ; needs no lookup
        ldx     ln_h+1
        bra     L2502

; The words a line number follows (GW-BASIC's LINRES; EDIT and LLIST are
; not here). After FNDLIN, not before it, for speed: see msbasic.s on
; where code sits.
crunch_lintoks:
        .byte   TOKEN_GOTO, TOKEN_GOSUB, TOKEN_THEN, TOKEN_ELSE
        .byte   TOKEN_RESTORE, TOKEN_RESUME, TOKEN_RUN, TOKEN_LIST
        .byte   TOKEN_RETURN, TOKEN_RENUM, TOKEN_DELETE
        .byte   TOKEN_AUTO
crunch_lintoks_end:

; ----------------------------------------------------------------------------
; "NEW" STATEMENT
; ----------------------------------------------------------------------------
NEW:
        bne     L2520
SCRTCH:
        jsr     TROFF                   ; NEW turns the trace off (Altair
                                        ; 4.0 manual, TRON)
        stz     auto_on                 ; and AUTO (GW-BASIC's SCRTCH)
        jsr     g_new                   ; back to the console (gfx.s), but
                                        ; CHAIN keeps the screen
        jsr     prog_empty
; ----------------------------------------------------------------------------
SETPTRS:
        jsr     STXTPT
        bra     CLEARC
; setptrs_edit — SETPTRS for a program edit: a close that fails is
; raised at L2351, once the edit is whole, not part-way through it.
; LOWTR is kept (nothing in SETPTRS or CLEARC writes it: var_clear
; keeps it round its moves), and so are LINNUM, EOLPNTR and TXTEND:
; NUMBERED_LINE and DELETE move the lines after it.
setptrs_edit:
        lda     #1
        sta     clr_keep
        bra     SETPTRS

; ----------------------------------------------------------------------------
; "CLEAR" STATEMENT: CLEAR alone. GW-BASIC's CLEAR [n][,[m][,k]] sets
; sizes this BASIC does not have, so a program that gives them must be
; changed when it is ported.
; ----------------------------------------------------------------------------
CLEAR:
        beq     CLEARC
        jmp     SYNERR          ; any argument: there is nothing to set it
                                ; to (no string space size, memory top or
                                ; stack size here), so it is a Syntax error
                                ; in both dialects
CLEARC:
        jsr     seg_xram                ; DEF SEG: XRAM (misc2.s)
        jsr     ev_init                 ; every event trap off (events.s;
                                        ; GW-BASIC's CLEARC calls INITRP)
        stz     TRAPPTR+1               ; as GW-BASIC's CLEARC: no trap,
        stz     ONEFLG                  ; no handler, ERL = 0; ERR stays
        stz     ERRLIN
        stz     ERRLIN+1
        ldx     #TEMPST                 ; the temporaries die (gc.s; then
        jsr     tmp_drop                ; sp_clear, but for CHAIN's)
        lda     lsav_chain              ; CHAIN reads its file: its
        bne     @kept                   ; variables, strings and DEF table
                                        ; stay (chain.s), as do the files
        jsr     snd_drop                ; no sound (sound.s)
        jsr     sp_clear                ; no strings, no variables (var.s:
        jsr     var_clear               ; the regions after the program's
                                        ; text), so closing a random file
        jsr     close_all_files         ; moves only the buffers above it
        ldx     #DEFTBL_END-DEFTBL-1 ; every letter single precision
:       stz     DEFTBL,x        ; again, and OPTION BASE 0
                                ; (opt_seen, var.s; GW-BASIC's CLEARC)
        dex
        bpl     :-
        stz     opt_base
@kept:  jsr     RESTORE_ALL             ; (RND is never set back here:
                                        ; seeded once, at start-up, init.s)
        lda     #0                      ; self-modified: clr_keep (file.s).
clr_keep = * - 1                        ; A close that failed: raised now,
        stz     clr_keep                ; or for an edit at L2351
        bne     STKINI
        jsr     close_raise
; ----------------------------------------------------------------------------
STKINI:
        ply                       ; Y = return-low (was pla; tay)
        pla                       ; A = return-high
        ldx     #STACK_TOP
        txs
        pha                       ; push return-high
        phy                       ; push return-low (was tya; pha)
        stz     OLDTEXTH
; The rest of STKINI, without the stack and CONT (ERROR).
stk_clean:
        ldx     #TEMPST                 ; (gc.s: their strings die)
        jsr     tmp_drop
        stz     FNSTK
        stz     fn_cur
        stz     val_end+1
        stz     SUBFLG
        stz     input_fin_sp      ; no INPUT is parsing a reply now
.if DIALECT = 5
        stz     ovf_mode          ; every overflow message prints again
.endif
L256A:
        rts

; ----------------------------------------------------------------------------
; SET TXTPTR TO BEGINNING OF PROGRAM
; ----------------------------------------------------------------------------
STXTPT:
        lda     #<TXTTAB
        ldy     #>TXTTAB
        jmp     txt_set

; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; "LIST" STATEMENT
; ----------------------------------------------------------------------------
; LIST alone lists it all, LIST n just line n (0 too), LIST n- from n to
; the end, LIST -m and LIST n-m to m (Altair 4.0 manual, LIST; GW-
; BASIC's SCNLIN, GWMAIN.ASM 838-866). Then BASIC goes back to Ok, from
; a program too: the rest of the line does not run, and after a program
; CONT can't continue (list_stop; GW-BASIC's LIST ends at STPRDY,
; GWLIST.ASM 323, and the 6502 releases' at RESTART).
; Both dialects also take LIST [range],file$ (GW-BASIC's LIST, GWLIST.ASM
; 279-294): the listing goes to the file, as SAVE writes it, and then
; to Ok; a "," with nothing after it is Missing operand, and what
; follows the name is not read, as GW-BASIC 3.23 has it.
; LIST is an overlay (overlay.s, group OVB): its code here and its loop
; (list_whole to L25E5) are in XRAM, copied to the window to run.
.segment "OVB"
ov_list:
        jsr     list_scan
        beq     @list                   ; no file
        jsr     CHRGET                  ; past the ","
        bne     :+
        jmp     MOERR                   ; eval.s: Missing operand
:       lda     LOWTR                   ; the first line and the last
        pha                             ; number outlive the name
        lda     LOWTR+1
        pha
        lda     LINNUM
        pha
        lda     LINNUM+1
        pha
        jsr     fs_eval                 ; the name (file.s)
        jsr     lsav_open               ; (which frees it)
        pla
        sta     LINNUM+1
        pla
        sta     LINNUM
        pla
        sta     LOWTR+1
        pla
        sta     LOWTR
        jsr     L25A6
        jsr     lsav_close
        bra     list_stop
@list:
        jsr     L25A6
; list_stop — back to Ok, as after END (LIST, RENUM; SAVE ,A in dialect
; 5). prog_stop: the same, without the Ok, for the caller to go on to
; the prompt (AUTO, MERGE). From a program CONT can't continue; a typed
; line leaves it as it was (GW-BASIC 3.23). The stack goes back to where
; the statement started, so its caller goes; FOR and GOSUB stay.
; list_stop is OVB's (RENUM, in OVC, has its own copy: typed.s); L2701
; gives the window back (overlay.s ov_give).
list_stop:
        jsr     prog_stop
        clc
        jmp     L2701
; prog_stop is OVB's (list_stop, MERGE, AUTO); RENUM (OVC) has it
; inline (typed.s).
prog_stop:
        jsr     ev_typed                ; (events.s)
        beq     :+
        stz     OLDTEXTH
        jsr     tty_flush               ; a program's keys go
:       ply                             ; this call's return
        pla
        ldx     SAVSTK
        txs
        pha
        phy
        rts

        .include "lscan.inc"            ; list_scan (OVB's copy)

; list_whole — list every line (SAVE). With LIST's loop, OVB's.
list_whole:
        jsr     list_all
L25A6:
        PAGER_ARM                       ; arms --More-- (macros.s: gates on
                                        ; direct mode, out_fd == tty,
                                        ; terminal dims). Placed
                                        ; AFTER LIST's arg-dispatch
                                        ; (list_scan). Matching disarm: at
                                        ; RESTART (after QT_OK), so the
                                        ; trailing CR/LF still flow through
                                        ; the pager's row counter.
; From the line at LOWTRX (a 64 KB address), each line in turn: its
; header is read (hdr_rd), and then the line is listed into INBUF
; (list_buf), which is free while a statement runs, and printed from
; there: one write for the text, one for the line's end. LOWTRX points at
; the line in RAM till then; lst_at keeps its 64 KB address.
        lda     LOWTRX
        ldx     LOWTRX+1
L25A6L:
        sta     lst_at
        stx     lst_at+1
        jsr     hdr_rd
        lda     ln_h+1
        beq     L25E5
        jsr     ISCNTC
        ldx     ln_h+2
        lda     ln_h+3
        cmp     LINNUM+1
        bne     L25C1
        cpx     LINNUM
        beq     L25C3
L25C1:
        bcs     L25E5
; ---LIST ONE LINE----------------
; LSTATE says how the bytes are read: $00 as tokens, $20 in DATA's items
; (to the next ":"), $40 in a string (bit 6, also in DATA), $80 after
; REM or ' (the rest of the line). Outside tokens the bytes are printed
; as they were typed, so a string's bytes with bit 7 set stay text. A
; number in binary is printed as GW-BASIC lists it (list_num).
; The hidden ":" before ELSE or ' is left out.
L25C3:
        stx     dot                     ; the line listed is the current
        sta     dot+1                   ; line (GWLIST.ASM 331)
        lda     lst_at
        ldx     lst_at+1
        jsr     list_buf
        ldx     #<INBUF
        lda     inbuf_off
        jsr     buf_prt                 ; one write per line; POSX not 0 till
        jsr     CRDO                    ; the end, so a Break starts a new line
        ldy     #1                      ; the next line (its link: not 0
        lda     (LOWTRX),y              ; here)
        tax
        lda     (LOWTRX)
        bra     L25A6L                  ; per-line loop top; skip PAGER_ARM
                                        ; which is one-shot per LIST and lives
                                        ; in the L25A6 entry prologue.
L25E5:
        jmp     ln_free                 ; the line's pins and any borrowed
                                        ; frame go (text.s)
.segment "CODE"

; ----------------------------------------------------------------------------
; list_line — print one line as LIST shows it: its number X (low) and A
; (high), a space, then its
; crunched text from (LOWTRX),4 to the 0, with
; no line ending. The current line and Ctrl-C are left to the caller, so
; list_len can measure any line with it.
; ----------------------------------------------------------------------------
list_line:
        ldy     #3
        sty     FORPNT
        stz     LSTATE
.if DIALECT = 5
        stz     lst_ta                  ; a line starts with no space
.endif
        jsr     LINPRTNS
        lda     #$20
L25CA:
        ldy     FORPNT
        and     #$7F
L25CE:
        jsr     OUTDO
L25D1:
        iny
        beq     @rts
        lda     (LOWTRX),y
        bne     L25E8
@rts:   rts
L25E8:
        ldx     LSTATE
.if DIALECT = 5
        ; LIST's spaces (LS_VAR): outside strings, DATA's items and
        ; remarks. lst_ta is the item before: LS_KW after a keyword
        ; whose name starts with a letter, 0 after any other keyword,
        ; else that item's first byte (a character, a number's code, a
        ; name's prefix: all under $80), whose class lst_cls finds only
        ; when a keyword follows it (@tok). Inside strings, DATA's items
        ; and remarks nothing is kept: only the first byte after DATA or
        ; REM can want a space (lst_tok), and lst_ta is 0 from there on:
        ; GW-BASIC's result, since a keyword comes after such text only
        ; past a ":" or a quote, whose class is 0 anyway (a string's
        ; opening quote stays in lst_ta: the same class as its closing).
        ; A ":" is kept only once it is known to show (@nc): the hidden
        ; one before ELSE is no item.
        bne     @go                     ; FLAG: N, Z from the LDX
        cmp     #$80                    ; (a keyword: @tok)
        bcs     @go
        cmp     #':'
        beq     @x0
        ldx     lst_ta
        sta     lst_ta                  ; (STA keeps N from the LDX)
        bpl     @x0                     ; no keyword before: no space
        pha                             ; after LS_KW (most keywords: the
        jsr     lst_cls                 ; space typed there is gone), a
        beq     :+                      ; space before LS_VAR (a byte
        lda     #' '                    ; under $80 is LS_VAR or 0)
        jsr     OUTDO                   ; (Y kept)
:       pla
@x0:    ldx     #0                      ; (LSTATE; N=0)
@go:
.endif
        bmi     L25CE                   ; a remark: as typed
        cmp     #'"'
        bne     @nq
        pha
        txa
        eor     #$40
        sta     LSTATE
        pla
        bra     L25CE
@nq:    cpx     #$40
        bcs     L25CE                   ; in a string
        cmp     #OCTCON
        bcc     :+
        cmp     #CON_LAST+1
        bcc     list_num                ; a number in binary
:       cmp     #':'
        bne     @nc
        stz     LSTATE                  ; DATA's items end
        iny
        lda     (LOWTRX),y
        dey
        cmp     #TOKEN_ELSE
        beq     L25D1                   ; hidden
        cmp     #TOKEN_SQUOTE
        beq     L25D1
        lda     #':'
.if DIALECT = 5
        sta     lst_ta
.endif
        bra     L25CE
@nc:    cpx     #$20
        beq     L25CE                   ; in DATA's items
        cmp     #$80
        bcc     L25CE
        ldx     #$80                    ; a token: is it REM, ' or DATA?
        cmp     #TOKEN_REM
        beq     @st
        cmp     #TOKEN_SQUOTE
        beq     @st
        ldx     #$20
        cmp     #TOKEN_DATA
        bne     @tok
@st:    stx     LSTATE
@tok:
.if DIALECT = 5
        ; A keyword: a space first when LIST puts one between the item
        ; before (lst_ta) and it; then lst_ta = its class. A keyword's
        ; class is LS_KW or 0 (an operator: no space either side of it);
        ; LS_KW wants a space after LS_VAR or LS_KW, that is after any
        ; class but 0.
        pha
        jsr     lst_cls
        beq     @spd                    ; FLAG: Z from lst_cls's last LDA
        lda     lst_ta                  ; (A = 0 there, for lst_ta)
        bmi     @sp                     ; LS_KW
        jsr     lst_cls                 ; an item's first byte, or 0
        beq     @spk
@sp:    lda     #' '
        jsr     OUTDO                   ; (Y kept)
@spk:   lda     #LS_KW
@spd:   sta     lst_ta
        pla
.endif
        cmp     #$FF                    ; C=1: a function, its token
        bcc     :+                      ; follows
        iny
        lda     (LOWTRX),y
:       sty     FORPNT
.if DIALECT = 5
        jsr     lst_tok                 ; the keyword, as LIST shows it
        jmp     lst_ny
.else
        jsr     token_name
@name:  lda     (INDEX)
        bmi     L25CA                   ; the last letter
        jsr     OUTDO
        jsr     o4_incidx
        bra     @name
.endif

; list_num — list_line's number in binary, code A at (LOWTRX),Y, as
; GW-BASIC's LIST shows it (GWLIST.ASM, NUMLIN): a line number or an
; integer in decimal with no leading zeros; &H and &O with their digits
; in that base (&HFF, &O17); a single or a double with the fewest digits
; that read back the same, and the "!" or "#" it needs to read back as its
; type (num_list: 100!, 3.141593, 1.5#, 1D+17). A line
; pointer (PTRCON, defines.s) is listed as its line's number (@ptr).
list_num:
        sta     num_nx                  ; the code (@pct)
        cmp     #PTRCON
        jeq     @ptr
.if DIALECT = 5
        cmp     #NAMPFX                 ; a name: its prefix and bucket
        bne     @nnam                   ; print nothing, its letters are
        iny                             ; printed here, at once (lst_ta
@nlet:  iny                             ; is LS_VAR: none wants a space)
        lda     (LOWTRX),y
        jsr     is_namech
        bcc     @nend
        jsr     OUTDO
        bra     @nlet
@nend:  dey                             ; the byte after it, as any
        jmp     L25D1
@nnam:
.endif
        ldx     #VT_DBL
        cmp     #DBLCON
        beq     @to_flt
        ldx     #0
        cmp     #SNGCON
        bne     @past_flt
@to_flt:
        jmp     @flt
@past_flt:
        cmp     #INTCON
        beq     @two
        cmp     #DIGCON
        bcs     @digit
        cmp     #INT1CON
        beq     @one
        cmp     #LINCON
        beq     @two
        ldx     #'H'                    ; &H or &O: the 16 bits, unsigned
        cmp     #HEXCON
        beq     :+
        ldx     #'O'
:       phx
        lda     #'&'
        jsr     OUTDO
        pla
        pha
        jsr     OUTDO
        iny
        lda     (LOWTRX),y
        sta     FAC_LAST
        iny
        lda     (LOWTRX),y
        sta     FAC_LAST-1
        sty     FORPNT
        iny
        jsr     lst_on
        lda     #$80                    ; (no mark may follow it: @str)
        sta     no_form
        pla
        ldy     #4                      ; bits a digit
        cmp     #'H'
        beq     :+
        dey
:       jsr     fout_16
        lda     #<FOUTBUF
        ldy     #>FOUTBUF
        bra     @str
@digit: sbc     #<(DIGCON-'0')           ; C=1: "0" to "9"
        sty     FORPNT
        jsr     OUTDO
        bra     @pct
@two:   iny
        lda     (LOWTRX),y
        tax
        iny
        lda     (LOWTRX),y
        bra     @dec
@one:   iny
        lda     (LOWTRX),y
        tax
        lda     #0
@dec:   sty     FORPNT                  ; X low, A high
@decp:  jsr     LINPRTNS
@pct:   lda     num_nx                  ; an integer, not a line number, gets a
        cmp     #INT1CON                ; "%" when what follows would read on
        bcc     lst_ny                  ; (5%E3)
        ldy     FORPNT
        iny
        jsr     lst_on
        bpl     lst_ny
        lda     #'%'
        jsr     OUTDO
        bra     lst_ny
@ptr:   iny                             ; the pointer, then its line's
        lda     (LOWTRX),y              ; number from the header (ptr_num;
        pha                             ; the line listed is pinned or
        iny                             ; copied, ln_ram, with a frame left
        lda     (LOWTRX),y              ; free for this lookup)
        tax
        pla
        sty     FORPNT
        jsr     ptr_num
        ldx     ln_h+2
        lda     ln_h+3
        bra     @decp
@flt:   stx     VALTYP                  ; its bytes, from (LOWTRX),Y+1
        sty     FORPNT
        tya
        sec
        adc     LOWTRX
        pha
        lda     LOWTRX+1
        adc     #0
        tay
        pla
        cpx     #0
        beq     :+
        jsr     dload_fac
        lda     #BYTES_DBL
        bra     @len
:       jsr     LOAD_FAC_FROM_YA
        lda     #BYTES_FP
@len:   clc                             ; FORPNT at its last byte
        adc     FORPNT
        sta     FORPNT
        tay                             ; past them: would it read on?
        iny
        jsr     lst_on
        jsr     num_list
@str:   jsr     STROUT
        bit     no_form                 ; after an exponent, or &H or &O, a
        bpl     lst_ny                  ; space before a number: 1E+11 5,
        bit     num_nx                  ; not 1E+115
        bvc     lst_ny
        lda     #' '
        jsr     OUTDO
lst_ny: ldy     FORPNT
        jmp     L25D1

; lst_on — num_nx bit 7 (and N) set when the item at (LOWTRX),Y, straight
; after a number, would be read as part of it, so that the number keeps its
; mark: another number (5%2; not &H or &O), with bit 6 set too; a name that
; FIN would take for an exponent, E or D and a digit (5%E3), or E or D alone
; with + or - and a number after it (5%E+3). A and Y lost.
lst_on: stz     num_nx
        jsr     @num
        bcc     @two
.if DIALECT = 5
        cmp     #NAMPFX
        bne     :+
        iny
        iny
        lda     (LOWTRX),y
:
.endif
        cmp     #'D'
        beq     @exp
        cmp     #'E'
        beq     @exp
@no:    lda     #0
        rts
@exp:   iny
        lda     (LOWTRX),y
        cmp     #TOKEN_PLUS
        beq     @sign
        cmp     #TOKEN_MINUS
        beq     @sign
        eor     #'0'
        cmp     #10
        bra     @if
@sign:  iny
        jsr     @num
@if:    bcs     @no
        bra     @one
@two:   sec                             ; a number: bit 6 too
        ror     num_nx
@one:   sec
        ror     num_nx                  ; (N from this)
        rts
; A = the byte at (LOWTRX),Y; C=0: a number's code.
@num:   lda     (LOWTRX),y
        cmp     #INT1CON                ; (NAMPFX is the next)
        beq     @yes
        cmp     #DIGCON
        bcc     @none
        cmp     #DBLCON+1
        rts
@none:  sec
        rts
@yes:   clc
        rts

.if DIALECT = 5
; LIST's spaces (dialect 5),
; as GW-BASIC 3.23's LIST puts them (GWLIST.ASM 404-470, 548-660,
; its TEMPA): each item has a class (lst_cls): a name, a number, an
; upper-case letter, a digit or "." is LS_VAR; a keyword whose name
; starts with a letter (a function too) is LS_KW; anything else, a space
; too, is 0. A space goes between two items when a keyword stands
; beside a name or another keyword: after LS_KW before LS_VAR or LS_KW,
; and after LS_VAR before LS_KW. FN, TAB( and SPC( have their class
; before them but 0 after (lst_aft). ?A lists as PRINT A, IF X>1GOTO 30
; as IF X>1 GOTO 30; X$THEN, (X)THEN and "A"AND stay as they are. The
; cruncher drops a single space typed where LIST puts one (cr_item).
LS_VAR          = $40                   ; FLAG: bit 6 set in LS_VAR and
                                        ; LS_KW (cr_item's BIT/BVS)
LS_KW           = $C0                   ; FLAG: the one negative value
                                        ; lst_ta holds (list_line's BPL
                                        ; and BMI, lst_tok's BIT: an
                                        ; item's byte is under $80)
                                        ; FLAG: chosen so that a class
                                        ; plus the one before it carries
                                        ; exactly when a space goes
                                        ; between them (cr_item; list_line
                                        ; tests the same in its own way):
                                        ; $40+$40 does not

; lst_tok — list_line's keyword: A the token, C=1 a function, its last
; byte at (LOWTRX),FORPNT (list_line's @tok has put the space before
; it). Its name is printed.
; X and Y lost.
lst_tok:
        tax                             ; X: the token, 0 for a function
        bcc     :+                      ; (TAX keeps C for token_name)
        ldx     #0
:       jsr     token_name              ; (X kept)
        txa
        jsr     lst_aft
        bne     @name
        stz     lst_ta                  ; FN, TAB(, SPC(: none after them
@name:  lda     (INDEX)                 ; the name, its last letter with
        bmi     @last                   ; bit 7 set
        jsr     OUTDO
        jsr     o4_incidx
        bra     @name
@last:  and     #$7F
        jsr     OUTDO
        bit     lst_ta                  ; DATA and REM (LS_KW, and LSTATE
        bpl     @rts                    ; set): a space before their text
        lda     LSTATE                  ; if its first byte under $80
        beq     @rts                    ; starts with a letter, a digit or
        stz     lst_ta                  ; "." (bytes of $80 or more have
        ldy     FORPNT                  ; no class, GW-BASIC)
@peek:  iny
        lda     (LOWTRX),y
        beq     @rts
        cmp     #$80
        bcs     @peek
        jsr     lst_cls
        beq     @rts
        lda     #' '
        jmp     OUTDO
@rts:   rts

; lst_aft — Z=1 when A is FN, TAB( or SPC(: their class after them is
; 0 (GW-BASIC: FN's name and TAB('s "(" follow with no space). A kept.
; Below TAB( (every statement, a character) it is done at once.
lst_aft:
        cmp     #TOKEN_TAB
        bcc     :+                      ; (Z=0)
        beq     :+
        cmp     #TOKEN_FN
        beq     :+
        cmp     #TOKEN_SPC
:       rts
.assert TOKEN_TAB < TOKEN_FN && TOKEN_TAB < TOKEN_SPC, error, "lst_aft"

; lst_cls — A = the class of byte A (above): LS_VAR for a number's code
; or a name's prefix (below $20 but not 0) and for an upper-case letter,
; a digit or "."; LS_KW for a function ($FF) and a one-byte keyword
; whose name starts with a letter (all but ' + - * / ^ \ > = <, the
; ranges the cruncher's @sttok knows); else 0. X and Y kept. FLAG: it
; ends with the LDA of its result, so Z=1 for 0 (lst_tok's peek,
; list_line's after-keyword test and @tok); the
; cruncher's @sttok counts on its 0 among keywords being just those
; operators (and ').
lst_cls:
        cmp     #$80
        bcs     @tok
        cmp     #'0'                    ; (is_namech's test, inline: LIST
        bcs     @hi                     ; and the cruncher run it a lot)
        cmp     #'.'
        beq     @var
        cmp     #$20
        bcs     @no                     ; punctuation
        cmp     #1                      ; a code; 0, the line's end, none
        bcc     @no
@var:   lda     #LS_VAR
        rts
@hi:    cmp     #'9'+1
        bcc     @var
        cmp     #'A'
        bcc     @no
        cmp     #'Z'+1
        bcc     @var
        bra     @no
@tok:   cmp     #TOKEN_SQUOTE
        beq     @no
        cmp     #TOKEN_PLUS
        bcc     @kw
        cmp     #TOKEN_PLUS+5
        bcc     @no
        cmp     #TOKEN_BACKSLASH
        bcc     @kw
        cmp     #TOKEN_LESS+1
        bcs     @kw
@no:    lda     #0
        rts
@kw:    lda     #LS_KW
        rts

.endif

; ----------------------------------------------------------------------------
; list_buf — the line at the 64 KB address A (low), X (page), as LIST
; shows it, into INBUF (chrout_buf, tabcomp.s): inbuf_off its length, at
; most LINE_MAX; LOWTRX the line in RAM (ln_ram: the caller's ln_free).
; LIST, SAVE and tab completion.
; list_bufn: the same for line number X (low) and A (high), its text at
; (LOWTRX),4 already (AUTO's prompt number: auto_prompt).
; list_len — list_cnt = how many characters list_line prints for line X
; (low) and A (high) with its text at (LOWTRX),4, plus 255-LINE_MAX: LIST's
; own printer, counted, not printed. So list_cnt+1 is not 0 just when the
; line lists in more than LINE_MAX characters (kbuf_fits, RENUM).
; Both: CHROUT goes there while list_line runs, then back to chrout_fd.
; ----------------------------------------------------------------------------
list_buf:
        jsr     ln_ram                  ; (its header in ln_h)
        ldx     ln_h+2
        lda     ln_h+3
list_bufn:
        stz     inbuf_off
        ldy     #<chrout_buf
        sty     chrout_vec
        ldy     #>chrout_buf
        bra     list_to
list_len:
        ldy     #255-LINE_MAX           ; (X and A: the line number)
        sty     list_cnt
        stz     list_cnt+1
        ldy     #<list_count
        sty     chrout_vec
        ldy     #>list_count
list_to:
        sty     chrout_vec+1
        scr_take SC_LIST, TEMP3, 2, TEMP2, 1
        jsr     list_line
        scr_drop SC_LIST, TEMP3, 2, TEMP2, 1
chrout_reset:
        lda     #<chrout_fd
        sta     chrout_vec
        lda     #>chrout_fd
        sta     chrout_vec+1
        rts
list_count:
        inc     list_cnt                ; A, X and Y kept, as chrout_fd
        bne     :+
        inc     list_cnt+1
:       rts

; ----------------------------------------------------------------------------
; kbuf_fits — a numbered line, crunched in KBUF, whose listing would be
; longer than LINE_MAX characters is refused with Line buffer overflow:
; the line editor and LOAD read no longer line, so SAVE
; would write one that could not be read back. As RENUM measures its
; lines.
; ----------------------------------------------------------------------------
kbuf_fits:
        lda     #<(KBUF-4)              ; the text at KBUF, as at (LOWTRX),4
        sta     LOWTRX
        lda     #>(KBUF-4)
        sta     LOWTRX+1
        ldx     LINNUM
        lda     LINNUM+1
        jsr     list_len
        lda     list_cnt+1
        jne     line_lbo
        rts

; ----------------------------------------------------------------------------
; token_name — INDEX = the name of the token whose last byte is A: a
; function's (the byte after $FF) when C=1, else a one-byte token's.
; X kept, Y lost; N and Z are X's (the PLX). FLAG: file.s's match_word
; passes that C from its CMP #$FF, through an LDA and INC that keep it;
; the BCC below and dialect 5's BCS read it (AND, TAX, LDY keep C).
; LIST walks hundreds of table bytes per keyword (about a third of
; LIST's time), so the walk counts in Y from INDEX = the list less 1,
; 13 cycles a byte, and adds Y to INDEX once at the end. A syntax
; word's walk (THEN, TO, = ...) starts at the first of them
; (SYNTAX_NAME_TABLE, macros.s), past the statements.
; ----------------------------------------------------------------------------
token_name:
        phx
        ldx     #<(TOKEN_NAME_TABLE-1)
        ldy     #>(TOKEN_NAME_TABLE-1)
        bcc     :+
        ldx     #<(FUNCTION_NAME_TABLE-1)
        ldy     #>(FUNCTION_NAME_TABLE-1)
:       stx     INDEX
        sty     INDEX+1
        ldy     #0
        and     #$7F                    ; its place in the list
        bcs     :+                      ; a function (C as given)
        cmp     #NUM_TOKENS
        bcc     :+                      ; a statement
        sbc     #NUM_TOKENS             ; (C=1) a syntax word: its place
        ldx     #<(SYNTAX_NAME_TABLE-1) ; among them
        stx     INDEX
        ldx     #>(SYNTAX_NAME_TABLE-1)
        stx     INDEX+1
:
        tax                             ; Z: the first name
        beq     @add
@skip:  iny
        bne     :+
        inc     INDEX+1                 ; Y wrapped: on 256
:       lda     (INDEX),y
        bpl     @skip                   ; not a name's last letter
        dex
        bne     @skip
@add:   tya                             ; INDEX = INDEX+Y+1: the name
        sec
        adc     INDEX
        sta     INDEX
        bcc     @done
        inc     INDEX+1
@done:  plx
        rts

; ----------------------------------------------------------------------------
; err_line — error X's words on a line of their own: a new line if the
; column is not 0, then in dialect 4 "?", then err_words. A, X and Y
; changed.
; err_words — print the words of error X as the table has them (built
; per dialect by define_error, macros.s; in XRAM); dialect 4 then prints
; " ERROR", for every error. A number with no words (0, or one the table
; lacks: in a gap, or past its end) prints as "Unprintable error".
; Nothing on the output path uses INDEX. It may run in the middle of an
; expression (dialect 5's Overflow goes on), so it reads the table with
; xr_get, portal 1 set at each byte.
err_line:
        jsr     CRDONZ
.if DIALECT = 4
        jsr     OUTQUES
.endif
err_words:
@search:
        lda     #<ERROR_MESSAGES
        sta     INDEX
        lda     #>ERROR_MESSAGES
        sta     INDEX+1
        txa
        tay                             ; Y counts down to the entry
@entry:
        jsr     xr_get
        beq     @unprintable            ; end of the table
        bpl     @words
:       dey                             ; a gap: $7F + the numbers with
        dec     a                       ; no words
        bmi     :-
        bra     @entry
@words: dey
        beq     @out
:       jsr     xr_get                  ; past the words, to their 0
        bne     :-
        bra     @entry
@unprintable:
        ldx     #ERR_UNPRINT
        bra     @search
@out:   jsr     OUTDO                   ; the first character, then the
.if DIALECT = 4                         ; rest
        jsr     xr_out
        lda     #QT_ERROR-msgs
        bra     msg_out
.else
        bra     xr_out
.endif

; o4_incidx — INDEX + 1. A, X, Y and C kept.
o4_incidx:
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       rts

; ----------------------------------------------------------------------------
; msg_nl — msg_out on a line of its own (CRDONZ first). Falls into
; msg_out.
; msg_out — print one of message.s's messages: A = its offset from msgs
; (lda #name-msgs). They are in XRAM, in msgs's page (message.s).
; xr_out — print the text in XRAM at INDEX, up to its 0, a byte at a
; time through OUTDO; INDEX past the 0. A changed; X and Y kept.
; xr_get — A = the byte in XRAM at INDEX, INDEX + 1; N and Z from A. X and
; Y kept. Portal 1 is set at each byte: OUTDO may use it (the pager, for
; a random file's record), and an error's words may come in the middle
; of anything.
; ----------------------------------------------------------------------------
msg_nl:
        pha
        jsr     CRDONZ
        pla
msg_out:
        sta     INDEX
        lda     #>msgs
        sta     INDEX+1
xr_out: jsr     xr_get
        beq     xr_rts
        jsr     OUTDO
        bra     xr_out
xr_get: lda     INDEX
        sta     RIA_ADDR1
        lda     INDEX+1
        sta     RIA_ADDR1+1
        jsr     o4_incidx
        lda     RIA_RW1
xr_rts: rts
.assert <msgs = 0, lderror, "msg_out: msgs at a page start"

; ----------------------------------------------------------------------------
; err_clean — put I/O back to the terminal after an error: tear down
; LOAD/SAVE (if LOAD was feeding lines, e.g. OUT OF MEMORY in
; NUMBERED_LINE, close the file, or RESTART would
; loop right back into it), and end any PRINT # or WRITE #
; output. Files stay open.
; ----------------------------------------------------------------------------
err_clean:
        jsr     ov_give                 ; an overlay's frames (overlay.s)
        ria_zxstack                     ; bytes pushed for an OS call the
                                        ; error cut short (OPEN's name)
        jsr     ln_free                 ; a line LIST or RENUM held (text.s)
        jsr     lsav_panic
        jmp     io_restore

