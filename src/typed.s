; Typed-only commands (decisions 91 and 93): recognised only as the
; first word of a line typed at the prompt, and only as a whole word
; (owner decision: what follows it is the line's end or no letter), and
; never tokenized, so in a program their letters are ordinary text (30
; PRINT "X":CONT is a Syntax error in 30): CONT, AUTO, RENUM, DELETE and
; MERGE. CONTINUE or AUTOX=5 is an ordinary line. Also here: the current
; line "." (LINSPC), AUTO's part in the main loop, and the text offered
; in the line editor at the prompt.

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
; increment, which starts at 10 (owner decision: AUTO 100, with no AUTO
; before it counts by 10; GW-BASIC's AUTINC is not set before, GWDATA.ASM
; 1224-1226).
auto_on:        .byte   0
auto_line:      .word   0
auto_inc:       .word   10
; The length of the text at INBUF to offer in the line editor at the
; prompt (offer_poke): AUTO's number and mark, or a typed line refused
; with Line buffer overflow. Not 0 while the offer waits for CHRIN.
offer_len:      .byte   0
offer_nd:       .byte   0       ; its digits, in numbuf, for CSI n @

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
@no:    rts
@found: iny                             ; a whole word: no letter after
        lda     (TXTPTR),y              ; it (no word starts another)
        dey
        and     #$DF
        cmp     #'A'
        bcc     :+
        cmp     #'Z'+1
        bcc     @no
:       pla                             ; it does not return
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
        jsr     linspc_end
        php
        lda     LINNUM
        sta     auto_line
        lda     LINNUM+1
        sta     auto_line+1
        plp
        beq     @inc10
@comma: jsr     CHKCOM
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
        sta     INBUF,x
        dey
        bne     :-
        inx
        lda     auto_on
        sta     INBUF,x
        inx
        jmp     offer_set
@rts:   rts

; offer_set — offer the first X bytes of INBUF in the line editor at the
; next read of con:. Their count's digits are made now, so offer_poke
; follows that read with as little delay as can be: keys typed ahead are
; taken by the line editor while the 6502 runs. DEST is changed.
offer_set:
        stx     offer_len
        stx     DEST
        stz     DEST+1
        jsr     num_digits
        sty     offer_nd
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
        jsr     offer_set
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
        ldx     #4
:       lda     @home,x
        sta     RIA_XSTACK
        dex
        bpl     :-
        stz     offer_len
        lda     #RIA_OP_RLN_POKE
        sta     RIA_OP
        jmp     RIA_SPIN
@home:  .byte   $1B, '[', 'H', $1B, '['

; ------------------------------------------------------------
; auto_typed — the main loop calls this after INLIN, A = its signal (3
; for Ctrl-C). Any offer is made or moot by now. Ctrl-C ends AUTO:
; dialect 4 goes back to OK, as the Altair 4.0 manual's example shows
; ("120 ^C" / "OK"); dialect 5 reads the next line with no Ok, as
; GW-BASIC's MAIN does (GWMAIN.ASM 624-629). (The offer always lands:
; the first read of con: returns nothing and starts the line editor, so
; a line typed ahead is typed after it.) Returns X/Y = INBUF-1, as INLIN
; does.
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
@done:  ldx     #0                      ; drop any LINCON byte typed (or
        ldy     #0                      ; in a file), so the program holds
@strip: lda     INBUF,x       ; none but the cruncher's
        inx
        cmp     #LINCON
        beq     @strip
        sta     INBUF,y
        iny
        cmp     #0
        bne     @strip
        ldx     #<(INBUF-1)
        ldy     #>(INBUF-1)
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
        jsr     inbuf_x
@back:  dex
        lda     INBUF,x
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
; a range given backwards is one too. Only "-" is Illegal function call.
; DELETE alone deletes the whole program, as GW-BASIC 3.23 does (with no
; program, Illegal function call). What follows must be the end, else
; Syntax error (checked after the lines, as GW-BASIC's EOSCHK is).
; Variables are cleared, as any change to the program does, and BASIC
; goes back to OK.
; ------------------------------------------------------------
DELETE:
        bne     @args
        stz     HIGHDS                  ; DELETE: from 0 to the end
        stz     HIGHDS+1
        php
        bra     @tail
@args:  cmp     #','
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
@tail:  lda     VARTAB                  ; the end of the program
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
; anything changes. Line buffer overflow, also before anything changes,
; if a line would list longer than 255 characters (its line numbers gain
; digits): the line editor and LOAD could not read it back, so no line
; ever lists longer (kbuf_fits). Every line number in the program
; changes: the cruncher keeps each as LINCON and 2 bytes
; (PARSE_INPUT_LINE says where), so each is patched where it is and
; nothing moves. A number
; that names no line stays as it is, and "Undefined line n in m" is
; printed, m the line's number before RENUM (GW-BASIC scans before it
; renumbers). Variables, open files, FOR and GOSUB and the READ place are
; kept, as GW-BASIC's RESEQ keeps them (it ends at STPRDY, with no RUNC).
; CONT: dialect 5 goes on (GW-BASIC's RESEQ leaves OLDTXT); dialect 4
; cannot ("execution cannot continue if the program was modified during
; the break", Altair 4.0 manual, CONT).
; ------------------------------------------------------------
ren_nn:         .word   0       ; the first new number
ren_mm:         .word   0       ; lines from this one are renumbered
ren_inc:        .word   0
ren_cur:        .word   0       ; ren_find: the new number so far
ren_val:        .word   0       ; a line number in the text
ren_new:        .word   0       ; ... and what it becomes
ren_lnum:       .word   0       ; the line it is in, as it was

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
        beq     @chk                    ; no lines
        tax
        lda     (HIGHDS)
        sta     HIGHDS
        stx     HIGHDS+1
        lda     (HIGHDS),y
        beq     @chk                    ; that was the last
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

@chk:   lda     #<(__TXTTAB_START__+1)  ; no line may list past 255
        sta     HIGHTR                  ; characters after it
        lda     #>(__TXTTAB_START__+1)
        sta     HIGHTR+1
@cl:    ldy     #1
        lda     (HIGHTR),y
        beq     @go
        lda     HIGHTR                  ; list_cnt = its listed length now
        sta     LOWTRX
        lda     HIGHTR+1
        sta     LOWTRX+1
        ldy     #2
        lda     (HIGHTR),y
        tax
        iny
        lda     (HIGHTR),y
        jsr     list_len
        ldy     #2                      ; the line's own number
        lda     (HIGHTR),y
        sta     ren_val
        iny
        lda     (HIGHTR),y
        sta     ren_val+1
@cs:    phy
        jsr     ren_grow
        ply
@cs2:   iny
        lda     (HIGHTR),y
        beq     @cend
        cmp     #LINCON
        bne     @cs2
        iny
        lda     (HIGHTR),y
        sta     ren_val
        iny
        lda     (HIGHTR),y
        sta     ren_val+1
        bra     @cs
@cend:  lda     list_cnt+1
        beq     :+
        ldx     #ERR_LBO
        jmp     ERROR
:       jsr     ren_nextl
        bra     @cl

@go:    lda     #<(__TXTTAB_START__+1)  ; every line number in the text
        sta     HIGHTR
        lda     #>(__TXTTAB_START__+1)
        sta     HIGHTR+1
@line:  ldy     #1
        lda     (HIGHTR),y
        beq     @hdrs
        iny
        lda     (HIGHTR),y
        sta     ren_lnum
        iny
        lda     (HIGHTR),y
        sta     ren_lnum+1
@scan:  iny                             ; only line numbers hold LINCON
        lda     (HIGHTR),y
        beq     @nextl
        cmp     #LINCON
        bne     @scan
        iny
        lda     (HIGHTR),y
        sta     ren_val
        iny
        lda     (HIGHTR),y
        sta     ren_val+1
        phy
        jsr     ren_find
        ply
        bcc     @undef
        lda     ren_new+1
        sta     (HIGHTR),y
        dey
        lda     ren_new
        sta     (HIGHTR),y
        iny
        bra     @scan
@undef: phy
        jsr     ren_undef
        ply
        bra     @scan
@nextl: jsr     ren_nextl
        bra     @line

@hdrs:  lda     ren_nn                  ; then the lines' own numbers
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
@done:
.if DIALECT = 4
        stz     OLDTEXT+1               ; Altair: no CONT after a change
.endif
        jmp     RESTART

; ren_nextl — HIGHTR to the next line.
ren_nextl:
        lda     (HIGHTR)
        tax
        ldy     #1
        lda     (HIGHTR),y
        stx     HIGHTR
        sta     HIGHTR+1
        rts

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
        bra     :+
@rts:   rts
:       adc     list_cnt
        sta     list_cnt
        bcs     :+
        dec     list_cnt+1
:       lda     ren_new                 ; ... + the new one's
        ldx     ren_new+1
        jsr     ren_digits
        clc
        adc     list_cnt
        sta     list_cnt
        bcc     :+
        inc     list_cnt+1
:       rts

; ren_digits — A = how many digits X:A has in decimal (1-5).
ren_digits:
        sta     INDEX
        stx     INDEX+1
        ldx     #3*2
        ldy     #1
@d:     lda     INDEX
        cmp     ren_pow,x
        lda     INDEX+1
        sbc     ren_pow+1,x
        bcc     :+
        iny
:       dex
        dex
        bpl     @d
        tya
        rts
ren_pow:        .word   10, 100, 1000, 10000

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

; ren_next — LOWTR to the next line.
ren_next:
        lda     (LOWTR)
        tax
        ldy     #1
        lda     (LOWTR),y
        stx     LOWTR
        sta     LOWTR+1
        rts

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
        jsr     STROUT
        lda     ren_val+1
        ldx     ren_val
        jsr     LINPRTNS
        lda     #<QT_IN
        ldy     #>QT_IN
        jsr     STROUT
        lda     ren_lnum+1
        ldx     ren_lnum
        jmp     LINPRT

.if DIALECT = 4
ren_msg:        .byte   "UNDEFINED LINE ", 0
.else
ren_msg:        .byte   "Undefined line ", 0
.endif
