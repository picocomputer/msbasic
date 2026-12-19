; The program commands AUTO, CONT, RENUM, DELETE and MERGE: tokenized
; statements, which a program may use too, as
; GW-BASIC 3.23 has them (they were typed-only
; before). Each one that ends at the prompt does so as LIST does: from a
; program, the program ends and CONT can't continue (prog_stop). Also
; here: the current line "." (LINSPC), AUTO's part in the main loop, and
; the text offered in the line editor at the prompt.

.segment "CODE"

; The current line, "." (Altair 4.0 manual, "the current line number may
; be designated by a period"): the last line typed, listed, or where an
; error stopped a program (GW-BASIC's DOT: GWMAIN.ASM 476-480 and 683,
; GWLIST.ASM 331).
; dot is in ram.s.

; o4_words: o4_linx's and o4_incarg's words, from here: RENUM's ren_nn,
; ren_mm and ren_inc, and AUTO's auto_line and auto_inc, which last from
; one AUTO to the next.
o4_words:
ren_nn:         .word   0       ; the first new number
ren_mm:         .word   0       ; lines from this one are renumbered
; AUTO: 0 when off (GW-BASIC's AUTFLG). The next line and the
; increment, which starts at 10 (AUTO 100, with no AUTO
; before it counts by 10; GW-BASIC's AUTINC is not set before, GWDATA.ASM
; 1224-1226).
; auto_on is in ram.s (BUFFERS, cleared at a cold start).
auto_line:      .word   0
auto_inc:       .word   10
ren_inc:        .word   0       ; RENUM's increment (set by each RENUM)
; The length of the text at INBUF to offer in the line editor at the
; prompt (offer_poke): a typed line refused with Line buffer overflow,
; or AUTO's number or line. Not 0 while the offer waits for
; con_read.
; offer_len is in ram.s.

; ------------------------------------------------------------
; CONT — go on where STOP, END, Ctrl-C or the program's end left off.
; What follows the word is never read: GW-BASIC's CONT (BIMISC.ASM
; 639-651) makes no test for the statement's end, as STOP and END do,
; and NEWSTT goes on at OLDTXT. In a program it does the same (Can't
; continue when nothing stopped since RUN, as GW-BASIC 3.23).
; ------------------------------------------------------------
CONT:
        ldx     #ERR_CANTCONT
        ldy     OLDTEXT+1
        bne     :+
        jmp     ERROR
:       lda     OLDTEXT                 ; (Y = OLDTEXT+1: a 64 KB place,
        jsr     txt_set                 ; program text, never page 0)
        lda     OLDLIN
        ldy     OLDLIN+1
        sta     CURLIN
        sty     CURLIN+1
        jmp     g_cont                  ; the graphics the prompt hid (gfx.s)

; o4_fndx — FNDLIN for the line number in the word at o4_words+X.
o4_fndx:
        lda     o4_words,x
        sta     LINNUM
        lda     o4_words+1,x
        sta     LINNUM+1
        jmp     FNDLIN

; ------------------------------------------------------------
; num_txt — the decimal digits of A (low) and X (high), no leading zeros
; (0 is "0"), at FOUTBUF+1 on (numout.s no_dec16); A = their count
; (1-5). X and Y changed.
; ------------------------------------------------------------
num_txt:
        sta     ts_t
        stx     ts_h
        stz     dfo_y
        jsr     no_dec16
        lda     dfo_y
        rts

; ------------------------------------------------------------
; AUTO [line][,[increment]] (Altair 4.0 manual, 1-3a; GW-BASIC's AUTO,
; GWMAIN.ASM 2539-2575): line 10 and increment 10 when not given; a
; comma with no increment after it takes the last AUTO's (10 before any).
; A missing line before the comma is 10 too (GW-BASIC's
; LINSPC gives 0). An increment of 0 is an Illegal function call. The
; main loop does the rest (auto_prompt, auto_typed, auto_next).
; AUTO is an overlay (overlay.s, group OVB), with OVB's copies of
; LINSPC and o4_linx to o4_put (linspc.inc, o4arg.inc).
; ------------------------------------------------------------
.segment "OVB"
ov_auto:
        php
        ldx     #10
        stx     auto_line
        stz     auto_line+1
        plp
        beq     @inc10                  ; AUTO: 10,10
        cmp     #','
        beq     @comma                  ; AUTO ,n: from 10
        ldx     #auto_line-o4_words
        jsr     o4_linx
        beq     @inc10
@comma: jsr     CHKCOM
        beq     @on                     ; AUTO n, : the last increment
        ldx     #auto_inc-o4_words
        jsr     o4_incarg               ; (C from CHKCOM's CHRGET)
        bra     @on
@inc10: lda     #10
        sta     auto_inc
        stz     auto_inc+1
@on:    lda     #1
        sta     auto_on
        jsr     prog_stop               ; from a program it ends
        jsr     g_prompt                ; a line of 254 (gfx.s)
        jsr     ov_give                 ; the window back (overlay.s):
        jmp     L2351                   ; as GW-BASIC: no Ok

        .include "linspc.inc"
        .include "o4arg.inc"
.segment "CODE"

; ------------------------------------------------------------
; auto_prompt — before the main loop reads a typed line: in AUTO, the
; line number and " ", or the whole line when it exists, as TAB recalls it,
; waits in INBUF for con_read to offer in the line editor, where it can be
; changed as if typed. (GW-BASIC prints the number, with a "*" when the line
; exists.) A refused line waiting there already holds its number.
; ------------------------------------------------------------
auto_prompt:
        lda     auto_on
        beq     ofs_rts
        lda     offer_len               ; a refused line is offered
        bne     ofs_rts
        lda     lsav_fd                 ; LOAD or MERGE is reading
        bne     ofs_rts
        ldx     #auto_line-o4_words
        jsr     o4_fndx                 ; C=1: the line exists
        bcc     @new
        lda     LOWTR
        ldx     LOWTR+1
        jsr     list_buf                ; (program.s)
        bra     @set
@new:   lda     #<(cn_nul-4) ; list_line with text that
        sta     LOWTRX                  ; is a 0 alone: the number and
        lda     #>(cn_nul-4) ; " "
        sta     LOWTRX+1
        ldx     LINNUM
        lda     LINNUM+1
        jsr     list_bufn               ; (program.s)
@set:   jsr     ln_free
        ldx     inbuf_off               ; its length: on into offer_set

; offer_set — offer the first X bytes of INBUF in the line editor at
; the next read of con: (auto_prompt, line_lbo).
offer_set:
        stx     offer_len
ofs_rts:
        rts

; ------------------------------------------------------------
; line_lbo — Line buffer overflow for the line the main loop read. A line
; typed at the prompt, not one LOAD or MERGE reads, is still in INBUF
; (with its number) and is offered in the line editor at the next prompt,
; so it can be shortened and entered. A trapped error
; drops the offer (ERROR).
; ------------------------------------------------------------
line_lbo:
        lda     lsav_fd
        bne     @err
        ldx     #$FF
:       inx
        lda     INBUF,x
        bne     :-
        jsr     offer_set
@err:   ldx     #ERR_LBO
        jmp     ERROR

; ------------------------------------------------------------
; offer_poke — con_read calls this when a read of con: has started the line
; editor and offer_len is not 0: that much of INBUF goes in the line
; editor as typed (term.rst, Non-blocking Read Line: "To start the line
; with text already in it, poke the text after the first read()"). Home,
; then room for it (ICH), so a key typed already stays after it. Its
; count's digits are made here, not at offer_set: an error's " in N"
; uses FOUTBUF between the two (line_lbo). A, X and Y are changed.
; ------------------------------------------------------------
offer_poke:
        ldy     offer_len
        jsr     push_inbuf              ; (tabcomp.s)
        lda     #'@'                    ; CSI n @ (ICH), then CSI H (Home),
        sta     RIA_XSTACK              ; pushed last to first
        lda     offer_len               ; n's digits at FOUTBUF+1
        ldx     #0
        jsr     num_txt
        tay
:       lda     FOUTBUF,y               ; the last digit first
        sta     RIA_XSTACK
        dey
        bne     :-
        stz     offer_len
        ldx     #4                      ; ESC [ H ESC [: the first 5 bytes
        jmp     o4_poke                 ; of tab completion's (tabcomp.s)

; ------------------------------------------------------------
; auto_typed — the main loop calls this after INLIN, A = its signal (3
; for Ctrl-C). Any offer is made or moot by now, so it is dropped (one
; left by a Ctrl-C before the line editor started must not go to the
; next INPUT). Ctrl-C ends AUTO:
; dialect 4 goes back to OK, as the Altair 4.0 manual's example shows
; ("120 ^C" / "OK"); dialect 5 reads the next line with no Ok, as
; GW-BASIC's MAIN does (GWMAIN.ASM 624-629). (The offer always lands:
; the first read of con: returns nothing and starts the line editor, so
; a line typed ahead is typed after it.) (The cruncher makes any control character in the line a space,
; so none can pass for a number's code byte.)
; ------------------------------------------------------------
auto_typed:
        stz     offer_len
        ldx     auto_on
        beq     @done
        cmp     #$03
        bne     @done
        stz     auto_on
        pla                             ; it does not return
        pla
.if DIALECT = 4
        jmp     RESTART
.else
        jmp     L2351
.endif
@done:  rts

; ------------------------------------------------------------
; num_space — NUMBERED_LINE calls this after LINGET, which leaves TXTPTR
; past any spaces after the number. As GW-BASIC's MAIN (GWMAIN.ASM
; 641-663): back up to just after the number (BAKSP, 1411-1421: over
; spaces; GW-BASIC also backs over tabs and line feeds, but none can
; reach INBUF: the line editor takes none and LOAD makes a tab a space
; and refuses other control characters), then eat one space; any more
; spaces are kept as typed, and LIST shows them after the one space it prints, so an indented listing
; lists back as it was typed.
; ------------------------------------------------------------
num_space:
        jsr     inbuf_x
@back:  dex
        lda     INBUF,x
        cmp     #' '
        beq     @back
        inx
        lda     INBUF,x
        cmp     #' '
        bne     @done
        inx
@done:  jmp     inbuf_set

; auto_next — NUMBERED_LINE calls this with the line's number in LINNUM:
; the current line is now that line, and in AUTO the next number is that
; line's plus the increment. At 65530 or more AUTO stops (GW-BASIC's
; AUTRES, GWMAIN.ASM 683-696).
; ------------------------------------------------------------
auto_next:
        lda     LINNUM
        sta     dot
        lda     LINNUM+1
        sta     dot+1
        lda     auto_on
        beq     @rts
        clc
        lda     LINNUM
        adc     auto_inc
        tax
        lda     LINNUM+1
        adc     auto_inc+1
        bcs     @stop
        cmp     #>65530                 ; ($FF: no higher)
        bcc     @ok
        cpx     #<65530
        bcs     @stop
@ok:    stx     auto_line
        sta     auto_line+1
        rts
@stop:  stz     auto_on
@rts:   rts

; ------------------------------------------------------------
; DELETE n, DELETE -n, DELETE n-m, DELETE n- (Altair 4.0 manual, DELETE;
; GW-BASIC's DELETE and SCNLIN, GWLIST.ASM 778-805,
; GWMAIN.ASM 838-866). "." is the current line. As in LIST, the lines named
; need not exist (GW-BASIC wants the last one); none in the range is
; Illegal function call, and so is a range given backwards. DELETE alone is
; Illegal function call, as the GW-BASIC manual says;
; DELETE - deletes every line. The range is read as LIST
; reads it (program.s list_scan). What follows must be the end, else
; Syntax error (a "," checked after the lines, as GW-BASIC's EOSCHK is).
; Variables are cleared, as any change to the program does, and BASIC
; goes back to OK, from a program too (GW-BASIC 3.23).
; DELETE is an overlay (overlay.s, group OVA, CHAIN's), with dl_range,
; dl_do and OVA's copies of list_scan and LINSPC (lscan.inc,
; linspc.inc, in .scope ova).
; ------------------------------------------------------------
.segment "OVA"
ov_delete:
        jsr     dl_range                ; (A and Z: the dispatch's CHRGET)
        jsr     dl_do                   ; variables cleared, as an edit
        jsr     close_raise             ; does (program.s)
        jsr     prog_flush              ; from a program it ends: its
        jsr     ov_give                 ; keys go; the window back
        jmp     RESTART                 ; (overlay.s)

; dl_range — DELETE's range, entered as DELETE is (A and Z from CHRGET):
; LOWTR the first line in it, HIGHTR the line after its last; then the
; statement must end. Illegal function call for a wrong range (above).
; CHAIN's DELETE too (chain.s).
dl_range:
        beq     @fc                     ; DELETE alone: an error (manual)
        cmp     #','
        beq     @fc
        jsr     CHRGOT                  ; (C again: list_scan reads it)
        jsr     ova::list_scan          ; (lscan.inc) LOWTR the first line;
        lda     LOWTR                   ; LINNUM the last number, $FFFF to
        pha                             ; the end
        lda     LOWTR+1
        pha
        lda     LINNUM
        and     LINNUM+1
        inc     a
        beq     @end
        inc     LINNUM                  ; HIGHTR = the first line after it
        bne     @end                    ; (65535: the end)
        inc     LINNUM+1
@end:   jsr     FNDLIN
        lda     LOWTR
        sta     HIGHTR
        lda     LOWTR+1
        sta     HIGHTR+1
        pla
        sta     LOWTR+1
        pla
        sta     LOWTR
        cmp     HIGHTR                  ; some line in the range
        lda     LOWTR+1
        sbc     HIGHTR+1
        bcs     @fc
        jmp     CHKEND
@fc:    jmp     IQERR

; dl_do — remove the lines from LOWTR up to HIGHTR (dl_range's): the
; rest of the program moves down over them, and the variables are
; cleared, as an edit clears them (ln_tail, a tail call: its STKINI
; resets the stack below the return to dl_do's caller).
dl_do:
        jsr     ptr_off                 ; the lines move (program.s)
        lda     LOWTR                   ; the links after them change by
        sec                             ; LOWTR - HIGHTR (ln_shift)
        sbc     HIGHTR
        sta     ln_dlo
        lda     LOWTR+1
        sbc     HIGHTR+1
        sta     ln_dhi
        stz     ln_hint+1               ; lines move: no hint (ln_find)
        lda     HIGHTR                  ; move the rest down over them
        sta     INDEX
        lda     HIGHTR+1
        sta     INDEX+1
        jsr     mem_down
        stz     EOLPNTR                 ; the links from LOWTR shifted,
        jmp     ln_tail                 ; and the variables cleared

.scope ova
        .include "lscan.inc"
        .include "linspc.inc"
.endscope
.segment "CODE"

; mem_down — copy (INDEX) up to TXTEND, the program's end, down to
; (LOWTR); TXTEND = the end of the copy. LOWTR is kept (DEST and INDEX
; move). A and Y changed. The copy goes up through memory, so it may
; overlap as long as DEST <= INDEX. All are 64 KB addresses: the copy is
; text.s's mv_down, a page's part at a time (line replace, DELETE, and
; so MERGE and LOAD). The end must not be below INDEX. Returns X = 0 and
; Z = 1 (FLAG: program.s's ln_size passes that Z on to NUMBERED_LINE).
mem_down:
        lda     LOWTR
        sta     DEST
        lda     LOWTR+1
        sta     DEST+1
        sec                             ; the count: the end - INDEX
        lda     TXTEND
        sbc     INDEX
        sta     mv_cnt
        lda     TXTEND+1
        sbc     INDEX+1
        sta     mv_cnt+1
        clc                             ; the new end: DEST + the count
        lda     mv_cnt
        adc     DEST
        sta     TXTEND
        lda     mv_cnt+1
        adc     DEST+1
        sta     TXTEND+1
        jsr     mv_down
        ldx     #0
        rts

; ------------------------------------------------------------
; MERGE "name" (Altair 4.0 manual 2-5e; GW-BASIC's MERGE, DSKCOM.ASM
; 432-460): the file's lines go in as if typed, replacing lines with the
; same number, and BASIC goes back to OK. What follows the name must be
; the end, else Syntax error, after the file is opened (as GW-BASIC). A
; first line that names this dialect is skipped; one that names another
; dialect is Bad file mode (a mismatch during MERGE is an
; error); any other line with no number is Direct statement in file.
; From a program, the program ends (prog_stop) and the file is read.
; MERGE is an overlay (overlay.s, group OVB).
; ------------------------------------------------------------
.segment "OVB"
ov_merge:
        jsr     lsav_ropen              ; loadsave.s: lsav_fd
        jsr     CHRGOT
        jne     SYNERR                  ; (the error closes the file)
        lda     #$01
        sta     lsav_mode
        stz     auto_run
        jsr     prog_stop
        jmp     lsav_go                 ; the rest as LOAD
.segment "CODE"

; ------------------------------------------------------------
; RENUM [new[,[old][,increment]]] (Altair 4.0 manual 1-3a2; GW-BASIC's
; RESEQ, GWMAIN.ASM 3101-3313). The lines from old (default the first)
; are numbered from new (default 10) by increment (default 10). If that
; would put a line before one that is not renumbered, or number a line
; past 65529, or the increment is 0: Illegal function call, before
; anything changes. Line buffer overflow, also before anything changes,
; if a line would list longer than LINE_MAX (254) characters (its line
; numbers gain digits): the line editor and LOAD could not read it back,
; so no line ever lists longer (kbuf_fits). Every line number in the program
; changes: the cruncher keeps each as LINCON and 2 bytes
; (PARSE_INPUT_LINE says where), so each is patched where it is and
; nothing moves; but not the 0 of ON ERROR GOTO 0 and RESUME 0
; (ren_next_lc). A number
; that names no line stays as it is, and "Undefined line n in m" is
; printed, m the line's number before RENUM (GW-BASIC scans before it
; renumbers). Variables, open files, FOR and GOSUB and the READ place are
; kept, as GW-BASIC's RESEQ keeps them (it ends at STPRDY, with no RUNC).
; CONT: dialect 5 goes on (GW-BASIC's RESEQ leaves OLDTXT); dialect 4
; cannot ("execution cannot continue if the program was modified during
; the break", Altair 4.0 manual, CONT). From a program the program
; ends, and CONT can't continue, as GW-BASIC 3.23.
; ------------------------------------------------------------
; ren_cur, ren_val and ren_new are in ram.s (st_u, a union with
; other statements' scratch); ren_lnum and ren_p1 to ren_p3 in INBUF
; (in_u, ram.s); ren_nn, ren_mm and ren_inc at o4_words, which stay
; resident.
; RENUM is an overlay (overlay.s): from here to ren_undef, but for
; lowtr_hdr, its code is the group OVC, in XRAM, which RENUM's stub
; copies to the window and calls (ov_run). Nothing resident may jump,
; branch or fall into it (tools/link_dialect.py checks).

.segment "OVC"
; The group's entry, at the window's start: A, Z and C as CHRGET left
; them (ov_run changed them; CHRGOT gives them again).
        jsr     CHRGOT
        php
        ldx     #10
        stx     ren_nn
        stz     ren_nn+1
        stx     ren_inc
        stz     ren_inc+1
        stz     ren_mm
        stz     ren_mm+1
        plp
        beq     @check                  ; RENUM
        cmp     #','
        beq     @old
        ldx     #ren_nn-o4_words
        jsr     ovc::o4_linx            ; (o4arg.inc, OVC's copy)
        beq     @check
@old:   jsr     CHKCOM
        ldx     #ren_mm-o4_words
        jsr     ovc::o4_linx
        beq     @check
        jsr     CHKCOM
        ldx     #ren_inc-o4_words
        jsr     ovc::o4_incarg          ; (C from CHKCOM's CHRGET)

@check: jsr     ptr_off                 ; the numbers change (program.s)
        ldx     #ren_nn-o4_words        ; no line below old may be at or
        jsr     o4_fndx                 ; above new
        lda     LOWTR
        sta     HIGHDS
        lda     LOWTR+1
        sta     HIGHDS+1
        ldx     #ren_mm-o4_words        ; LOWTR = old's line
        jsr     o4_fndx
        lda     HIGHDS
        cmp     LOWTR
        lda     HIGHDS+1
        sbc     LOWTR+1
        bcc     @fc
        jsr     ren_cur0                ; the last new number <= 65529
        jsr     lowtr_hdr
        beq     @chk                    ; no lines
@count: jsr     ren_next
        jsr     lowtr_hdr
        beq     @chk                    ; that was the last
        jsr     ren_step                ; C=1: past 65535
        bcs     @fc
        lda     ren_cur
        cmp     #<65530
        lda     ren_cur+1
        sbc     #>65530
        bcc     @count
@fc:    jmp     IQERR

; Each line is read whole through a RAM pointer, HIGHTR (text.s ln_ram:
; its frames pinned, or a copy), while ren_find walks the headers; ren_at
; is the line's 64 KB address.
@chk:   jsr     ren_first               ; no line may list past 254
                                        ; characters after it
@cl:    jsr     ren_line                ; LOWTRX = HIGHTR = it, in RAM
        beq     @go
        ldx     ln_h+2                  ; ren_val = the line's own number
        stx     ren_val                 ; (ren_line's header)
        lda     ln_h+3
        sta     ren_val+1
        jsr     list_len                ; (keeps ren_val; list_cnt = its
                                        ; listed length now)
        jsr     ren_lc_line             ; Y = 3: the text from Y+1
@cs:    phy
        jsr     ren_grow
        ply
        jsr     ren_next_lc
        bcs     @cs
@cend:  lda     list_cnt+1
        beq     :+
        ldx     #ERR_LBO
        jmp     ERROR
:       jsr     ren_nextl
        bra     @cl

@go:    jsr     ren_first               ; every line number in the text
@line:  lda     #$80                    ; to be changed (ln_rams)
        jsr     ren_linew
        beq     @hdrs
        lda     ln_h+2                  ; (ren_linew's header)
        sta     ren_lnum
        lda     ln_h+3
        sta     ren_lnum+1
        jsr     ren_lc_line
@scan:  jsr     ren_next_lc
        bcc     @nextl
        phy
        jsr     ren_find
        bcc     @undef                  ; (@undef pulls Y too)
        ply
        lda     ren_new+1
        sta     (HIGHTR),y
        dey
        lda     ren_new
        sta     (HIGHTR),y
        iny
        bra     @scan
@undef: jsr     ren_undef
        ply
        bra     @scan
@nextl: jsr     ren_nextl               ; (its write-back: ren_nextl)
        bra     @line

@hdrs:  jsr     o4_ren_top              ; then the lines' own numbers
@hdr:   jsr     lowtr_hdr
        beq     @done
        jsr     ren_ge_mm
        bcc     @nexth
        lda     ren_cur
        sta     ln_h+2
        lda     ren_cur+1
        sta     ln_h+3
        lda     LOWTR
        ldx     LOWTR+1
        jsr     hdr_wr
        jsr     ren_step
@nexth: jsr     ren_next
        bra     @hdr
@done:  jsr     ln_free                 ; (text.s)
        jsr     ev_typed                ; list_stop and prog_stop
        beq     :+                      ; (program.s, OVB's), copied: from
        stz     OLDTEXT+1               ; a program it ends (events.s),
        jsr     g_drop                  ; the screen goes (gfx.s) and
        jsr     tty_flush               ; its keys go
:       ldx     SAVSTK                  ; the stack as the statement found
        txs                             ; it
        clc
        jmp     L2701

; ren_first — ren_at at the program's first line. A changed.
ren_first:
        lda     #<(TXTTAB+1)
        sta     ren_at
        lda     #>(TXTTAB+1)
        sta     ren_at+1
        rts

; ren_line — the line at ren_at, whole, in RAM (text.s ln_ram): LOWTRX
; and HIGHTR point at it. Z=1 at the end of the program, where there is
; no line. ren_linew: the same, A = $80, for a line to be changed
; (text.s ln_rams). A, X and Y changed.
ren_line:
        lda     #0
ren_linew:
        pha
        lda     ren_at
        ldx     ren_at+1
        jsr     hdr_rd
        ply
        ldx     ln_h+1
        beq     @rts                    ; the end
        lda     ren_at
        ldx     ren_at+1
        jsr     ln_rams
        lda     LOWTRX
        sta     HIGHTR
        lda     LOWTRX+1
        sta     HIGHTR+1                ; (not 0: Z=0)
@rts:   rts

; ren_lc_line — ren_next_lc is to look at a new line: no words before,
; and Y = 3, so it reads from the text (Y+1).
ren_lc_line:
        ldy     #3
        stz     ren_tm
        stz     ren_p1
        stz     ren_p2
        stz     ren_p3
        rts

; ren_next_lc — the next line number RENUM changes in the line at
; HIGHTR, from (HIGHTR),Y+1: C=1, ren_val = it and Y at its high byte;
; C=0 at the line's end. Other numbers' bytes are stepped over
; (cn_skip). A 0 that does not mean line 0 is passed over: the 0 of ON
; ERROR GOTO 0 or GO TO 0 (trapping off, GW-BASIC's own exception), of
; RESUME 0 (the failed statement again; GW-BASIC's RENUM misses it) and
; of ON TIMER(n) GOSUB 0 (no subroutine; and ON VSYNC's, ON KEY's
; and ON PLAY's). ren_p1 to ren_p3 keep the bytes before, spaces left
; out, the nearest first.
ren_next_lc:
@byte:  iny
        lda     (HIGHTR),y
        jeq     @end
        cmp     #' '
        beq     @byte
        cmp     #$FF                    ; a function: its token is no word
        bne     @nofn                   ; here (a $FF in a string or a
        iny                             ; remark, kept as typed, may be
        lda     (HIGHTR),y              ; the line's last byte)
        beq     @end
        cmp     #TOKEN_TIMER            ; ON TIMER: its GOSUB 0 is none
        beq     @on
        cmp     #TOKEN_VSYNC            ; ON VSYNC too (tick.s)
        beq     @on
        cmp     #TOKEN_PLAY             ; and ON PLAY
        bne     @fn
@on:    ldx     ren_p1
        cpx     #TOKEN_ON
        bne     @fn
        stx     ren_tm                  ; (bit 7 set: a token)
@fn:    lda     #$FF
        bra     @prev
@nofn:  cmp     #':'                    ; a new statement
        bne     :+
        stz     ren_tm
:       cmp     #LINCON
        beq     @lc
        iny                             ; over another number's bytes
        jsr     cn_skip
        dey
@prev:  jsr     @push
        bra     @byte
@lc:    iny
        lda     (HIGHTR),y
        sta     ren_val
        iny
        lda     (HIGHTR),y
        sta     ren_val+1
        ora     ren_val
        bne     @found
        lda     ren_p1
        cmp     #TOKEN_RESUME
        beq     @keep
        cmp     #TOKEN_GOSUB            ; ON TIMER(n) GOSUB 0: no
        bne     :+                      ; subroutine, as ON ERROR GOTO 0
        bit     ren_tm
        bmi     @keep
        ldx     ren_p2                  ; ON KEY GOSUB 0 too (tick.s)
        cpx     #TOKEN_KEY
        bne     :+
        ldx     ren_p3
        cpx     #TOKEN_ON
        beq     @keep
:       ldx     ren_p2
        cmp     #TOKEN_GOTO
.if DIALECT = 4
        beq     :+
        cmp     #TOKEN_TO               ; GO TO (dialect 5 stores GOTO)
        bne     @found
        cpx     #TOKEN_GO
        bne     @found
        ldx     ren_p3
:
.else
        bne     @found
.endif
        cpx     #TOKEN_ERROR
        bne     @found
@keep:  lda     #LINCON
        bra     @prev
@found: lda     #LINCON
        jsr     @push
        sec
        rts
@end:   clc
        rts
@push:  ldx     ren_p2
        stx     ren_p3
        ldx     ren_p1
        stx     ren_p2
        sta     ren_p1
        rts

; ren_nextl — ren_at to the next line, from the link in the line at
; HIGHTR (in RAM); then the line is done with (ln_done: a copy that is
; changed goes back to the 64 KB).
ren_nextl:
        lda     (HIGHTR)
        sta     ren_at
        ldy     #1
        lda     (HIGHTR),y
        sta     ren_at+1
; ln_done — the line from ln_ram (text.s) is done with: a copy to be
; changed (ln_rams, Y = $80) is written back to the 64 KB, and the pins
; go. A, X and Y changed. RENUM's alone, so in its overlay.
ln_done:
        lda     bnc_w
        cmp     #$81                    ; a copy, to be written back
        bne     @to_ln_unpin
        lda     bnc_fr
        sta     @get+2
        lda     bnc_at+1
        jsr     scn_atw
        ldx     #0
        ldy     bnc_at
@b:
@get:   lda     $FF00,x                 ; (the bounce frame, set above)
        sta     (SCN),y
        inx
        cpx     bnc_len
        bne     @past_ln_unpin
@to_ln_unpin:
        jmp     ln_unpin
@past_ln_unpin:
        SCN_INYW
        bra     @b

; ren_grow — list_cnt += the digits line ren_val's new number has more
; than it (none when there is no such line).
ren_grow:
        jsr     ren_find
        bcc     @rts
        lda     ren_val
        ldx     ren_val+1
        jsr     ren_digits
        eor     #$FF                    ; - its digits ...
        sec
        adc     list_cnt
        sta     list_cnt
        bcs     :+
        dec     list_cnt+1
:       lda     ren_new                 ; ... + the new one's
        ldx     ren_new+1
        jsr     ren_digits
        clc
        adc     list_cnt
        sta     list_cnt
        bcc     @rts
        inc     list_cnt+1
@rts:   rts

; ren_digits — A = how many digits X:A has in decimal (1-5): num_txt
; (FOUTBUF is changed). X and Y are changed.
ren_digits      = num_txt

; ren_ge_mm — C=1 when the line at LOWTR, its header in ln_h (lowtr_hdr),
; is numbered from ren_mm up: one that RENUM renumbers.
ren_ge_mm:
        lda     ln_h+2
        cmp     ren_mm
        lda     ln_h+3
        sbc     ren_mm+1
        rts

; lowtr_hdr — ln_h = the header of the line at LOWTR (text.s hdr_rd); Z=1
; at the end of the program. A, X and Y changed. Resident: program.s
; calls it too.
.segment "CODE"
lowtr_hdr:
        lda     LOWTR
        ldx     LOWTR+1
        jsr     hdr_rd
        lda     ln_h+1
        rts
.segment "OVC"

; ren_step — ren_cur += ren_inc. Returns C=1 when the sum passes 65535
; (RENUM's count reads it).
ren_step:
        clc
        lda     ren_cur
        adc     ren_inc
        sta     ren_cur
        lda     ren_cur+1
        adc     ren_inc+1
        sta     ren_cur+1
        rts

; ren_next — LOWTR to the next line, from its header in ln_h.
ren_next:
        lda     ln_h
        sta     LOWTR
        lda     ln_h+1
        sta     LOWTR+1
        rts

; ren_find — find line ren_val: C=1 and ren_new = its new number, or C=0
; when there is no such line.
ren_find:
        jsr     o4_ren_top
@walk:  jsr     lowtr_hdr
        beq     @no                     ; the end
        lda     ln_h+3
        cmp     ren_val+1
        bcc     @less
        bne     @no                     ; past it
        lda     ln_h+2
        cmp     ren_val
        bcc     @less
        bne     @no
        jsr     ren_ge_mm               ; found
        ldx     #0                      ; renumbered: ren_cur
        bcs     :+
        ldx     #ren_val-ren_cur        ; else as it is, ren_val
:       lda     ren_cur,x
        sta     ren_new
        lda     ren_cur+1,x
        sta     ren_new+1
        sec
        rts
@less:  jsr     ren_ge_mm
        bcc     :+
        jsr     ren_step
:       jsr     ren_next
        bra     @walk
@no:    clc
        rts

; o4_ren_top — LOWTR = the first line, then ren_cur0: ren_cur = the
; first new number (RENUM's count calls ren_cur0 alone).
o4_ren_top:
        lda     #<(TXTTAB+1)
        sta     LOWTR
        lda     #>(TXTTAB+1)
        sta     LOWTR+1
ren_cur0:
        lda     ren_nn
        sta     ren_cur
        lda     ren_nn+1
        sta     ren_cur+1
        rts

; ren_undef — print "Undefined line <ren_val> in <ren_lnum>" on a line of
; its own (GW-BASIC's SCCLIN: CRDONZ, LINM, LINPRT, INPRT).
ren_undef:
        lda     #ren_msg-msgs
        jsr     msg_nl
        lda     ren_val+1
        ldx     ren_val
        jsr     LINPRTNS
        lda     ren_lnum+1
        ldx     ren_lnum
        jmp     in_num

; OVC's copies of LINSPC and o4_linx to o4_put (RENUM's numbers).
.scope ovc
        .include "linspc.inc"
        .include "o4arg.inc"
.endscope

; ren_msg is in message.s.
.segment "CODE"
