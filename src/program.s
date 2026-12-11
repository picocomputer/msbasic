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
        stx     ERRNUM
        lda     val_end+1               ; VAL's FIN failed: put back the
        beq     @fn                     ; byte after its string
        lda     val_byte
        sta     (val_end)
        stz     val_end+1
@fn:
        stz     FNSTK                   ; FN calls the error cut short:
        stz     fn_cur                  ; their entries go with the stack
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
.if DIALECT = 5
        lda     ERRLIN                  ; an error in a program line: CONT
        and     ERRLIN+1                ; runs the failed statement again
        inc     a                       ; (GW-BASIC's ERRMOR, GWMAIN.ASM
        beq     :+                      ; 493-500; a direct line's error
        lda     SAVTXT                  ; leaves OLDTXT alone)
        sta     OLDTEXT
        lda     SAVTXT+1
        sta     OLDTEXT+1
        lda     ERRLIN
        sta     OLDLIN
        lda     ERRLIN+1
        sta     OLDLIN+1
:
.endif
        lda     TRAPPTR+1
        beq     ERRFATAL                ; no trap
        lda     ERRLIN
        and     ERRLIN+1
        inc     a
        beq     @trap                   ; direct statement: trapped
        bit     ONEFLG
        bmi     ERRFATAL                ; in a handler already
@trap:
        ldx     SAVSTK
        lda     ERRNUM
        cmp     #ERR_MEMFULL            ; out of memory drops every FOR
        bne     :+                      ; and GOSUB, as GW-BASIC's OMERR
        ldx     #STACK_TOP              ; does, so the handler has room
:       txs
        jsr     err_clean
        ldx     #TEMPST
        stx     TEMPPT
        stz     SUBFLG
        stz     input_fin_sp
.if DIALECT = 5
        stz     ovf_mode
.endif
        stz     offer_len               ; a refused typed line is not
                                        ; offered again (line_lbo)
        dec     ONEFLG                  ; $FF: in the handler
        lda     SAVTXT
        sta     ERRTXT
        lda     SAVTXT+1
        sta     ERRTXT+1
        lda     TRAPPTR
        sta     TXTPTR
        lda     TRAPPTR+1
        sta     TXTPTR+1
        jmp     NEWSTT

ERRFATAL:
        stz     ONEFLG
        ldx     #TEMPST                 ; free the string temporaries: " ERROR"
        stx     TEMPPT                  ; is printed with STROUT, which needs one
        jsr     err_clean
        jsr     CRDONZ                  ; (io_restore in err_clean put
                                        ; the terminal's column in POSX)
.if DIALECT = 4
        jsr     OUTQUES
.endif
        ldx     ERRNUM
        jsr     err_words
        ; The stack goes back to where the failed statement started, so
        ; FOR and GOSUB survive for CONT or a direct GOTO, as GW-BASIC's
        ; ERESET does (GWMAIN.ASM 487-489; BIMISC.ASM 130: "versions
        ; where stack context survives other errors"); out of memory
        ; drops it all (OMERR, BIMISC.ASM 125-135). A direct-mode error
        ; leaves CONT possible (Altair 4.0 manual, CONT: only 4K and 8K
        ; lose it; GW-BASIC's ERRMOR, GWMAIN.ASM 494-497). In dialect 4
        ; an error in a program line ends it ("CAN'T CONTINUE ... an
        ; error occured", Altair 4.0 manual, error messages); dialect 5
        ; has set CONT to run the statement again (ERRESM).
        ldx     SAVSTK
        lda     ERRNUM
        cmp     #ERR_MEMFULL
        bne     :+
        ldx     #STACK_TOP
:       txs
.if DIALECT = 4
        lda     ERRLIN
        and     ERRLIN+1
        inc     a
        beq     :+
        stz     OLDTEXT+1
:
.endif
        jsr     stk_clean
        lda     ERRLIN                  ; " in" the line ERL names
        sta     CURLIN
        lda     ERRLIN+1
        sta     CURLIN+1
        bra     PRINT_LINNUM

; ----------------------------------------------------------------------------
; PRINT STRING AT (Y,A)
; PRINT CURRENT LINE # UNLESS IN DIRECT MODE
; FALL INTO WARM RESTART
; ----------------------------------------------------------------------------
PRINT_ERROR_LINNUM:
        jsr     STROUT
PRINT_LINNUM:
        ldy     CURLIN+1
        iny
        beq     RESTART
        jsr     INPRT

; ----------------------------------------------------------------------------
; WARM RESTART ENTRY
; ----------------------------------------------------------------------------
RESTART:
        lsr     Z14
        jsr     tty_width_get
        lda     auto_run                ; cold-boot auto-load suppresses
        bne     L2351                   ; the first "OK" so the program
                                        ; runs straight from the banner
        jsr     CRDONZ
        lda     #<QT_OK
        ldy     #>QT_OK
        jsr     STROUT
        jsr     chrout_vec_reset        ; disarms LIST's --More-- pager AFTER
                                        ; QT_OK so its CR LFs are counted
                                        ; (rather than scrolling unwatched).
                                        ; Idempotent when the pager wasn't
                                        ; armed (non-LIST RESTART paths).
L2351:
        tsx                             ; an error before a statement
        stx     SAVSTK                  ; runs (a line typed, a command)
                                        ; keeps the stack as it is here
        jsr     close_raise             ; a close an edit's CLEARC kept
        jsr     auto_prompt             ; AUTO's next number (typed.s)
        jsr     INLIN
        jsr     auto_typed              ; Ctrl-C ends AUTO
        stx     TXTPTR
        sty     TXTPTR+1
        jsr     CHRGET
        tax
        bne     :+
        stz     lsav_first              ; a blank line: a file's dialect
        bra     L2351                   ; line can't come after it
:       ldx     #$FF
        stx     CURLIN
        stx     CURLIN+1
        ldx     #<fake_end              ; an error before the line runs
        stx     SAVTXT                  ; (a bad numbered line) resumes
        ldx     #>fake_end              ; at an end of program, as
        stx     SAVTXT+1                ; GW-BASIC's MAIN sets ENDPRG
        bcc     NUMBERED_LINE
        ; First non-space char isn't a digit. If LOAD is feeding lines,
        ; only the dialect line may lack a number, and only as the first
        ; line; anything else is bad data. Without this guard, a stray
        ; non-numbered line would execute mid-LOAD as if typed.
        lda     lsav_fd
        jne     dialect_load_line
        jsr     dialect_new             ; NEW DIALECT is typed-only
        jsr     typed_cmd               ; so are CONT and the like
        jsr     PARSE_INPUT_LINE        ; the line runs from KBUF, so an
                                        ; INPUT or LINE INPUT reply, read
                                        ; into INBUF, leaves it alone
                                        ; (GW-BASIC's KBUF and BUF)
        lda     #':'                    ; KBUF-1 lies in start-up code
        sta     KBUF-1                  ; (header.s)
        lda     #<(KBUF-1)              ; the first statement of a typed
        sta     TXTPTR                  ; line skips NEWSTT, so note its
        sta     SAVTXT                  ; start here (see NEWSTT)
        lda     #>(KBUF-1)
        sta     TXTPTR+1
        sta     SAVTXT+1
        tsx
        stx     SAVSTK
        jmp     NEWSTT2

; A fake end of program (GW-BASIC's ENDPRG): ":", then a line end and a
; zero link. RESUME and RESUME NEXT after a trapped error in a typed line
; that never ran come here, and the program ends.
fake_end:
        .byte   ':', 0, 0, 0

; ----------------------------------------------------------------------------
; HANDLE NUMBERED LINE
; ----------------------------------------------------------------------------
; Its errors, such as a bad line number, are trapped by ON ERROR GOTO
; with ERL 65535, as GW-BASIC's are; the trap is cleared (CLEARC, in
; SETPTRS) only once the line goes in, before the memory move, so out
; of memory there is not trapped.
NUMBERED_LINE:
        stz     lsav_first              ; a file's dialect line comes first
        jsr     LINGET
        jsr     auto_star               ; not the "*" AUTO showed
        jsr     PARSE_INPUT_LINE
        sty     EOLPNTR
        jsr     kbuf_fits               ; it lists in 255 characters
        jsr     auto_next               ; the current line; AUTO's next
        jsr     FNDLIN
        bcs     @found
        jsr     kbuf_blank              ; a bare number for a line that
        jne     PUT_NEW_LINE            ; does not exist: GW-BASIC's
        lda     auto_on                 ; USERR, except in AUTO (GWMAIN.ASM
        jne     FIX_LINKS               ; 700-712)
        ldx     #ERR_UNDEFSTAT
        jmp     ERROR
@found:
        jsr     kbuf_blank              ; in AUTO, a bare number keeps
        bne     :+                      ; its line (GW-BASIC: "Don't erase
        lda     auto_on                 ; line on null input when in AUTO
        jne     FIX_LINKS               ; mode")
:
        ldy     #$01
        lda     (LOWTR),y
        sta     INDEX+1
        lda     VARTAB
        sta     INDEX
        lda     LOWTR+1
        sta     DEST+1
        lda     LOWTR
        dey
        sbc     (LOWTR),y
        clc
        adc     VARTAB
        sta     VARTAB
        sta     DEST
        lda     VARTAB+1
        adc     #$FF
        sta     VARTAB+1
        sbc     LOWTR+1
        tax
        sec
        lda     LOWTR
        sbc     VARTAB
        tay
        bcs     L23A5
        inx
        dec     DEST+1
L23A5:
        clc
        adc     INDEX
        bcc     L23AD
        dec     INDEX+1
        clc
L23AD:
        lda     (INDEX),y
        sta     (DEST),y
        iny
        bne     L23AD
        inc     INDEX+1
        inc     DEST+1
        dex
        bne     L23AD
; ----------------------------------------------------------------------------
PUT_NEW_LINE:
        jsr     setptrs_edit
        jsr     LE33D
        jsr     kbuf_blank
        jeq     L2351
        clc
        lda     VARTAB
        sta     HIGHTR
        adc     EOLPNTR
        sta     HIGHDS
        ldy     VARTAB+1
        sty     HIGHTR+1
        bcc     L23D6
        iny
L23D6:
        sty     HIGHDS+1
        jsr     BLTU
        lda     STREND
        ldy     STREND+1
        sta     VARTAB
        sty     VARTAB+1

; ---COPY LINE INTO PROGRAM-------
; Tokenized-line format at (LOWTR):
;   +0..+1   link to next line ($0101 placeholder; FIX_LINKS rewrites)
;   +2..+3   line number (LINNUM)
;   +4..     tokenized text plus trailing $00 terminator
; EOLPNTR is the total length (header + text + null). The link
; placeholder just needs link-high ≠ 0 so FIX_LINKS doesn't treat
; the new line as end-of-program before patching.
L23E6:
        ldy     #$00
        lda     #$01
        sta     (LOWTR),y                 ; link low (placeholder)
        iny
        sta     (LOWTR),y                 ; link high (placeholder, A=$01)
        iny
        lda     LINNUM
        sta     (LOWTR),y
        iny
        lda     LINNUM+1
        sta     (LOWTR),y

        ; Text-copy loop: walks Y from EOLPNTR-1 down to 4. KBUF
        ; offset 0 lines up with (LOWTR) offset 4, so the `-4` on the
        ; src keeps src and dest sharing Y.
        ldy     EOLPNTR
@txt:
        dey
        cpy     #$04
        bcc     @done
        lda     KBUF-4,y
        sta     (LOWTR),y
        bra     @txt
@done:

; ----------------------------------------------------------------------------
; CLEAR ALL VARIABLES
; RE-ESTABLISH ALL FORWARD LINKS
; ----------------------------------------------------------------------------
FIX_LINKS:
        jsr     setptrs_edit
        jsr     LE33D
        jmp     L2351
LE33D:
        lda     #<(__TXTTAB_START__+1)
        ldy     #>(__TXTTAB_START__+1)
        sta     INDEX
        sty     INDEX+1
L23FA:
        ldy     #$01
        lda     (INDEX),y
        beq     RET3
        ldy     #$04
L2405:
        iny
        lda     (INDEX),y
        beq     :+
        cmp     #LINCON                 ; over a line number's 2 bytes
        bne     L2405
        iny
        iny
        bra     L2405
:       iny
        tya
        clc
        adc     INDEX
        tax
        ldy     #$00
        sta     (INDEX),y
        lda     INDEX+1
        adc     #$00
        iny
        sta     (INDEX),y
        stx     INDEX
        sta     INDEX+1
        bra     L23FA

; ----------------------------------------------------------------------------

RET3:
        rts

.include "inline.s"

; inbuf_x — X = TXTPTR's place in INBUF, for TXTPTR in INBUF.
inbuf_x:
        lda     TXTPTR
        sec
        sbc     #<INBUF
        tax
        rts

; inbuf_set — TXTPTR = INBUF + X.
inbuf_set:
        txa
        clc
        adc     #<INBUF
        sta     TXTPTR
        lda     #>INBUF
        adc     #0
        sta     TXTPTR+1
        rts

; ----------------------------------------------------------------------------
; TOKENIZE THE INPUT LINE
;
; Crunches the typed line in INBUF, from TXTPTR, into KBUF (GW-BASIC's
; KRUNCH, BUF to KBUF): keywords become tokens (macros.s), "?" becomes
; PRINT, and the rest is kept as typed, letters in upper case. Keywords
; are found wherever they start, as the Altair and 6502 releases do;
; spaces are kept and never skipped inside one. Taken as typed, with no
; search: spaces, digits, ":" and ";"; a string to its closing quote;
; DATA's items to the next ":"; the rest of the line after REM or ';
; the hex digits after &H (decision 107: &HDEF is no DEF). ELSE and '
; get a hidden ":" before them (GW-BASIC's KRUNCH; LIST leaves it out).
; A line number after GOTO and the like becomes LINCON and its 2 bytes
; (@state, @linum).
; A byte with bit 7 set outside a string, DATA or a remark becomes $7F.
;
; Returns Y = the crunched length + 5: 4 for a line's link and number,
; and its ending 0. Two more 0s follow it, so a typed line's end looks
; like the end of a program to NEWSTT. A crunched line longer than 250
; bytes, which would not fit in a program line, is error 23, Line buffer
; overflow (Altair 4.0 and GW-BASIC); a typed line comes back in the
; line editor (line_lbo).
; ----------------------------------------------------------------------------
PARSE_INPUT_LINE:
        jsr     inbuf_x                 ; TXTPTR's low byte is the cruncher's
                                        ; place to keep X from here on
        ldy     #$04
        stz     DATAFLG                 ; bit 6: in DATA's items
@loop:
        lda     INBUF,x
        cmp     #' '
        beq     @put
        sta     ENDCHR
        cmp     #'"'
        beq     @quote
        bit     DATAFLG
        bvs     @put
        cmp     #'?'
        bne     :+
        lda     #TOKEN_PRINT
        bra     @put
:       cmp     #'&'
        jeq     @amp
        cmp     #'0'
        jcc     @search
        cmp     #';'+1
        jcs     @search
        cmp     #'9'+1
        bcs     @put                    ; ":" and ";"
        bit     DATAFLG
        jmi     @linum                  ; a digit where a line number goes
@put:                                   ; store A; X is at its last byte
        inx
        jsr     dialect_upper
        jsr     crunch_put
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
        jne     @state
@rem:   stz     ENDCHR                  ; the rest of the line
@lit:   lda     INBUF,x       ; as typed, to ENDCHR or the end
        beq     @put
        cmp     ENDCHR
        beq     @put
        inx
        cmp     #$07                    ; control characters are dropped,
        beq     :+                      ; but a bell is kept, as Microsoft's
        cmp     #' '                    ; INLIN keeps it (6502 BASIC
        bcc     @lit                    ; inline.s: "cmp #$07")
:       jsr     crunch_put
        bra     @lit
@quote: inx
        jsr     crunch_put
        bra     @lit

; ---END OF LINE: the 0 is at KBUF[Y-5]. NEWSTT reads a typed line's end
; at (TXTPTR),2 as the next line's link: two more 0s, as GW-BASIC.
@end:   sta     KBUF-4,y
        sta     KBUF-3,y
        rts

; ---WHERE A NUMBER IS A LINE NUMBER------------------------------------
; As GW-BASIC's cruncher (DONUM, LINRES: GWMAIN.ASM 1189-1213, 1243-
; 1290, 1396-1409): after GOTO, GOSUB, THEN, ELSE, RESTORE, RESUME, RUN,
; LIST and RETURN, and on through a list (ON n GOTO a,b; LIST a-b) until
; a word, a name or a ":"; spaces, strings, punctuation and the
; operators + - * / ^ \ > = < keep it. After ERL, only the one number
; just after a relation is (IF ERL=100, ERL<>100; not the 1 of
; ERL=100+1), and not when E, D, %, ! or # follows its digits (ERL=1E3:
; GW-BASIC splits that). ON ERROR GOTO 0 and ON ERROR GO TO 0 keep the 0.
; DATAFLG holds the state between bytes: bit 7 a number is a line
; number, bit 6 DATA's items, bit 5 after GO (GO TO, GO SUB), bit 4
; after ERL, bit 1 after ERROR GOTO, bit 0 after ERROR.
; @state: A = the byte just stored, not in DATA or a remark.
@state: cmp     #' '
        beq     @stdone
        cmp     #'"'
        beq     @stdone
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
        lda     #'U'
        inx
        jsr     crunch_put
        lda     #'B'
        inx
        jsr     crunch_put
@lnok:  lda     #$80
        bra     @setst
@stname: lda    #$00
        bra     @setst
@sttok: cmp     #TOKEN_PLUS             ; + - * / ^
        bcc     @word
        cmp     #TOKEN_PLUS+5
        bcc     @punct
        cmp     #TOKEN_BACKSLASH        ; \ > = <
        bcc     @word
        cmp     #TOKEN_LESS+1
        bcs     @word
        cmp     #TOKEN_GREATER
        bcc     @punct
        lda     DATAFLG                 ; a relation after ERL: one
        and     #$10                    ; number, bit 4 kept
        beq     @punct
        lda     #$90
        bra     @setst
@punct: lda     DATAFLG                 ; keeps bit 7, and bit 4 with it
        bmi     :+
        lda     #$00
:       and     #$90
@setst: sta     DATAFLG
@stdone:
        jmp     @loop
@word:  phx
        tax                             ; X = the word
        lda     DATAFLG
        and     #$20
        beq     :+
        cpx     #TOKEN_TO               ; TO after GO is GOTO
        bne     :+
        ldx     #TOKEN_GOTO
:       lda     DATAFLG                 ; GOTO after ERROR: 2
        and     #$01
        cpx     #TOKEN_GO               ; GO keeps ERROR's bit (ON ERROR
        bne     :+                      ; GO TO 0)
        ora     #$20
        bra     @wst
:       cpx     #TOKEN_GOTO
        beq     :+
        lda     #$00
:       asl     a
        cpx     #TOKEN_ERROR
        bne     @wst
        lda     #$01
@wst:   sta     DATAFLG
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
; Its digits, with any spaces between them, as LINGET reads them. One
; past 65529, with a fraction, or the 0 of ON ERROR GOTO 0 stays as
; typed. Spaces after it are kept (GW-BASIC's BAKSP).
@linum: sty     STRNG2
        stx     TXTPTR                  ; the first digit
        lda     KBUF-5,y                ; .5 is no line number
        cmp     #'.'
        jeq     @ltext
        stz     INDEX
        stz     INDEX+1
        stz     CHARAC                  ; not 0: past 65529
@ld:    stx     EOLPNTR                 ; just after the last digit
@lsp:   lda     INBUF,x
        inx
        cmp     #' '
        beq     @lsp
        sec
        sbc     #'0'
        cmp     #10
        bcs     @lend
        pha
        lda     INDEX                   ; no more digits after 6552
        cmp     #<6553
        lda     INDEX+1
        sbc     #>6553
        bcc     :+
        stx     CHARAC
:       lda     INDEX+1                 ; INDEX = INDEX * 10 + the digit
        sta     DEST+1
        lda     INDEX
        asl     a
        rol     DEST+1
        asl     a
        rol     DEST+1
        clc
        adc     INDEX
        sta     INDEX
        lda     DEST+1
        adc     INDEX+1
        sta     INDEX+1
        asl     INDEX
        rol     INDEX+1
        pla
        clc
        adc     INDEX
        sta     INDEX
        bcc     @ld
        inc     INDEX+1
        bra     @ld
@lend:  ldx     EOLPNTR
        lda     CHARAC
        bne     @ltext                  ; too big
        lda     INBUF,x
        cmp     #'.'
        beq     @ltext                  ; a fraction
        lda     DATAFLG                 ; after ERL: 1E3, 100% and the
        and     #$10                    ; like are numbers
        beq     @lerl
        lda     INBUF,x
        jsr     dialect_upper
        ldy     #crunch_numsuf_end-crunch_numsuf-1
:       cmp     crunch_numsuf,y
        beq     @ltext
        dey
        bpl     :-
@lerl:  lda     DATAFLG
        and     #$02
        beq     @lbin
        lda     INDEX                   ; ON ERROR GOTO 0
        ora     INDEX+1
        beq     @ltext
@lbin:  ldy     STRNG2
        cpy     #$FC                    ; room for 3 bytes and the line's 0
        jcs     line_lbo
        lda     #LINCON
        jsr     crunch_put
        lda     INDEX
        jsr     crunch_put
        lda     INDEX+1
        jsr     crunch_put
        lda     DATAFLG                 ; more may follow: ON n GOTO a,b
        and     #$10                    ; ($80); after ERL, no more (0)
        eor     #$10
        asl     a
        asl     a
        asl     a
        sta     DATAFLG
        jmp     @loop
@ltext: ldx     TXTPTR
        ldy     STRNG2
        stz     DATAFLG                 ; the digits as typed
        lda     INBUF,x
        jmp     @put

; ---&H: the hex digits after it are taken as typed---------------------
@amp:   stz     DATAFLG                 ; a name or a number: no line
        lda     INBUF+1,x     ; numbers after it
        jsr     dialect_upper
        cmp     #'H'
        bne     @notamp
        lda     #'&'
        inx
        jsr     crunch_put
        lda     #'H'
@hex:   inx
        jsr     crunch_put
        lda     INBUF,x
        jsr     dialect_upper
        cmp     #'0'
        bcc     @hexend
        cmp     #'9'+1
        bcc     @hex
        cmp     #'A'
        bcc     @hexend
        cmp     #'F'+1
        bcc     @hex
@hexend:
        jmp     @loop
@notamp:
        lda     #'&'
        jmp     @put

; ---SEARCH THE KEYWORD NAMES FOR ONE STARTING AT X----------------------
; The one-byte list, then the functions; the first match wins. TXTPTR
; keeps where the name would start, STRNG2 the output place, EOLPNTR the
; name's place in its list, TOKBASE the name, TOKBASE_TOKEN which list
; ($FF: the functions).
@search:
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
        lda     INBUF,x
        bpl     @put2
        lda     #$7F
        bra     @put2
@found: ldy     STRNG2
        lda     EOLPNTR
        ora     #$80
        bit     TOKBASE_TOKEN
        bpl     @one
        pha                             ; a function: $FF, then its token
        lda     #$FF                    ; (which the tests after @put must
        jsr     crunch_put              ; not see: it can equal DATA's or
        pla                             ; REM's)
        inx
        jsr     crunch_put
        stz     DATAFLG                 ; ERL: line numbers after a
        cmp     #TOKEN_ERL              ; relation
        jne     @loop
        lda     #$10
        sta     DATAFLG
        jmp     @loop
@one:   cmp     #TOKEN_ELSE
        beq     @colon
        cmp     #TOKEN_SQUOTE
        bne     @put2
@colon: pha                             ; a hidden ":" before ELSE and '
        lda     #':'
        jsr     crunch_put
        pla
@put2:  jmp     @put

; crunch_put — store A at KBUF[Y-4], Y+1. Line buffer overflow when a
; byte that is not the line's ending 0 would not fit in a program line.
; kbuf_blank — Z=1 when the crunched line holds nothing but spaces: a
; bare number, which deletes the line (GW-BASIC's MAIN tests the first
; character with CHRGTR, which skips spaces, GWMAIN.ASM 677-681). X and
; Y are kept.
kbuf_blank:
        phx
        ldx     #$FF
:       inx
        lda     KBUF,x
        cmp     #' '
        beq     :-
        plx
        cmp     #$00
        rts

crunch_put:
        iny
        sta     KBUF-5,y
        cpy     #$FF
        bcc     @rts
        cmp     #$01
        jcs     line_lbo
@rts:   rts

; The words a line number follows (GW-BASIC's LINRES; the others there,
; AUTO, RENUM, DELETE, EDIT and LLIST, are not tokens here).
crunch_lintoks:
        .byte   TOKEN_GOTO, TOKEN_GOSUB, TOKEN_THEN, TOKEN_ELSE
        .byte   TOKEN_RESTORE, TOKEN_RESUME, TOKEN_RUN, TOKEN_LIST
        .byte   TOKEN_RETURN
crunch_lintoks_end:
; What may follow the digits of a number after ERL and a relation that
; makes it no line number (GW-BASIC makes 1E3 a line number and an E3).
crunch_numsuf:
        .byte   "ED%!#"
crunch_numsuf_end:

; ----------------------------------------------------------------------------
; SEARCH FOR LINE
;
; (LINNUM) = LINE # TO FIND
; IF NOT FOUND:  CARRY = 0
;    LOWTR POINTS AT NEXT LINE
; IF FOUND:      CARRY = 1
;    LOWTR POINTS AT LINE
; ----------------------------------------------------------------------------
FNDLIN:
        lda     #<(__TXTTAB_START__+1)
        ldx     #>(__TXTTAB_START__+1)
FL1:
        ldy     #$01
        sta     LOWTR
        stx     LOWTR+1
        lda     (LOWTR),y
        beq     L251F
        iny
        iny
        lda     LINNUM+1
        cmp     (LOWTR),y
        bcc     L2520
        beq     L250D
        dey
        bne     L2516
L250D:
        lda     LINNUM
        dey
        cmp     (LOWTR),y
        bcc     L2520
        beq     L2520
L2516:
        dey
        lda     (LOWTR),y
        tax
        dey
        lda     (LOWTR),y
        bcs     FL1
L251F:
        clc
L2520:
        rts

; ----------------------------------------------------------------------------
; "NEW" STATEMENT
; ----------------------------------------------------------------------------
NEW:
        bne     L2520
SCRTCH:
        stz     trcflg                  ; NEW turns the trace off (Altair
                                        ; 4.0 manual, TRON)
        stz     auto_on                 ; and AUTO (GW-BASIC's SCRTCH)
        stz     __TXTTAB_START__+1
        stz     __TXTTAB_START__+2
        lda     #<(__TXTTAB_START__+3)
        sta     VARTAB
        lda     #>(__TXTTAB_START__+3)
        sta     VARTAB+1
; ----------------------------------------------------------------------------
SETPTRS:
        jsr     STXTPT
        bra     CLEARC
; setptrs_edit — SETPTRS for a program edit: a close that fails is
; raised at L2351, once the edit is whole, not part-way through it.
setptrs_edit:
        lda     #1
        sta     clr_keep
        bra     SETPTRS

; ----------------------------------------------------------------------------
; "CLEAR" STATEMENT
; ----------------------------------------------------------------------------
CLEAR:
        beq     CLEARC
        jsr     DATA            ; arguments are taken and ignored (decision
                                ; "CLEAR arguments ignored")
CLEARC:
        stz     def_seg                 ; DEF SEG back to RAM
        stz     TRAPPTR+1               ; as GW-BASIC's CLEARC: no trap,
        stz     ONEFLG                  ; no handler, ERL = 0; ERR stays
        stz     ERRLIN
        stz     ERRLIN+1
        lda     VARTAB                  ; no variables, temporaries or
        ldy     VARTAB+1                ; strings now, so closing a random
        sta     ARYTAB                  ; file has nothing to move (NEW
        sty     ARYTAB+1                ; has already dropped the
        sta     STREND                  ; variables, leaving ARYTAB stale)
        sty     STREND+1
        ldx     #TEMPST
        stx     TEMPPT
        lda     strtop
        ldy     strtop+1
        sta     FRETOP
        sty     FRETOP+1
        jsr     close_all_files
        lda     strtop                  ; string space ends below any
        ldy     strtop+1                ; record buffers still open (LOAD)
        sta     FRETOP
        sty     FRETOP+1
        jsr     RESTORE_ALL
        ldx     #25             ; every letter single precision again
:       stz     DEFTBL,x        ; (GW-BASIC's CLEARC)
        dex
        bpl     :-
        lda     clr_keep                ; a close that failed: raised now,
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
        stz     OLDTEXT+1
; The rest of STKINI, without the stack and CONT (ERRFATAL).
stk_clean:
        ldx     #TEMPST
        stx     TEMPPT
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
        lda     #<__TXTTAB_START__
        sta     TXTPTR
        lda     #>__TXTTAB_START__
        sta     TXTPTR+1
        rts

; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; "LIST" STATEMENT
; ----------------------------------------------------------------------------
; LIST alone lists it all, LIST n just line n (0 too), LIST n- from n to
; the end, LIST -m and LIST n-m to m (Altair 4.0 manual, LIST; GW-
; BASIC's SCNLIN, GWMAIN.ASM 838-866).
LIST:
        bcc     L2581
        beq     list_all
        cmp     #LINCON
        beq     L2581
        cmp     #'.'                    ; the current line
        beq     L2581
        cmp     #TOKEN_MINUS
        bne     L256A
L2581:
        jsr     LINSPC
        jsr     FNDLIN
        jsr     CHRGOT
        beq     L25A6                   ; one line
        cmp     #TOKEN_MINUS
        jne     L2520
        jsr     CHRGET
        beq     L2598                   ; n-: to the end
        jsr     LINSPC
        jne     L2520
        bra     L25A6
list_all:
        stz     LINNUM
        stz     LINNUM+1
        jsr     FNDLIN
L2598:
        lda     #$FF
        sta     LINNUM
        sta     LINNUM+1
L25A6:
        jsr     pager_arm               ; arms --More-- (gates on direct mode,
                                        ; no PRINT # under way, out_fd == tty,
                                        ; terminal dims). Placed
                                        ; AFTER LIST's arg-dispatch so it
                                        ; doesn't clobber the carry/zero flags
                                        ; that bcc/beq L2581 above need, and
                                        ; placed BEFORE L25A6X (a separate
                                        ; entry) so tab completion's direct
                                        ; jsr L25A6X bypasses the arm and keeps
                                        ; chrout_vec pointed at chrout_buf.
                                        ; Matching disarm: chrout_vec_reset
                                        ; at RESTART (after QT_OK), so the
                                        ; trailing CR/LF still flow through
                                        ; the pager's row counter.
L25A6X:
        ldy     #$01
        lda     (LOWTRX),y
        beq     L25E5
        jsr     ISCNTC
        iny
        lda     (LOWTRX),y
        tax
        iny
        lda     (LOWTRX),y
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
; LINCON's number is printed in decimal, with no leading zeros.
; The hidden ":" before ELSE or ' is left out.
L25C3:
        stx     dot                     ; the line listed is the current
        sta     dot+1                   ; line (GWLIST.ASM 331)
        jsr     list_line
        ; End of line: emit a trailing LF and advance to next line.
        ; Putting CRDO here (rather than at L25A6X's top) keeps the
        ; file format clean: each line is followed by exactly one LF,
        ; no leading blank line, and the last line is also LF-terminated
        ; so LOAD's INLIN can finish reading it before EOF.
        jsr     CRDO
        tay
        lda     (LOWTRX),y
        tax
        iny
        lda     (LOWTRX),y
        stx     LOWTRX
        sta     LOWTRX+1
        bne     L25A6X                  ; per-line loop top; skip pager_arm
                                        ; which is one-shot per LIST and lives
                                        ; in the L25A6 entry prologue.
L25E5:
        rts

; ----------------------------------------------------------------------------
; list_line — print one line as LIST shows it: its number X (low) and A
; (high), a space, then its crunched text from (LOWTRX),4 to the 0, with
; no line ending. The current line and Ctrl-C are left to the caller, so
; list_len can measure any line with it.
; ----------------------------------------------------------------------------
list_line:
        ldy     #3
        sty     FORPNT
        stz     LSTATE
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
        cmp     #LINCON
        beq     @lincon
        cmp     #':'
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
@tok:   cmp     #$FF                    ; C=1: a function, its token
        bcc     :+                      ; follows
        iny
        lda     (LOWTRX),y
:       sty     FORPNT
        jsr     token_name
@name:  lda     (INDEX)
        bmi     L25CA                   ; the last letter
        jsr     OUTDO
        inc     INDEX
        bne     @name
        inc     INDEX+1
        bra     @name
@lincon:                                ; a line number, in decimal
        iny
        lda     (LOWTRX),y
        tax
        iny
        lda     (LOWTRX),y
        sty     FORPNT
        jsr     LINPRTNS
        ldy     FORPNT
        jmp     L25D1

; ----------------------------------------------------------------------------
; list_len — list_cnt = how many characters list_line prints for line X
; (low) and A (high) with its text at (LOWTRX),4: LIST's own printer,
; counted, not printed. POSX and chrout_vec are kept.
; ----------------------------------------------------------------------------
list_cnt:       .word   0

list_len:
        stz     list_cnt
        stz     list_cnt+1
        ldy     POSX
        phy
        ldy     chrout_vec
        phy
        ldy     chrout_vec+1
        phy
        ldy     #<@count
        sty     chrout_vec
        ldy     #>@count
        sty     chrout_vec+1
        jsr     list_line
        pla
        sta     chrout_vec+1
        pla
        sta     chrout_vec
        pla
        sta     POSX
        rts
@count: inc     list_cnt                ; A, X and Y kept, as chrout_fd
        bne     :+
        inc     list_cnt+1
:       rts

; ----------------------------------------------------------------------------
; kbuf_fits — a numbered line, crunched in KBUF, whose listing would be
; longer than 255 characters is refused with Line buffer overflow (owner
; decision): the line editor and LOAD read no longer line, so SAVE would
; write one that could not be read back. As RENUM measures its lines.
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
; X kept.
; ----------------------------------------------------------------------------
token_name:
        phx
        ldx     #<TOKEN_NAME_TABLE
        ldy     #>TOKEN_NAME_TABLE
        bcc     :+
        ldx     #<FUNCTION_NAME_TABLE
        ldy     #>FUNCTION_NAME_TABLE
:       stx     INDEX
        sty     INDEX+1
        and     #$7F                    ; its place in the list
        tax
        beq     @done
@skip:  lda     (INDEX)
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       asl     a
        bcc     @skip
        dex
        bne     @skip
@done:  plx
        rts

; ----------------------------------------------------------------------------
; err_words — print the words of error X: dialect 5 as the table has
; them, dialect 4 in upper case followed by " ERROR" unless they end in
; "error". A number with no words prints as "Unprintable error". Nothing
; on the output path uses INDEX.
err_words:
        txa
        bmi     @unprintable            ; no number above 127 has words
@search:
        lda     #<ERROR_MESSAGES
        sta     INDEX
        lda     #>ERROR_MESSAGES
        sta     INDEX+1
@entry:
        lda     (INDEX)                 ; the number byte
        beq     @unprintable            ; end of the table
        txa
        eor     (INDEX)
        asl     a                       ; drop the "ends in error" bit
        beq     @found
@skip:
        jsr     @step                   ; past the number, then the words
        lda     (INDEX)
        bpl     @skip
        jsr     @step
        bra     @entry
@unprintable:
        ldx     #ERR_UNPRINT
        bra     @search
@found:
        lda     (INDEX)
        pha                             ; bit 7: the words end in "error"
@char:
        jsr     @step
        lda     (INDEX)
        and     #$7F
.if DIALECT = 4
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF
:
.endif
        jsr     OUTDO
        lda     (INDEX)
        bpl     @char
        pla
.if DIALECT = 4
        bmi     @done
        lda     #<QT_ERROR
        ldy     #>QT_ERROR
        jmp     STROUT
.endif
@done:
        rts
@step:
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       rts

; ----------------------------------------------------------------------------
; err_clean — put I/O back to the terminal after an error: tear down
; LOAD/SAVE (if LOAD was feeding lines, e.g. OUT OF MEMORY in
; NUMBERED_LINE, close the file and unhook getln_vec, or RESTART would
; loop right back into the file), and end any PRINT # or WRITE #
; output. Files stay open.
; ----------------------------------------------------------------------------
err_clean:
        ria_zxstack                     ; bytes pushed for an OS call the
                                        ; error cut short (OPEN's name)
        jsr     lsav_panic
        lsr     Z14
        jmp     io_restore

