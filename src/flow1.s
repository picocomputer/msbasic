.segment "CODE"

; ----------------------------------------------------------------------------
; "FOR" STATEMENT
;
; FOR PUSHES 16 BYTES ON THE STACK:
; 2 -- TXTPTR
; 2 -- LINE NUMBER
; 4 -- INITIAL (CURRENT)  FOR VARIABLE VALUE
; 1 -- STEP SIGN
; 4 -- STEP VALUE
; 2 -- ADDRESS OF FOR VARIABLE IN VARTAB
; 1 -- FOR TOKEN
; ----------------------------------------------------------------------------
FOR:
        lda     #$80
        sta     SUBFLG
        jsr     LET
        jsr     GTFORPNT
        bne     L2619
        txa
        adc     #(2 * BYTES_FP + 5)
        tax
        txs
L2619:
        pla
        pla
        tsx                     ; FOR has dropped the frames it ended:
        stx     SAVSTK          ; a trap must not bring them back (GW-
                                ; BASIC's FOR updates SAVSTK the same)
        lda     #(BYTES_FP + 4)
        jsr     CHKMEM
        jsr     DATAN
        clc
        tya
        adc     TXTPTR
        pha
        lda     TXTPTR+1
        adc     #$00
        pha
        lda     CURLIN+1
        pha
        lda     CURLIN
        pha
        lda     #TOKEN_TO
        jsr     SYNCHR
        jsr     CHKNUM
        jsr     FRMNUM
        jsr     for_int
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
        jsr     for_int
L2665:
        jsr     SIGN
        jsr     FRM_STACK2
        lda     FORPNT+1
        pha
        lda     FORPNT
        pha
        lda     #TOKEN_FOR
        pha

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
        clc
        jeq     PRGEND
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
; CARRY IS SET
; ----------------------------------------------------------------------------
EXECUTE_STATEMENT:
        beq     RET2
EXECUTE_STATEMENT1:
        sbc     #$80
        bcc     LET1; new: 1 cycle more on assignment
        cmp     #NUM_TOKENS
        bcs     LC721
        asl     a
        tay
        lda     TOKEN_ADDRESS_TABLE+1,y
        pha
        lda     TOKEN_ADDRESS_TABLE,y
        pha
        jmp     CHRGET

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
        sta     OLDTEXT         ; ENDCON)
        lda     TXTPTR+1
        sta     OLDTEXT+1
        lda     CURLIN
        sta     OLDLIN
        lda     CURLIN+1
        sta     OLDLIN+1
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
        lda     LOWTR           ; C=1: the byte before the line
        sbc     #$01
        ldy     LOWTR+1
        bcs     SETDA
        dey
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
CONTROL_C_TYPED:
        lda     SAVTXT
        ldy     SAVTXT+1
L26F0:
        ldx     CURLIN+1        ; not in a typed line
        inx
        beq     END4
        sta     OLDTEXT
        sty     OLDTEXT+1
        lda     CURLIN
        ldy     CURLIN+1
        sta     OLDLIN
        sty     OLDLIN+1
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

; ----------------------------------------------------------------------------
; GO TO AND GO SUB, WITH ANY SPACES BETWEEN (DECISION 101; GW-BASIC'S
; CRUNCHER TAKES THEM SO, GWMAIN.ASM 1043-1060). TXTPTR IS AT A GO TOKEN.
; go_peek: A = TOKEN_GOTO, Y = THE TO TOKEN'S OFFSET, OR A = TOKEN_GOSUB,
; Y = THE B'S OFFSET; TXTPTR STAYS. go_word: THE SAME, WITH TXTPTR MOVED
; THERE, SO THE NEXT CHRGET READS WHAT FOLLOWS, AND C=1. ANYTHING ELSE
; AFTER GO IS A SYNTAX ERROR.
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
        cmp     #'S'
        jne     SYNERR
        iny
        lda     (TXTPTR),y
        cmp     #'U'
        jne     SYNERR
        iny
        lda     (TXTPTR),y
        cmp     #'B'
        jne     SYNERR
        lda     #TOKEN_GOSUB
        rts
@to:    lda     #TOKEN_GOTO
        rts

; ----------------------------------------------------------------------------
; AN INTEGER FOR VARIABLE (Altair 3.2 supplement, "FOR LOOPS (Integer)";
; GW-BASIC): the limit and the step are made integers as CINT does,
; Overflow out of range (dialect 4 floors, dialect 5 rounds).
; for_int: FAC so, when the variable at FORPNT is an integer.
; for_isint: N=1 when it is (bit 7 of its name's first byte). X, Y and
; INDEX are changed.
; ----------------------------------------------------------------------------
for_int:
        jsr     for_isint
        bpl     RTS_FI
        jsr     FRCINT
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jmp     GIVAYF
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

