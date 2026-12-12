.segment "CODE"

; ----------------------------------------------------------------------------
; "DIM" STATEMENT
; ----------------------------------------------------------------------------
NXDIM:
        jsr     CHKCOM
DIM:
        tax
        jsr     PTRGET2
        jsr     CHRGOT
        bne     NXDIM
        rts

; ----------------------------------------------------------------------------
; PTRGET -- GENERAL VARIABLE SCAN
;
; SCANS VARIABLE NAME AT TXTPTR, AND SEARCHES THE
; VARTAB AND ARYTAB FOR THE NAME.
; IF NOT FOUND, CREATE VARIABLE OF APPROPRIATE TYPE.
; RETURN WITH ADDRESS IN VARPNT AND Y,A
;
; ACTUAL ACTIVITY CONTROLLED SOMEWHAT BY TWO FLAGS:
;    DIMFLG -- NONZERO IF CALLED FROM "DIM"
;        ELSE = 0
;
;    SUBFLG -- = $00
;        = $40 IF CALLED FROM "GETARYPT"
; ----------------------------------------------------------------------------
PTRGET:
        ldx     #$00
        jsr     CHRGOT
PTRGET2:
        stx     DIMFLG
PTRGET3:
        sta     VARNAM
        jsr     CHRGOT
        jsr     ISLETC
        bcs     NAMOK
SYNERR3:
        jmp     SYNERR
NAMOK:
        ldx     #$00
        stx     VALTYP
        stx     VALTYP+1
        ; The rest of the name, and its suffix, come straight from the
        ; text: a space ends the name (decision "Spaces end names and
        ; numbers"; GW-BASIC's name reader takes letters as they come).
        jsr     NUMGET
        bcc     L2ECD
        jsr     ISLETC
        bcc     L2ED8
L2ECD:
        tax
L2ECE:
        jsr     NUMGET
        bcc     L2ECE
        jsr     ISLETC
        bcs     L2ECE
L2ED8:
        ; The type: the suffix (! $ %, and # in the D builds), else the
        ; default the DEF table holds for the first letter (DEFINT,
        ; DEFSNG, DEFSTR, DEFDBL; the Altair 4.0 manual and GW-BASIC). An
        ; explicit suffix always wins.
        ; Names are kept as before: an integer has bit 7 set in both
        ; bytes, a string in the second, a double VN_DBL in the first. A
        ; function's name (SUBFLG bit 6, from FNC) has bit 7 set in the
        ; first byte, and bit 5 there for a string or integer function,
        ; bit 7 in the second for a string or double one, so it is never
        ; taken for a variable, and GARBAG passes it by.
        ldy     #$00            ; Y=0: a suffix to step over
        cmp     #'!'
        beq     @single
        cmp     #'$'
        beq     @typed
        cmp     #'%'
        beq     @typed
.if DOUBLES
        cmp     #'#'
        beq     @typed
.endif
        lda     VARNAM
        and     #$1F
        tay
        lda     DEFTBL-1,y      ; '$', '%', '#' or 0
        ldy     #$FF            ; no suffix in the text
@typed: cmp     #'$'
        beq     @str
.if DOUBLES
        cmp     #'#'
        bne     @notdbl
        lda     #VN_DBL
        sta     VALTYP+1
        bit     SUBFLG
        bvs     @second         ; a double function
        tsb     VARNAM          ; a double variable
        bra     @single
@notdbl:
.endif
        cmp     #'%'
        bne     @single
        lda     #$80
        sta     VALTYP+1
        bit     SUBFLG
        bvs     @fn
        tsb     VARNAM
        bra     @second
@str:   dec     VALTYP          ; $FF
        bit     SUBFLG
        bvc     @second
@fn:    lda     #$20
        tsb     VARNAM
        bit     VALTYP+1
        bmi     @single         ; an integer function
@second:
        txa
        ora     #$80
        tax
@single:
        tya
        bne     @here
        jsr     CHRGET          ; past the suffix
        bra     L2EF9
@here:  jsr     CHRGOT
L2EF9:
        stx     VARNAM+1
        ldy     SUBFLG          ; FOR and FN names have no arrays
        bne     o3_sub
        ; A subscript opens with ( or [: "Brackets are interchangable
        ; with parentheses as delimiters for array subscripts" (Altair
        ; 4.0 manual, special characters); GW-BASIC's PTRGET takes
        ; either (BIPTRG.ASM 181) and either closer (407).
        cmp     #'('
        beq     :+
        cmp     #'['
        bne     L2F05
:       jmp     ARRAY
o3_sub: dey                     ; ERASE (SUBFLG 1) wants the name only:
        beq     L2F3C           ; A the character after it, as before
L2F05:
        stz     SUBFLG
        ; The running FN call's parameters come first, and only its own:
        ; GW-BASIC's PTRGET searches PARM1 (BIPTRG.ASM 188-196). They
        ; are entries on the stack (misc2.s), never in the table, so a
        ; call creates no variable and moves no array.
        ldy     fn_cur
        beq     L2F05V
        ldx     fn_blk
:       lda     $0102,x
        cmp     VARNAM
        bne     :+
        lda     $0103,x
        cmp     VARNAM+1
        jeq     fn_param
:       txa
        clc
        adc     #FN_ENTRY
        tax
        dey
        bne     :--
L2F05V:
        lda     VARTAB
        ldx     VARTAB+1
        ldy     #$00
L2F0F:
        stx     LOWTR+1
L2F11:
        sta     LOWTR
        cpx     ARYTAB+1
        bne     L2F1B
        cmp     ARYTAB
        beq     NAMENOTFOUND
L2F1B:
        lda     VARNAM
        cmp     (LOWTR),y
        bne     L2F29
        lda     VARNAM+1
        iny
        cmp     (LOWTR),y
        beq     SET_VARPNT_AND_YA
        dey
L2F29:
.if DOUBLES
        lda     (LOWTR),y       ; this one's size (Y=0): a double's is
        and     #$A0            ; 4 bytes more
        eor     #VN_DBL
        beq     :+
        lda     #BYTES_PER_VARIABLE
        .byte   $2C             ; BIT abs: skip the next lda
:       lda     #BYTES_PER_VARIABLE+BYTES_DBL-BYTES_FP
        clc
.else
        clc
        lda     #BYTES_PER_VARIABLE
.endif
        adc     LOWTR
        bcc     L2F11
        inx
        bne     L2F0F

; ----------------------------------------------------------------------------
; CHECK IF (A) IS ASCII LETTER A-Z
;
; RETURN CARRY = 1 IF A-Z
;    = 0 IF NOT
; ----------------------------------------------------------------------------
ISLETC:
        cmp     #$41
        bcc     L2F3C
        sbc     #$5B
        sec
        sbc     #$A5
L2F3C:
        rts

; ----------------------------------------------------------------------------
; VARIABLE NOT FOUND, SO MAKE ONE
; ----------------------------------------------------------------------------
NAMENOTFOUND:
        pla
        pha
        cmp     #<FRM_VARIABLE_CALL
        bne     MAKENEWVARIABLE
        tsx
        lda     STACK+2,x
        cmp     #>FRM_VARIABLE_CALL
        bne     MAKENEWVARIABLE
LD015:
        lda     #<C_ZERO
        ldy     #>C_ZERO
        rts

; ----------------------------------------------------------------------------
; MAKE A NEW SIMPLE VARIABLE
;
; MOVE ARRAYS UP 6 BYTES TO MAKE ROOM FOR NEW VARIABLE
; ENTER 6-BYTE VARIABLE DATA IN THE HOLE
; ----------------------------------------------------------------------------
MAKENEWVARIABLE:
.if DOUBLES
        lda     VARNAM                  ; its size: a double's is 4
        jsr     o3_vsize                ; bytes more
        sta     var_new
.endif
        lda     ARYTAB
        ldy     ARYTAB+1
        sta     LOWTR
        sty     LOWTR+1
        lda     STREND
        ldy     STREND+1
        sta     HIGHTR
        sty     HIGHTR+1
        clc
.if DOUBLES
        adc     var_new
.else
        adc     #BYTES_PER_VARIABLE
.endif
        bcc     L2F68
        iny
L2F68:
        sta     HIGHDS
        sty     HIGHDS+1
        jsr     BLTU
        lda     HIGHDS
        ldy     HIGHDS+1
        iny
        sta     ARYTAB
        sty     ARYTAB+1
        ldy     #$00
        lda     VARNAM
        sta     (LOWTR),y
        iny
        lda     VARNAM+1
        sta     (LOWTR),y
        lda     #$00            ; its value 0
.if DOUBLES
        iny
:       sta     (LOWTR),y
        iny
        cpy     var_new
        bne     :-
.else
        iny
:       sta     (LOWTR),y
        iny
        cpy     #BYTES_PER_VARIABLE
        bne     :-
.endif

; ----------------------------------------------------------------------------
; PUT ADDRESS OF VALUE OF VARIABLE IN VARPNT AND Y,A
; ----------------------------------------------------------------------------
SET_VARPNT_AND_YA:
        lda     LOWTR
        clc
        adc     #$02
        ldy     LOWTR+1
        bcc     L2F9E
        iny
L2F9E:
        sta     VARPNT
        sty     VARPNT+1
        rts
fn_param:
        txa                     ; the value, at $0104,X
        clc
        adc     #$04
        ldy     #>STACK
        bra     L2F9E

; ----------------------------------------------------------------------------
; "DEFINT", "DEFSNG", "DEFSTR", "DEFDBL" (THE D BUILDS) STATEMENTS:
; DEFxxx r[,r...], r a letter
; or a range of letters A-Z. They set the type a name with no suffix
; has, by its first letter (Altair 4.0 manual, "The table of types";
; GW-BASIC's DEFCON, GWMAIN.ASM 1872-1920: a range that runs backward,
; or no letter, is a Syntax error). RUN, CLEAR, NEW and editing the
; program set every letter back to single precision (CLEARC, as
; GW-BASIC's, BIMISC.ASM 205-228).
; ----------------------------------------------------------------------------
.if DOUBLES
DEFDBL:
        lda     #'#'
        .byte   $2C
.endif
DEFSTR:
        lda     #'$'
        .byte   $2C
DEFINT:
        lda     #'%'
        .byte   $2C
DEFSNG:
        lda     #$00
        sta     CHARAC          ; the type
@range:
        jsr     CHRGOT
        jsr     ISLETC
        bcc     @syn
        sta     ENDCHR          ; the first letter
        sta     EOLPNTR         ; the last
        jsr     CHRGET
        cmp     #TOKEN_MINUS
        bne     @set
        jsr     CHRGET
        jsr     ISLETC
        bcc     @syn
        sta     EOLPNTR
        cmp     ENDCHR
        bcc     @syn            ; backward
        jsr     CHRGET
@set:   ldx     ENDCHR
        lda     CHARAC
:       sta     DEFTBL-'A',x
        cpx     EOLPNTR
        inx
        bcc     :-
        jsr     CHRGOT
        cmp     #','
        bne     @rts
        jsr     CHRGET
        bra     @range
@syn:   jmp     SYNERR
@rts:   rts

; ----------------------------------------------------------------------------
; "SWAP" STATEMENT: SWAP v,w exchanges two values; either may be an array
; element. Types differ: Type mismatch. A simple variable with no value
; yet: Illegal function call (Altair 4.0 manual, SWAP: "If one or both
; of the variables are non-array variables which have not had values
; assigned to them"). Dialect 5 as GW-BASIC's SWAP (BIMISC.ASM 675-725),
; which finds out only for the second (it notes whether making it moved
; the arrays); the first is made, with 0 or "".
; Stack: ARYTAB (2), the first value's address (2), its VALTYP (2).
; ----------------------------------------------------------------------------
SWAP:
.if DIALECT = 5
        jsr     PTRGET          ; ARYTAB after the first is made
.endif
        ldx     ARYTAB+1
        phx
        ldx     ARYTAB
        phx
.if DIALECT = 4
        jsr     PTRGET
.endif
        pha
        phy
        lda     VALTYP
        pha
        lda     VALTYP+1
        pha
        jsr     CHKCOM
        jsr     PTRGET
        sta     INDEX
        sty     INDEX+1
        tsx
        lda     VALTYP+1
        cmp     STACK+1,x
        bne     @tm
        lda     VALTYP
        cmp     STACK+2,x
        bne     @tm
        lda     ARYTAB
        cmp     STACK+5,x
        bne     @fc
        lda     ARYTAB+1
        cmp     STACK+6,x
        bne     @fc
        lda     STACK+4,x
        sta     DEST
        lda     STACK+3,x
        sta     DEST+1
        ldy     #BYTES_FP-1     ; a number: 4 bytes
        bit     VALTYP+1
        bpl     :+
        ldy     #1              ; an integer: 2
:
.if DOUBLES
        lda     VALTYP+1
        cmp     #VN_DBL
        bne     :+
        ldy     #BYTES_DBL-1    ; a double: 8
:
.endif
        bit     VALTYP
        bpl     @swap
        ldy     #2              ; a string's descriptor: 3
@swap:  lda     (INDEX),y
        pha
        lda     (DEST),y
        sta     (INDEX),y
        pla
        sta     (DEST),y
        dey
        bpl     @swap
        txa
        clc
        adc     #6
        tax
        txs
        rts
@tm:    jmp     L2C43           ; Type mismatch
@fc:    jmp     IQERR

; ----------------------------------------------------------------------------
; "ERASE" STATEMENT: ERASE a[,b...] removes whole arrays, which may then
; be DIMmed again; a name with no array: Illegal function call (Altair
; 4.0 manual, ERASE; GW-BASIC's ERASE, BIMISC.ASM 725-790). The arrays
; above move down over it.
; ----------------------------------------------------------------------------
ERASE:
        lda     #$01            ; PTRGET: the name only
        sta     SUBFLG
        jsr     PTRGET
        stz     SUBFLG
        jsr     find_array
        bcc     @fc
        ldy     #$02            ; INDEX: the next array
        lda     (LOWTR),y
        adc     LOWTR           ; FLAG: C=1 from find_array: one too many
        sta     INDEX
        iny
        lda     (LOWTR),y
        adc     LOWTR+1
        sta     INDEX+1
        lda     INDEX
        bne     :+
        dec     INDEX+1
:       dec     INDEX
@move:  lda     INDEX
        cmp     STREND
        bne     @byte
        lda     INDEX+1
        cmp     STREND+1
        beq     @done
@byte:  lda     (INDEX)
        sta     (LOWTR)
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       inc     LOWTR
        bne     @move
        inc     LOWTR+1
        bra     @move
@done:  lda     LOWTR
        sta     STREND
        lda     LOWTR+1
        sta     STREND+1
        jsr     CHRGOT
        cmp     #','
        bne     @rts
        jsr     CHRGET
        bra     ERASE
@fc:    jmp     IQERR
@rts:   rts

; ----------------------------------------------------------------------------
; "TRON" AND "TROFF" STATEMENTS: while the trace is on, the number of
; each program line is printed in brackets as the line starts (Altair
; 4.0 manual, TRON, TROFF: "[10] 1"; GW-BASIC's TON/TOFF, BIMISC.ASM
; 664-667, and NEWSTT, GWMAIN.ASM 1658-1669). NEW turns it off.
; ----------------------------------------------------------------------------
TRON:
        lda     #$80
        .byte   $2C
TROFF:
        lda     #$00
        sta     trcflg
        rts
trace_line:
        lda     #'['
        jsr     OUTDO
        lda     CURLIN+1
        ldx     CURLIN
        jsr     LINPRTNS
        lda     #']'
        jmp     OUTDO

; The default type of each letter: 0 single, '%' integer, '$' string,
; '#' double.
DEFTBL: .res    26
.if DOUBLES
var_new:        .res    1       ; a new simple variable's size

; o3_vsize — A: a simple variable's first name byte; A = the size of its
; entry, a double's 4 bytes more (MAKENEWVARIABLE, GARBAG). X, Y kept.
o3_vsize:
        and     #$A0
        cmp     #VN_DBL
        beq     :+
        lda     #BYTES_PER_VARIABLE
        rts
:       lda     #BYTES_PER_VARIABLE+BYTES_DBL-BYTES_FP
        rts
.endif
