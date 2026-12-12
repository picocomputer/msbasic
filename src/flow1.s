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
        jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
.if DOUBLES
        lda     VALTYP+1        ; a double variable: Type mismatch, as
        cmp     #VN_DBL         ; GW-BASIC 3.23 has it
        jeq     L2C43
.endif
.if DIALECT = 5
        lda     #TOKEN_EQUAL
        jsr     SYNCHR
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
        jsr     DATAN           ; the FOR statement's end
        clc
        tya
        adc     TXTPTR
        sta     for_end
        lda     TXTPTR+1
        adc     #$00
        sta     for_end+1
        ; A frame of this FOR statement goes, with all above it, so a
        ; FOR run again by GOTO does not grow the stack (GW-BASIC's
        ; LPFORM); a frame of another FOR of the same variable stays.
        tsx
        inx                     ; over FOR's return to NEWSTT
        inx
        txa
@frame: tax
        lda     STACK+1,x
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
        jsr     DATAN
        clc
        tya
        adc     TXTPTR
        pha
        lda     TXTPTR+1
        adc     #$00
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
        jsr     ISCNTC
        lda     TXTPTR          ; where this statement starts and the
        sta     SAVTXT          ; stack it starts with (GW-BASIC's
        lda     TXTPTR+1        ; SAVTXT, SAVSTK): for a trapped error,
        sta     SAVTXT+1        ; INPUT's ?REDO, and CONT after INPUT's
        tsx                     ; Ctrl-C. CONT's own place (OLDTEXT,
        stx     SAVSTK          ; OLDLIN) is set only by STOP, END,
                                ; Ctrl-C and the program's end, as in
                                ; GW-BASIC, never by program text a
                                ; typed line runs (GOSUB, a handler).
        ldy     #$00
L2683:
        lda     (TXTPTR),y
        bne     COLON; new: 1 cycle more on ":" case
        ldy     #$02
        lda     (TXTPTR),y
        clc                     ; Flags: C=0 for PRGEND, and for the
        jeq     PRGEND          ; ADC TXTPTR below (nothing between
                                ; changes C)
        iny
        lda     (TXTPTR),y
        sta     CURLIN
        iny
        lda     (TXTPTR),y
        sta     CURLIN+1
        tya
        adc     TXTPTR
        sta     TXTPTR
        bcc     :+
        inc     TXTPTR+1
:       bit     trcflg
        bpl     NEWSTT2
        jsr     trace_line
NEWSTT2:
        jsr     CHRGET
        jsr     EXECUTE_STATEMENT
        jmp     NEWSTT

; ----------------------------------------------------------------------------
; EXECUTE A STATEMENT
;
; (A) IS FIRST CHAR OF STATEMENT
; CARRY IS SET (Flags: the SBC #$80 needs it). Callers: NEWSTT2 and
; typed lines (CHRGET: C=1 for a token); go_word's SEC (GO TO, GO SUB);
; ON (C=1 from its CMP that matched GOTO, GOSUB or ","); IF's clause
; (C=1: not a digit, and the CMP #LINCON had A >= $3A > LINCON).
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

; GO TO, GO SUB; MID$(...)=, the one function that starts a statement
; (Altair 4.0 manual, MID$; decision "Function tokens as statements").
LC721:
        cmp     #$FF-$80
        jeq     MIDSTMT
        cmp     #TOKEN_GO-$80
        bne     SYNERR1
        jsr     go_word
        jmp     EXECUTE_STATEMENT1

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
@end:
        lda     TXTPTR          ; CONT here ends again (GW-BASIC's
        ldy     TXTPTR+1        ; ENDCON)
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
        jsr     FNDLIN
        jcc     UNDERR
        jsr     o6_lowm1        ; C=1: the byte before the line
        bra     SETDA
RESTORE_ALL:
        lda     #<__TXTTAB_START__
        ldy     #>__TXTTAB_START__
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
        ldx     #TEMPST         ; STOP, END and Ctrl-C free the string
        stx     TEMPPT          ; temporaries (GW-BASIC's CONSTP,
                                ; BIMISC.ASM 583-586: "RESET STRING
                                ; TEMP POINTER"; the program's end and a
                                ; typed line's end, ENDCON, do not)
        lda     TXTPTR
        ldy     TXTPTR+1
        bra     L26F0
; Ctrl-C at INPUT's prompt (C=1): CONT runs the INPUT again.
; Flags: C here (from STOP, END or CONTROL_C_TYPED's callers) is not
; touched on the way to L2701's PHP, which keeps it as "in n wanted":
; nothing between may change C (o6_old does not).
CONTROL_C_TYPED:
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
L2701:
        ldx     #$00
        stx     Z14
        php                     ; C: "in n" wanted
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
; KEPT). TXTPTR IS AT A GO TOKEN.
; go_peek: A = TOKEN_GOTO, Y = THE TO TOKEN'S OFFSET, OR A = TOKEN_GOSUB,
; Y = THE B'S OFFSET; TXTPTR STAYS. go_word: THE SAME, WITH TXTPTR MOVED
; THERE, SO THE NEXT CHRGET READS WHAT FOLLOWS, AND C=1. ANYTHING ELSE
; AFTER GO IS A SYNTAX ERROR. X IS CHANGED (NO CALLER KEEPS ANYTHING IN X).
; ----------------------------------------------------------------------------
go_word:
        jsr     go_peek
        pha
        jsr     ADDON
        pla
        sec
        rts
go_peek:
        ldy     #$00
:       iny
        lda     (TXTPTR),y
        cmp     #' '
        beq     :-
        cmp     #TOKEN_TO
        beq     @to
        ldx     #$FD            ; S, U, B: X = -3 to -1
@sub:   cmp     o6_sub-$FD,x
        jne     SYNERR
        inx
        beq     @gosub          ; Y at the B, C=1 (CMP's equal)
        iny
        lda     (TXTPTR),y
        bra     @sub
@gosub: lda     #TOKEN_GOSUB
        rts
@to:    lda     #TOKEN_GOTO
        rts
o6_sub: .byte   "SUB"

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
; for_isint: N=1 when it is (bit 7 of its name's first byte). X, Y and
; INDEX are changed.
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
        jmp     SIGN
@int:   jsr     FRCINT
        stz     FAC
        lda     FAC_LAST-1
        bmi     @neg
        ora     FAC_LAST
        beq     RTS_FI
        lda     #$01
        rts
@neg:   lda     #$FF
        rts
for_isint:
        lda     FORPNT
        sta     INDEX
        ldx     FORPNT+1
        dex
        stx     INDEX+1
        ldy     #$FE
        lda     (INDEX),y
RTS_FI:
        rts


.if DIALECT = 5
; ----------------------------------------------------------------------------
; FOR'S LOOK FOR ITS NEXT (GW-BASIC's NXTSCN, GWMAIN.ASM 3415-3520), AND
; ITS FIRST PASS. The frame is pushed, less the NEXT's place; TXTPTR is
; where the FOR statement ends, which must be there. From there to the
; end of the program, statement by statement: a FOR counts one more, a
; NEXT one less, and each name after the first in NEXT a,b one less
; again; the NEXT or the name that brings the count to 0 is this FOR's.
; A statement starts after ":", at a line's start, and after THEN and
; ELSE, so IF ... THEN NEXT counts; strings, REM, ' and DATA are passed
; over, as are a number's bytes (cn_skip) and a function's second byte. The names in a NEXT passed over are read as names (PTRGET), and
; an error in them, or a missing comma, is in the NEXT's line. No NEXT
; is FOR Without NEXT, in the FOR's line, with the variable untouched.
; The look is by text only: a NEXT before the FOR, reached by GOTO,
; does not count.
; ----------------------------------------------------------------------------
for_scan:
        jsr     CHKEND          ; the FOR statement must end here
        lda     CURLIN
        sta     for_lin
        lda     CURLIN+1
        sta     for_lin+1
        lda     #$01
        sta     for_depth
@term:  lda     (TXTPTR)        ; at a ":" or a line's end
        bne     @stmt
        ldy     #$02            ; the next line's link: 0, the end
        lda     (TXTPTR),y
        dey
        ora     (TXTPTR),y
        bne     :+
        ldx     #ERR_NONEXT
        jmp     ERROR
:       ldy     #$03
        lda     (TXTPTR),y
        sta     for_lin
        iny
        lda     (TXTPTR),y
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
        cmp     #TOKEN_NEXT
        beq     @next
        cmp     #TOKEN_FOR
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
        bra     @term
@rem:   jsr     REM             ; to the line's end
        bra     @term
@data:  jsr     DATA            ; to the ":" or the line's end
        bra     @term
@next:  jsr     CHRGET          ; past NEXT: its first name, or the end
@name:  dec     for_depth
        beq     @found
        jsr     CHRGOT          ; a bare NEXT, or nothing after the ",":
        jeq     @term           ; the NEXT ends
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
        jmp     @term
@found: tsx                     ; TXTPTR is the NEXT's place
        lda     TXTPTR
        sta     STACK+FR_NEXT,x
        lda     TXTPTR+1
        sta     STACK+FR_NEXT+1,x
        jsr     o6_forlin       ; the first pass runs in the NEXT's line
        stz     for_first
        jsr     next_at         ; it does not come back

; o6_forlin — CURLIN = for_lin. X and Y kept.
o6_forlin:
        lda     for_lin
        sta     CURLIN
        lda     for_lin+1
        sta     CURLIN+1
        rts

; The start value, kept till the first pass; the FOR statement's end;
; the line the look is in; the FORs it has open; for_first: bit 7 clear
; while NEXT runs as FOR's first pass.
for_val:        .res    BYTES_FP
for_end:        .res    2
for_lin:        .res    2
for_depth:      .res    1
for_first:      .res    1
.endif
