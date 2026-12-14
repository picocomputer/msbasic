.segment "CODE"

; ----------------------------------------------------------------------------
; "FOR" STATEMENT
;
; FOR PUSHES A FRAME ON THE STACK (FR_x IN defines.s), FROM THE TOP:
; 1 -- FOR TOKEN
; 2 -- ADDRESS OF FOR VARIABLE IN VARTAB
; 4 -- STEP VALUE
; 1 -- STEP SIGN
; 4 -- LIMIT
; 2 -- LINE NUMBER
; 2 -- TXTPTR AT THE END OF THE FOR STATEMENT
; 2 -- DIALECT 5: WHERE THE MATCHING NEXT IS
;
; Dialect 4, as the Microsoft releases before 5.0: the variable gets its
; start value, a frame for the same variable goes with all above it, and
; the body runs at least once; NEXT finds a frame by its variable.
;
; Dialect 5, as GW-BASIC's FOR (GWMAIN.ASM 1444-1610) and BASIC-80 5.0:
; the start value is kept aside (for_val), and only a frame of this same
; FOR statement goes. After TO and STEP, FOR looks ahead in the text for
; its NEXT (for_scan): none is FOR Without NEXT. It then runs that NEXT
; as its first pass (next_at with for_first set): the NEXT must be one
; for this loop, else NEXT without FOR in the NEXT's line, and the
; variable gets its start value; a start past the limit goes on after
; the NEXT with the body never run. The frame keeps where the NEXT is,
; and no other NEXT runs the loop.
; ----------------------------------------------------------------------------
FOR:
        lda     #$80
        sta     SUBFLG
        jsr     PTRFOR          ; file.s
.if DOUBLES
        lda     VALTYP+1        ; a double variable: Type mismatch, as
        cmp     #VN_DBL         ; GW-BASIC 3.23 has it
        jeq     L2C43
.endif
.if DIALECT = 5
        lda     VALTYP+1        ; bit 7: an integer variable (for_isint;
        sta     for_typ         ; NEXT finds it in the step: for_lim)
        jsr     CHKEQ
        lda     VALTYP          ; the start value must have the
        pha                     ; variable's type, as for LET
        jsr     FRMEVL
        pla
        rol     a
        jsr     CHKVAL
        jsr     for_int         ; an integer variable: CINT, Overflow
        ldx     #<for_val
        ldy     #>for_val
        jsr     STORE_FAC_AT_YX_ROUNDED
        jsr     DATAN           ; the FOR statement's end, a 64 KB
        sty     for_end         ; address: Y in page SCNPG
        lda     SCNPG
        sta     for_end+1
        ; A frame of this FOR statement goes, with all above it, so a
        ; FOR run again by GOTO does not grow the stack (GW-BASIC's
        ; LPFORM); a frame of another FOR of the same variable stays.
        ; WHILE frames are passed (GW-BASIC's FNDFOR), and those above
        ; the frame go with it.
        tsx
        inx                     ; over FOR's return to NEWSTT
        inx
        txa
@frame: tax
        lda     STACK+1,x
        cmp     #TOKEN_WHILE
        beq     @while
        cmp     #TOKEN_FOR
        bne     @none
        lda     STACK+FR_VAR,x
        cmp     FORPNT
        bne     @next
        lda     STACK+FR_VAR+1,x
        cmp     FORPNT+1
        bne     @next
        lda     STACK+FR_TEXT+1,x
        cmp     for_end
        bne     @next
        lda     STACK+FR_TEXT,x
        cmp     for_end+1
        bne     @next
        txa                     ; this FOR's own frame: it goes
        clc
        adc     #BYTES_PER_FRAME
        tax
        bra     @drop
@while: txa                     ; C=1 from the CMP that matched; with
        adc     #<(WH_FRAME-BYTES_PER_FRAME-1) ; @next's ADC this passes
        tax                     ; WH_FRAME bytes in all
@next:  txa
        clc
        adc     #BYTES_PER_FRAME
        bne     @frame
@none:  tsx                     ; nothing goes but the return
        inx
        inx
@drop:  txs
        stx     SAVSTK          ; a trap must not bring them back (GW-
                                ; BASIC's FOR updates SAVSTK the same)
        lda     #BYTES_PER_FRAME / 2
        jsr     CHKMEM
        pha                     ; room for the NEXT's place
        pha
        lda     for_end
        pha
        lda     for_end+1
        pha
.else
        jsr     LET_EQ
        jsr     GTFORPNT        ; Flags: Z=1, a frame of this variable,
        bne     L2619           ; and then C=1 (GTFORPNT's CMP found it,
        txa                     ; memory.s): the ADC adds one more, so
        adc     #(BYTES_PER_FRAME - 3) ; X goes up BYTES_PER_FRAME - 2
        tax
        txs
L2619:
        pla
        pla
        tsx                     ; FOR has dropped the frames it ended:
        stx     SAVSTK          ; a trap must not bring them back (GW-
                                ; BASIC's FOR updates SAVSTK the same)
        lda     #BYTES_PER_FRAME / 2
        jsr     CHKMEM
        jsr     DATAN           ; the FOR statement's end, a 64 KB
        phy                     ; address: Y in page SCNPG
        lda     SCNPG
        pha
.endif
        lda     CURLIN+1
        pha
        lda     CURLIN
        pha
        lda     #TOKEN_TO
        jsr     SYNCHR
        jsr     CHKNUM
        jsr     FRMNUM
        jsr     for_lim
        lda     FACSIGN
        ora     #$7F
        and     FAC+1
        sta     FAC+1
        lda     #<STEP
        ldy     #>STEP
        sta     INDEX
        sty     INDEX+1
        jmp     FRM_STACK3

; ----------------------------------------------------------------------------
; "STEP" PHRASE OF "FOR" STATEMENT
; ----------------------------------------------------------------------------
STEP:
        lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     LOAD_FAC_FROM_YA
        jsr     CHRGOT
        cmp     #TOKEN_STEP
        bne     L2665
        jsr     CHRGET
        jsr     FRMNUM
L2665:
        jsr     for_lim         ; A: its sign
.if DIALECT = 5
        bne     :+              ; STEP 0: sign 2, which NEXT's test never
        lda     #$02            ; meets, so the loop never ends and the
:                               ; body runs even from past the limit
.endif                          ; (GW-BASIC's NT0STP, GWMAIN.ASM 1566-1584)
        jsr     FRM_STACK2
        lda     FORPNT+1
        pha
        lda     FORPNT
        pha
        lda     #TOKEN_FOR
        pha
.if DIALECT = 5
        jmp     for_scan
.endif

; ----------------------------------------------------------------------------
; PERFORM NEXT STATEMENT
; ----------------------------------------------------------------------------
NEWSTT:
        lda     TXTPTR          ; where this statement starts and the
        sta     SAVTXT          ; stack it starts with (GW-BASIC's
        lda     TXTPG           ; SAVTXT, SAVSTK): for a trapped error,
        sta     SAVTXT+1        ; INPUT's ?REDO, and CONT after INPUT's
        tsx                     ; Ctrl-C. CONT's own place (OLDTEXT,
        stx     SAVSTK          ; OLDLIN) is set only by STOP, END,
                                ; Ctrl-C and the program's end, as in
                                ; GW-BASIC, never by program text a
                                ; typed line runs (GOSUB, a handler).
; Self-modifying: ev_patch (events.s) points this call at ev_hook while
; an event trap is on, and back at ISCNTC when none is, so the check
; before each statement costs nothing while no trap is on. It comes after
; SAVTXT and SAVSTK, so an error ev_hook raises (Out of memory for the
; trap's GOSUB) is the statement's own, with the stack it starts with.
; ISCNTC's Break pops this call's return (END4): ev_hook therefore
; jumps to ISCNTC, never calls it.
ev_jsr: jsr     ISCNTC
        lda     (TXTPTR)
        bne     COLON; new: 1 cycle more on ":" case
        ; A line's end: the next line's link and number follow. Read here
        ; when all 4 are on this page (TXTPTR low $FB or less), else by
        ; nst_far, a byte at a time (txt_pk).
        lda     TXTPTR
        cmp     #$FC
        bcs     nst_far
        ldy     #$02
        lda     (TXTPTR),y
        clc                     ; Flags: C=0 for PRGEND, and for the
        beq     PRGEND          ; ADC TXTPTR below (nothing between
                                ; changes C)
        iny
        lda     (TXTPTR),y
        sta     CURLIN
        iny
        lda     (TXTPTR),y
        sta     CURLIN+1
        tya
        adc     TXTPTR
        sta     TXTPTR          ; (no carry: on this page)
nst_trace:
        bit     trcflg
        bpl     NEWSTT2
        jsr     trace_line
NEWSTT2:
        jsr     CHRGET
        jsr     EXECUTE_STATEMENT
; The return address that call pushes: below every GOSUB frame, so an
; event trap's GOSUB (ev_hook, events.s) puts it below its own frame.
NEWSTT_RET := * - 1
        bra     NEWSTT

; ----------------------------------------------------------------------------
; EXECUTE A STATEMENT
;
; (A) IS FIRST CHAR OF STATEMENT
; CARRY IS SET (Flags: the SBC #$80 needs it). Callers: NEWSTT2 and
; typed lines (CHRGET: C=1 for a token); go_word's SEC (dialect 4's GO
; TO, GO SUB);
; ON (C=1 from its CMP that matched GOTO, GOSUB or ","); IF's clause
; (C=1: not a digit, and its CMP #LINCON+1 had A above LINCON: A >= $3A,
; or dialect 5's NAMPFX, $10, a name: LET).
; ----------------------------------------------------------------------------
EXECUTE_STATEMENT:
        beq     RET2
EXECUTE_STATEMENT1:
        sbc     #$80
        bcc     LET1; new: 1 cycle more on assignment
        cmp     #NUM_TOKENS
        bcs     LC721
        asl     a
        tax
        jsr     CHRGET          ; keeps X; its A and flags reach the
        jmp     (TOKEN_ADDRESS_TABLE,x) ; handler
        ; A handler is entered with X = its token*2 and Y as it was (with
        ; the old RTS dispatch, Y was the token*2). No handler reads X or
        ; Y before it sets them: checked over every path, through calls,
        ; in all four builds, when this changed.

LET1:
        jmp     LET

COLON:
        cmp     #$3A
        beq     NEWSTT2
SYNERR1:
        jmp     SYNERR

; nst_far — NEWSTT at a line's end whose next header crosses a page.
nst_far:
        ldy     #$02
        jsr     txt_pk
        clc                     ; C=0 for PRGEND
        beq     PRGEND
        iny
        jsr     txt_pk
        sta     CURLIN
        iny
        jsr     txt_pk
        sta     CURLIN+1
        jsr     ADDON           ; TXTPTR on by 4, to the next page
        bra     nst_trace

; GO TO, GO SUB (dialect 4: dialect 5 stores no GO, program.s @go);
; MID$(...)=, the one function that starts a statement (Altair 4.0
; manual, MID$; decision "Function tokens as statements").
LC721:
        cmp     #$FF-$80
.if DIALECT = 4
        jeq     MIDSTMT
        cmp     #TOKEN_GO-$80
        bne     SYNERR1
        jsr     go_word
        bra     EXECUTE_STATEMENT1
.else
        bne     SYNERR1
        jmp     MIDSTMT
.endif

; ----------------------------------------------------------------------------
; END OF THE PROGRAM (OR OF A TYPED LINE), C=0. A handler that runs off
; the end of the program has forgotten its RESUME (GW-BASIC's PRGEND).
; ----------------------------------------------------------------------------
PRGEND:
        lda     CURLIN
        and     CURLIN+1
        inc     a
        beq     @done           ; a typed line, or the fake end one
                                ; resumes at
        bit     ONEFLG
        bmi     @noresume
        lda     TXTPTR          ; CONT here ends again (GW-BASIC's
        ldy     TXTPG           ; ENDCON); L2701 drops the program's keys
        jsr     o6_old
@done:
        clc
        bra     L2701
@noresume:
        ldx     #ERR_NORESUME
        jmp     ERROR

; ----------------------------------------------------------------------------
; "RESTORE" STATEMENT. RESTORE line: READ goes on from the first DATA at
; or after the line, which must exist (Undefined line number), as
; GW-BASIC's RESTORE (BIMISC.ASM 547-560; decision "CLEAR arguments
; ignored": both dialects). As there, what is not a line number reads as
; line 0.
; ----------------------------------------------------------------------------
RESTORE:
        beq     RESTORE_ALL
        jsr     LINGET
        jsr     lc_line         ; the byte before the line (misc1.s;
        bra     SETDA           ; none: Undefined line)
RESTORE_ALL:
        lda     #<TXTTAB
        ldy     #>TXTTAB
SETDA:
        sta     DATPTR
        sty     DATPTR+1
RET2:
        rts

; ----------------------------------------------------------------------------
; "STOP" STATEMENT
; ----------------------------------------------------------------------------
STOP:
        bcs     END2

; ----------------------------------------------------------------------------
; "END" STATEMENT
; ----------------------------------------------------------------------------
END:
        bne     RET1
        jsr     close_all_files ; END closes every file (GW-BASIC's
                                ; ENDST); STOP and the program's end don't
        jsr     close_raise     ; a close that failed, as CLOSE reports it
        stz     ONEFLG          ; END leaves a handler (GW-BASIC's ENDST)
        lda     #$00            ; Z=1 for END2
        clc
END2:
        bne     RET1
; break_to_stop (a Ctrl-C) comes in here too, with C=1.
brk_end:
        php                     ; (C kept: below)
        ldx     #TEMPST         ; STOP, END and Ctrl-C free the string
        jsr     tmp_drop        ; temporaries (gc.s; GW-BASIC's CONSTP,
                                ; BIMISC.ASM 583-586: "RESET STRING
                                ; TEMP POINTER"; the program's end and a
                                ; typed line's end, ENDCON, do not)
        plp
        lda     TXTPTR
        ldy     TXTPG
        bra     L26F0
; Ctrl-C at INPUT's prompt (C=1): CONT runs the INPUT again.
; Flags: C here (from STOP, END or CONTROL_C_TYPED's callers) is not
; touched on the way to L2701's PHP, which keeps it as "in n wanted":
; nothing between may change C (o6_old does not).
CONTROL_C_TYPED:
        php                     ; (C kept) the temporaries die, as at
        ldx     #TEMPST         ; brk_end: CONT runs the statement again
        jsr     tmp_drop        ; from its start (gc.s)
        plp
        lda     SAVTXT
        ldy     SAVTXT+1
L26F0:
        ldx     CURLIN+1        ; not in a typed line
        inx
        beq     END4
        jsr     o6_old          ; keeps C
END4:
        pla
        pla
; Every way back to the prompt from a program but an error (ERRFATAL)
; and the statements that end it (prog_stop) comes here: the program's
; end, END, STOP and every Break (Ctrl-C, the LIST pager's Q). prog_flush
; drops the keys typed while the program ran, a Ctrl-C's own $03 with
; them (decision 51); a typed line (CURLIN 65535) drops none. CURLIN is
; still the program's line here. PHP/PLP keep C round it.
L2701:
        ldx     #$00
        stx     Z14
        php                     ; C: "in n" wanted
        jsr     prog_flush
        jsr     CRDONZ          ; Break starts a new line only if needed
        plp
        lda     #<QT_BREAK
        ldy     #>QT_BREAK
        bcc     L270E
        jmp     PRINT_ERROR_LINNUM
L270E:
        jmp     RESTART

RET1:
        rts

; o6_old — CONT's place: OLDTEXT = (A,Y), OLDLIN = CURLIN. A and Y
; changed; C and X kept (L26F0 carries C to L2701's PHP through here).
o6_old:
        sta     OLDTEXT
        sty     OLDTEXT+1
        lda     CURLIN
        ldy     CURLIN+1
        sta     OLDLIN
        sty     OLDLIN+1
        rts

; o6_lowm1 — (A,Y) = LOWTR - 1, the TXTPTR before a line FNDLIN or FL1
; found. In: C=1 (their "found"). X kept; flags as left by LDY/DEY.
o6_lowm1:
        lda     LOWTR
        sbc     #$01
        ldy     LOWTR+1
        bcs     :+
        dey
:       rts

; ----------------------------------------------------------------------------
; GO TO AND GO SUB WITH ANY NUMBER OF SPACES BETWEEN (DECISION "GO TO AND
; GO SUB SPACING"; GW-BASIC 3.23'S ONE-SPACE LIMIT FOR GO SUB IS NOT
; KEPT). TXTPTR IS AT A GO TOKEN. DIALECT 4 ONLY: DIALECT 5'S CRUNCHER
; STORES GO TO AND GO SUB AS GOTO AND GOSUB, AS GW-BASIC'S (program.s).
.if DIALECT = 4
; go_peek: A = TOKEN_GOTO, Y = THE TO TOKEN'S OFFSET, OR A = TOKEN_GOSUB,
; Y = THE B'S OFFSET; TXTPTR STAYS. go_word: THE SAME, WITH TXTPTR MOVED
; THERE, SO THE NEXT CHRGET READS WHAT FOLLOWS, AND C=1. ANYTHING ELSE
; AFTER GO IS A SYNTAX ERROR. X IS CHANGED (NO CALLER KEEPS ANYTHING IN X).
; ----------------------------------------------------------------------------
; (The place is a scan's, text.s: Y in page SCNPG.)
go_word:
        jsr     go_peek
        pha
        jsr     scn_go
        pla
        sec
        rts
go_peek:
        jsr     scn_txt
:       SCN_INY
        lda     (SCN),y
        cmp     #' '
        beq     :-
        cmp     #TOKEN_TO
        beq     @to
        ldx     #$FD            ; S, U, B: X = -3 to -1
@sub:   cmp     o6_sub-$FD,x
        jne     SYNERR
        inx
        beq     @gosub          ; Y at the B, C=1 (CMP's equal)
        SCN_INY
        lda     (SCN),y
        bra     @sub
@gosub: lda     #TOKEN_GOSUB
        rts
@to:    lda     #TOKEN_GOTO
        rts
.endif
o6_sub: .byte   "SUB"         ; (the dialect 5 cruncher's too: program.s)

; ----------------------------------------------------------------------------
; AN INTEGER FOR VARIABLE (Altair 3.2 supplement, "FOR LOOPS (Integer)";
; GW-BASIC): the limit and the step are made integers as CINT does,
; Overflow out of range (dialect 4 floors, dialect 5 rounds). In the D
; builds a single variable's are made the nearest single; a double
; variable is Type mismatch at FOR, as GW-BASIC 3.23 has it.
; for_int (dialect 5's start value): FAC so, when the variable at FORPNT
; is an integer, as a single.
; for_lim (the limit and the step): the same, but an integer variable's
; are kept as integers, as NEXT counts in them (eval.s, next_int): their
; 16 bits at FAC+2, FAC+3 and FAC 0, so FRM_STACK3 rounds nothing. A =
; the sign, 1, 0 or $FF (SIGN), Z set for 0.
; for_isint: N=1 when it is (dialect 4: bit 7 of its name's first byte;
; dialect 5: for_typ). X, Y and INDEX are changed.
; ----------------------------------------------------------------------------
.if DIALECT = 5
for_int:
        jsr     for_isint
.if DOUBLES
        bmi     :+
        jmp     FRCSNG          ; a single variable: the nearest single
:
.else
        bpl     RTS_FI
.endif
        jsr     FRCINT
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jmp     GIVAYF
.endif
for_lim:
        jsr     for_isint
        bmi     @int
.if DOUBLES
        jsr     FRCSNG
.endif
.if DIALECT = 5
        lda     #$80            ; FLAG: bit 7 of the step's FAC+1 (at
        tsb     FAC+1           ; FR_STEP+1) is 1 for a single variable,
.endif                          ; 0 for an integer one (@int): NEXT reads
        jmp     SIGN            ; the type there (eval.s). A single's
                                ; mantissa has it set, but for 0; the
                                ; loads and FCOMP never read it.
@int:   jsr     FRCINT
        stz     FAC
.if DIALECT = 5
        stz     FAC+1           ; (the type, above)
.endif
        lda     FAC_LAST-1
        bmi     @neg
        ora     FAC_LAST
        beq     RTS_FI
        lda     #$01
        rts
@neg:   lda     #$FF
        rts
for_isint:
.if DIALECT = 5
        lda     for_typ         ; (FOR sets it, NEXT from the frame's
.else                           ; step: a name's first letter is not
                                ; always 2 bytes before its value)
        lda     FORPNT+1        ; dialect 4: the name's first byte, 2
        jsr     pg_vr           ; before the value (FORPNT, a 64 KB
        sta     INDEX+1         ; address: an entry never crosses a
        lda     FORPNT          ; page)
        sec
        sbc     #2
        sta     INDEX
        lda     (INDEX)
.endif
RTS_FI:
        rts


.if DIALECT = 5
; ----------------------------------------------------------------------------
; FOR'S LOOK FOR ITS NEXT (GW-BASIC's NXTSCN, GWMAIN.ASM 3415-3520), AND
; ITS FIRST PASS. The frame is pushed, less the NEXT's place; TXTPTR is
; where the FOR statement ends, which must be there. blk_scan finds the
; NEXT; the first pass runs in the NEXT's line.
; ----------------------------------------------------------------------------
for_scan:
        jsr     CHKEND          ; the FOR statement must end here
        ldx     #TOKEN_FOR
        lda     #ERR_NONEXT
        jsr     blk_scan
        tsx                     ; TXTPTR is the NEXT's place (64 KB)
        lda     TXTPTR
        sta     STACK+FR_NEXT,x
        lda     TXTPG
        sta     STACK+FR_NEXT+1,x
        jsr     o6_forlin       ; the first pass runs in the NEXT's line
        stz     for_first
        jsr     next_at         ; it does not come back
.endif

; ----------------------------------------------------------------------------
; blk_scan — THE LOOK FOR THE NEXT OF A FOR, OR THE WEND OF A WHILE
; (GW-BASIC's NXTSCN and WNDSCN, one routine there too). X = the opening
; token, FOR or WHILE; the closing one is the next token, NEXT or WEND
; (token.s asserts it); A = the error when there is none. TXTPTR is in
; the opening statement: at its end (FOR), or at the condition (WHILE).
; From there to the end of the program, statement by statement: an
; opening token counts one more, a closing one one less, and for NEXT
; each name after the first in NEXT a,b one less again; the one that
; brings the count to 0 is the one wanted. A statement starts after
; ":", at a line's start, and after THEN and ELSE, so IF ... THEN NEXT
; counts; strings, REM, ' and DATA are passed over (GW-BASIC 3.23: a
; WEND in them is not counted), as are a number's bytes (cn_skip) and a
; function's second byte. The names in a NEXT passed over are read as
; names (PTRGET), and an error in them, or a missing comma, is in the
; NEXT's line; what follows a WEND is passed over as any statement (it
; is a Syntax error when the WEND runs). None is the error A, in the
; opening statement's line (CURLIN is not changed). The look is by text
; only: a NEXT or WEND before the opening statement, reached by GOTO,
; does not count. Returns with TXTPTR at the closing token's place (as
; the CHRGET after the token leaves it), for_lin its line. Self-
; modifying: the tokens and the error are patched in here, before every
; look.
; Dialect 4's FOR does not look ahead (its NEXT finds the frame), so
; there only WHILE calls it, and the part that reads NEXT's names is
; left out.
; ----------------------------------------------------------------------------
blk_scan:
        stx     @open+1
        inx
        stx     @close+1
        sta     @err+1
        lda     CURLIN
        sta     for_lin
        lda     CURLIN+1
        sta     for_lin+1
        lda     #$01
        sta     for_depth
        jsr     CHRGOT          ; the rest of this statement: WHILE's
        bne     @in             ; condition (FOR is at its end)
@term:  lda     (TXTPTR)        ; at a ":" or a line's end
        bne     @stmt
        lda     TXTPTR          ; the next line's header: read in place
        cmp     #$FC            ; when all 4 bytes are on this page
        bcs     @tfar           ; (TXTPTR low $FB or less), as NEWSTT
        ldy     #$01
        lda     (TXTPTR),y
        sta     for_lin
        iny
        lda     (TXTPTR),y
        ora     for_lin
        beq     @err            ; the link 0: the end
        iny
        lda     (TXTPTR),y
        sta     for_lin
        iny
        lda     (TXTPTR),y
        sta     for_lin+1
        tya                     ; at the number's last byte (C=0 from
        adc     TXTPTR          ; the CMP; no carry: on this page)
        sta     TXTPTR
        bra     @stmt
@tfar:  ldy     #$01            ; the next line's link: 0, the end (its
        jsr     txt_pk          ; bytes may be on the next page)
        sta     for_lin
        iny
        jsr     txt_pk
        ora     for_lin
        bne     :+
@err:   ldx     #ERR_NONEXT     ; (patched: the error)
        jmp     ERROR
:       iny
        jsr     txt_pk
        sta     for_lin
        iny
        jsr     txt_pk
        sta     for_lin+1
        jsr     ADDON           ; at the number's last byte
@stmt:  jsr     CHRGET          ; a statement's first byte
        beq     @term
        cmp     #TOKEN_ELSE
        beq     @stmt
        cmp     #TOKEN_REM
        beq     @rem
        cmp     #TOKEN_SQUOTE
        beq     @rem
        cmp     #TOKEN_DATA
        beq     @data
@close: cmp     #TOKEN_NEXT     ; (patched: the closing token)
        beq     @next
@open:  cmp     #TOKEN_FOR      ; (patched: the opening token)
        bne     @in
        inc     for_depth
@skip:  jsr     CHRGET          ; on through the statement
        beq     @term
@in:    cmp     #TOKEN_THEN
        beq     @stmt
        cmp     #TOKEN_ELSE
        beq     @stmt
        cmp     #'"'
        beq     @quote
        ldy     #$01
        cmp     #$FF
        beq     @over
        dey
        jsr     cn_skip
        tya
        beq     @skip
@over:  jsr     ADDON
        bra     @skip
@quote: jsr     CHRGET          ; to the closing quote or the line's end
        cmp     #'"'
        beq     @skip
        cmp     #$00
        bne     @quote
        jmp     @term           ; (JMP: as quick as BRA, and reaches)
@rem:   jsr     REM             ; to the line's end
        jmp     @term
@data:  jsr     DATA            ; to the ":" or the line's end
        jmp     @term
@next:  jsr     CHRGET          ; past NEXT: its first name, or the end
@name:  dec     for_depth
        beq     @found
        jsr     CHRGOT          ; a bare NEXT, or nothing after the ",":
        beq     @to_term        ; the NEXT ends
.if DIALECT = 4
        bra     @in             ; a WEND: what follows it is passed over
.else                           ; as any statement (A as CHRGOT left it)
        ldx     @open+1         ; a WEND: what follows it is passed
        cpx     #TOKEN_FOR      ; over as any statement (A as CHRGOT
        bne     @in             ; left it)
        lda     CURLIN+1        ; a name passed over: an error in it is
        pha                     ; in the NEXT's line
        lda     CURLIN
        pha
        jsr     o6_forlin
        jsr     PTRGET
        ldx     #$00
        jsr     CHRGOT
        beq     :+              ; the NEXT ends: X = 0
        jsr     CHKCOM          ; else a "," and another name: X = 1
        ldx     #$01
:       pla
        sta     CURLIN
        pla
        sta     CURLIN+1
        txa
        bne     @name
.endif
@to_term:
        jmp     @term
@found: rts

.if DIALECT = 5
; o6_forlin — CURLIN = for_lin. X and Y kept.
o6_forlin:
        lda     for_lin
        sta     CURLIN
        lda     for_lin+1
        sta     CURLIN+1
        rts
.endif

; for_val, the start value, kept till the first pass (dialect 5); for_end,
; the FOR statement's end (dialect 5) or WHILE's condition; for_lin, the
; line the look is in; for_depth, the FORs or WHILEs it has open: in
; INBUF (in_u, ram.s). for_first (bit 7 clear while NEXT runs as
; FOR's first pass, dialect 5) is in ram.s.

; ----------------------------------------------------------------------------
; "WHILE" AND "WEND" STATEMENTS, AS GW-BASIC'S (FIVEO.ASM 59-130), IN
; BOTH DIALECTS (BATCH M).
;
; WHILE c: blk_scan looks for the matching WEND first, so none is WHILE
; without WEND in the WHILE's line, even when c is false. A frame of
; this same WHILE still on the stack (a GOTO back to it from inside the
; loop) goes, with all above it, so the stack does not grow. The frame
; (WH_x, defines.s) goes on the stack in place of WHILE's return to
; NEWSTT, and c is worked out (wh_eval).
; WEND: nothing may follow it. The WHILE frame whose WEND is this one is
; found (wh_find, past FOR frames, not past a GOSUB one): none is WEND
; without WHILE. All above it go, and c is worked out again, in the
; WHILE's line.
; wh_eval: c true, on after c, in the WHILE's line; false, the frame
; goes and BASIC goes on after the WEND, in its line (for_lin). A string
; is Type mismatch, as GW-BASIC's VSIGN has it; an error in c is in the
; WHILE's line, with the frame gone (WHILE) or kept (WEND) by SAVSTK.
; for_end and for_lin are FOR's, in INBUF (in_u, ram.s): WHILE and
; WEND set and read them in their own statement, and no expression
; reaches them (FOR keeps for_val there over its expressions too).
; ----------------------------------------------------------------------------
WHILE:
        lda     TXTPTR          ; the condition's place, kept over the
        sta     for_end         ; look (64 KB)
        lda     TXTPG
        sta     for_end+1
        ldx     #TOKEN_WHILE
        lda     #ERR_NOWEND
        jsr     blk_scan        ; TXTPTR: the WEND's place; for_lin its line
        jsr     wh_find
        bne     @new
        txa                     ; this WHILE's old frame goes, and all
        adc     #WH_FRAME-1     ; above it (FLAG: C=1 from wh_find's
        tax                     ; found, so this adds WH_FRAME)
        txs
        stx     SAVSTK          ; an error in c must not bring it back
        bra     @push
@new:   pla                     ; the return to NEWSTT: wh_eval goes on
        pla                     ; through NEWSTT itself (SAVSTK is so)
@push:  lda     #(WH_FRAME+1)/2
        jsr     CHKMEM
        lda     CURLIN+1        ; WH_LINE
        pha
        lda     CURLIN
        pha
        lda     TXTPG           ; WH_WEND
        pha
        lda     TXTPTR
        pha
        lda     for_end+1       ; WH_COND, and TXTPTR back to it
        pha
        lda     for_end
        pha
        lda     #TOKEN_WHILE
        pha
        lda     for_end
        ldy     for_end+1
        jsr     txt_set
wh_eval:
        jsr     FRMNUM
        lda     FAC
        bne     @go             ; true: on after c
        lda     for_lin         ; false: on after the WEND, in its line
        sta     CURLIN
        lda     for_lin+1
        sta     CURLIN+1
        pla                     ; the token
        pla                     ; WH_COND
        pla
        pla                     ; WH_WEND
        ply
        jsr     txt_set
        pla                     ; WH_LINE
        pla
@go:    jmp     NEWSTT

WEND:
        bne     wo_syn          ; (Z from the CHRGET after the token)
        jsr     wh_find
        beq     :+
        ldx     #ERR_NOWHILE
        jmp     ERROR
:       txs                     ; the frame on top: all above it go
        stx     SAVSTK
        lda     CURLIN          ; where to go on when c is false
        sta     for_lin
        lda     CURLIN+1
        sta     for_lin+1
        lda     STACK+WH_COND,x
        ldy     STACK+WH_COND+1,x
        TXT_SET                 ; (X kept)
        lda     STACK+WH_LINE,x
        sta     CURLIN
        lda     STACK+WH_LINE+1,x
        sta     CURLIN+1
        bra     wh_eval

; wh_find — the WHILE frame whose WEND's place is TXTPTR, for WHILE and
; WEND, called straight from the statement, as GW-BASIC's FNDWND: FOR
; frames and other WHILE frames are passed, anything else (a GOSUB
; frame) ends the look. GTFORPNT does it (memory.s), with FORPNT+1 = $FF
; so no FOR frame matches. Z=1: found, X the frame (STACK+1,X its
; token), and C=1 (FLAG: WHILE's ADC counts on it). Z=0: none.
wh_find:
        lda     #$FF
        sta     FORPNT+1
        jmp     GTFORPNT        ; (its look starts past this return and
                                ; the statement's: the same depth)

wo_syn: jmp     SYNERR          ; (WEND's and OPTION's)

; ----------------------------------------------------------------------------
; "OPTION BASE" STATEMENT, AS GW-BASIC 3.23 HAS IT, IN BOTH DIALECTS
; (BATCH M): OPTION, the word BASE
; (match_word, so BASE1 run together works, as there), and 0 or 1: a
; digit as typed (BASE1), or the constant 0 or 1. Anything else is a
; Syntax error with the base unchanged (GW-BASIC reads the first digit
; of BASE 10, BASE 1.0 and BASE 01 and sets that base first; here those
; are one number in binary, so the base is not changed). The base there
; now: nothing changes, arrays or not, but an OPTION BASE has run. Another
; base is Duplicate Definition after an OPTION BASE (even OPTION BASE 0
; at the start), or while any array is there (ARYTAB is not STREND; none
; after ERASE). Checked on GW-BASIC 3.23, which differs here from its
; 1983 source (GWMAIN.ASM 3327-3367: the same base does not count as an
; OPTION BASE run). Then on to the next byte; NEWSTT finds any junk
; (OPTION BASE 1 2 sets 1, then Syntax error). opt_base and opt_seen
; are cleared with DEFTBL (CLEARC), as GW-BASIC's CLEARC clears OPTVAL
; and OPTFLG.
; ----------------------------------------------------------------------------
OPTION:
        ldx     #mw_base - mw_words
        jsr     match_word      ; file.s
        bcs     wo_syn
        sec                     ; '0' and '1' to 0 and 1
        sbc     #'0'
        cmp     #2
        bcc     @val
        adc     #'0'-DIGCON-1   ; (C=1) DIGCON and DIGCON+1 to 0 and 1
        cmp     #2
        bcs     wo_syn
@val:   cmp     opt_base
        beq     @set
        ldy     opt_seen        ; another base: none set before,
        bne     @dd
        ldy     ARYTAB          ; and no arrays there
        cpy     STREND
        bne     @dd
        ldy     ARYTAB+1
        cpy     STREND+1
        bne     @dd
@set:   sta     opt_base
        ora     #$80            ; (not 0)
        sta     opt_seen
        jmp     CHRGET
@dd:    ldx     #ERR_REDIMD
        jmp     ERROR
