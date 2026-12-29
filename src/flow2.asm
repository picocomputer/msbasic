.segment CODE

; ----------------------------------------------------------------------------
; "ON ERROR GOTO" STATEMENT (GW-BASIC's ONGOTO). "GO TO" is taken too.
; A line sets the trap: its address less 1, a TXTPTR for NEWSTT, so a
; missing line is an error now. 0 clears it, and in a handler stops with
; the error that ran the handler.
; ----------------------------------------------------------------------------
ON_ERROR:
        jsr     CHRGET
.if DIALECT == 4
        cmp     #TOKEN_GO
        bne     @goto
        jsr     go_word
.end
@goto:
        cmp     #TOKEN_GOTO
        bne     JSYNERR
        jsr     CHRGET
        jsr     LINGET
        jsr     lc_line0        ; (misc1.asm; none: Undefined line)
        sta     TRAPPTR
        sty     TRAPPTR+1       ; Z=1: line 0, trapping off
        bne     @rts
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
resume_ok:
        stz     ERRNUM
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
        lda     ERRTXT: #$00    ; self-modified: ERRTXT and ERRTXTH
        ldy     ERRTXTH: #$00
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
.if DIALECT == 5
        bne     @rts            ; not the end: NEWSTT finds the junk
        txa
        jeq     IQERR
        jmp     ERROR
@rts:
        rts
.else
        beq     hop_ERROR       ; else not the end: NEWSTT finds the junk
        rts
.end


; ----------------------------------------------------------------------------
; "RUN" COMMAND
; ----------------------------------------------------------------------------
; RUN and RUN n record TIMER(x)'s clocks (timer_run, timer.asm, then
; CLEARC); RUN "file" does when the RUN it types after the load runs.
; FLAGS: Z and C from CHRGET (EXECUTE_STATEMENT's): Z the statement's
; end, C=0 a digit.
; ----------------------------------------------------------------------------
RUN:
        bne     @line
        jsr     STXTPT          ; SETPTRS, with the clocks recorded
        jmp     timer_run
@line:  bcc     JSYNERR         ; digits kept as typed: no line number
        cmp     #PTRCON
        beq     :+
        cmp     #LINCON
        jne     RUNFILE         ; not a line number, so a file name
:       jsr     timer_run       ; and CLEARC
        lda     (TXTPTR)        ; (no space there: CHRGET's)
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
        CHKMEM  3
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
        lda     (TXTPTR)        ; LINCON or PTRCON, as GOTO; else a
        sbc     #PTRCON         ; Syntax error (C=1 from CHKMEM)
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
; A line number a jump has used is a pointer (PTRCON, defines.asm): the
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
                                ; 2106), in both dialects
        jsr     linget_con
goto_num:
        lda     CURLIN          ; the whole number, not just its high
        cmp     LINNUM          ; byte (Microsoft's shortcut searched
        lda     CURLIN+1        ; from the start for a line under 256
        sbc     LINNUM+1        ; on): CURLIN >= LINNUM, C=1
        bcs     @all            ; not after this line: from the start
        jsr     REMN            ; the line's end: Y in page SCNPG, SCN
        ldx     SCNPG           ; its frame; the next line from the 0
        tya                     ; past it
        inc     a
        bne     :+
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
        jsr     o6_lowm1        ; the byte before the line (C=1 from FL1
        jsr     lc_put          ; or FNDLIN). No caller of GOTO reads
                                ; the flags it returns
go_at:  TXT_SET
        rts

; ----------------------------------------------------------------------------
; "POP" AND "RETURN" STATEMENTS
; ----------------------------------------------------------------------------
; RETURN line, as GW-BASIC's RETURN (GWMAIN.ASM 2154-2210), both
; dialects: the GOSUB frame goes, with any FOR frames above it, as for
; RETURN, then GOTO line, in the RETURN's line. They are gone for good:
; after a trapped error in the GOTO (no such line), a RETURN is RETURN
; without GOSUB, as GW-BASIC 3.23 has it. The frame search is wh_find's
; (flow1.asm: GTFORPNT, FORPNT+1 = $FF, at the same depth); it finds no
; WHILE frame here (memory.asm, its FLAG).
ret_line:
        jsr     wh_find
        cmp     #TOKEN_GOSUB
        beq     :+
        jsr     ev_ret
:
.for i in range(5)              ; the frame's bytes
        inx
.end
        txs
        inx                     ; less the return to NEWSTT
        inx
        stx     SAVSTK
        lda     (TXTPTR)        ; (no space there: CHRGET's)
        bra     GOTO

; go_ptr — GOTO's pointer: its 2 bytes after the code at TXTPTR (read
; by linget_con when they cross onto the next page).
go_ptr: ldy     TXTPTR
        cpy     #$FE
        bcs     @far
        ldy     #1
        lda     (TXTPTR),y
        tax
        iny
        lda     (TXTPTR),y
        tay
        txa
        bra     go_at
@far:   jsr     linget_con      ; (its bytes on the next page)
        bra     GOTO_LINNUM

UNDERR:
        ldx     #ERR_UNDEFSTAT
        jmp     ERROR

; A frame an event trap's GOSUB made (EV_FRAME, events.asm) is ended as
; a GOSUB's is, after ev_ret ends the event's stop; any other is RETURN
; without GOSUB (ev_ret raises it).
POP:
        bne     ret_line        ; Flags: CHRGET's (EXECUTE_STATEMENT): Z,
        jsr     wh_find         ; RETURN alone (FORPNT+1 = $FF: bugfix,
                                ; wrong in AppleSoft II)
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
; "REM" STATEMENT, AND "ELSE" REACHED BY RUNNING A THEN CLAUSE: TO EOL
; ----------------------------------------------------------------------------
DATA:
        ldx     #':'
        .byte   $2C
REM:
        ldx     #0
        jsr     dn_txt          ; (DATAN's, with X set)
        jmp     scn_go          ; TXTPTR at its end (text.asm)

; ----------------------------------------------------------------------------
; ADD (Y) TO TXTPTR, ONTO THE NEXT PAGE WHEN IT CROSSES ONE (Y up to 255)
; A changed; X and Y kept.
; ----------------------------------------------------------------------------
ADDON:
        tya
        clc
        adc     TXTPTR
        sta     TXTPTR
        jcs     chr_page        ; text.asm
dn_rts: rts

; ----------------------------------------------------------------------------
; SCAN AHEAD TO NEXT ":" OR EOL, OUTSIDE QUOTES; A LINE NUMBER'S 2
; BYTES (LINCON) ARE STEPPED OVER. A scan (text.asm): it ends with Y THE
; PLACE OF THE ":" OR THE 0 IN PAGE SCNPG (SCN at its frame), and A that
; byte; TXTPTR stays. X changed.
; dn_scan: the same from the scan's place Y in page SCNPG (SCN at its
; frame), X the end byte (":" for DATAN's): RETURN's, and IF's for DATA
; and a remark. dn_txt: DATAN's from the cursor, X the end byte (DATA,
; REM).
; ----------------------------------------------------------------------------
DATAN:
        ldx     #':'
        .byte   $2C
REMN:
        ldx     #$00
dn_txt:
        lda     TXTPTR+1        ; the scan from the cursor (scn_txt's,
        sta     SCN+1           ; inline)
        lda     TXTPG
        sta     SCNPG
        ldy     TXTPTR
dn_scan:
        stx     ENDCHR          ; the end byte; a quote swaps it with
        stz     CHARAC          ; 0, the only end inside quotes
dn_look:
        lda     (SCN),y
        beq     dn_rts
        cmp     ENDCHR
        beq     dn_rts
        iny                     ; (SCN_INY, its page step out of line)
        beq     @pg
@on:    cmp     #'"'
        beq     @quote
        cmp     #' '            ; over a number's bytes (REM's and a
        bcs     dn_look         ; string's text hold no code byte)
        jsr     cn_skip
        bcc     dn_look
        jsr     scn_next        ; (C: they ran onto the next page)
        bra     dn_look
@pg:    jsr     scn_next
        bra     @on
@quote: ldx     CHARAC
        lda     ENDCHR
        stx     ENDCHR
        sta     CHARAC
        bra     dn_look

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
        scr_evl
        lda     (TXTPTR)        ; (no space: the expression passed it)
        cmp     #','
        bne     :+
        jsr     CHRGET
:       cmp     #TOKEN_GOTO             ; IF c GOTO: the GOTO runs as the
        beq     if_test                 ; clause, so a line number must
.if DIALECT == 4                        ; follow it. GO
        cmp     #TOKEN_GO
        bne     @then                   ; TO, not GO SUB (GW-BASIC crunches
        jsr     go_peek                 ; GO SUB to GOSUB, which IF does
        cmp     #TOKEN_GOTO             ; not take; so does dialect 5's
        beq     if_test                 ; cruncher, GO TO to GOTO too)
        jmp     SYNERR
.end
@then:  lda     #TOKEN_THEN
        jsr     SYNCHR
if_test:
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
        bne     if_clause
        beq     if_false        ; (always)
:       lda     FAC
        bne     if_clause

; ----------------------------------------------------------------------------
; FALSE "IF": ON AFTER THE ELSE THAT MATCHES THIS IF, OR THE NEXT LINE.
; Each ELSE matches the closest IF before it that has none (GW-BASIC's
; FALSIF): every IF passed on the way needs an ELSE of its own. The
; search looks at the start of each statement for ELSE (behind its
; hidden ":"), counts IFs, steps over a function's second byte and a
; number's bytes (cn_skip), and never looks inside quotes, a remark or
; DATA's items, which hold bytes as typed.
; ----------------------------------------------------------------------------
if_false:
        ldx     #$01            ; the ELSEs to pass, the last one ours
        jsr     scn_txt         ; a scan (text.asm), from TXTPTR
@scan:  lda     (SCN),y
        beq     @eol
        iny                     ; (SCN_INY, its page step out of line)
        beq     @spg
@sin:   cmp     #' '            ; a number's bytes follow only a code
        bcs     @tok            ; under " " (defines.asm), as REMN has it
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
@rem:   ldx     #0              ; the rest of the line
        jsr     dn_scan
        bra     @eol
@fn:    jsr     scn_iny
        bra     @scan
@if:    inx
        bra     @scan
@colon: lda     (SCN),y
        cmp     #TOKEN_ELSE
        bne     @scan
        dex
        beq     @else
        bra     @fn             ; over the ELSE
@spg:   jsr     scn_next
        bra     @sin
@quote: lda     (SCN),y
        beq     @eol
        SCN_INY
        cmp     #'"'
        bne     @quote
        bra     @scan
@data:  phx                     ; to the ":" or the 0 that ends DATA,
        ldx     #':'            ; outside quotes: @scan reads it
        jsr     dn_scan
        plx
        bra     @scan
@else:  jsr     scn_go          ; at the ELSE
        jsr     CHRGET
        bra     if_else
@eol:   jmp     scn_go          ; at the line's end

; THE CLAUSE TO RUN: A LINE NUMBER, STATEMENTS, OR NOTHING (THEN :)
if_clause:
        jsr     CHRGOT
if_else:
        beq     @rts                    ; ":" or the end
        bcc     @goto                   ; digits kept as typed (GOTO's
        cmp     #LINCON+1               ; Syntax error), or a line number
        jcs     EXECUTE_STATEMENT       ; (C=1 here: A > LINCON, as
                                        ; EXECUTE_STATEMENT needs for a
                                        ; token; a character is $3A up,
                                        ; dialect 5's NAMPFX $10, above
                                        ; LINCON: defines.asm). LINCON,
                                        ; PTRCON, or a code below them
@goto:  jmp     GOTO                    ; (a Syntax error there, as LET's)
@rts:   rts

; ----------------------------------------------------------------------------
; "ON" STATEMENT
;
; ON <EXP> GOTO <LIST>
; ON <EXP> GOSUB <LIST>
; ----------------------------------------------------------------------------
; ON ERROR GOTO, and ON TIMER(n) GOSUB (events.asm). Both tokens are at
; least TOKEN_ERROR, so an expression that starts lower (a name, a
; number, a bracket) tests nothing more.
ON:
        cmp     #TOKEN_ERROR
        bcs     on_word         ; (Flags: on_word's JEQ reads this Z)
ON_EXPR:
        jsr     GETBYT                  ; A: the next character; the count
.if DIALECT == 4                        ; is left in FAC_LAST (CONINT)
        cmp     #TOKEN_GO
        bne     :+
        jsr     go_word
:
.end
        pha
        cmp     #TOKEN_GOSUB
        beq     @next
        cmp     #TOKEN_GOTO
        bne     hop_SYNERR2
@next:  dec     FAC_LAST
        bne     @pass
        pla                             ; Flags: C=1 from the CMP that
        jmp     EXECUTE_STATEMENT1      ; matched (GOTO, GOSUB or ",")
@pass:  jsr     CHRGET
        jsr     LINGET
        scr_drop SC_LC, lc_tok, 3       ; (passed over: its lc_ are dead)
        cmp     #$2C
        beq     @next
        pla
on_rts: rts
on_word:
        jeq     ON_ERROR                ; Z: ON's CMP #TOKEN_ERROR
        cmp     #$FF                    ; a function: TIMER, or one that
        bne     ON_EXPR                 ; starts an expression
        ldy     #$01
        jsr     txt_pk
        cmp     #TOKEN_TIMER
        jeq     ON_TIMER
        jmp     ON_VSYNC                ; ON VSYNC, ON PLAY, ON KEYBOARD,
                                        ; ON GAMEPAD, ON TABLET (tick.asm), or
                                        ; back to ON_EXPR

