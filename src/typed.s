; The program commands AUTO, CONT, RENUM, DELETE and MERGE: tokenized
; statements, which a program may use too, as
; GW-BASIC 3.23 has them (decision 151 item 12; they were typed-only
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

; o4_words: o4_linx's words, from here: RENUM's ren_nn and ren_mm, and
; AUTO's auto_line and auto_inc, which last from one AUTO to the next.
o4_words:
ren_nn:         .word   0       ; the first new number
ren_mm:         .word   0       ; lines from this one are renumbered
; AUTO: 0 when off; else the character shown after the line number, " "
; or "*" when the line exists (GW-BASIC's AUTFLG). The next line and the
; increment, which starts at 10 (owner decision: AUTO 100, with no AUTO
; before it counts by 10; GW-BASIC's AUTINC is not set before, GWDATA.ASM
; 1224-1226).
; auto_on is in ram.s (BUFFERS, cleared at a cold start).
auto_line:      .word   0
auto_inc:       .word   10
; The length of the text at INBUF to offer in the line editor at the
; prompt (offer_poke): a typed line refused with Line buffer overflow,
; or AUTO's number and mark. Not 0 while the offer waits for
; CHRIN.
; offer_len is in ram.s.
offer_nd:       .byte   0       ; its digits, in numbuf, for CSI n @

; numbuf — num_digits's digits.
numbuf:         .res    5
numch:          .byte   0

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
        rts                             ; NEWSTT goes on there

; ------------------------------------------------------------
; LINSPC — LINGET that also takes "." for the current line (GW-BASIC's
; LINSPC, GWMAIN.ASM 1944-1955). Entered as LINGET is, with A and C from
; CHRGET. Returns LINNUM; with ".", A and the flags from CHRGET.
; ------------------------------------------------------------
LINSPC:
        cmp     #'.'
        bne     @get
        lda     dot
        sta     LINNUM
        lda     dot+1
        sta     LINNUM+1
        jmp     CHRGET
@get:   jsr     CHRGOT
        jmp     LINGET

; linspc_end — LINSPC, then A and the flags from CHRGOT.
linspc_end:
        jsr     LINSPC
        jmp     CHRGOT

; o4_linx — linspc_end, with LINNUM also put in the word at o4_words+X
; (RENUM's line numbers, and AUTO's). Returns A and the flags from CHRGOT.
o4_linx:
        phx
        jsr     LINSPC
        plx
        lda     LINNUM
        sta     o4_words,x
        lda     LINNUM+1
        sta     o4_words+1,x
        jmp     CHRGOT

; o4_fndx — FNDLIN for the line number in the word at o4_words+X.
o4_fndx:
        lda     o4_words,x
        sta     LINNUM
        lda     o4_words+1,x
        sta     LINNUM+1
        jmp     FNDLIN

; o4_incarg — RENUM's increment (and AUTO's), after the ",": a line number,
; then the end of the statement, and not 0 (Illegal function call).
; Entered with A and C from CHRGET, as LINGET is: the caller's CHKCOM
; leaves them, and the JSR here keeps them. Returns LINNUM.
; o4_nzlin: Illegal function call when LINNUM is 0 (also CLEAR's sizes).
o4_incarg:
        jsr     LINGET
        jsr     CHKEND
o4_nzlin:
        lda     LINNUM
        ora     LINNUM+1
        jeq     IQERR
        rts

; ------------------------------------------------------------
; num_digits — the decimal digits of the value in DEST into numbuf, with
; no leading zeros (0 is "0"); Y = their count. DEST is changed.
; ------------------------------------------------------------
num_digits:
        ldy     #0
        ldx     #4
@pow:   lda     #'0'
        sta     numch
@sub:   lda     DEST
        sec
        sbc     @lo,x
        pha
        lda     DEST+1
        sbc     @hi,x
        bcc     @less
        sta     DEST+1
        pla
        sta     DEST
        inc     numch
        bra     @sub
@less:  pla
        lda     numch
        cpy     #0
        bne     @put                    ; a digit after the first
        cpx     #0
        beq     @put                    ; the last is always there
        cmp     #'0'
        beq     @next                   ; a leading zero
@put:   sta     numbuf,y
        iny
@next:  dex
        bpl     @pow
        rts
@lo:    .byte   <1, <10, <100, <1000, <10000
@hi:    .byte   >1, >10, >100, >1000, >10000

; offer_set_ — offer the first X bytes of INBUF in the line editor at
; the next read of con:. Their count's digits are made now, so offer_poke
; follows that read with as little delay as can be: keys typed ahead are
; taken by the line editor while the 6502 runs. DEST is changed.
.macro  offer_set_
        stx     offer_len
        stx     DEST
        stz     DEST+1
        jsr     num_digits
        sty     offer_nd
.endmacro

; ------------------------------------------------------------
; AUTO [line][,[increment]] (Altair 4.0 manual, 1-3a; GW-BASIC's AUTO,
; GWMAIN.ASM 2539-2575): line 10 and increment 10 when not given; a
; comma with no increment after it takes the last AUTO's (10 before any).
; A missing line before the comma is 10 too (owner decision; GW-BASIC's
; LINSPC gives 0). An increment of 0 is an Illegal function call. The
; main loop does the rest (auto_prompt, auto_typed, auto_star,
; auto_next).
; ------------------------------------------------------------
AUTO:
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
        jsr     o4_incarg               ; (C from CHKCOM's CHRGET)
        bra     @inc
@inc10: lda     #10
        sta     LINNUM
        stz     LINNUM+1
@inc:   lda     LINNUM
        sta     auto_inc
        lda     LINNUM+1
        sta     auto_inc+1
@on:    lda     #' '
        sta     auto_on
        jsr     prog_stop               ; from a program it ends
        jmp     L2351                   ; as GW-BASIC: no Ok

; ------------------------------------------------------------
; auto_prompt — before the main loop reads a typed line: in AUTO, the
; line number and " ", or "*" when that line exists, waits in INBUF for
; CHRIN to offer in the line editor, where it can be changed as if
; typed. (GW-BASIC prints them on the screen, where its editor reads
; them back with the line: MAIN, GWMAIN.ASM 609-622.) A refused line
; waiting there already holds its number.
; ------------------------------------------------------------
auto_prompt:
        lda     auto_on
        beq     @rts
        lda     offer_len               ; a refused line is offered
        bne     @rts
        lda     lsav_fd                 ; LOAD or MERGE is reading
        bne     @rts
        ldx     #auto_line-o4_words
        jsr     o4_fndx                 ; C=1: the line exists
        lda     LINNUM                  ; DEST = the number, for
        sta     DEST                    ; num_digits (C kept)
        lda     LINNUM+1
        sta     DEST+1
        lda     #' '
        bcc     :+                      ; (C from FNDLIN)
        lda     #'*'
:       sta     auto_on
        jsr     num_digits
        ldx     #$FF
:       inx
        lda     numbuf,x
        sta     INBUF,x
        dey
        bne     :-
        inx
        lda     auto_on
        sta     INBUF,x
        inx
        bra     offer_set
@rts:   rts

; offer_set — line_lbo's offer_set, for auto_prompt.
offer_set:
        offer_set_
        rts

; ------------------------------------------------------------
; line_lbo — Line buffer overflow for the line the main loop read. A line
; typed at the prompt, not one LOAD or MERGE reads, is still in INBUF
; (with its number) and is offered in the line editor at the next prompt,
; so it can be shortened and entered (owner decision). A trapped error
; drops the offer (ERROR).
; ------------------------------------------------------------
line_lbo:
        lda     lsav_fd
        bne     @err
        ldx     #$FF
:       inx
        lda     INBUF,x
        bne     :-
        offer_set_
@err:   ldx     #ERR_LBO
        jmp     ERROR

; ------------------------------------------------------------
; offer_poke — CHRIN calls this when a read of con: has started the line
; editor and offer_len is not 0: that much of INBUF goes in the line
; editor as typed (term.rst, Non-blocking Read Line: "To start the line
; with text already in it, poke the text after the first read()"). Home,
; then room for it (ICH), so a key typed already stays after it. A, X
; and Y are changed.
; ------------------------------------------------------------
offer_poke:
        ldy     offer_len
:       dey
        lda     INBUF,y
        sta     RIA_XSTACK
        tya
        bne     :-
        lda     #'@'                    ; CSI n @ (ICH), then CSI H (Home),
        sta     RIA_XSTACK              ; pushed last to first
        ldy     offer_nd
:       dey
        lda     numbuf,y
        sta     RIA_XSTACK
        tya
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
; a line typed ahead is typed after it.) Returns X/Y = INBUF-1, as INLIN
; does. (The cruncher makes any control character in the line a space,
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
@done:  ldx     #<(INBUF-1)
        ldy     #>(INBUF-1)
        rts

; ------------------------------------------------------------
; auto_star — NUMBERED_LINE calls this after LINGET, which leaves TXTPTR
; past any spaces after the number. As GW-BASIC's MAIN (GWMAIN.ASM
; 641-663): back up to just after the number (BAKSP, 1411-1421: over
; spaces; GW-BASIC also backs over tabs and line feeds, but none can
; reach INBUF: the line editor takes none and LOAD makes a tab a space
; and refuses other control characters), step over the "*" AUTO showed
; (NTASTC), then eat one space; any more spaces are kept as typed, and
; LIST shows them after the one space it prints, so an indented listing
; lists back as it was typed.
; ------------------------------------------------------------
auto_star:
        jsr     inbuf_x
@back:  dex
        lda     INBUF,x
        cmp     #' '
        beq     @back
        inx
        lda     auto_on
        cmp     #'*'
        bne     @space
        cmp     INBUF,x
        bne     @space
        inx
@space: lda     INBUF,x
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
        cmp     #>65530
        bcc     @ok
        bne     @stop
        cpx     #<65530
        bcs     @stop
@ok:    stx     auto_line
        sta     auto_line+1
        rts
@stop:  stz     auto_on
@rts:   rts

; ------------------------------------------------------------
; DELETE n, DELETE -n, DELETE n-m, DELETE n- (Altair 4.0 manual, DELETE;
; decision 101 for n-; GW-BASIC's DELETE and SCNLIN, GWLIST.ASM 778-805,
; GWMAIN.ASM 838-866). "." is the current line. The last line named must
; exist, and some line must be in the range, else Illegal function call;
; a range given backwards is one too. DELETE alone is Illegal function
; call, as the GW-BASIC manual says (decision "DELETE with no line
; numbers"); DELETE - deletes every line. What follows must be the end,
; else Syntax error (checked after the lines, as GW-BASIC's EOSCHK is).
; Variables are cleared, as any change to the program does, and BASIC
; goes back to OK, from a program too (GW-BASIC 3.23).
; ------------------------------------------------------------
DELETE:
        jsr     dl_range                ; (A and Z: the dispatch's CHRGET)
        jsr     dl_do                   ; variables cleared, as an edit
        jsr     close_raise             ; does (program.s)
        jsr     prog_flush              ; from a program it ends: its
        jmp     RESTART                 ; keys go (decision 51)

; dl_range — DELETE's range, entered as DELETE is (A and Z from CHRGET):
; LOWTR the first line in it, HIGHTR the line after its last; then the
; statement must end. Illegal function call for a wrong range (above).
; CHAIN's DELETE too (chain.s).
dl_range:
        beq     @to_fc                  ; DELETE alone: an error (manual)
        cmp     #','
        bne     @past_fc
@to_fc: bra     @fc
@past_fc:
        jsr     linspc_end              ; "-": no first number, 0
        php
        ldx     LINNUM
        stx     HIGHDS                  ; HIGHDS = the first number
        ldx     LINNUM+1
        stx     HIGHDS+1
        plp
        beq     @one
        cmp     #','
        beq     @one
        cmp     #TOKEN_MINUS
        bne     @to_synerr
        jsr     CHRGET
        beq     @open
        jsr     linspc_end
        beq     @last
        cmp     #','
        beq     @past_synerr
@to_synerr: jmp     SYNERR
@past_synerr:
        bra     @last
@open:                                  ; n- or -: to the end
@tail:  lda     TXTEND                  ; the end of the program
        sec
        sbc     #2
        sta     HIGHTR
        lda     TXTEND+1
        sbc     #0
        sta     HIGHTR+1
        bra     @first
@one:   lda     HIGHDS
        sta     LINNUM
        lda     HIGHDS+1
        sta     LINNUM+1
@last:  jsr     FNDLIN                  ; the last line must be there
        bcc     @fc
        lda     LOWTR                   ; HIGHTR = the line after it (its
        ldx     LOWTR+1                 ; header: text.s)
        jsr     hdr_rd
        lda     ln_h
        sta     HIGHTR
        lda     ln_h+1
        sta     HIGHTR+1
@first: lda     HIGHDS
        sta     LINNUM
        lda     HIGHDS+1
        sta     LINNUM+1
        jsr     FNDLIN                  ; LOWTR = the first line in range
        lda     LOWTR
        cmp     HIGHTR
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
; dialect is Bad file mode (decision 76: a mismatch during MERGE is an
; error); any other line with no number is Direct statement in file.
; From a program, the program ends (prog_stop) and the file is read.
; ------------------------------------------------------------
MERGE:
        jsr     lsav_ropen              ; loadsave.s
        pha
        jsr     CHRGOT
        jne     lsav_syn                ; closes the file
        pla
        sta     lsav_fd
        lda     #$01
        sta     lsav_merge
        stz     auto_run
        stz     auto_on
        jsr     prog_stop
        jmp     lsav_go                 ; the rest as LOAD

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
; other statements' scratch); ren_inc, ren_lnum and ren_p1 to ren_p3 in
; INBUF (in_u, ram.s).

RENUM:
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
        jsr     o4_linx
        beq     @check
@old:   jsr     CHKCOM
        ldx     #ren_mm-o4_words
        jsr     o4_linx
        beq     @check
        jsr     CHKCOM
        jsr     o4_incarg               ; (C from CHKCOM's CHRGET)
        lda     LINNUM
        sta     ren_inc
        lda     LINNUM+1
        sta     ren_inc+1

@check: jsr     ptr_off                 ; the numbers change (program.s)
        ldx     #ren_mm-o4_words        ; no line below old may be at or
        jsr     o4_fndx                 ; above new
        lda     LOWTR
        sta     HIGHDS
        lda     LOWTR+1
        sta     HIGHDS+1
        ldx     #ren_nn-o4_words
        jsr     o4_fndx
        lda     LOWTR
        cmp     HIGHDS
        lda     LOWTR+1
        sbc     HIGHDS+1
        bcc     @fc
        jsr     o4_ren_top              ; the last new number <= 65529
@count: lda     HIGHDS                  ; (the headers: text.s)
        ldx     HIGHDS+1
        jsr     hdr_rd
        lda     ln_h+1
        beq     @chk                    ; no lines
        tax
        lda     ln_h
        sta     HIGHDS
        stx     HIGHDS+1
        jsr     hdr_rd
        lda     ln_h+1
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
@chk:   lda     #<(TXTTAB+1)            ; no line may list past 254
        sta     ren_at                  ; characters after it
        lda     #>(TXTTAB+1)
        sta     ren_at+1
@cl:    jsr     ren_line                ; LOWTRX = HIGHTR = it, in RAM
        beq     @go
        ldy     #2                      ; ren_val = the line's own number
        lda     (HIGHTR),y
        sta     ren_val
        tax
        iny
        lda     (HIGHTR),y
        sta     ren_val+1
        jsr     list_len                ; (keeps ren_val; list_cnt = its
        ldy     #3                      ; listed length now) ren_next_lc
        jsr     ren_lc_line             ; reads from Y+1: the text
@cs:    phy                             ; (ren_lc_line keeps Y)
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

@go:    lda     #<(TXTTAB+1)            ; every line number in the text
        sta     ren_at
        lda     #>(TXTTAB+1)
        sta     ren_at+1
@line:  lda     #$80                    ; to be changed (ln_ramw)
        jsr     ren_linew
        beq     @hdrs
        ldy     #2
        lda     (HIGHTR),y
        sta     ren_lnum
        iny
        lda     (HIGHTR),y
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
@hdr:   jsr     ren_hdr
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
        jmp     list_stop               ; from a program it ends

; ren_line — the line at ren_at, whole, in RAM (text.s ln_ram): LOWTRX
; and HIGHTR point at it. Z=1 at the end of the program, where there is
; no line. ren_linew: the same, A = $80, for a line to be changed
; (ln_ramw). A, X and Y changed.
ren_line:
        lda     #0
ren_linew:
        pha
        lda     ren_at
        ldx     ren_at+1
        jsr     hdr_rd
        pla
        ldx     ln_h+1
        beq     @rts                    ; the end
        asl     a
        lda     ren_at
        ldx     ren_at+1
        bcs     :+
        jsr     ln_ram
        bra     @set
:       jsr     ln_ramw
@set:   lda     LOWTRX
        sta     HIGHTR
        lda     LOWTRX+1
        sta     HIGHTR+1                ; (not 0: Z=0)
@rts:   rts

; ren_lc_line — ren_next_lc is to look at a new line: no words before.
ren_lc_line:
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
; of ON TIMER(n) GOSUB 0 (no subroutine), by decision "Line number 0 as
; a sentinel". ren_p1 to ren_p3 keep the
; bytes before, spaces left out, the nearest first.
ren_next_lc:
@byte:  iny
        lda     (HIGHTR),y
        beq     @end
        cmp     #' '
        beq     @byte
        cmp     #$FF                    ; a function: its token is no word
        bne     @nofn                   ; here (a $FF in a string or a
        iny                             ; remark, kept as typed, may be
        lda     (HIGHTR),y              ; the line's last byte)
        beq     @end
        cmp     #TOKEN_TIMER            ; ON TIMER: its GOSUB 0 is none
        bne     @fn
        ldx     ren_p1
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
        jmp     ln_done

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

; ren_digits — A = how many digits X:A has in decimal (1-5), by
; num_digits (numbuf and DEST are changed; no offer can be waiting while
; a statement runs). X and Y are changed.
ren_digits:
        sta     DEST
        stx     DEST+1
        jsr     num_digits
        tya
        rts

; ren_ge_mm — C=1 when the line at LOWTR, its header in ln_h (ren_hdr),
; is numbered from ren_mm up: one that RENUM renumbers.
ren_ge_mm:
        lda     ln_h+2
        cmp     ren_mm
        lda     ln_h+3
        sbc     ren_mm+1
        rts

; ren_hdr — ln_h = the header of the line at LOWTR (text.s hdr_rd); Z=1
; at the end of the program. A, X and Y changed.
ren_hdr:
        lda     LOWTR
        ldx     LOWTR+1
        jsr     hdr_rd
        lda     ln_h+1
        rts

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
@walk:  jsr     ren_hdr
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
        bcs     @new
        lda     ren_val
        sta     ren_new
        lda     ren_val+1
        sta     ren_new+1
        sec
        rts
@new:   lda     ren_cur
        sta     ren_new
        lda     ren_cur+1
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

; o4_ren_top — ren_cur = the first new number, LOWTR = the first line
; (RENUM's count uses only ren_cur).
o4_ren_top:
        lda     ren_nn
        sta     ren_cur
        lda     ren_nn+1
        sta     ren_cur+1
        lda     #<(TXTTAB+1)
        sta     LOWTR
        lda     #>(TXTTAB+1)
        sta     LOWTR+1
        rts

; ren_undef — print "Undefined line <ren_val> in <ren_lnum>" on a line of
; its own (GW-BASIC's SCCLIN: CRDONZ, LINM, LINPRT, INPRT).
ren_undef:
        jsr     CRDONZ
        lda     #ren_msg-msgs
        jsr     msg_out
        lda     ren_val+1
        ldx     ren_val
        jsr     LINPRTNS
        lda     #QT_IN-msgs
        jsr     msg_out
        lda     ren_lnum+1
        ldx     ren_lnum
        jmp     LINPRT

; ren_msg is in message.s.
