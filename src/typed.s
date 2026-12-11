; Typed-only commands (decisions 91 and 93): recognised only as the
; first word of a line typed at the prompt, and never tokenized, so in a
; program their letters are ordinary text (30 PRINT "X":CONT is a Syntax
; error in 30): CONT, AUTO, RENUM, DELETE and MERGE. Also here: the
; current line "." (LINSPC) and AUTO's part in the main loop.

.segment "CODE"

; Each word with its last letter's bit 7 set, then a 0; and its command's
; address less 1 (RTS style), in the same order.
typed_words:
        htasc   "CONT"
        htasc   "AUTO"
        htasc   "RENUM"
        htasc   "DELETE"
        htasc   "MERGE"
        .byte   0
typed_addrs:
        .word   CONT-1
        .word   AUTO-1
        .word   RENUM-1
        .word   DELETE-1
        .word   MERGE-1

; The current line, "." (Altair 4.0 manual, "the current line number may
; be designated by a period"): the last line typed, listed, or where an
; error stopped a program (GW-BASIC's DOT: GWMAIN.ASM 476-480 and 683,
; GWLIST.ASM 331).
dot:    .word   0

; AUTO: 0 when off; else the character shown after the line number, " "
; or "*" when the line exists (GW-BASIC's AUTFLG). The next line and the
; increment, which starts at 0, as GW-BASIC's AUTINC does: AUTO 100, with
; no AUTO before it is an Illegal function call.
auto_on:        .byte   0
auto_line:      .word   0
auto_inc:       .word   0
; The number and its mark, offered in the line editor; auto_len is not 0
; while the offer waits for CHRIN to make it.
auto_text:      .res    6
auto_len:       .byte   0

; numbuf — num_digits's digits.
numbuf:         .res    5
numch:          .byte   0

; ------------------------------------------------------------
; typed_cmd — the main loop calls this with a typed line that has no line
; number, TXTPTR at its first character (in INBUF, not crunched). Returns
; if the line does not start with a typed-only word, in either case.
; Otherwise runs the command, which never returns. A command is entered
; by jmp as a statement would be after CHRGET: TXTPTR on the first
; character after the word (spaces skipped), A and the flags from CHRGOT
; (Z=1 at the line's end or a ":"), the stack as a typed line runs with
; it, SAVSTK set. CURLIN is $FFFF and SAVTXT the fake end of program, so
; an error is a direct statement's. The text after the word is as typed;
; a command that evaluates an expression crunches it first (MERGE).
; ------------------------------------------------------------
typed_cmd:
        ldx     #$FF
        stz     EOLPNTR                 ; the word's number
@word:  ldy     #$FF
@char:  inx
        iny
        lda     (TXTPTR),y
        bmi     @miss
        jsr     dialect_upper
        eor     typed_words,x
        beq     @char                   ; the same, and more to come
        cmp     #$80
        beq     @found                  ; the same, and the word's last
@miss:  lda     typed_words,x           ; to the end of the word
        inx
        asl     a
        bcc     @miss
        dex
        inc     EOLPNTR
        lda     typed_words+1,x
        bne     @word
        rts
@found: pla                             ; it does not return
        pla
        jsr     ADDON                   ; TXTPTR at the word's last letter
        tsx
        stx     SAVSTK
        lda     EOLPNTR
        asl     a
        tax
        lda     typed_addrs+1,x
        pha
        lda     typed_addrs,x
        pha
        jsr     CHRGET
        rts                             ; to the command

; ------------------------------------------------------------
; CONT — go on where STOP, END, Ctrl-C or the program's end left off.
; What follows the word on the line is never read: GW-BASIC's CONT
; (BIMISC.ASM 639-651) makes no test for the statement's end, as STOP
; and END do, and NEWSTT goes on at OLDTXT.
; ------------------------------------------------------------
CONT:
        ldx     #ERR_CANTCONT
        ldy     OLDTEXT+1
        bne     :+
        jmp     ERROR
:       lda     OLDTEXT
        sta     TXTPTR
        sty     TXTPTR+1
        lda     OLDLIN
        ldy     OLDLIN+1
        sta     CURLIN
        sty     CURLIN+1
        jmp     NEWSTT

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

; ------------------------------------------------------------
; AUTO [line][,[increment]] (Altair 4.0 manual, 1-3a; GW-BASIC's AUTO,
; GWMAIN.ASM 2539-2575): line 10 and increment 10 when not given; a
; comma with no increment after it takes the last AUTO's. A missing line
; before the comma is 0, as GW-BASIC's LINSPC gives. An increment of 0
; is an Illegal function call. The main loop does the rest (auto_prompt,
; auto_typed, auto_star, auto_next).
; ------------------------------------------------------------
AUTO:
        php
        ldx     #10
        stx     auto_line
        stz     auto_line+1
        plp
        beq     @inc10                  ; AUTO: 10,10
        jsr     linspc_end
        php
        lda     LINNUM
        sta     auto_line
        lda     LINNUM+1
        sta     auto_line+1
        plp
        beq     @inc10
        jsr     CHKCOM
        beq     @last                   ; AUTO n, : the last increment
        jsr     LINGET
        jsr     CHRGOT
        jne     SYNERR
        bra     @inc
@inc10: lda     #10
        sta     LINNUM
        stz     LINNUM+1
        bra     @inc
@last:  lda     auto_inc
        sta     LINNUM
        lda     auto_inc+1
        sta     LINNUM+1
@inc:   lda     LINNUM
        ora     LINNUM+1
        jeq     IQERR
        lda     LINNUM
        sta     auto_inc
        lda     LINNUM+1
        sta     auto_inc+1
        lda     #' '
        sta     auto_on
        jmp     L2351                   ; as GW-BASIC: no Ok

; ------------------------------------------------------------
; auto_prompt — before the main loop reads a typed line: in AUTO, the
; line number and " ", or "*" when that line exists, waits in auto_text
; for CHRIN to offer in the line editor, where it can be changed as if
; typed. (GW-BASIC prints them on the screen, where its editor reads
; them back with the line: MAIN, GWMAIN.ASM 609-622.)
; ------------------------------------------------------------
auto_prompt:
        lda     auto_on
        beq     @rts
        lda     lsav_fd                 ; LOAD or MERGE is reading
        bne     @rts
        lda     auto_line
        sta     LINNUM
        sta     DEST
        lda     auto_line+1
        sta     LINNUM+1
        sta     DEST+1
        jsr     FNDLIN
        lda     #' '
        bcc     :+
        lda     #'*'
:       sta     auto_on
        jsr     num_digits
        ldx     #$FF
:       inx
        lda     numbuf,x
        sta     auto_text,x
        dey
        bne     :-
        inx
        lda     auto_on
        sta     auto_text,x
        inx
        stx     auto_len
@rts:   rts

; ------------------------------------------------------------
; auto_poke — CHRIN calls this when a read of con: has started the line
; editor and auto_len is not 0: the number goes in the line editor as
; typed (term.rst, Non-blocking Read Line: "poke the text after the first
; read()"). Home, then room for it, so a key typed already stays after
; it. A, X and Y are changed.
; ------------------------------------------------------------
auto_poke:
        ldy     auto_len
:       dey
        lda     auto_text,y
        sta     RIA_XSTACK
        tya
        bne     :-
        lda     #'@'                    ; CSI n @ (ICH), then CSI H (Home),
        sta     RIA_XSTACK              ; pushed last to first
        lda     auto_len
        ora     #'0'
        sta     RIA_XSTACK
        ldx     #4
:       lda     @home,x
        sta     RIA_XSTACK
        dex
        bpl     :-
        stz     auto_len
        lda     #RIA_OP_RLN_POKE
        sta     RIA_OP
        jmp     RIA_SPIN
@home:  .byte   $1B, '[', 'H', $1B, '['

; ------------------------------------------------------------
; auto_typed — the main loop calls this after INLIN, A = its signal (3
; for Ctrl-C). Ctrl-C ends AUTO: dialect 4 goes back to OK, as the Altair
; 4.0 manual's example shows ("120 ^C" / "OK"); dialect 5 reads the next
; line with no Ok, as GW-BASIC's MAIN does (GWMAIN.ASM 624-629). A line
; that came before the number could be offered (typed ahead of it) gets
; the number in front, as if the editor had shown it. Returns X/Y =
; INBUF-1, as INLIN does.
; ------------------------------------------------------------
auto_typed:
        ldx     auto_on
        beq     @done
        cmp     #$03
        bne     @line
        stz     auto_on
        stz     auto_len
        pla                             ; it does not return
        pla
.if DIALECT = 4
        jmp     RESTART
.else
        jmp     L2351
.endif
@line:  lda     auto_len
        beq     @done
        ldx     #$FF                    ; X = the line's length
:       inx
        lda     __INBUF_START__,x
        bne     :-
        txa                             ; no longer than 254 with it
        clc
        adc     auto_len
        bcs     @cut
        cmp     #$FF
        bcc     @fits
@cut:   lda     #$FE
        sec
        sbc     auto_len
        tax
        stz     __INBUF_START__,x
@fits:  txa                             ; move it up, its 0 too
        clc
        adc     auto_len
        tay
:       lda     __INBUF_START__,x
        sta     __INBUF_START__,y
        dey
        dex
        cpx     #$FF
        bne     :-
        ldy     auto_len
:       dey
        lda     auto_text,y
        sta     __INBUF_START__,y
        tya
        bne     :-
        stz     auto_len
@done:  ldx     #<(__INBUF_START__-1)
        ldy     #>(__INBUF_START__-1)
        rts

; ------------------------------------------------------------
; auto_star — NUMBERED_LINE calls this after LINGET, which leaves TXTPTR
; past any spaces after the number. As GW-BASIC's MAIN (GWMAIN.ASM
; 641-663): back up to just after the number (BAKSP, 1411-1421: over
; spaces, tabs and line feeds), step over the "*" AUTO showed (NTASTC),
; then eat one space; any more spaces are kept as typed, and LIST shows
; them after the one space it prints, so an indented listing lists back
; as it was typed.
; ------------------------------------------------------------
auto_star:
        ldx     TXTPTR
@back:  dex
        lda     __INBUF_START__,x
        cmp     #' '
        beq     @back
        cmp     #$09
        beq     @back
        cmp     #$0A
        beq     @back
        inx
        lda     auto_on
        cmp     #'*'
        bne     @space
        cmp     __INBUF_START__,x
        bne     @space
        inx
@space: lda     __INBUF_START__,x
        cmp     #' '
        bne     @done
        inx
@done:  stx     TXTPTR
        rts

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
; a range given backwards is one too. With nothing given, or only "-",
; Illegal function call. What follows must be the end, else Syntax error
; (checked after the lines, as GW-BASIC's EOSCHK is). Variables are
; cleared, as any change to the program does, and BASIC goes back to OK.
; ------------------------------------------------------------
DELETE:
        jeq     @fc                     ; DELETE
        cmp     #','
        jeq     @fc
        cmp     #'-'
        php                             ; Z=1: no first number
        jsr     linspc_end
        php
        ldx     LINNUM
        stx     HIGHDS                  ; HIGHDS = the first number
        ldx     LINNUM+1
        stx     HIGHDS+1
        plp
        beq     @one
        cmp     #','
        beq     @one
        cmp     #'-'
        jne     SYNERR
        jsr     CHRGET
        beq     @open
        jsr     linspc_end
        beq     @last
        cmp     #','
        jne     SYNERR
        bra     @last
@open:  plp                             ; n-: to the end, if n was given
        beq     @fc
        php
        lda     VARTAB                  ; the end of the program
        sec
        sbc     #2
        sta     HIGHTR
        lda     VARTAB+1
        sbc     #0
        sta     HIGHTR+1
        bra     @first
@one:   lda     HIGHDS
        sta     LINNUM
        lda     HIGHDS+1
        sta     LINNUM+1
@last:  jsr     FNDLIN                  ; the last line must be there
        bcc     @fc1
        lda     (LOWTR)                 ; HIGHTR = the line after it
        sta     HIGHTR
        ldy     #1
        lda     (LOWTR),y
        sta     HIGHTR+1
@first: plp
        lda     HIGHDS
        sta     LINNUM
        lda     HIGHDS+1
        sta     LINNUM+1
        jsr     FNDLIN                  ; LOWTR = the first line in range
        lda     LOWTR
        cmp     HIGHTR
        lda     LOWTR+1
        sbc     HIGHTR+1
        bcs     @fc
        jsr     CHRGOT
        jne     SYNERR
        lda     LOWTR                   ; move the rest down over them
        sta     DEST
        lda     LOWTR+1
        sta     DEST+1
        lda     HIGHTR
        sta     INDEX
        lda     HIGHTR+1
        sta     INDEX+1
        jsr     mem_down
        jsr     setptrs_edit            ; clears variables, as an edit does
        jsr     LE33D
        jsr     close_raise
        jmp     RESTART
@fc1:   plp
@fc:    jmp     IQERR

; mem_down — copy (INDEX) up to VARTAB down to (DEST); VARTAB = the end
; of the copy.
mem_down:
        lda     INDEX
        cmp     VARTAB
        lda     INDEX+1
        sbc     VARTAB+1
        bcs     @done
        lda     (INDEX)
        sta     (DEST)
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       inc     DEST
        bne     mem_down
        inc     DEST+1
        bra     mem_down
@done:  lda     DEST
        sta     VARTAB
        lda     DEST+1
        sta     VARTAB+1
        rts

; ------------------------------------------------------------
; MERGE "name" (Altair 4.0 manual 2-5e; GW-BASIC's MERGE, DSKCOM.ASM
; 432-460): the file's lines go in as if typed, replacing lines with the
; same number, and BASIC goes back to OK. What follows the name must be
; the end, else Syntax error, after the file is opened (as GW-BASIC). A
; first line that names this dialect is skipped; one that names another
; dialect is Bad file mode (decision 76: a mismatch during MERGE is an
; error); any other line with no number is Direct statement in file.
; ------------------------------------------------------------
MERGE:
        jsr     typed_crunch
        jsr     ria_push_string
        lda     #O_RDONLY
        jsr     ria_open
        jcs     os_error
        pha
        jsr     CHRGOT
        beq     :+
        pla
        jsr     ria_close
        jmp     SYNERR
:       pla
        sta     lsav_fd
        lda     #$01
        sta     lsav_merge
        sta     lsav_first              ; a dialect line may come first
        stz     auto_run
        stz     auto_on
        stz     TEMP1                   ; lsav_load_chrin's line count
        lda     #<lsav_load_chrin
        sta     getln_vec
        lda     #>lsav_load_chrin
        sta     getln_vec+1
        jmp     L2351

; typed_crunch — crunch the rest of a typed command's line into KBUF and
; read it from there: A and the flags from CHRGET.
typed_crunch:
        jsr     PARSE_INPUT_LINE
        lda     #<(KBUF-1)
        sta     TXTPTR
        lda     #>(KBUF-1)
        sta     TXTPTR+1
        jmp     CHRGET

; ------------------------------------------------------------
; RENUM [new[,[old][,increment]]] (Altair 4.0 manual 1-3a2; GW-BASIC's
; RESEQ, GWMAIN.ASM 3101-3313). The lines from old (default the first)
; are numbered from new (default 10) by increment (default 10). If that
; would put a line before one that is not renumbered, or number a line
; past 65529, or the increment is 0: Illegal function call, before
; anything changes. Line numbers in the program change wherever
; GW-BASIC's cruncher takes a number as a line number (LINRES,
; GWMAIN.ASM 1189-1213): after GOTO, GOSUB, THEN, ELSE, RESTORE, RESUME,
; RUN, LIST, RETURN and ERL, and on through a list (ON n GOTO a,b and
; ERL=n) until a word or a name; ON ERROR GOTO 0 keeps its 0 (SCCLIN,
; 3247-3256). A number that names no line stays as it is, and
; "Undefined line n in m" is printed, m the line's number before RENUM
; (GW-BASIC scans before it renumbers).
;
; This port keeps line numbers in a line as text, as Altair BASIC does,
; so a line can grow or shrink. A dry pass first works out every line's
; new length: a line that would pass 255 bytes is Line buffer overflow,
; and a program that would not fit Out of memory, both before anything
; changes. Then the program and the variables move up by the most it
; ever grows, and each line is rebuilt in KBUF and copied down to its
; place; the variables follow it down.
; Variables, open files, FOR and GOSUB and the READ place are kept, as
; GW-BASIC's RESEQ keeps them (it ends at STPRDY, with no RUNC). Every
; pointer into the program follows its text (rel_walk): DEF FN's, READ's,
; ON ERROR's, RESUME's, CONT's, those in FOR and GOSUB, and every string
; variable or array element whose text lies in the program (A$="X", READ),
; which keeps pointing there, as in GW-BASIC (whose RESEQ moves no text)
; and so costs no string space. CONT: dialect 5 goes on (GW-BASIC's RESEQ leaves OLDTXT);
; dialect 4 cannot ("execution cannot continue if the program was
; modified during the break", Altair 4.0 manual, CONT).
; ------------------------------------------------------------
ren_nn:         .word   0       ; the first new number
ren_mm:         .word   0       ; lines from this one are renumbered
ren_inc:        .word   0
ren_cur:        .word   0       ; ren_find: the new number so far
ren_val:        .word   0       ; a line number in the text
ren_new:        .word   0       ; ... and what it becomes
ren_lnum:       .word   0       ; the line being rebuilt, as it was
ren_grow:       .word   0       ; growth of the lines so far
ren_max:        .word   0       ; the most it grows at any line
gap_lo:         .word   0       ; rebuilt lines end here; the lines not
gap_hi:         .word   0       ; yet rebuilt start here
ren_prt:        .byte   0       ; 0: the dry pass; 1: rebuild
ren_ok:         .byte   0       ; 1: a number here is a line number
ren_eg:         .byte   0       ; 1: after ERROR; 2: after ERROR GOTO
ren_go:         .byte   0       ; 1: after GO (GO TO, GO SUB)
ren_ovf:        .byte   0       ; not 0: the rebuilt line is too long
ren_old:        .byte   0       ; the old line's length
ren_ys:         .byte   0
ren_ye:         .byte   0
ren_xs:         .byte   0
ren_tok:        .byte   0
ren_big:        .byte   0       ; 1: digits past 65529, no line number
ren_pg:         .word   0       ; the most a line has grown part way
ren_gb:         .word   0       ; ren_grow before the line
rel_mode:       .byte   0       ; rel_walk: 0 move up, 1 find, 2 set
rel_on:         .byte   0       ; bit 7: ren_put follows the pointers
rel_lo:         .word   0       ; pointers up to here are done
rel_hi:         .word   0       ; the rebuild's old address
rel_v:          .word   0       ; ... and where it goes
rel_tgt:        .word   0       ; the next table entry the rebuild meets
rel_hn:         .byte   0       ; entries in the heap
rel_tn:         .byte   0       ; entries in the table
rel_i:          .byte   0       ; entries the rebuild has reached
rel_sz:         .byte   0       ; rel_sift: the heap's size
rel_val:        .word   0
rel_ovt:        .word   0       ; VARTAB and ARYTAB before RENUM
rel_oat:        .word   0
rel_d:          .word   0
rel_ae:         .word   0       ; rel_walk: the end of an array
rel_y:          .byte   0       ; rel_do: the offset of the word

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
        jsr     linspc_end
        php
        lda     LINNUM
        sta     ren_nn
        lda     LINNUM+1
        sta     ren_nn+1
        plp
        beq     @check
@old:   jsr     CHKCOM
        jsr     linspc_end
        php
        lda     LINNUM
        sta     ren_mm
        lda     LINNUM+1
        sta     ren_mm+1
        plp
        beq     @check
        jsr     CHKCOM
        jsr     LINGET
        jsr     CHRGOT
        jne     SYNERR
        lda     LINNUM
        ora     LINNUM+1
        jeq     IQERR
        lda     LINNUM
        sta     ren_inc
        lda     LINNUM+1
        sta     ren_inc+1

@check: lda     ren_mm                  ; no line below old may be at or
        sta     LINNUM                  ; above new
        lda     ren_mm+1
        sta     LINNUM+1
        jsr     FNDLIN
        lda     LOWTR
        sta     HIGHDS
        lda     LOWTR+1
        sta     HIGHDS+1
        lda     ren_nn
        sta     LINNUM
        lda     ren_nn+1
        sta     LINNUM+1
        jsr     FNDLIN
        lda     LOWTR
        cmp     HIGHDS
        lda     LOWTR+1
        sbc     HIGHDS+1
        bcc     @fc
        lda     ren_nn                  ; the last new number <= 65529
        sta     ren_cur
        lda     ren_nn+1
        sta     ren_cur+1
@count: ldy     #1
        lda     (HIGHDS),y
        beq     @dry                    ; no lines
        tax
        lda     (HIGHDS)
        sta     HIGHDS
        stx     HIGHDS+1
        lda     (HIGHDS),y
        beq     @dry                    ; that was the last
        clc
        lda     ren_cur
        adc     ren_inc
        sta     ren_cur
        lda     ren_cur+1
        adc     ren_inc+1
        sta     ren_cur+1
        bcs     @fc
        lda     ren_cur
        cmp     #<65530
        lda     ren_cur+1
        sbc     #>65530
        bcc     @count
@fc:    jmp     IQERR

@dry:   stz     ren_prt
        stz     gap_lo+1                ; no gap: the walk never jumps
        lda     #<(__TXTTAB_START__+1)
        sta     HIGHTR
        lda     #>(__TXTTAB_START__+1)
        sta     HIGHTR+1
        jsr     ren_pass
        clc                             ; room for the program and the
        lda     STREND                  ; variables to move up
        adc     ren_max
        tax
        lda     STREND+1
        adc     ren_max+1
        bcs     @om
        cpx     FRETOP
        sbc     FRETOP+1
        bcc     @move
@om:    jmp     MEMERR

@move:  lda     VARTAB
        sta     rel_ovt
        lda     VARTAB+1
        sta     rel_ovt+1
        lda     ARYTAB
        sta     rel_oat
        lda     ARYTAB+1
        sta     rel_oat+1
        lda     ren_max
        ora     ren_max+1
        beq     @moved0
        lda     STREND                  ; INDEX = the end of the arrays,
        sta     INDEX                   ; DEST = where it moves to
        clc
        adc     ren_max
        sta     DEST
        lda     STREND+1
        sta     INDEX+1
        adc     ren_max+1
        sta     DEST+1
@up:    lda     INDEX
        cmp     #<(__TXTTAB_START__+1)
        bne     :+
        lda     INDEX+1
        cmp     #>(__TXTTAB_START__+1)
        beq     @moved
:       lda     INDEX
        bne     :+
        dec     INDEX+1
:       dec     INDEX
        lda     DEST
        bne     :+
        dec     DEST+1
:       dec     DEST
        lda     (INDEX)
        sta     (DEST)
        bra     @up
@moved0:
        lda     #<(__TXTTAB_START__+1)
        sta     DEST
        lda     #>(__TXTTAB_START__+1)
        sta     DEST+1
@moved: lda     DEST                    ; the lines start here now
        sta     HIGHTR
        lda     DEST+1
        sta     HIGHTR+1
        ldx     #VARTAB                 ; the variables too
        jsr     ren_addmax
        ldx     #ARYTAB
        jsr     ren_addmax
        ldx     #STREND
        jsr     ren_addmax
        stz     rel_mode                ; the pointers too
        jsr     rel_walk
        lda     HIGHTR                  ; the first the rebuild meets
        sec
        sbc     #1
        sta     rel_hi
        sta     rel_lo
        lda     HIGHTR+1
        sbc     #0
        sta     rel_hi+1
        sta     rel_lo+1
        jsr     rel_first
        lda     #$80
        sta     rel_on
        inc     ren_prt
        jsr     ren_pass
        stz     rel_on
        stz     gap_lo+1                ; the walk below never jumps
        lda     ren_nn                  ; number the lines
        sta     ren_cur
        lda     ren_nn+1
        sta     ren_cur+1
        lda     #<(__TXTTAB_START__+1)
        sta     LOWTR
        lda     #>(__TXTTAB_START__+1)
        sta     LOWTR+1
@hdr:   ldy     #1
        lda     (LOWTR),y
        beq     @done
        jsr     ren_ge_mm
        bcc     @nexth
        ldy     #2
        lda     ren_cur
        sta     (LOWTR),y
        iny
        lda     ren_cur+1
        sta     (LOWTR),y
        jsr     ren_step
@nexth: jsr     ren_next
        bra     @hdr
@done:  jsr     LE33D                   ; links
.if DIALECT = 4
        stz     OLDTEXT+1               ; Altair: no CONT after a change
.endif
        sec                             ; FOR's variables have moved by
        lda     VARTAB                  ; rel_d = VARTAB - its old place
        sbc     rel_ovt
        sta     rel_d
        lda     VARTAB+1
        sbc     rel_ovt+1
        sta     rel_d+1
        ldx     SAVSTK
@for:   lda     STACK+1,x
        cmp     #TOKEN_GOSUB
        bne     :+
        txa                             ; GOSUB: 5 bytes and the return
        adc     #7-1                    ; to NEWSTT under them (C=1)
        bra     @nfr
:       cmp     #TOKEN_FOR
        bne     @fordone
        lda     STACK+2,x               ; its variable
        cmp     rel_ovt
        lda     STACK+3,x
        sbc     rel_ovt+1
        bcc     @nfor
        lda     STACK+2,x
        cmp     rel_oat
        lda     STACK+3,x
        sbc     rel_oat+1
        bcs     @nfor
        clc
        lda     STACK+2,x
        adc     rel_d
        sta     STACK+2,x
        lda     STACK+3,x
        adc     rel_d+1
        sta     STACK+3,x
@nfor:  txa
        clc
        adc     #BYTES_PER_FRAME
@nfr:   bcs     @fordone
        tax
        bra     @for
@fordone:
        jmp     RESTART

; ren_addmax — the word at X (zero page) += ren_max.
ren_addmax:
        clc
        lda     0,x
        adc     ren_max
        sta     0,x
        lda     1,x
        adc     ren_max+1
        sta     1,x
        rts

; ------------------------------------------------------------
; rel_walk — each pointer that follows the program text: READ's place,
; ON ERROR's line, RESUME's statement, CONT's, every DEF FN's text, every
; string variable's and string array element's text, the string
; temporaries still held (a function that ignores its string argument
; keeps one until STOP, END or an error), and the text places in FOR and
; GOSUB frames above SAVSTK. rel_mode says what is done with its value
; (rel_do). A typed command runs RENUM, so no FN call is live (ERROR and
; STKINI drop them).
;
; The rebuild relocates them a batch at a time. A walk gathers the
; RELK least pointers above rel_lo into a heap (as a multiset: a value
; equal to the greatest is left out), which is sorted into a table
; (rel_tab). As the rebuild reaches each, rel_hook notes where it goes;
; once it has reached them all, one walk sets every pointer from rel_lo
; to there (a binary search), every pointer up to the rebuild's place
; (bytes it skipped) to the place it puts the next byte, and gathers the
; next batch. So there are about pointers / RELK walks, not one walk
; for each pointer.
; rel_first — the first batch: the least pointers above rel_lo.
; rel_win — the batch is reached: set its pointers, gather the next.
; ------------------------------------------------------------
RELK    = 42                            ; 6 * 42 bytes of INBUF, free
rel_hlo = __INBUF_START__               ; once a typed command runs:
rel_hhi = rel_hlo+RELK                  ; the heap,
rel_olo = rel_hhi+RELK                  ; the table's old addresses,
rel_ohi = rel_olo+RELK
rel_nlo = rel_ohi+RELK                  ; and its new ones
rel_nhi = rel_nlo+RELK
.assert rel_nhi+RELK <= __INBUF_START__+__INBUF_SIZE__, error, "RELK"
rel_zp: .byte   DATPTR, TRAPPTR, ERRTXT, OLDTEXT
rel_zp_end:

rel_first:
        lda     #1
        bra     :+
rel_win:
        lda     #2
:       sta     rel_mode
        stz     rel_hn
        jsr     rel_walk
        lda     rel_hi                  ; done up to the rebuild's place
        sta     rel_lo
        lda     rel_hi+1
        sta     rel_lo+1
        ldx     rel_hn                  ; heapsort: the greatest to the end
@sort:  cpx     #2
        bcc     @sorted
        dex
        lda     rel_hlo,x
        sta     rel_val
        lda     rel_hhi,x
        sta     rel_val+1
        lda     rel_hlo
        sta     rel_hlo,x
        lda     rel_hhi
        sta     rel_hhi,x
        stx     rel_sz
        phx
        jsr     rel_sift
        plx
        bra     @sort
@sorted:
        ldx     rel_hn                  ; the table
        stx     rel_tn
        stz     rel_i
        lda     #$FF
        sta     rel_tgt
        sta     rel_tgt+1
        dex
        bmi     @rts
:       lda     rel_hlo,x
        sta     rel_olo,x
        lda     rel_hhi,x
        sta     rel_ohi,x
        dex
        bpl     :-
        lda     rel_olo
        sta     rel_tgt
        lda     rel_ohi
        sta     rel_tgt+1
@rts:   rts

; rel_sift — rel_val into the heap from its root down; rel_sz entries.
rel_sift:
        ldx     #0
@sd:    txa                             ; its first child
        asl     a
        inc     a
        cmp     rel_sz
        bcs     @place
        tay
        iny
        cpy     rel_sz
        bcs     @one
        lda     rel_hlo-1,y             ; the greater child
        cmp     rel_hlo,y
        lda     rel_hhi-1,y
        sbc     rel_hhi,y
        bcc     @use
@one:   dey
@use:   lda     rel_val                 ; at least as great: here
        cmp     rel_hlo,y
        lda     rel_val+1
        sbc     rel_hhi,y
        bcs     @place
        lda     rel_hlo,y
        sta     rel_hlo,x
        lda     rel_hhi,y
        sta     rel_hhi,x
        tya
        tax
        bra     @sd
@place: lda     rel_val
        sta     rel_hlo,x
        lda     rel_val+1
        sta     rel_hhi,x
        rts

rel_walk:
        stz     rel_ptr+1
        ldx     #rel_zp_end-rel_zp-1
:       lda     rel_zp,x
        sta     rel_ptr
        phx
        ldy     #0
        jsr     rel_do
        plx
        dex
        bpl     :-
        ldx     #TEMPST                 ; the string temporaries held
@t:     cpx     TEMPPT
        bcs     @tdone
        stx     rel_ptr
        phx
        ldy     #1
        jsr     rel_do
        plx
        inx
        inx
        inx
        bra     @t
@tdone:
        lda     VARTAB                  ; the simple variables: a function's
        ldx     VARTAB+1                ; name has bit 7 set in its first
@v:     sta     rel_ptr                 ; byte, and bit 5 there or bit 7
        stx     rel_ptr+1               ; clear in the second (var.s); a
        cpx     ARYTAB+1                ; string's has bit 7 clear in the
        bne     :+                      ; first and set in the second
        cmp     ARYTAB
        beq     @arys
:       ldy     #1
        lda     (rel_ptr)
        bpl     @str
        and     #$20
        bne     @fn
        lda     (rel_ptr),y
        bmi     @vnext                  ; an integer
@fn:    ldy     #2                      ; its text pointer
        bra     @do
@str:   lda     (rel_ptr),y
        bpl     @vnext                  ; a number
        ldy     #3                      ; the descriptor's pointer
@do:    jsr     rel_do
@vnext: lda     rel_ptr
        ldx     rel_ptr+1
        clc
        adc     #BYTES_PER_VARIABLE
        bcc     @v
        inx
        bra     @v
@arys:  lda     ARYTAB                  ; the string arrays' elements
        ldx     ARYTAB+1
@a:     sta     rel_ptr
        stx     rel_ptr+1
        cpx     STREND+1
        bne     :+
        cmp     STREND
        beq     @frames
:       ldy     #2                      ; its end
        clc
        lda     (rel_ptr),y
        adc     rel_ptr
        sta     rel_ae
        iny
        lda     (rel_ptr),y
        adc     rel_ptr+1
        sta     rel_ae+1
        lda     (rel_ptr)
        bmi     @anext                  ; integers
        ldy     #1
        lda     (rel_ptr),y
        bpl     @anext                  ; numbers
        ldy     #4                      ; the first element
        lda     (rel_ptr),y
        asl     a
        adc     #5
        adc     rel_ptr
        sta     rel_ptr
        bcc     @el
        inc     rel_ptr+1
@el:    lda     rel_ptr
        cmp     rel_ae
        lda     rel_ptr+1
        sbc     rel_ae+1
        bcs     @anext
        ldy     #1
        jsr     rel_do
        lda     rel_ptr
        clc
        adc     #3
        sta     rel_ptr
        bcc     @el
        inc     rel_ptr+1
        bra     @el
@anext: lda     rel_ae
        ldx     rel_ae+1
        bra     @a
@frames:
        lda     #>STACK
        sta     rel_ptr+1
        ldx     SAVSTK
@f:     lda     STACK+1,x
        cmp     #TOKEN_GOSUB
        bne     @for
        txa                             ; GOSUB: the text place at 3
        clc
        adc     #<(STACK+4)
        sta     rel_ptr
        phx
        ldy     #0
        jsr     rel_do
        plx
        txa                             ; 5 bytes, and RETURN's return
        clc                             ; to NEWSTT under them
        adc     #7
        bcs     @rts
        tax
        bra     @f
@for:   cmp     #TOKEN_FOR
        bne     @rts
        lda     STACK+16,x              ; FOR: the text place at 14, high
        sta     rel_tmp                 ; byte first
        lda     STACK+15,x
        sta     rel_tmp+1
        lda     #<rel_tmp
        sta     rel_ptr
        lda     #>rel_tmp
        sta     rel_ptr+1
        phx
        ldy     #0
        jsr     rel_do
        plx
        lda     rel_tmp
        sta     STACK+16,x
        lda     rel_tmp+1
        sta     STACK+15,x
        lda     #>STACK
        sta     rel_ptr+1
        txa
        clc
        adc     #BYTES_PER_FRAME
        bcs     @rts
        tax
        bra     @f
@rts:   rts

rel_tmp:        .word   0

; rel_do — on the word at rel_ptr+Y, by rel_mode:
;   0 move up: one in the program before it moved += ren_max
;   1 find: one above rel_lo and in the program goes into the heap
;   2 set: one above rel_lo, up to the last table entry reached, becomes
;     that entry's new address; one up to rel_hi (bytes the rebuild
;     skipped) rel_v; others as find. Set values are at most rel_hi (a
;     line is never rebuilt above where it was), which is rel_lo after
;     the walk, so a pointer is never set twice.
rel_do: sty     rel_y
        lda     (rel_ptr),y
        sta     rel_val
        iny
        lda     (rel_ptr),y
        sta     rel_val+1
        lda     rel_mode
        jeq     @up
        lda     rel_lo                  ; done already, or not the program
        cmp     rel_val
        lda     rel_lo+1
        sbc     rel_val+1
        jcs     @rts
        lda     rel_mode
        lsr     a
        bcs     @cand
        ldx     rel_i                   ; set: up to the last reached?
        beq     @skip
        dex
        lda     rel_olo,x
        cmp     rel_val
        lda     rel_ohi,x
        sbc     rel_val+1
        bcc     @skip
        stz     rel_sz                  ; yes: the first entry not below
@bs:    cpx     rel_sz                  ; it, from rel_sz to X
        beq     @hit
        txa
        clc
        adc     rel_sz
        lsr     a
        tay
        lda     rel_olo,y
        cmp     rel_val
        lda     rel_ohi,y
        sbc     rel_val+1
        bcs     :+
        iny                             ; below it: after the middle
        sty     rel_sz
        bra     @bs
:       tya                             ; not below: to the middle
        tax
        bra     @bs
@hit:   lda     rel_nhi,x
        pha
        lda     rel_nlo,x
        plx
        jmp     @put
@skip:  lda     rel_hi                  ; up to rel_hi: rel_v
        cmp     rel_val
        lda     rel_hi+1
        sbc     rel_val+1
        bcc     @cand
        lda     rel_v
        ldx     rel_v+1
        jmp     @put
@cand:  lda     rel_val                 ; in the program?
        cmp     VARTAB
        lda     rel_val+1
        sbc     VARTAB+1
        bcs     @rts
        ldx     rel_hn                  ; into the heap
        cpx     #RELK
        bcs     @full
        inc     rel_hn
@sup:   txa                             ; sift up
        beq     @place
        dec     a
        lsr     a
        tay
        lda     rel_hlo,y
        cmp     rel_val
        lda     rel_hhi,y
        sbc     rel_val+1
        bcs     @place
        lda     rel_hlo,y
        sta     rel_hlo,x
        lda     rel_hhi,y
        sta     rel_hhi,x
        tya
        tax
        bra     @sup
@place: lda     rel_val
        sta     rel_hlo,x
        lda     rel_val+1
        sta     rel_hhi,x
@rts:   rts
@full:  lda     rel_val                 ; full: in place of the greatest,
        cmp     rel_hlo                 ; if below it
        lda     rel_val+1
        sbc     rel_hhi
        bcs     @rts
        stx     rel_sz
        jmp     rel_sift
@up:    lda     rel_val                 ; move up: in the program before
        cmp     #<(__TXTTAB_START__+1)  ; it moved, += ren_max
        lda     rel_val+1
        sbc     #>(__TXTTAB_START__+1)
        bcc     @rts
        lda     rel_val
        cmp     rel_ovt
        lda     rel_val+1
        sbc     rel_ovt+1
        bcs     @rts
        clc
        lda     rel_val
        adc     ren_max
        pha
        lda     rel_val+1
        adc     ren_max+1
        tax
        pla
@put:   ldy     rel_y
        sta     (rel_ptr),y
        iny
        txa
        sta     (rel_ptr),y
        rts

; rel_hook — ren_put's, while the lines are rebuilt: the byte at
; HIGHTR+Y goes to HIGHDS+X. Each table entry the rebuild reaches (or
; passes: bytes it skips go where the next byte does) goes there; once
; it has reached them all, rel_win. A, X and Y kept.
rel_hook:
        pha
        tya
        clc
        adc     HIGHTR
        sta     rel_hi
        lda     HIGHTR+1
        adc     #0
        sta     rel_hi+1
        lda     rel_hi
        cmp     rel_tgt
        lda     rel_hi+1
        sbc     rel_tgt+1
        bcc     @rts                    ; not there yet
        phx
        phy
        txa
        clc
        adc     HIGHDS
        sta     rel_v
        lda     HIGHDS+1
        adc     #0
        sta     rel_v+1
        ldx     rel_i
@r:     lda     rel_v
        sta     rel_nlo,x
        lda     rel_v+1
        sta     rel_nhi,x
        inx
        stx     rel_i
        cpx     rel_tn
        beq     @all
        lda     rel_hi                  ; the next one passed too?
        cmp     rel_olo,x
        lda     rel_hi+1
        sbc     rel_ohi,x
        bcs     @r
        lda     rel_olo,x
        sta     rel_tgt
        lda     rel_ohi,x
        sta     rel_tgt+1
        bra     :+
@all:   jsr     rel_win
:       ply
        plx
@rts:   pla
        rts

; ren_pass — rebuild every line from HIGHTR, into place from the start of
; the program when ren_prt is 1; work out ren_grow and ren_max either way.
ren_pass:
        lda     #<(__TXTTAB_START__+1)
        sta     HIGHDS
        lda     #>(__TXTTAB_START__+1)
        sta     HIGHDS+1
        stz     ren_grow
        stz     ren_grow+1
        stz     ren_max
        stz     ren_max+1
@line:  lda     ren_prt
        beq     :+
        lda     HIGHDS                  ; rebuilt up to here, not from here
        sta     gap_lo
        lda     HIGHDS+1
        sta     gap_lo+1
        lda     HIGHTR
        sta     gap_hi
        lda     HIGHTR+1
        sta     gap_hi+1
:       ldy     #1
        lda     (HIGHTR),y
        jeq     @end
        jsr     ren_line                ; X = the new length
        lda     ren_ovf
        beq     :+
        ldx     #ERR_LBO
        jmp     ERROR
:       clc                             ; ren_max covers the growth part
        lda     ren_grow                ; way through a line too, so a
        adc     ren_pg                  ; byte is never rebuilt above
        sta     ren_gb                  ; where it was (rel_hook)
        lda     ren_grow+1
        adc     ren_pg+1
        sta     ren_gb+1
        bmi     :+
        lda     ren_max
        cmp     ren_gb
        lda     ren_max+1
        sbc     ren_gb+1
        bcs     :+
        lda     ren_gb
        sta     ren_max
        lda     ren_gb+1
        sta     ren_max+1
:       txa                             ; ren_grow += new - old
        sec
        sbc     ren_old
        ldy     #0
        bcs     :+
        dey
:       clc
        adc     ren_grow
        sta     ren_grow
        tya
        adc     ren_grow+1
        sta     ren_grow+1
        bmi     @nomax                  ; and ren_max = the most
        lda     ren_max
        cmp     ren_grow
        lda     ren_max+1
        sbc     ren_grow+1
        bcs     @nomax
        lda     ren_grow
        sta     ren_max
        lda     ren_grow+1
        sta     ren_max+1
@nomax: lda     ren_prt
        beq     @adv
        txa
        tay
:       dey
        lda     KBUF,y
        sta     (HIGHDS),y
        tya
        bne     :-
@adv:   txa
        clc
        adc     HIGHDS
        sta     HIGHDS
        bcc     :+
        inc     HIGHDS+1
:       lda     ren_old
        clc
        adc     HIGHTR
        sta     HIGHTR
        bcc     :+
        inc     HIGHTR+1
:       jmp     @line
@end:   lda     ren_prt
        beq     @rts
        bit     rel_on                  ; a pointer at the end of the
        bpl     :+                      ; program follows it too
        ldx     #0
        ldy     #0
        jsr     rel_hook
        inx
        iny
        jsr     rel_hook
        lda     rel_i                   ; and those of the last batch
        beq     :+
        jsr     rel_win
:       lda     #0                      ; the end of the program
        tay
        sta     (HIGHDS),y
        iny
        sta     (HIGHDS),y
        clc                             ; the variables follow it down
        lda     HIGHDS
        adc     #2
        sta     DEST
        lda     HIGHDS+1
        adc     #0
        sta     DEST+1
        sec
        lda     DEST
        sbc     VARTAB
        sta     rel_d
        lda     DEST+1
        sbc     VARTAB+1
        sta     rel_d+1
        lda     VARTAB
        sta     INDEX
        lda     VARTAB+1
        sta     INDEX+1
@mv:    lda     INDEX
        cmp     STREND
        bne     :+
        lda     INDEX+1
        cmp     STREND+1
        beq     @mvd
:       lda     (INDEX)
        sta     (DEST)
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       inc     DEST
        bne     @mv
        inc     DEST+1
        bra     @mv
@mvd:   ldx     #VARTAB
        jsr     ren_addd
        ldx     #ARYTAB
        jsr     ren_addd
        ldx     #STREND
        jsr     ren_addd
@rts:   rts

; ren_addd — the word at X (zero page) += rel_d.
ren_addd:
        clc
        lda     0,x
        adc     rel_d
        sta     0,x
        lda     1,x
        adc     rel_d+1
        sta     1,x
        rts

; ren_line — rebuild the line at HIGHTR into KBUF: X = its new length,
; ren_old the old one, ren_ovf not 0 when it is too long.
ren_line:
        stz     ren_ovf
        stz     ren_pg
        stz     ren_pg+1
        ldx     #0
        ldy     #0
:       lda     (HIGHTR),y              ; its link and number as they are
        jsr     ren_put
        iny
        cpy     #4
        bne     :-
        lda     KBUF+2
        sta     ren_lnum
        lda     KBUF+3
        sta     ren_lnum+1
        stz     ren_ok
        stz     ren_eg
        stz     ren_go
        ldx     #4
        ldy     #4
@loop:  lda     (HIGHTR),y
        beq     @end
        cmp     #'"'
        beq     @str
        cmp     #$FF
        beq     @fn
        cmp     #$80
        bcs     @tok
        cmp     #'0'
        bcc     @spec
        cmp     #'9'+1
        jcc     @digit
        cmp     #'A'
        bcc     @spec
        cmp     #'Z'+1
        jcc     @ident
@spec:  cmp     #' '                    ; a space changes nothing
        beq     @put
        cmp     #'&'
        jeq     @amp
        stz     ren_eg                  ; others keep ren_ok, as GW-BASIC's
        stz     ren_go                  ; special characters do (NOTRS1)
@put:   jsr     ren_put
        iny
        bra     @loop
@end:   jsr     ren_put
        iny
        sty     ren_old
        rts

@str:   jsr     ren_put                 ; a string, as it is
        iny
        lda     (HIGHTR),y
        beq     @loop
        cmp     #'"'
        bne     @str
        bra     @put

@fn:    jsr     ren_put                 ; a function: ERL takes line
        iny                             ; numbers after it
        lda     (HIGHTR),y
        stz     ren_ok
        cmp     #TOKEN_ERL
        bne     :+
        inc     ren_ok
:       stz     ren_eg
        stz     ren_go
        bra     @put

@tok:   cmp     #TOKEN_REM
        beq     @rest
        cmp     #TOKEN_SQUOTE
        beq     @rest
        cmp     #TOKEN_DATA
        beq     @data
        cmp     #TOKEN_PLUS             ; an operator keeps ren_ok
        bcc     @word
        cmp     #TOKEN_PLUS+5
        bcc     @op
        cmp     #TOKEN_BACKSLASH
        bcc     @word
        cmp     #TOKEN_LESS+1
        bcc     @op
@word:  sta     ren_tok                 ; a word: TO after GO is GOTO
        stx     ren_xs
        cmp     #TOKEN_TO
        bne     :+
        ldx     ren_go
        beq     :+
        lda     #TOKEN_GOTO
:       stz     ren_ok                  ; line numbers after it?
        ldx     #ren_lintoks_end-ren_lintoks-1
:       cmp     ren_lintoks,x
        beq     @lin
        dex
        bpl     :-
        bra     @eg
@lin:   inc     ren_ok
@eg:    ldx     #1                      ; ERROR: 1; GOTO after it: 2
        cmp     #TOKEN_ERROR
        beq     @egset
        ldx     #0
        cmp     #TOKEN_GOTO
        bne     @egset
        ldx     ren_eg
        cpx     #1
        bne     @eg0
        ldx     #2
        bra     @egset
@eg0:   ldx     #0
@egset: stx     ren_eg
        stz     ren_go
        cmp     #TOKEN_GO
        bne     :+
        inc     ren_go
:       ldx     ren_xs
        lda     ren_tok
        jmp     @put
@op:    stz     ren_eg
        stz     ren_go
        jmp     @put

@rest:  jsr     ren_put                 ; REM and ': the rest as it is
        iny
        lda     (HIGHTR),y
        bne     @rest
        jmp     @loop

@data:  stz     ren_ok                  ; DATA's items as they are, to a
        stz     ren_eg                  ; ":" outside quotes
        stz     ren_go
        stz     ren_ys                  ; bit 7: in quotes
@dat:   jsr     ren_put
        iny
        lda     (HIGHTR),y
        beq     @dend
        cmp     #'"'
        bne     :+
        pha
        lda     ren_ys
        eor     #$80
        sta     ren_ys
        pla
:       bit     ren_ys
        bmi     @dat
        cmp     #':'
        bne     @dat
@dend:  jmp     @loop

@ident: lda     ren_go                  ; GO SUB: SUB is GOSUB's
        beq     @name
        lda     (HIGHTR),y
        cmp     #'S'
        bne     @name
        iny
        lda     (HIGHTR),y
        dey
        cmp     #'U'
        bne     @name
        iny
        iny
        lda     (HIGHTR),y
        dey
        dey
        cmp     #'B'
        bne     @name
        lda     #'S'
        jsr     ren_putr
        lda     #'U'
        jsr     ren_putr
        lda     #'B'
        jsr     ren_putr
        iny
        iny
        iny
        lda     #1
        sta     ren_ok
        stz     ren_eg
        stz     ren_go
        jmp     @loop
@name:  stz     ren_ok                  ; a name: letters and digits
        stz     ren_eg
        stz     ren_go
@nm:    lda     (HIGHTR),y
        jsr     ren_alnum
        bcs     :+
        jmp     @loop
:       jsr     ren_put
        iny
        bra     @nm

@amp:   jsr     ren_put                 ; &H..., &O..., &...
        iny
        bra     @name

@digit: stz     ren_go
        lda     ren_ok
        bne     @linum
        stz     ren_eg
        lda     (HIGHTR),y
        jmp     @put
@linum: sty     ren_ys                  ; a line number: its digits, with
        stz     ren_val                 ; spaces between them, as LINGET
        stz     ren_val+1               ; reads it through CHRGET
        stz     ren_big
@ld:    lda     (HIGHTR),y
        sec
        sbc     #'0'
        cmp     #10
        bcs     @lend
        pha
        lda     ren_val+1               ; no more digits after 6552
        cmp     #>6553
        bcc     @dig
        bne     @big
        lda     ren_val
        cmp     #<6553
        bcc     @dig
@big:   lda     #1
        sta     ren_big
@dig:   lda     ren_val                 ; ren_val = ren_val*10 + digit
        asl     a
        sta     DEST
        lda     ren_val+1
        rol     a
        sta     DEST+1                  ; DEST = 2v
        lda     DEST
        asl     a
        sta     ren_val
        lda     DEST+1
        rol     a
        sta     ren_val+1
        asl     ren_val
        rol     ren_val+1               ; 8v
        clc
        lda     ren_val
        adc     DEST
        sta     ren_val
        lda     ren_val+1
        adc     DEST+1
        sta     ren_val+1               ; 10v
        pla
        clc
        adc     ren_val
        sta     ren_val
        bcc     :+
        inc     ren_val+1
:       iny
        sty     ren_ye
:       lda     (HIGHTR),y              ; spaces, then another digit?
        cmp     #' '
        bne     @ld
        iny
        bra     :-
@lend:  ldy     ren_ye
        lda     ren_big
        jne     @asis                   ; too big to be a line number
        lda     ren_eg
        cmp     #2
        bne     @find
        lda     ren_val                 ; ON ERROR GOTO 0
        ora     ren_val+1
        beq     @asis
@find:  stz     ren_eg
        phy
        jsr     ren_find
        ply
        bcc     @undef
        lda     ren_new
        cmp     ren_val
        bne     @newnum
        lda     ren_new+1
        cmp     ren_val+1
        beq     @asis
@newnum:
        lda     ren_new
        sta     DEST
        lda     ren_new+1
        sta     DEST+1
        phy
        phx
        jsr     num_digits
        sty     ren_xs
        plx
        ldy     #0
:       lda     numbuf,y
        jsr     ren_putr
        iny
        cpy     ren_xs
        bne     :-
        ply
        stx     DEST                    ; ren_pg = the most of X - Y
        tya
        eor     #$FF
        sec
        adc     DEST
        sta     DEST
        lda     #0
        adc     #$FF                    ; high byte: borrow
        sta     DEST+1
        lda     ren_pg
        cmp     DEST
        lda     ren_pg+1
        sbc     DEST+1
        bvc     :+
        eor     #$80
:       bpl     :+
        lda     DEST
        sta     ren_pg
        lda     DEST+1
        sta     ren_pg+1
:       jmp     @loop
@undef: lda     ren_prt
        beq     @asis
        phx
        phy
        jsr     ren_undef
        ply
        plx
@asis:  stz     ren_eg
        lda     ren_ye                  ; the digits as they were
        sta     ren_xs
        ldy     ren_ys
:       lda     (HIGHTR),y
        jsr     ren_put
        iny
        cpy     ren_xs
        bne     :-
        jmp     @loop

; Line numbers follow these words (GW-BASIC's LINRES; the others there,
; AUTO, RENUM, DELETE, EDIT and LLIST, are not tokens here).
ren_lintoks:
        .byte   TOKEN_GOTO, TOKEN_GOSUB, TOKEN_THEN, TOKEN_ELSE
        .byte   TOKEN_RESTORE, TOKEN_RESUME, TOKEN_RUN, TOKEN_LIST
        .byte   TOKEN_RETURN
ren_lintoks_end:

; ren_put — A at KBUF,X, then X+1; past 254 bytes, only ren_ovf is set.
ren_put:
        bit     rel_on
        bpl     ren_putr
        jsr     rel_hook
ren_putr:
        cpx     #$FF
        bcs     @ovf
        sta     KBUF,x
        inx
        rts
@ovf:   stx     ren_ovf
        rts

; ren_alnum — C=1 when A is a letter or a digit.
ren_alnum:
        cmp     #'0'
        bcc     @no
        cmp     #'9'+1
        bcc     @yes
        cmp     #'A'
        bcc     @no
        cmp     #'Z'+1
        bcc     @yes
@no:    clc
        rts
@yes:   sec
        rts

; ren_ge_mm — C=1 when the line at LOWTR is numbered from ren_mm up: one
; that RENUM renumbers.
ren_ge_mm:
        ldy     #2
        lda     (LOWTR),y
        cmp     ren_mm
        iny
        lda     (LOWTR),y
        sbc     ren_mm+1
        rts

; ren_step — ren_cur += ren_inc.
ren_step:
        clc
        lda     ren_cur
        adc     ren_inc
        sta     ren_cur
        lda     ren_cur+1
        adc     ren_inc+1
        sta     ren_cur+1
        rts

; ren_next — LOWTR to the next line, found by its length (the links are
; stale while RENUM rebuilds), jumping over the gap between the rebuilt
; lines and the rest.
ren_next:
        ldy     #3
:       iny
        lda     (LOWTR),y
        bne     :-
        iny
        tya
        clc
        adc     LOWTR
        sta     LOWTR
        bcc     ren_gap
        inc     LOWTR+1
ren_gap:
        lda     LOWTR
        cmp     gap_lo
        bne     @rts
        lda     LOWTR+1
        cmp     gap_lo+1
        bne     @rts
        lda     gap_hi
        sta     LOWTR
        lda     gap_hi+1
        sta     LOWTR+1
@rts:   rts

; ren_find — find line ren_val: C=1 and ren_new = its new number, or C=0
; when there is no such line.
ren_find:
        lda     ren_nn
        sta     ren_cur
        lda     ren_nn+1
        sta     ren_cur+1
        lda     #<(__TXTTAB_START__+1)
        sta     LOWTR
        lda     #>(__TXTTAB_START__+1)
        sta     LOWTR+1
        jsr     ren_gap
@walk:  ldy     #1
        lda     (LOWTR),y
        beq     @no                     ; the end
        ldy     #3
        lda     (LOWTR),y
        cmp     ren_val+1
        bcc     @less
        bne     @no                     ; past it
        dey
        lda     (LOWTR),y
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

; ren_undef — print "Undefined line <ren_val> in <ren_lnum>" on a line of
; its own (GW-BASIC's SCCLIN: CRDONZ, LINM, LINPRT, INPRT).
ren_undef:
        jsr     CRDONZ
        lda     #<ren_msg
        ldy     #>ren_msg
        jsr     ren_puts
        lda     ren_val
        ldy     ren_val+1
        jsr     ren_putnum
        lda     #<QT_IN
        ldy     #>QT_IN
        jsr     ren_puts
        jsr     OUTSP
        lda     ren_lnum
        ldy     ren_lnum+1
ren_putnum:
        sta     DEST
        sty     DEST+1
        jsr     num_digits
        sty     ren_xs
        ldy     #0
:       lda     numbuf,y
        jsr     OUTDO
        iny
        cpy     ren_xs
        bne     :-
        rts
ren_puts:
        sta     INDEX
        sty     INDEX+1
        ldy     #0
:       lda     (INDEX),y
        beq     :+
        jsr     OUTDO
        iny
        bne     :-
:       rts

.if DIALECT = 4
ren_msg:        .byte   "UNDEFINED LINE ", 0
.else
ren_msg:        .byte   "Undefined line ", 0
.endif
