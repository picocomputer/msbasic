.segment "CODE"

; ----------------------------------------------------------------------------
; "ON ERROR GOTO" STATEMENT (GW-BASIC's ONGOTO). "GO TO" is taken too.
; A line sets the trap: its address less 1, a TXTPTR for NEWSTT, so a
; missing line is an error now. 0 clears it, and in a handler stops with
; the error that ran the handler.
; ----------------------------------------------------------------------------
ON_ERROR:
        jsr     CHRGET
.if DIALECT = 4
        cmp     #TOKEN_GO
        bne     @goto
        jsr     go_word
.endif
@goto:
        cmp     #TOKEN_GOTO
        jne     SYNERR
        jsr     CHRGET
        jsr     LINGET
        lda     LINNUM
        ora     LINNUM+1
        beq     @off
        jsr     lc_line         ; (misc1.s; none: Undefined line)
        sta     TRAPPTR
        sty     TRAPPTR+1
        rts
@off:
        stz     TRAPPTR+1
        bit     ONEFLG
        bpl     @rts
        ldx     ERRNUM
        jmp     ERRESM
@rts:
        rts

; ----------------------------------------------------------------------------
; "RESUME" STATEMENT (GW-BASIC's RESUME): only in a handler. ERR goes
; back to 0.
;   RESUME, RESUME 0   run the failing statement again
;   RESUME NEXT        go on after it
;   RESUME line        go on at the line
; Outside a handler, as GW-BASIC 3.23: the trap goes off (ON ERROR GOTO
; 0), then RESUME without error, which is therefore never trapped, and
; the trap stays off.
; ----------------------------------------------------------------------------
RESUME:
        bit     ONEFLG
        bmi     resume_ok
        stz     TRAPPTR+1
        ldx     #ERR_RESUMEWO
hop_ERROR:
        jmp     ERROR
resume_ok:                      ; (named: the JMP above can then take a
        stz     ERRNUM          ; name, a hop target)
        cmp     #TOKEN_NEXT
        beq     @next
        jsr     CHRGOT
        jsr     LINGET
        jsr     CHRGOT
        bne     JSYNERR
        lda     LINNUM
        ora     LINNUM+1
        beq     @again
        jsr     GOTO_LINNUM     ; a missing line is fatal: still in the
        stz     ONEFLG          ; handler, so it can't loop
        rts
@next:
        jsr     CHRGET
        bne     JSYNERR
        jsr     @again
        ; ERRTXT is at the ":" or the line's end before the statement;
        ; a line's end is followed by its link and number. After a
        ; statement, junk is a statement of its own, and ERRTXT is at it
        ; (a Syntax error at NEWSTT): from there, so a line number's 2
        ; bytes in it are stepped over.
        ldy     #$01
        lda     (TXTPTR)
        cmp     #':'
        beq     @skip
        dey
        tax
        bne     @skip
        ldy     #$05
@skip:
        jsr     ADDON
        jmp     DATA            ; to the end of the statement
@again:
        stz     ONEFLG
        lda     ERRTXT
        ldy     ERRTXT+1
        jsr     txt_set
; erl_cur — CURLIN = ERL (RESUME, as GW-BASIC; ERROR's message). A
; changed.
erl_cur:
        lda     ERRLIN
        sta     CURLIN
        lda     ERRLIN+1
        sta     CURLIN+1
        rts
JSYNERR:
        jmp     SYNERR

; ----------------------------------------------------------------------------
; "ERROR" STATEMENT: raise error n. Dialect 5 takes 1 to 255, as
; GW-BASIC's ERRORS does; dialect 4 0 to 255, as the Altair BASIC 4.0
; manual has it ("less than zero or greater than 255 ... ILLEGAL
; FUNCTION CALL").
; ----------------------------------------------------------------------------
ERRSTMT:
        jsr     GETBYT          ; Flags: Z from GETBYT's closing CHRGOT
.if DIALECT = 5
        bne     @rts            ; not the end: NEWSTT finds the junk
        txa
        jeq     IQERR
        jmp     ERROR
@rts:
        rts
.else
        beq     hop_ERROR       ; else not the end: NEWSTT finds the junk
        rts
.endif


; ----------------------------------------------------------------------------
; "RUN" COMMAND
; ----------------------------------------------------------------------------
; RUN and RUN n record TIMER(x)'s clocks (timer_run, timer.s, then
; CLEARC); RUN "file" does when the RUN it types after the load runs.
; FLAGS: Z and C from CHRGET (EXECUTE_STATEMENT's): Z the statement's
; end, C=0 a digit.
; ----------------------------------------------------------------------------
RUN:
        bne     L27CF
        jsr     STXTPT          ; SETPTRS, with the clocks recorded
        jmp     timer_run
L27CF:
        bcc     JSYNERR         ; digits kept as typed: no line number
        cmp     #PTRCON
        beq     :+
        cmp     #LINCON
        jne     RUNFILE         ; not a line number, so a file name
:       jsr     timer_run       ; and CLEARC
        jsr     CHRGOT
        jsr     GOTO
        jmp     NEWSTT

; ----------------------------------------------------------------------------
; "GOSUB" STATEMENT
;
; LEAVES 7 BYTES ON STACK:
; 2 -- RETURN ADDRESS (NEWSTT)
; 2 -- TXTPTR
; 2 -- LINE #
; 1 -- GOSUB TOKEN
; The TXTPTR is a place RETURN scans on from to the statement's end
; (DATAN's ":" or the line's 0). When the number is followed by just
; that (CHRGET's Z=1 after LINGET: spaces passed, as the scan passes
; them), the frame holds that very place, so RETURN's scan stops at
; once; else (a "," in ON's list, junk) the place before the number.
; ----------------------------------------------------------------------------
GOSUB:
        lda     #$03
        jsr     CHKMEM
        lda     TXTPG           ; TXTPTR's 64 KB place
        pha
        lda     TXTPTR
        pha
        lda     CURLIN+1
        pha
        lda     CURLIN
        pha
        lda     #TOKEN_GOSUB
        pha
        jsr     CHRGOT          ; LINCON or PTRCON (C=1: no digit), as
        sbc     #PTRCON         ; GOTO; else a Syntax error
        cmp     #2
        bcs     JSYNERR
        jsr     linget_con
        bne     :+              ; more after the number
        tsx                     ; the frame's place: the statement's end
        lda     TXTPTR
        sta     STACK+4,x
        lda     TXTPG
        sta     STACK+5,x
:       jsr     GOTO_LINNUM
        jmp     NEWSTT

; ----------------------------------------------------------------------------
; "GOTO" STATEMENT
; ALSO USED BY "RUN" AND "GOSUB"
; ----------------------------------------------------------------------------
; A line number a jump has used is a pointer (PTRCON, defines.s): the
; byte before its line, so GOTO puts TXTPTR there with no search
; (go_ptr). A LINCON's line is searched for, and once found the number
; becomes that pointer in place (lc_put). GOTO_LINNUM: the line
; linget_con or LINGET read (lc_tok): GOSUB's and RESUME's.
GOTO_LINNUM:
        lda     lc_tok
        cmp     #PTRCON
        bne     goto_num
        lda     LINNUM
        ldy     LINNUM+1
        bra     go_at
GOTO:
        cmp     #PTRCON
        beq     go_ptr
        cmp     #LINCON         ; no line number after GOTO or GOSUB, or
        bne     JSYNERR         ; in ON's chosen place, is a Syntax error,
                                ; as GW-BASIC's GOTO2 (GWMAIN.ASM 2098-
                                ; 2106), in both dialects (decision "GOTO
                                ; with no line number")
        jsr     linget_con
goto_num:
        lda     CURLIN          ; the whole number, not just its high
        cmp     LINNUM          ; byte (Microsoft's shortcut searched
        lda     CURLIN+1        ; from the start for a line under 256
        sbc     LINNUM+1        ; on): CURLIN >= LINNUM, C=1
        bcs     @all            ; not after this line: from the start
        jsr     REMN            ; the line's end: Y in page SCNPG, SCN
        tya                     ; its frame; the next line from the 0
        sec                     ; past it
        adc     #0
        ldx     SCNPG
        bcc     :+
        inx                     ; (on the next page: fl_walk looks it up)
:       ldy     SCNPG           ; SCN holds page SCNPG (REMN's): no
        sty     LOWTR+1         ; lookup when the next line is there
        jsr     fl_walk
        bcs     @found
@all:   jsr     FNDLIN          ; not after this line: search again from
        bcc     UNDERR          ; the start, as GW-BASIC's GOTO does
                                ; (GWMAIN.ASM 2120-2133), since CURLIN
                                ; in a FOR or GOSUB frame is stale after
                                ; RENUM
@found:
        lda     LOWTR           ; the byte before the line (o6_lowm1's,
        sbc     #1              ; inline; C=1 from FL1 or FNDLIN). No
        ldy     LOWTR+1         ; caller of GOTO reads the flags it
        bcs     :+              ; returns
        dey
:       jsr     lc_put
go_at:  TXT_SET
        rts

; ----------------------------------------------------------------------------
; "POP" AND "RETURN" STATEMENTS
; ----------------------------------------------------------------------------
; RETURN line, as GW-BASIC's RETURN (GWMAIN.ASM 2154-2210), both
; dialects: the GOSUB frame goes, with any FOR frames above it, as for
; RETURN, then GOTO line, in the RETURN's line. They are gone for good:
; after a trapped error in the GOTO (no such line), a RETURN is RETURN
; without GOSUB, as GW-BASIC 3.23 has it. (Its own copy of the frame
; search, so a plain RETURN tests nothing more than it did.)
ret_line:
        lda     #$FF
        sta     FORPNT+1
        jsr     GTFORPNT
        cmp     #TOKEN_GOSUB
        beq     :+
        jsr     ev_ret
:       txs
        pla
        pla
        pla
        pla
        pla
        tsx                     ; less the return to NEWSTT
        inx
        inx
        stx     SAVSTK
        jsr     CHRGOT
        bra     GOTO

; go_ptr — GOTO's pointer: its 2 bytes after the code at TXTPTR (read
; by linget_con when they cross onto the next page).
go_ptr: ldy     TXTPTR
        cpy     #$FE
        bcs     @far
        ldy     #2
        lda     (TXTPTR),y
        tax
        dey
        lda     (TXTPTR),y
        phx
        ply
        bra     go_at
@far:   jsr     linget_con      ; (its bytes on the next page)
        jmp     GOTO_LINNUM

UNDERR:
        ldx     #ERR_UNDEFSTAT
        jmp     ERROR

; A frame an event trap's GOSUB made (EV_FRAME, events.s) is ended as
; a GOSUB's is, after ev_ret ends the event's stop; any other is RETURN
; without GOSUB (ev_ret raises it).
POP:
        bne     ret_line        ; Flags: CHRGET's (EXECUTE_STATEMENT): Z,
        lda     #$FF            ; RETURN alone
        sta     FORPNT+1 ; bugfix, wrong in AppleSoft II
        jsr     GTFORPNT
        cmp     #TOKEN_GOSUB
        beq     :+
        jsr     ev_ret          ; (before the TXS: it may push nothing
:       txs                     ; over the frames above the stack's top)
                                ; on into RETURN
; The rest of the GOSUB statement is passed over by a scan from the
; frame's place (dn_scan, DATAN's), and scn_go puts the cursor at its
; end: one lookup at most, none when the place is on TXTPG's page.
RETURN:
        pla
        pla
        sta     CURLIN
        pla
        sta     CURLIN+1
        ply                     ; the place: Y in page SCNPG
        pla
        sta     SCNPG
        cmp     TXTPG
        bne     @pg
        lda     TXTPTR+1        ; on the cursor's page: its frame
@scn:   sta     SCN+1
        ldx     #':'
        jsr     dn_scan
        jmp     scn_go
@pg:    MAPR                    ; (Y kept)
        bra     @scn

; ----------------------------------------------------------------------------
; "DATA" STATEMENT
; EXECUTED BY SKIPPING TO NEXT COLON OR EOL
; ----------------------------------------------------------------------------
DATA:
        jsr     DATAN
        jmp     scn_go          ; TXTPTR at its end (text.s)

; ----------------------------------------------------------------------------
; ADD (Y) TO TXTPTR, ONTO THE NEXT PAGE WHEN IT CROSSES ONE (Y up to 255)
; A changed; X and Y kept.
; ----------------------------------------------------------------------------
ADDON:
        tya
        clc
        adc     TXTPTR
        sta     TXTPTR
        bcc     L2852
        jmp     chr_page        ; text.s
L2852:
        rts

; ----------------------------------------------------------------------------
; SCAN AHEAD TO NEXT ":" OR EOL, OUTSIDE QUOTES; A LINE NUMBER'S 2
; BYTES (LINCON) ARE STEPPED OVER. A scan (text.s): it ends with Y THE
; PLACE OF THE ":" OR THE 0 IN PAGE SCNPG (SCN at its frame), and A that
; byte; TXTPTR stays. X changed.
; dn_scan: the same from the scan's place Y in page SCNPG (SCN at its
; frame), X the end byte (":" for DATAN's): RETURN's.
; ----------------------------------------------------------------------------
DATAN:
        ldx     #$3A
        .byte   $2C
REMN:
        ldx     #$00
        lda     TXTPTR+1        ; the scan from the cursor (scn_txt's,
        sta     SCN+1           ; inline)
        lda     TXTPG
        sta     SCNPG
        ldy     TXTPTR
dn_scan:
        stx     CHARAC
        stz     ENDCHR
L285E:
        lda     ENDCHR
        ldx     CHARAC
        sta     CHARAC
        stx     ENDCHR
L2866:
        lda     (SCN),y
        beq     L2852
        cmp     ENDCHR
        beq     L2852
        iny                     ; (SCN_INY, its page step out of line)
        beq     @pg
@on:    cmp     #$22
        beq     L285E
        cmp     #' '            ; over a number's bytes (REM's and a
        bcs     L2866           ; string's text hold no code byte)
        jsr     cn_skip
        bcc     L2866
        jsr     scn_next        ; (C: they ran onto the next page)
        bra     L2866
@pg:    jsr     scn_next
        bra     @on

; ----------------------------------------------------------------------------
; "IF" STATEMENT
;
; IF c THEN line|statements [ELSE line|statements], IF c GOTO line [ELSE
; ...] (Altair 4.0 manual, IF...THEN...ELSE; GW-BASIC's IFS, GWMAIN.ASM
; 2578-2632). A comma may stand before THEN or GOTO (IF X, THEN). The
; cruncher puts a hidden ":" before each ELSE, so an ELSE reached by
; running the THEN clause starts a statement, and that statement skips
; the rest of the line, as REM (GW-BASIC's ELSES).
; ----------------------------------------------------------------------------
IF:
        jsr     FRMTYP
        jsr     CHRGOT
        cmp     #','
        bne     :+
        jsr     CHRGET
:       cmp     #TOKEN_GOTO             ; IF c GOTO: the GOTO runs as the
        beq     L2884                   ; clause, so a line number must
.if DIALECT = 4                         ; follow it (decision "IF c GOTO
        cmp     #TOKEN_GO               ; followed by a statement"). GO
        bne     L287F                   ; TO, not GO SUB (GW-BASIC crunches
        jsr     go_peek                 ; GO SUB to GOSUB, which IF does
        cmp     #TOKEN_GOTO             ; not take; so does dialect 5's
        beq     L2884                   ; cruncher, GO TO to GOTO too)
        jmp     SYNERR
.endif
L287F:
        lda     #TOKEN_THEN
        jsr     SYNCHR
L2884:
        jsr     CHKNUM          ; a string condition is Type mismatch, after
                                ; THEN is checked (GW-BASIC's IFS calls
                                ; VSIGN, GWMAIN.ASM 2587-2592; VSIGN,
                                ; MATH1.ASM 2658-2660). Both dialects:
                                ; VSIGN's type dispatch came with the
                                ; integer type of Extended 4.x (IF A%),
                                ; and Altair 4.x has TYPE MISMATCH; the
                                ; 6502 source, from the 8K BASIC with
                                ; one number type, takes a string
        lda     VALTYP
        cmp     #VT_INT
        bne     :+
        lda     FAC_LAST-1      ; an integer: true when not 0
        ora     FAC_LAST
        bra     :++
:       lda     FAC
:       jne     L288D

; ----------------------------------------------------------------------------
; FALSE "IF": ON AFTER THE ELSE THAT MATCHES THIS IF, OR THE NEXT LINE.
; Each ELSE matches the closest IF before it that has none (GW-BASIC's
; FALSIF): every IF passed on the way needs an ELSE of its own. The
; search looks at the start of each statement for ELSE (behind its
; hidden ":"), counts IFs, steps over a function's second byte and a
; number's bytes (cn_skip), and never looks inside quotes, a remark or
; DATA's items, which hold bytes as typed.
; ----------------------------------------------------------------------------
        ldx     #$01            ; the ELSEs to pass, the last one ours
        jsr     scn_txt         ; a scan (text.s), from TXTPTR
@scan:  lda     (SCN),y
        jeq     @eol
        iny                     ; (SCN_INY, its page step out of line)
        beq     @spg
@sin:   cmp     #' '            ; a number's bytes follow only a code
        bcs     @tok            ; under " " (defines.s), as REMN has it
        jsr     cn_skip
        bcc     @tok
        jsr     scn_next        ; (C: they ran onto the next page)
@tok:   cmp     #':'
        beq     @colon
        cmp     #'"'
        beq     @quote
        cmp     #$FF
        beq     @fn
        cmp     #TOKEN_IF
        beq     @if
        cmp     #TOKEN_DATA
        beq     @data
        cmp     #TOKEN_REM
        beq     @rem
        cmp     #TOKEN_SQUOTE
        bne     @scan
@rem:   lda     (SCN),y         ; the rest of the line
        beq     @eol
        SCN_INY
        bra     @rem
@fn:    jsr     scn_iny
        bra     @scan
@if:    inx
        bra     @scan
@colon: lda     (SCN),y
        cmp     #TOKEN_ELSE
        bne     @scan
        dex
        beq     @else
        jsr     scn_iny
        bra     @scan
@spg:   jsr     scn_next
        bra     @sin
@quote: lda     (SCN),y
        beq     @eol
        SCN_INY
        cmp     #'"'
        bne     @quote
        bra     @scan
@data:  lda     (SCN),y         ; to the ":" that ends DATA
        beq     @eol
        SCN_INY
        cmp     #':'
        beq     @colon
        cmp     #'"'
        bne     @data
@dq:    lda     (SCN),y
        beq     @eol
        SCN_INY
        cmp     #'"'
        bne     @dq
        bra     @data
@else:  jsr     scn_go          ; at the ELSE
        jsr     CHRGET
        bra     L2890
@eol:   jmp     scn_go          ; at the line's end

; ----------------------------------------------------------------------------
; "REM" STATEMENT, AND "ELSE" REACHED BY RUNNING A THEN CLAUSE
; ----------------------------------------------------------------------------
REM:
        jsr     REMN
        jmp     scn_go
; THE CLAUSE TO RUN: A LINE NUMBER, STATEMENTS, OR NOTHING (THEN :)
L288D:
        jsr     CHRGOT
L2890:
        beq     L2896                   ; ":" or the end
        bcc     L2894                   ; digits kept as typed (GOTO's
        cmp     #LINCON+1               ; Syntax error), or a line number
        bcs     L2895                   ; (C=1 here: A > LINCON, as
                                        ; EXECUTE_STATEMENT needs for a
                                        ; token; a character is $3A up,
                                        ; dialect 5's NAMPFX $10, above
                                        ; LINCON: defines.s). LINCON,
                                        ; PTRCON, or a code below them
L2894:  jmp     GOTO                    ; (a Syntax error there, as LET's)
L2895:
        jmp     EXECUTE_STATEMENT
L2896:
        rts

; ----------------------------------------------------------------------------
; "ON" STATEMENT
;
; ON <EXP> GOTO <LIST>
; ON <EXP> GOSUB <LIST>
; ----------------------------------------------------------------------------
; ON ERROR GOTO, and ON TIMER(n) GOSUB (events.s). Both tokens are at
; least TOKEN_ERROR, so an expression that starts lower (a name, a
; number, a bracket) tests nothing more.
ON:
        cmp     #TOKEN_ERROR
        bcs     on_word         ; (Flags: on_word's JEQ reads this Z)
ON_EXPR:
        jsr     GETBYT                  ; A: the next character; the count
.if DIALECT = 4                         ; is left in FAC_LAST (CONINT)
        cmp     #TOKEN_GO
        bne     :+
        jsr     go_word
:
.endif
        pha
        cmp     #TOKEN_GOSUB
        beq     L28A4
L28A0:
        cmp     #TOKEN_GOTO
        bne     hop_SYNERR2
L28A4:
        dec     FAC_LAST
        bne     L28AC
        pla                             ; Flags: C=1 from the CMP that
        jmp     EXECUTE_STATEMENT1      ; matched (GOTO, GOSUB or ",")
L28AC:
        jsr     CHRGET
        jsr     LINGET
        cmp     #$2C
        beq     L28A4
        pla
L28B7:
        rts
on_word:
        jeq     ON_ERROR                ; Z: ON's CMP #TOKEN_ERROR
        cmp     #$FF                    ; a function: TIMER, or one that
        bne     ON_EXPR                 ; starts an expression
        ldy     #$01
        jsr     txt_pk
        cmp     #TOKEN_TIMER
        bne     ON_EXPR
        jmp     ON_TIMER

