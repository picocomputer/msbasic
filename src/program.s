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
        lda     crunch_sp               ; the cruncher's FIN: the number
        jne     crunch_unwind           ; stays as typed, no error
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
        stz     pw_sp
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
.if DIALECT = 5
        ; An untrapped Syntax error, ERROR 2 too, leaves ERR 0 once it is
        ; reported, as GW-BASIC 3.23 has it (ERL is kept).
        lda     ERRNUM
        cmp     #ERR_SYNTAX
        bne     :+
        stz     ERRNUM
:
.endif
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
        jsr     linget_digits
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
        ldy     #$03                    ; from the text's first byte (a
L2405:                                  ; number may be there)
        iny
        lda     (INDEX),y
        beq     :+
        iny                             ; over a number's bytes
        jsr     cn_skip
        dey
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
; PRINT, numbers become binary (defines.s), and the rest is kept as
; typed, letters in upper case (but not DATA's items in dialect 5, as
; GW-BASIC 3.23 keeps them). Keywords are found wherever they start, as
; the Altair and 6502 releases do; spaces are kept and never skipped
; inside one. Taken as typed, with no search: spaces, ":" and ";"; a
; string to its closing quote; DATA's items to the next ":"; the rest of
; the line after REM or '; digits and "." in a name (A1, A.B). ELSE and
; ' get a hidden ":" before them (GW-BASIC's KRUNCH; LIST leaves it out).
; A line number after GOTO and the like becomes LINCON and its 2 bytes
; (@state, @linum); a constant becomes binary in GW-BASIC's forms
; (crunch_num), or stays as typed when it can't (crunch_typed). Entering
; a line never fails because of what is in it (decision "Numbers in
; program lines"): only a line too long is refused.
; A byte with bit 7 set outside a string, DATA or a remark becomes $7F;
; one below 32 there, but a tab or a line feed, a space (GW-BASIC's
; NOTRS5), so a number's code byte is found nowhere else.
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
        stz     cr_name
@loop:  lda     INBUF,x
        cmp     #' '
        bcs     @text
        cmp     #$00
        beq     @put                    ; the end
        cmp     #9
        beq     @put                    ; a tab or a line feed, as typed
        cmp     #10
        beq     @put
        lda     #' '                    ; any other: a space
@text:  cmp     #' '
        beq     @put
        sta     ENDCHR
        cmp     #'"'
        jeq     @quote
        bit     DATAFLG
        bvs     @put
        cmp     #'?'
        bne     :+
        lda     #TOKEN_PRINT
        bra     @put
:       cmp     #'&'
        jeq     @number
        cmp     #'.'
        jeq     @dot
        cmp     #'0'
        jcc     @search
        cmp     #';'+1
        jcs     @search
        cmp     #'9'+1
        bcs     @put                    ; ":" and ";"
        bit     DATAFLG
        jmi     @linum                  ; a digit where a line number goes
        bit     cr_name
        jpl     @number                 ; else a number, or in a name
@put:                                   ; store A; X is at its last byte
        inx
.if DIALECT = 5
        bit     DATAFLG                 ; DATA's items keep their case,
        bvs     @case                   ; as GW-BASIC's cruncher copies
.endif                                  ; them (dialect 4 types in caps)
        jsr     dialect_upper
@case:  jsr     crunch_put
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

; ---"." AND NUMBERS-----------------------------------------------------
; Where a line number goes, "." is the current line, kept as typed
; (GW-BASIC: "EDIT ."); in a name it is a letter (A.B). Elsewhere it
; starts a number, and "." alone is 0, as GW-BASIC reads it.
@dot:   bit     DATAFLG
        bmi     @put
        bit     cr_name
        bmi     @put
@number:
        jsr     crunch_num
        lda     DATAFLG                 ; a list of line numbers goes on
        and     #$80                    ; (GOTO &H10 keeps it, as GW-BASIC)
        sta     DATAFLG
        stz     cr_name
        jmp     @loop

; ---WHERE A NUMBER IS A LINE NUMBER------------------------------------
; As GW-BASIC's cruncher (DONUM, LINRES: GWMAIN.ASM 1189-1213, 1243-
; 1290, 1396-1409): after GOTO, GOSUB, THEN, ELSE, RESTORE, RESUME, RUN,
; LIST, RETURN, AUTO, RENUM, DELETE and ERL, and on through a list (ON n
; GOTO a,b; LIST a-b; IF ERL=100) until a word, a name or a ":"; spaces,
; strings, punctuation and the operators + - * / ^ \ > = < keep it.
; DATAFLG holds the state between bytes: bit 7 a number is a line
; number, bit 6 DATA's items, bit 5 after GO (GO TO, GO SUB). cr_name
; bit 7: in a name, where digits and "." are its letters.
; @state: A = the byte just stored, not in DATA or a remark.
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
        lda     #'U'
        inx
        jsr     crunch_put
        lda     #'B'
        inx
        jsr     crunch_put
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
        lda     DATAFLG
        and     #$80
        sta     DATAFLG
@stdone:
        jmp     @loop
@sttok: stz     cr_name
        cmp     #TOKEN_PLUS             ; + - * / ^
        bcc     @word
        cmp     #TOKEN_PLUS+5
        bcc     @op
        cmp     #TOKEN_BACKSLASH        ; \ > = <
        bcc     @word
        cmp     #TOKEN_LESS+1
        bcc     @op
@word:  phx
        tax                             ; X = the word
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
; Its digits, 0 to 65529 (a space ends them, as it ends every number).
; One past 65529, or with a fraction (10.5), or after a "." (.5), is no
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
        pha
        lda     INDEX                   ; 6553 or more: one digit more
        cmp     #<6553                  ; is past 65529
        lda     INDEX+1
        sbc     #>6553
        pla
        bcs     @lbig
        pha
        lda     INDEX+1                 ; INDEX = INDEX * 10 + the digit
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
        bcc     :+
        inc     INDEX+1
:       inx
        bra     @ld
@lend:  lda     INBUF,x
        cmp     #'.'
        beq     @lbig                   ; a fraction
        pla                             ; (the first digit's place)
        lda     #3
        jsr     cn_room
        lda     #LINCON
        jsr     crunch_put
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
        stz     cr_name
        stz     DATAFLG                 ; ERL: line numbers after it
        cmp     #TOKEN_ERL
        jne     @loop
        lda     #$80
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

; cr_name — bit 7: the cruncher is in a name (PARSE_INPUT_LINE).
cr_name:        .byte   0

; crunch_put — store A at KBUF[Y-4], Y+1. Line buffer overflow when a
; byte that is not the line's ending 0 would not fit in a program line.
crunch_put:
        iny
        sta     KBUF-5,y
        cpy     #$FF
        bcc     @rts
        cmp     #$01
        jcs     line_lbo
@rts:   rts

; cn_room — Line buffer overflow unless A more bytes fit in a program
; line before its ending 0: a number's bytes may hold a 0, which
; crunch_put would take for the end. Y kept.
cn_room:
        sta     cn_tmp
        tya
        clc
        adc     cn_tmp
        jcs     line_lbo
        cmp     #$FF
        jcs     line_lbo
        tya
        rts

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

; ----------------------------------------------------------------------------
; crunch_num — the number at INBUF+X (a digit, "." or "&") into KBUF at Y
; in binary, in GW-BASIC's forms (GWMAIN.ASM 1292-1350): read by FIN as
; program text, so a space ends it; an integer 0 to 32767 with no ".",
; exponent or "!" (DIGCON+n, INT1CON, INTCON); &H and &O as HEXCON and
; OCTCON; in the D builds a double as GW-BASIC 3.23 has one (more than 7
; digits, a D exponent or a "#": DBLCON); anything else a single
; (SNGCON). Returns X past it and Y past what went in. It stays as typed
; (crunch_typed) when FIN can't read it (1E39 and &H10000 Overflow, &O8
; Syntax error: FIN's error, through ERROR or OVERFLOW, comes back here
; by crunch_unwind, with nothing printed and ERR as it was); in the S
; builds when a D follows it (1D3: no D exponents there, so it runs as
; the Syntax error it is); and when a single or double would not list
; back as itself: LIST prints 6 digits of a single and 16 of a double, so
; 3.141593 stays as typed, and SAVE and LOAD never change a number.
; ----------------------------------------------------------------------------
crunch_num:
        phy
        phx
        jsr     inbuf_set               ; TXTPTR at the number
        tsx
        stx     crunch_sp               ; FIN's error comes back here
        jsr     CHRGOT                  ; (not a space)
        ldx     #FM_PROG
        jsr     FIN
        stz     crunch_sp
.if !DOUBLES
        lda     (TXTPTR)                ; after it, a D or d
        ora     #$20
        cmp     #'d'
        jeq     cn_fail
.endif
        jsr     inbuf_x
        stx     cn_end
        lda     fin_type
        bmi     @sng
        beq     @dec
.if DOUBLES
        cmp     #VT_DBL
        jeq     @dbl
.endif
        clc                             ; &H 4, &O 3: HEXCON, OCTCON
        adc     #OCTCON-3
        sta     cn_code
        lda     INDEX
        sta     cn_val
        lda     INDEX+1
        sta     cn_val+1
        lda     #3
        jmp     @emit
@dec:   lda     FAC                     ; 32768 or more: a single
        cmp     #$90
        bcs     @sng
        jsr     QINT
        lda     FAC_LAST
        sta     cn_val
        ldx     FAC_LAST-1
        stx     cn_val+1
        bne     @int2
        cmp     #10
        bcs     @int1
        adc     #DIGCON                 ; 0 to 9: the code alone
        sta     cn_code
        lda     #1
        jmp     @emit
@int1:  lda     #INT1CON
        sta     cn_code
        lda     #2
        jmp     @emit
@int2:  lda     #INTCON
        sta     cn_code
        lda     #3
        jmp     @emit
@sng:   ldx     #<cn_val                ; would it list back as itself?
        ldy     #>cn_val
        jsr     STORE_FAC_AT_YX_ROUNDED
        ldy     #0                      ; LIST's digits, at FOUTBUF+1
        jsr     FOUT1
        lda     #<FOUTBUF
        sta     TXTPTR
        lda     #>FOUTBUF
        sta     TXTPTR+1
        jsr     CHRGET
        ldx     #0
        jsr     FIN
        ldx     #<cn_t
        ldy     #>cn_t
        jsr     STORE_FAC_AT_YX_ROUNDED
        ldx     #BYTES_FP-1
        lda     cn_val                  ; 0 (an exponent byte of 0): all
        bne     @cmp                    ; its bytes 0 (and so read back)
@zero:  stz     cn_val,x
        dex
        bne     @zero
        bra     @same
@cmp:   lda     cn_val,x
        cmp     cn_t,x
        jne     cn_fail
        dex
        bpl     @cmp
@same:  lda     #SNGCON
        sta     cn_code
        lda     #BYTES_FP+1
.if DOUBLES
        bra     @emit
@dbl:   ldx     #<cn_val                ; would it list back as itself?
        ldy     #>cn_val
        jsr     dstore
        ldy     #0                      ; LIST's digits, at FOUTBUF+1
        jsr     DFOUT1
        lda     #<FOUTBUF
        sta     TXTPTR
        lda     #>FOUTBUF
        sta     TXTPTR+1
        jsr     CHRGET
        ldx     #FM_DBL
        jsr     FIN
        ldx     #<cn_t
        ldy     #>cn_t
        jsr     dstore
        ldx     #BYTES_DBL-1            ; (0 is 8 zeros either way)
:       lda     cn_val,x
        cmp     cn_t,x
        jne     cn_fail
        dex
        bpl     :-
        lda     #DBLCON
        sta     cn_code
        lda     #BYTES_DBL+1
.endif
@emit:  sta     cn_tmp                  ; the bytes: the code, then cn_val
        plx
        ply
        jsr     cn_room
        lda     cn_code
        jsr     crunch_put
        ldx     #0
:       dec     cn_tmp
        beq     :+
        lda     cn_val,x
        jsr     crunch_put
        inx
        bra     :-
:       ldx     cn_end
        rts

; crunch_unwind — ERROR or OVERFLOW while crunch_num's FIN reads: back to
; crunch_num's stack, and the number stays as typed.
crunch_unwind:
        ldx     crunch_sp
        txs
        stz     crunch_sp
.if DIALECT = 5
        stz     ovf_mode
.endif
cn_fail:
        plx
        ply
; crunch_typed — the number at INBUF+X into KBUF at Y as typed, upper
; case, as FIN would read it: & then H and hex digits, or O and digits,
; or digits; else digits and points, then E (or D in the D builds), a
; sign and digits, or a "#" after the digits in the D builds. Returns X
; and Y past it.
crunch_typed:
        lda     INBUF,x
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
        jsr     dialect_upper
        cmp     #'0'
        bcc     @rts
        cmp     #'9'+1
        bcc     :+
        cmp     #'A'
        bcc     @rts
        cmp     #'F'+1
        bcs     @rts
:       jsr     @cp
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
.if DOUBLES
        cmp     #'#'
        beq     @cp
        cmp     #'D'
        beq     @ecp
.endif
        cmp     #'E'
        bne     @rts
@ecp:   jsr     @cp
        lda     INBUF,x
        cmp     #'+'
        beq     :+
        cmp     #'-'
        bne     @digits
:       jsr     @cp
@digits:
        lda     INBUF,x
        cmp     #'0'
        bcc     @rts
        cmp     #'9'+1
        bcs     @rts
        jsr     @cp
        bra     @digits
@cp:    lda     INBUF,x
        jsr     dialect_upper
        inx
        jmp     crunch_put
@rts:   rts

crunch_sp:      .byte   0       ; crunch_num's stack while FIN reads; 0 not
cn_end:         .byte   0       ; past the number, in INBUF
cn_code:        .byte   0       ; its code
cn_tmp:         .byte   0
cn_val:         .res    BYTES_VAL ; its bytes
cn_t:           .res    BYTES_VAL ; a number read back from its listing

; ----------------------------------------------------------------------------
; cn_skip — Y past the bytes of the number whose code is A, the byte
; before (Y): a program walker reads a byte, steps Y over it, and calls
; this, which leaves any other byte alone. A and X are kept.
; ----------------------------------------------------------------------------
cn_skip:
        cmp     #OCTCON
        bcc     @rts
        cmp     #CON_LAST+1
        bcs     @rts
        phx
        tax
        tya
        clc
        adc     cn_size-OCTCON,x
        tay
        txa
        plx
@rts:   rts
cn_size:        ; the bytes after each code, OCTCON to CON_LAST
        .byte   2, 2, 0, 2, 1, 0                ; OCTCON to $10
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0, 0    ; DIGCON: 0 to 9
        .byte   0, 2, 4                         ; $1B, INTCON, SNGCON
.if DOUBLES
        .byte   0, 8                            ; $1E, DBLCON
.endif
        .assert * - cn_size = CON_LAST + 1 - OCTCON, error, "cn_size: one per code"

; NUMGET — CHRGET that does not skip a space: the rest of a name, and a
; number in program text, end at one (decision "Spaces end names and
; numbers"). NUMGOT: the byte at TXTPTR so. A and the flags as CHRGET's:
; Z=1 for a 0 or ":", C=0 for a digit. X and Y kept.
NUMGET:
        inc     TXTPTR
        bne     NUMGOT
        inc     TXTPTR+1
NUMGOT:
        lda     (TXTPTR)
        cmp     #':'
        bcs     @rts
        sec
        sbc     #'0'
        sec
        sbc     #$D0
@rts:   rts

inc_txtptr:
        inc     TXTPTR
        bne     :+
        inc     TXTPTR+1
:       rts

; The words a line number follows (GW-BASIC's LINRES; EDIT and LLIST are
; not here).
crunch_lintoks:
        .byte   TOKEN_GOTO, TOKEN_GOSUB, TOKEN_THEN, TOKEN_ELSE
        .byte   TOKEN_RESTORE, TOKEN_RESUME, TOKEN_RUN, TOKEN_LIST
        .byte   TOKEN_RETURN, TOKEN_AUTO, TOKEN_RENUM, TOKEN_DELETE
crunch_lintoks_end:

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
        jsr     prog_empty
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
.if DIALECT = 5
        ; CLEAR [n][,[m][,k]], as GW-BASIC 3.23 (BIMISC.ASM, CLEAR): the
        ; files are closed first, even when an argument is wrong. The
        ; arguments are checked and then ignored (decision "CLEAR
        ; arguments ignored"; GW-BASIC's Out of memory for its PC's sizes
        ; is not copied): n an integer, -32768 to 32767 or Overflow, and
        ; not negative (Illegal function call); m and k 16 bits unsigned,
        ; as PEEK's address (GETADR), and not 0 (Illegal function call).
        ; A "," with nothing after it, or a fourth argument, is a Syntax
        ; error.
        pha
        jsr     close_all_files
        pla
        cmp     #','
        beq     @m
        jsr     FRMNUM
        jsr     FRCINT
        lda     FAC_LAST-1
        jmi     IQERR
        jsr     CHRGOT
        beq     CLEARC
@m:     jsr     clr_comma
        cmp     #','
        beq     @k
        jsr     clr_size
        beq     CLEARC
@k:     jsr     clr_comma
        jsr     clr_size
        beq     CLEARC
        jmp     SYNERR
clr_comma:
        lda     #','
        jsr     SYNCHR
        jeq     SYNERR
        rts
clr_size:
        jsr     FRMNUM
        jsr     GETADR
        lda     LINNUM
        ora     LINNUM+1
        jeq     IQERR
        jmp     CHRGOT
.else
        jsr     DATA            ; arguments are taken and ignored (decision
                                ; "CLEAR arguments ignored"; release 4's
                                ; CLEAR took none)
.endif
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
.if DIALECT = 5
        jsr     rnd_clear               ; RND's start value (rnd.s)
.endif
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
        stz     pw_sp             ; nor a power being worked out
.if DIALECT = 5
        stz     ovf_mode          ; every overflow message prints again
.endif
L256A:
        rts

; ----------------------------------------------------------------------------
; prog_empty — no program and no variables: the program's end at its
; start, and READ from the start. NEW's first step, and a LOAD that
; fails part-way (lsav_panic).
; ----------------------------------------------------------------------------
prog_empty:
        stz     __TXTTAB_START__+1
        stz     __TXTTAB_START__+2
        lda     #<(__TXTTAB_START__+3)
        ldy     #>(__TXTTAB_START__+3)
        sta     VARTAB
        sty     VARTAB+1
        sta     ARYTAB
        sty     ARYTAB+1
        sta     STREND
        sty     STREND+1
        jmp     RESTORE_ALL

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
; BASIC's SCNLIN, GWMAIN.ASM 838-866). Then BASIC goes back to Ok, from
; a program too: the rest of the line does not run, and after a program
; CONT can't continue (list_stop; GW-BASIC's LIST ends at STPRDY,
; GWLIST.ASM 323, and the 6502 releases' at RESTART).
; Dialect 5 also takes LIST [range],file$ (GW-BASIC's LIST, GWLIST.ASM
; 279-294): the listing goes to the file, as SAVE writes it, and then
; to Ok; a "," with nothing after it is Missing operand, and what
; follows the name is not read, as GW-BASIC 3.23 has it.
LIST:
        jsr     list_scan
.if DIALECT = 5
        beq     @list                   ; no file
        jsr     CHRGET                  ; past the ","
        bne     :+
        ldx     #ERR_MISSOP
        jmp     ERROR
:       lda     LOWTR                   ; the first line and the last
        pha                             ; number outlive the name
        lda     LOWTR+1
        pha
        lda     LINNUM
        pha
        lda     LINNUM+1
        pha
        jsr     FRMEVL
        jsr     CHKSTR
        jsr     FREFAC                  ; A = length, INDEX = its bytes
        jsr     lsav_open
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
.endif
        jsr     L25A6
; list_stop — back to Ok, as after END (LIST, RENUM; SAVE ,A in dialect
; 5). prog_stop: the same, without the Ok, for the caller to go on to
; the prompt (AUTO, MERGE). From a program CONT can't continue; a typed
; line leaves it as it was (GW-BASIC 3.23). The stack goes back to where
; the statement started, so its caller goes; FOR and GOSUB stay.
list_stop:
        jsr     prog_stop
        clc
        jmp     L2701
prog_stop:
        lda     CURLIN+1
        and     CURLIN
        inc     a
        beq     :+
        stz     OLDTEXT+1
:       ply                             ; this call's return
        pla
        ldx     SAVSTK
        txs
        pha
        phy
        rts

; list_scan — LIST's range: LOWTR the first line to list, LINNUM the
; last number. Returns A and Z from CHRGOT at its end (Z=1: the end of
; the statement); after the range there may be nothing else, but in
; dialect 5 a "," (Z=0).
list_scan:
        bcc     @range
        beq     list_all
        cmp     #LINCON
        beq     @range
        cmp     #'.'                    ; the current line
        beq     @range
        cmp     #TOKEN_MINUS
        beq     @range
.if DIALECT = 5
        cmp     #','
        beq     list_all
.endif
        jmp     SYNERR
@range: jsr     LINSPC
        jsr     FNDLIN
        jsr     CHRGOT
        cmp     #TOKEN_MINUS
        bne     @end                    ; one line
        jsr     CHRGET
        beq     list_tail               ; n-: to the end
.if DIALECT = 5
        cmp     #','
        beq     list_tail
.endif
        jsr     LINSPC
@end:   jsr     CHRGOT
        beq     @rts
.if DIALECT = 5
        cmp     #','
        jeq     CHRGOT                  ; Z=0
.endif
        jmp     SYNERR
@rts:   rts
list_all:
        stz     LINNUM
        stz     LINNUM+1
        jsr     FNDLIN
list_tail:
        lda     #$FF
        sta     LINNUM
        sta     LINNUM+1
        jmp     CHRGOT

; list_whole — list every line (SAVE).
list_whole:
        jsr     list_all
L25A6:
        jsr     pager_arm               ; arms --More-- (gates on direct mode,
                                        ; no PRINT # under way, out_fd == tty,
                                        ; terminal dims). Placed
                                        ; AFTER LIST's arg-dispatch
                                        ; (list_scan), and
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
; number in binary is printed as GW-BASIC lists it (list_num).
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
; (high), a space (none when the text starts with a tab), then its
; crunched text from (LOWTRX),4 to the 0, with
; no line ending. The current line and Ctrl-C are left to the caller, so
; list_len can measure any line with it.
; ----------------------------------------------------------------------------
list_line:
        ldy     #3
        sty     FORPNT
        stz     LSTATE
        jsr     LINPRTNS
        ldy     #4                      ; no space before a tab that
        lda     (LOWTRX),y              ; starts the text, as GW-BASIC
        ldy     FORPNT                  ; 3.23 lists and saves it
        cmp     #9
        beq     L25D1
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
        cmp     #OCTCON
        bcc     :+
        cmp     #CON_LAST+1
        jcc     list_num                ; a number in binary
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

; list_num — list_line's number in binary, code A at (LOWTRX),Y, as
; GW-BASIC's LIST shows it (GWLIST.ASM, NUMLIN): a line number or an
; integer in decimal with no leading zeros; &H and &O with their digits
; in that base (&HFF, &O17); a single as PRINT shows it, with "!" after
; it when it has no "." and no E, so it reads back as a single (100!); a
; double as PRINT shows it, with "#" after it when it has no D (1.5#,
; 100#, 1D+16), so it reads back as a double.
list_num:
.if DOUBLES
        cmp     #DBLCON
        bne     :+
        sty     FORPNT
        tya                             ; its 8 bytes, from (LOWTRX),Y+1
        sec
        adc     LOWTRX
        pha
        lda     LOWTRX+1
        adc     #0
        tay
        pla
        jsr     dload_fac
        lda     FORPNT
        clc
        adc     #BYTES_DBL
        sta     FORPNT
        ldy     #0
        jsr     DFOUT1                  ; at FOUTBUF+1, no sign
        lda     #'#'
        sta     list_bang
        ldx     #0
@dd:    lda     FOUTBUF+1,x
        beq     @dout
        cmp     #'D'
        bne     @dn
        stz     list_bang               ; a D: no "#"
@dn:    inx
        bra     @dd
@dout:  lda     #<(FOUTBUF+1)
        ldy     #>(FOUTBUF+1)
        jsr     STROUT
        lda     list_bang
        jeq     @done
        jsr     OUTDO
        jmp     @done
:
.endif
        cmp     #SNGCON
        beq     @sng
        ldx     #0                      ; X: the high byte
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
        pla
        ldy     #4                      ; bits a digit
        cmp     #'H'
        beq     :+
        dey
:       jsr     fout_base
        lda     #<FOUTBUF
        ldy     #>FOUTBUF
        bra     @str
@digit: sbc     #<(DIGCON-'0')           ; C=1: "0" to "9"
        jsr     OUTDO
        jmp     L25D1
@two:   iny
        lda     (LOWTRX),y
        pha
        iny
        lda     (LOWTRX),y
        tax
        pla
        bra     @dec
@one:   iny
        lda     (LOWTRX),y
@dec:   sty     FORPNT                  ; A low, X high
        phx
        tax
        pla
        jsr     LINPRTNS
        ldy     FORPNT
        jmp     L25D1
@sng:   sty     FORPNT
        tya                             ; its 4 bytes, from (LOWTRX),Y+1
        sec
        adc     LOWTRX
        pha
        lda     LOWTRX+1
        adc     #0
        tay
        pla
        jsr     LOAD_FAC_FROM_YA
        lda     FORPNT
        clc
        adc     #BYTES_FP
        sta     FORPNT
        ldy     #0
        jsr     FOUT1                   ; at FOUTBUF+1, no sign
        ldx     #0
        stx     list_bang
:       lda     FOUTBUF+1,x
        beq     :++
        cmp     #'.'
        beq     :+
        cmp     #'E'
        bne     @nx
:       dec     list_bang               ; not 0: no "!"
@nx:    inx
        bra     :--
:       lda     #<(FOUTBUF+1)
        ldy     #>(FOUTBUF+1)
        jsr     STROUT
        lda     list_bang
        bne     @done
        lda     #'!'
        jsr     OUTDO
@done:  ldy     FORPNT
        jmp     L25D1
@str:   jsr     STROUT
        ldy     FORPNT
        jmp     L25D1
list_bang:      .byte   0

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

