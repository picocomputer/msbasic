.segment "CODE"

; ----------------------------------------------------------------------------
; "ON ERROR GOTO" STATEMENT (GW-BASIC's ONGOTO). "GO TO" is taken too.
; A line sets the trap: its address less 1, a TXTPTR for NEWSTT, so a
; missing line is an error now. 0 clears it, and in a handler stops with
; the error that ran the handler.
; ----------------------------------------------------------------------------
ON_ERROR:
        jsr     CHRGET
        cmp     #TOKEN_GO
        bne     @goto
        jsr     CHRGET
        lda     #TOKEN_TO
        .byte   $2C
@goto:
        lda     #TOKEN_GOTO
        jsr     SYNCHR
        jsr     LINGET
        lda     LINNUM
        ora     LINNUM+1
        beq     @off
        jsr     FNDLIN
        bcc     JUNDERR
        lda     LOWTR           ; C=1
        sbc     #$01
        sta     TRAPPTR
        lda     LOWTR+1
        sbc     #$00
        sta     TRAPPTR+1
        rts
@off:
        stz     TRAPPTR+1
        bit     ONEFLG
        bpl     @rts
        ldx     ERRNUM
        jmp     ERRESM
@rts:
        rts
JUNDERR:
        jmp     UNDERR

; ----------------------------------------------------------------------------
; "RESUME" STATEMENT (GW-BASIC's RESUME): only in a handler. ERR goes
; back to 0.
;   RESUME, RESUME 0   run the failing statement again
;   RESUME NEXT        go on after it
;   RESUME line        go on at the line
; ----------------------------------------------------------------------------
RESUME:
        bit     ONEFLG
        bmi     @ok
        ldx     #ERR_RESUMEWO
        jmp     ERROR
@ok:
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
        ; a line's end is followed by its link and number.
        ldy     #$01
        lda     (TXTPTR)
        bne     @skip
        ldy     #$05
@skip:
        jsr     ADDON
        jmp     DATA            ; to the end of the statement
@again:
        ; A typed line's first statement starts after the byte before
        ; INBUF (INPUT's ","), so NEWSTT must find a ":" there.
        lda     #':'
        sta     __INBUF1_START__
        stz     ONEFLG
        lda     ERRTXT
        sta     TXTPTR
        lda     ERRTXT+1
        sta     TXTPTR+1
        lda     ERRLIN          ; as GW-BASIC: CURLIN = ERL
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
        jsr     GETBYT
        bne     @rts            ; not the end: NEWSTT finds the junk
.if DIALECT = 5
        txa
        bne     :+
        jmp     IQERR
:
.endif
        jmp     ERROR
@rts:
        rts


; ----------------------------------------------------------------------------
; "RUN" COMMAND
; ----------------------------------------------------------------------------
RUN:
        bne     L27CF
        jmp     SETPTRS
L27CF:
        jcs     RUNFILE         ; not a line number, so a file name
        jsr     CLEARC
        jmp     L27E9

; ----------------------------------------------------------------------------
; "GOSUB" STATEMENT
;
; LEAVES 7 BYTES ON STACK:
; 2 -- RETURN ADDRESS (NEWSTT)
; 2 -- TXTPTR
; 2 -- LINE #
; 1 -- GOSUB TOKEN
; ----------------------------------------------------------------------------
GOSUB:
        lda     #$03
        jsr     CHKMEM
        lda     TXTPTR+1
        pha
        lda     TXTPTR
        pha
        lda     CURLIN+1
        pha
        lda     CURLIN
        pha
        lda     #TOKEN_GOSUB
        pha
L27E9:
        jsr     CHRGOT
        jsr     GOTO
        jmp     NEWSTT

; ----------------------------------------------------------------------------
; "GOTO" STATEMENT
; ALSO USED BY "RUN" AND "GOSUB"
; ----------------------------------------------------------------------------
GOTO:
        jsr     LINGET
GOTO_LINNUM:
        jsr     REMN
        lda     CURLIN+1
        cmp     LINNUM+1
        bcs     L2809
        tya
        sec
        adc     TXTPTR
        ldx     TXTPTR+1
        bcc     L280D
        inx
        bcs     L280D
L2809:
        lda     #<(__TXTTAB_START__+1)
        ldx     #>(__TXTTAB_START__+1)
L280D:
        jsr     FL1
        bcc     UNDERR
        lda     LOWTRX
        sbc     #$01
        sta     TXTPTR
        lda     LOWTRX+1
        sbc     #$00
        sta     TXTPTR+1
L281E:
        rts

; ----------------------------------------------------------------------------
; "POP" AND "RETURN" STATEMENTS
; ----------------------------------------------------------------------------
POP:
        bne     L281E
        lda     #$FF
        sta     FORPNT+1 ; bugfix, wrong in AppleSoft II
        jsr     GTFORPNT
        txs
        cmp     #TOKEN_GOSUB
        beq     RETURN
        ldx     #ERR_NOGOSUB
        .byte   $2C
UNDERR:
        ldx     #ERR_UNDEFSTAT
        jmp     ERROR
; ----------------------------------------------------------------------------
SYNERR2:
        jmp     SYNERR
; ----------------------------------------------------------------------------
RETURN:
        pla
        pla
        sta     CURLIN
        pla
        sta     CURLIN+1
        pla
        sta     TXTPTR
        pla
        sta     TXTPTR+1

; ----------------------------------------------------------------------------
; "DATA" STATEMENT
; EXECUTED BY SKIPPING TO NEXT COLON OR EOL
; ----------------------------------------------------------------------------
DATA:
        jsr     DATAN

; ----------------------------------------------------------------------------
; ADD (Y) TO TXTPTR
; ----------------------------------------------------------------------------
ADDON:
        tya
        clc
        adc     TXTPTR
        sta     TXTPTR
        bcc     L2852
        inc     TXTPTR+1
L2852:
        rts

; ----------------------------------------------------------------------------
; SCAN AHEAD TO NEXT ":" OR EOL
; ----------------------------------------------------------------------------
DATAN:
        ldx     #$3A
        .byte   $2C
REMN:
        ldx     #$00
        stx     CHARAC
        ldy     #$00
        sty     ENDCHR
L285E:
        lda     ENDCHR
        ldx     CHARAC
        sta     CHARAC
        stx     ENDCHR
L2866:
        lda     (TXTPTR),y
        beq     L2852
        cmp     ENDCHR
        beq     L2852
        iny
        cmp     #$22
        bne     L2866; new: cont is faster
        beq     L285E

; ----------------------------------------------------------------------------
; "IF" STATEMENT
; ----------------------------------------------------------------------------
IF:
        jsr     FRMEVL
        jsr     CHRGOT
        cmp     #TOKEN_GOTO
        beq     L2884
        lda     #TOKEN_THEN
        jsr     SYNCHR
L2884:
        lda     FAC
        bne     L288D

; ----------------------------------------------------------------------------
; "REM" STATEMENT, OR FALSE "IF" STATEMENT
; ----------------------------------------------------------------------------
REM:
        jsr     REMN
        beq     ADDON
L288D:
        jsr     CHRGOT
        bcs     L2895
        jmp     GOTO
L2895:
        jmp     EXECUTE_STATEMENT

; ----------------------------------------------------------------------------
; "ON" STATEMENT
;
; ON <EXP> GOTO <LIST>
; ON <EXP> GOSUB <LIST>
; ----------------------------------------------------------------------------
ON:
        cmp     #TOKEN_ERROR
        jeq     ON_ERROR
        jsr     GETBYT
        pha
        cmp     #TOKEN_GOSUB
        beq     L28A4
L28A0:
        cmp     #TOKEN_GOTO
        bne     SYNERR2
L28A4:
        dec     FAC_LAST
        bne     L28AC
        pla
        jmp     EXECUTE_STATEMENT1
L28AC:
        jsr     CHRGET
        jsr     LINGET
        cmp     #$2C
        beq     L28A4
        pla
L28B7:
        rts

