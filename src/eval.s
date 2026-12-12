.segment "CODE"

; ----------------------------------------------------------------------------
; "NEXT" STATEMENT
;
; NEXT [name][,name]...: the FOR frame of the name (no name: the top
; one) and the frames above it go; the step is added, and the loop goes
; round again unless the limit is passed, else on to the next name.
; Dialect 5, as GW-BASIC's NEXT (NEXT86.ASM): the frame must be one
; whose NEXT is this one, at this place (for_scan), else NEXT without
; FOR; FOR runs its NEXT first with for_first clear (next_at), which
; puts the start value in the variable instead of adding the step. A ","
; with no name after it is NEXT without FOR, as there.
; ----------------------------------------------------------------------------
NEXT:
.if DIALECT = 5
        lda     #$80
        sta     for_first
next_at:                        ; TXTPTR at the NEXT's place
        lda     TXTPTR
        sta     next_txt
        lda     TXTPTR+1
        sta     next_txt+1
        jsr     CHRGOT
.endif
        bne     NEXT1
        ldy     #$00
        beq     NEXT2
NEXT1:
        jsr     PTRGET
NEXT2:
        sta     FORPNT
        sty     FORPNT+1
        jsr     GTFORPNT
        beq     NEXT3
NEXT_NOFOR:
        ldx     #ERR_NOFOR
GERR:
        jmp     ERROR
NEXT3:
.if DIALECT = 5
        lda     STACK+FR_NEXT,x ; this loop's own NEXT? If not, the
        cmp     next_txt        ; frames stay, as GW-BASIC's (NEXT86.ASM
        bne     NEXT_NOFOR      ; 70-73: SAVSTK is not moved)
        lda     STACK+FR_NEXT+1,x
        cmp     next_txt+1
        bne     NEXT_NOFOR
.endif
        txs
        stx     SAVSTK          ; inner FOR frames are gone for good
.if DIALECT = 5
        bit     for_first
        bmi     @step
        lda     #<for_val       ; the first pass: the start value
        ldy     #>for_val
        jsr     LOAD_FAC_FROM_YA
        bra     @set
@step:
.endif
        lda     FORPNT          ; STRNG2: the variable as a packed number
        sta     STRNG2
        lda     FORPNT+1
        sta     STRNG2+1
        jsr     for_isint
        bpl     :+
        lda     (FORPNT)        ; an integer: as a number in TEMP1X
        pha
        ldy     #$01
        lda     (FORPNT),y
        tay
        pla
        jsr     GIVAYF
        jsr     STORE_FAC_IN_TEMP1_ROUNDED
        lda     #TEMP1X
        sta     STRNG2
        stz     STRNG2+1
:       tsx
        txa
        clc
        adc     #FR_STEP
        ldy     #>STACK
        jsr     LOAD_FAC_FROM_YA
        tsx
        lda     STACK+FR_SIGN,x
        sta     FACSIGN
        lda     STRNG2
        ldy     STRNG2+1
        jsr     FADD
@set:   jsr     for_isint
        bmi     @int
        jsr     SETFOR
        bra     @cmp
@int:   jsr     FRCINT          ; out of range: Overflow, in NEXT's line
        lda     FAC_LAST-1      ; (Altair 3.2 supplement, integer FOR;
        sta     (FORPNT)        ; GW-BASIC's INTNXT, NEXT86.ASM 118-121)
        pha
        ldy     #$01
        lda     FAC_LAST
        sta     (FORPNT),y
        tay
        pla
        jsr     GIVAYF
@cmp:   tsx
        txa
        clc
        adc     #FR_LIMIT
        sta     DEST
        ldy     #>STACK
        jsr     FCOMP2
        tsx
        sec
        sbc     STACK+FR_SIGN,x
        beq     L2C22
        lda     STACK+FR_LINE,x
        sta     CURLIN
        lda     STACK+FR_LINE+1,x
        sta     CURLIN+1
        lda     STACK+FR_TEXT+1,x
        sta     TXTPTR
        lda     STACK+FR_TEXT,x
        sta     TXTPTR+1
L2C1F:
        jmp     NEWSTT
L2C22:
        txa
        adc     #BYTES_PER_FRAME-1
        tax
        txs
        stx     SAVSTK          ; this FOR's frame is gone for good
        jsr     CHRGOT
        cmp     #$2C
        bne     L2C1F
        jsr     CHRGET
.if DIALECT = 5
        jeq     NEXT_NOFOR      ; NEXT I, with no name after
        lda     #$80
        sta     for_first
        jsr     next_at
.else
        jsr     NEXT1
.endif

.if DIALECT = 5
next_txt:       .res    2       ; this NEXT's place
.endif

; ----------------------------------------------------------------------------
; EVALUATE EXPRESSION, MAKE SURE IT IS NUMERIC
; ----------------------------------------------------------------------------
FRMNUM:
        jsr     FRMEVL

; ----------------------------------------------------------------------------
; MAKE SURE (FAC) IS NUMERIC
; ----------------------------------------------------------------------------
CHKNUM:
        clc
        .byte   $24

; ----------------------------------------------------------------------------
; MAKE SURE (FAC) IS STRING
; ----------------------------------------------------------------------------
CHKSTR:
        sec

; ----------------------------------------------------------------------------
; MAKE SURE (FAC) IS CORRECT TYPE
; IF C=0, TYPE MUST BE NUMERIC
; IF C=1, TYPE MUST BE STRING
; ----------------------------------------------------------------------------
CHKVAL:
        bit     VALTYP
        bmi     L2C41
        bcs     L2C43
L2C40:
        rts
L2C41:
        bcs     L2C40
L2C43:
        ldx     #ERR_BADTYPE
JERROR:
        jmp     ERROR
SNTXERR:                        ; within reach of FRMEVL2's branches
        jmp     SYNERR

; The left operand of a relation may be a string; the CPRTYP bit made
; from it (rel_type) is what RELOPS checks the right operand against.
; VALTYP stays as it is until then, so an operator done before the
; relation still sees a string (1--"A"<"B" and dialect 4's -"A"<"B" are
; a Type mismatch, as GW-BASIC 3.23 has them). It used to be shifted to
; $7F here, which every CHKNUM took for a number.
rel_type:                       ; C = VALTYP is a string; A = X (CPRTYP)
        lda     VALTYP
        asl     a
        txa
        rts
chk_left:                       ; the left operand of operator Y; A kept
        cpy     #MATH_REL
        bne     CHKNUM
        rts

; ----------------------------------------------------------------------------
; EVALUATE THE EXPRESSION AT TXTPTR, LEAVING THE
; RESULT IN FAC.  WORKS FOR BOTH STRING AND NUMERIC
; EXPRESSIONS.
; ----------------------------------------------------------------------------
FRMEVL:
        ldx     TXTPTR
        bne     L2C4E
        dec     TXTPTR+1
L2C4E:
        dec     TXTPTR
        ldx     #$00
        .byte   $24
FRMEVL1:
        pha
        txa
        pha
        lda     #$01
        jsr     CHKMEM
        jsr     FRM_ELEMENT
.if DIALECT = 5
        stz     ovf_mode        ; overflow messages print again (GW-
.endif                          ; BASIC's LPOPER clears FLGOVC here)
        lda     #$00
        sta     CPRTYP
FRMEVL2:
        jsr     CHRGOT
L2C65:
        sec
        sbc     #TOKEN_GREATER
        bcc     L2C81
        cmp     #$03
        bcs     L2C81
        cmp     #$01
        rol     a
        eor     #$01
        eor     CPRTYP
        cmp     CPRTYP
        bcc     SNTXERR
        sta     CPRTYP
        jsr     CHRGET
        jmp     L2C65
L2C81:
        ldx     CPRTYP
        bne     FRM_RELATIONAL
        jcs     L2D02
        adc     #TOKEN_GREATER-TOKEN_PLUS
        jcc     L2D02
        tax                     ; A: the operator, 0 for +; + after a
        bne     L2C92           ; string joins strings
        bit     VALTYP
        bpl     L2C92
        jmp     CAT
L2C92:
        sta     INDEX           ; MATHTBL's entry: 3 bytes each
        asl     a
        adc     INDEX           ; (C=0 from the asl)
        tay
FRM_PRECEDENCE_TEST:
        pla
        cmp     MATHTBL,y
        jcs     FRM_PERFORM1
chknum_left:
        jsr     chk_left
L2CA2:
        jsr     int_left
L2CA3:
        pha
L2CA4:
        jsr     FRM_RECURSE
        pla
        ldy     LASTOP
        bpl     PREFNC
        tax
        beq     GOEX
.if DIALECT = 5
        jmp     perform_stacked
.else
        jne     FRM_PERFORM2
.endif

; ----------------------------------------------------------------------------
; FOUND ONE OR MORE RELATIONAL OPERATORS <,=,>
; ----------------------------------------------------------------------------
FRM_RELATIONAL:
        jsr     rel_type        ; C = the left operand is a string
        rol     a
        ldx     TXTPTR
        bne     L2CBB
        dec     TXTPTR+1
L2CBB:
        dec     TXTPTR
        ldy     #MATH_REL
        sta     CPRTYP
        bne     FRM_PRECEDENCE_TEST
PREFNC:
        cmp     MATHTBL,y
.if DIALECT = 5
        bcc     chknum_left     ; the left operand of the next operator
        jcs     perform_stacked ; the right operand of the stacked one
.else
        bcs     FRM_PERFORM2
        bcc     L2CA2
.endif

; ----------------------------------------------------------------------------
; STACK THIS OPERATION AND CALL FRMEVL FOR
; ANOTHER ONE
; ----------------------------------------------------------------------------
FRM_RECURSE:
        lda     MATHTBL+2,y
        pha
        lda     MATHTBL+1,y
        pha
        jsr     FRM_STACK1
        lda     CPRTYP
        jmp     FRMEVL1

; ----------------------------------------------------------------------------
; STACK (FAC)
; THREE ENTRY POINTS:
;     1, FROM FRMEVL
;     2, FROM "STEP"
;     3, FROM "FOR"
; ----------------------------------------------------------------------------
FRM_STACK1:
.if DOUBLES
        ; A double's low bytes go first, under the sign and the single's
        ; bytes FRM_STACK2 and FRM_STACK3 push (FOR pushes only singles),
        ; and the sign byte has bit 6 set for it: a single takes no more
        ; room than in the S builds. FRM_PERFORM2 takes them back to ARG
        ; and ARGTYP.
        lda     VALTYP
        cmp     #VT_DBL
        bne     @sng
        pla
        sta     INDEX
        pla
        sta     INDEX+1
        lda     FAC+7
        pha
        lda     FAC+6
        pha
        lda     FAC+5
        pha
        lda     FAC+4
        pha
        lda     INDEX+1
        pha
        lda     INDEX
        pha
        lda     FACSIGN
        ora     #$40
        bra     @sign
@sng:   lda     FACSIGN
        and     #$BF
@sign:
.else
        lda     FACSIGN
.endif
        ldx     MATHTBL,y

; ----------------------------------------------------------------------------
; ENTER HERE FROM "STEP", TO PUSH STEP SIGN AND VALUE
; ----------------------------------------------------------------------------
FRM_STACK2:
        tay
        pla
        sta     INDEX
        pla
        sta     INDEX+1
        inc     INDEX
        bne     LEB69
        inc     INDEX+1
LEB69:
        tya
        pha

; ----------------------------------------------------------------------------
; ENTER HERE FROM "FOR", WITH (INDEX) = STEP,
; TO PUSH INITIAL VALUE OF "FOR" VARIABLE
; ----------------------------------------------------------------------------
FRM_STACK3:
        jsr     ROUND_FAC
        lda     FAC+3
        pha
        lda     FAC+2
        pha
        lda     FAC+1
        pha
        lda     FAC
        pha
        jmp     (INDEX)
L2D02:
        ldy     #$FF
        pla
GOEX:
        beq     EXIT

; ----------------------------------------------------------------------------
; PERFORM STACKED OPERATION
;
; (A) = PRECEDENCE BYTE
; STACK:  1 -- CPRMASK
;         4 -- (ARG)
;         2 -- ADDR OF PERFORMER
; ----------------------------------------------------------------------------
FRM_PERFORM1:
        cmp     #$64
        beq     L2D0E
        jsr     CHKNUM
L2D0E:
        sty     LASTOP
FRM_PERFORM2:
        pla
        lsr     a
        sta     CPRMASK
        pla
        sta     ARG
        pla
        sta     ARG+1
        pla
        sta     ARG+2
        pla
        sta     ARG+3
        pla
        sta     ARGSIGN
.if DOUBLES
        stz     ARGTYP
        and     #$40            ; a double (FRM_STACK1): its low bytes
        beq     :+
        pla
        sta     ARG+4
        pla
        sta     ARG+5
        pla
        sta     ARG+6
        pla
        sta     ARG+7
        lda     #VT_DBL
        sta     ARGTYP
        lda     #$40
        trb     ARGSIGN
:       lda     ARGSIGN
.endif
        eor     FACSIGN
        sta     SGNCPR
EXIT:
        lda     FAC
        rts

.if DIALECT = 5
; A unary op has been done (L2CA4, PREFNC) and its result is the right
; operand of the stacked op. A relation takes a string; any other
; operator, unary minus included, is a Type mismatch on one (-"A" is
; one in both dialects, by owner decision).
perform_stacked:
        cmp     #$64
        beq     FRM_PERFORM2
        jsr     CHKNUM
        bra     FRM_PERFORM2
.endif

; ----------------------------------------------------------------------------
; GET ELEMENT IN EXPRESSION
;
; GET VALUE OF VARIABLE OR NUMBER AT TXTPNT, OR POINT
; TO STRING DESCRIPTOR IF A STRING, AND PUT IN FAC.
; ----------------------------------------------------------------------------
FRM_ELEMENT:
        lda     #$00
        sta     VALTYP
L2D31:
        jsr     CHRGET
FRM_ELEMENT_GOT:                ; entry with the first character got and
        bcs     L2D39           ; VALTYP clear (CAT)
L2D36:                          ; a number the cruncher kept as typed: the
        ldx     #FM_PROG        ; number reader gives its error (1E39,
        jsr     FIN             ; &H10000 Overflow; &O8 Syntax error)
.if !DOUBLES
        jsr     CHRGOT          ; no D exponents without doubles: 1D2
        cmp     #'D'            ; is a Syntax error, not 1 and D2
        beq     SYNERR          ; (decision "D exponents")
.endif
        rts
L2D39:
        beq     MOERR           ; the statement ends where an operand
        jsr     ISLETC          ; should be (GW-BASIC's MOERR)
        jcs     FRM_VARIABLE
        cmp     #$2E
        beq     L2D36
        cmp     #'&'            ; &H, &O, & constants
        bne     :+
        ldx     #FM_PROG
        jmp     FIN
:
        cmp     #TOKEN_MINUS
        beq     MIN
        cmp     #TOKEN_PLUS
        beq     L2D31
        cmp     #$22
        bne     NOT_

; ----------------------------------------------------------------------------
; STRING CONSTANT ELEMENT
;
; SET Y,A = (TXTPTR)+CARRY
; ----------------------------------------------------------------------------
STRTXT:
        lda     TXTPTR
        ldy     TXTPTR+1
        adc     #$00
        bcc     L2D57
        iny
L2D57:
        jsr     STRLIT
        jmp     POINT

; ----------------------------------------------------------------------------
; "NOT" FUNCTION
; IF FAC=0, RETURN FAC=1
; IF FAC<>0, RETURN FAC=0
; ----------------------------------------------------------------------------
NOT_:
        cmp     #TOKEN_NOT
        bne     L2D74
        ldy     #MATH_NOT
        bne     EQUL

; ----------------------------------------------------------------------------
; COMPARISON FOR EQUALITY (= OPERATOR)
; ALSO USED TO EVALUATE "NOT" FUNCTION
; ----------------------------------------------------------------------------
EQUOP:
        jsr     AYINT
        lda     FAC_LAST
        eor     #$FF
        tay
        lda     FAC_LAST-1
        eor     #$FF
        jmp     GIVAYF
L2D74:
        cmp     #TOKEN_FN
        bne     L2D7B
        jmp     L31F3
L2D7B:
        cmp     #$FF            ; a function: $FF, then its token
        bne     L2D7C
        jsr     CHRGET
        cmp     #TOKEN_ERR
        beq     ERR_FN
        cmp     #TOKEN_ERL
        jeq     ERL_FN
        jmp     UNARY

; ----------------------------------------------------------------------------
; EVALUATE "(EXPRESSION)"
; ----------------------------------------------------------------------------
PARCHK:
        jsr     CHKOPN
        jsr     FRMEVL
CHKCLS:
        lda     #$29
        .byte   $2C
CHKOPN:
        lda     #$28
        .byte   $2C
CHKCOM:
        lda     #$2C

; ----------------------------------------------------------------------------
; UNLESS CHAR AT TXTPTR = (A), SYNTAX ERROR
; ----------------------------------------------------------------------------
SYNCHR:    ; XXX all CBM code calls SYNCHR instead of CHKCOM
        ldy     #$00
        cmp     (TXTPTR),y
        bne     SYNERR
        jmp     CHRGET
; ----------------------------------------------------------------------------
SYNERR:
        ldx     #ERR_SYNTAX
        .byte   $2C             ; BIT abs: skip the next ldx
MOERR:
        ldx     #ERR_MISSOP
        jmp     ERROR
; ----------------------------------------------------------------------------
MIN:
        ldy     #MATH_NEG
EQUL:
        pla
        pla
        jmp     L2CA4
; ----------------------------------------------------------------------------
FRM_VARIABLE:
        jsr     PTRGET
FRM_VARIABLE_CALL    = *-1
        sta     FAC_LAST-1
        sty     FAC_LAST
        ldx     VALTYP
        beq     L2DB1
        ldx     #$00
        stx     STRNG1+1
        rts
L2DB1:
        ldx     VALTYP+1
        bpl     L2DC2
        ldy     #$00
        lda     (FAC_LAST-1),y
        tax
        iny
        lda     (FAC_LAST-1),y
        tay
        txa
        jmp     GIVAYF
L2DC2:
.if DOUBLES
        cpx     #VN_DBL
        jeq     dload_fac       ; a double variable
.endif
        jmp     LOAD_FAC_FROM_YA

; ----------------------------------------------------------------------------
; ERR AND ERL: THE LAST ERROR'S NUMBER AND LINE (65535: A TYPED LINE)
; ----------------------------------------------------------------------------
ERR_FN:
        ldy     ERRNUM
        jsr     SNGFLT
        jmp     CHRGET
L2D7C:
        cmp     #OCTCON         ; a number in binary (defines.s), or a
        jcc     PARCHK          ; line number (IF ERL=100)
        cmp     #CON_LAST+1
        jcs     PARCHK
; CONST_EL — the number whose code is A, at TXTPTR: into FAC, then
; CHRGET after its bytes.
CONST_EL:
.if DOUBLES
        cmp     #DBLCON
        bne     :+
        lda     TXTPTR          ; a double: its 8 bytes, packed
        ldy     TXTPTR+1
        inc     a
        bne     @dbl
        iny
@dbl:   jsr     dload_fac
        ldy     #BYTES_DBL
        jsr     ADDON
        jmp     CHRGET
:
.endif
        cmp     #SNGCON
        beq     @sng
        ldx     #0              ; X: the high byte
        cmp     #INTCON
        beq     @two
        cmp     #DIGCON
        bcs     @digit
        cmp     #INT1CON
        beq     @one
@two:   pha                     ; OCTCON, HEXCON, LINCON, INTCON
        ldy     #1
        lda     (TXTPTR),y
        pha
        iny
        lda     (TXTPTR),y
        tax
        bra     @add
@one:   pha
        ldy     #1
        lda     (TXTPTR),y
        pha
@add:   jsr     ADDON           ; at the number's last byte
        ply                     ; Y = the low byte
        txa                     ; A = the high
        plx                     ; X = the code
        cpx     #LINCON
        bne     :+
        phy                     ; 0 to 65529: X = the low byte
        plx
        bra     uint_el
:       jsr     GIVAYF          ; -32768 to 32767
        jmp     CHRGET
@digit: sbc     #DIGCON         ; C=1: 0 to 9
        tay
        txa
        jsr     GIVAYF
        jmp     CHRGET
@sng:   lda     TXTPTR          ; its 4 bytes, packed
        ldy     TXTPTR+1
        inc     a
        bne     :+
        iny
:       jsr     LOAD_FAC_FROM_YA
        ldy     #4
        jsr     ADDON
        jmp     CHRGET
ERL_FN:
        lda     ERRLIN+1
        ldx     ERRLIN
uint_el:                        ; A,X (high, low) as a number; CHRGET
        sta     FAC+1
        stx     FAC+2
        ldx     #$90
        sec
        jsr     FLOAT2
        jmp     CHRGET

; ----------------------------------------------------------------------------
UNARY:
        asl     a
        pha
        tax
        jsr     CHRGET
        cpx     #<(TOKEN_INSTR*2)
        bcs     unary_self      ; INSTR on: they read their own arguments
        cpx     #<(TOKEN_LEFTSTR*2-1)
        bcc     L2DEF
        jsr     CHKOPN
        jsr     FRMEVL
        jsr     CHKCOM
        jsr     CHKSTR
        pla
        tax
        lda     FAC_LAST
        pha
        lda     FAC_LAST-1
        pha
        txa
        pha
        jsr     GETBYT
        pla
        tay
        txa
        pha
        jmp     L2DF4
L2DEF:
        jsr     PARCHK
        pla
        tay
L2DF4:
.if DOUBLES
        ; A double argument: INT, ABS, FIX, CDBL, STR$, MKD$ and SQR to
        ; ATN take it as it is (decision "Maths functions in double
        ; precision"); CSNG and MKS$ the nearest single; the rest, which
        ; want a whole number, a single rounded to odd, so theirs is the
        ; double's (FRCSNG, FRCSNGI).
        cpy     #<(TOKEN_CSNG*2)
        bcc     @keep
        cpy     #<(TOKEN_SGN*2)
        bcs     @odd
        jsr     FRCSNG
        bra     @keep
@odd:   jsr     FRCSNGI
@keep:
.endif
.if DIALECT = 5
        lda     #$01            ; a function prints one overflow message
        sta     ovf_mode        ; at most, as GW-BASIC's dispatch has it;
                                ; FRMEVL clears it after (string functions
                                ; return straight there)
.endif
        lda     UNFNC-TOKEN_FN1-TOKEN_FN1+$100,y
        sta     JMPADRS+1
        lda     UNFNC-TOKEN_FN1-TOKEN_FN1+$101,y
        sta     JMPADRS+2
        jsr     JMPADRS
        jmp     CHKNUM
unary_self:             ; A: the character after the name
        ply
        ldx     UNFNC-TOKEN_FN1-TOKEN_FN1+$100,y
        stx     JMPADRS+1
        ldx     UNFNC-TOKEN_FN1-TOKEN_FN1+$101,y
        stx     JMPADRS+2
        jmp     JMPADRS

;
; ----------------------------------------------------------------------------
; int_left — FRMEVL is about to stack the left operand of operator Y (an
; offset in MATHTBL), A the precedence before it. For AND, OR, XOR, EQV,
; IMP, MOD and \ the operand is made an integer now, before the right
; one is read, as GW-BASIC's ANDORD does (GWEVAL.ASM 358-363, 428-435),
; so its error comes first. A and Y kept.
; ----------------------------------------------------------------------------
int_left:
        pha
        phy
        lda     MATHTBL,y
        cmp     #$51
        bcc     @logic          ; AND OR XOR EQV IMP: AYINT
        and     #$FE
        cmp     #$7A
        bne     @done           ; not MOD or \
        jsr     FRCINT
        bra     @float
@logic: jsr     AYINT
@float: lda     FAC_LAST-1
        ldy     FAC_LAST
        jsr     GIVAYF
@done:  ply
        pla
        rts

; ----------------------------------------------------------------------------
; AND, OR, XOR, EQV, IMP: 16-bit signed, as the Altair 4.0 manual has
; them ("convert their arguments into sixteen bit, signed, two's
; complement integers"; out of range: ILLEGAL FUNCTION CALL in dialect
; 4, AYINT; Overflow in dialect 5, GW-BASIC's FRCINT). IMP is
; NOT(A AND NOT B), as GW-BASIC's DANDOR (GWEVAL.ASM 1064-1106).
; ----------------------------------------------------------------------------
TAND:
        jsr     logic_prep
        and     ENDCHR
        tay
        lda     FAC_LAST-1
        and     CHARAC
        jmp     GIVAYF
OR:
        jsr     logic_prep
        ora     ENDCHR
        tay
        lda     FAC_LAST-1
        ora     CHARAC
        jmp     GIVAYF
XOR_OP:
        ldx     #$00
        .byte   $2C
EQV_OP:
        ldx     #$FF
        stx     EOLPNTR
        jsr     logic_prep
        eor     ENDCHR
        eor     EOLPNTR
        tay
        lda     FAC_LAST-1
        eor     CHARAC
        eor     EOLPNTR
        jmp     GIVAYF
IMP_OP:
        jsr     logic_prep
        eor     #$FF
        ora     ENDCHR
        tay
        lda     FAC_LAST-1
        eor     #$FF
        ora     CHARAC
        jmp     GIVAYF

; logic_prep — the right operand (FAC) to CHARAC (high) and ENDCHR (low),
; the left (ARG) to FAC_LAST-1 (high) and FAC_LAST (low); A = its low.
logic_prep:
        jsr     AYINT
        lda     FAC_LAST-1
        sta     CHARAC
        lda     FAC_LAST
        sta     ENDCHR
        jsr     COPY_ARG_TO_FAC
        jsr     AYINT
        lda     FAC_LAST
        rts

; ----------------------------------------------------------------------------
; \ AND MOD: integer division of the operands made integers as CINT
; does (Overflow out of range; dialect 4 floors, dialect 5 rounds, as
; GW-BASIC's FRCINT). The quotient is truncated (Altair 4.0 manual: A\B
; = FIX(INT(A)/INT(B))); the remainder has the dividend's sign
; (A MOD B = A-B*(A\B); GW-BASIC's IDIV and IMOD, MATH1.ASM 2487-2520,
; 2774-2806). -32768\-1 is 32768, a single, as GW-BASIC's IDIV gives.
; By zero: dialect 4 DIVISION BY ZERO (Altair 4.0 manual and 3.2
; supplement); dialect 5 as GW-BASIC's IDIV/IMOD, which go to DIV0S:
; "Division by zero" (an error under ON ERROR) and the largest number
; with the dividend's sign.
; RESULT, RESULT+1: the divisor's size, then the remainder;
; INDEX: the dividend's size, then the quotient; DEST: the signs.
; ----------------------------------------------------------------------------
IDIV_OP:
        clc
        .byte   $24             ; BIT zp: skip the sec
MOD_OP:
        sec
        php
        jsr     FRCINT          ; the divisor
        lda     FAC_LAST-1
        sta     RESULT+1
        lda     FAC_LAST
        sta     RESULT
        jsr     COPY_ARG_TO_FAC
        jsr     FRCINT          ; the dividend (dialect 4's FRCINT may
        lda     FAC_LAST-1      ; use DEST, through FCOMP)
        sta     INDEX+1
        sta     DEST            ; its sign
        eor     RESULT+1
        sta     DEST+1          ; the quotient's sign
        lda     FAC_LAST
        sta     INDEX
        lda     RESULT
        ora     RESULT+1
        bne     @nonzero
        plp
        ldx     #ERR_ZERODIV
.if DIALECT = 5
        jsr     fp_report
        lda     DEST
        sta     FACSIGN
        jmp     fp_saturate
.else
        jmp     ERROR
.endif
@nonzero:
        ldx     #INDEX          ; sizes
        jsr     @abs
        ldx     #RESULT
        jsr     @abs
        lda     RESULT          ; the divisor to ARG
        sta     ARG
        lda     RESULT+1
        sta     ARG+1
        stz     RESULT
        stz     RESULT+1
        ldx     #16
@shift: asl     INDEX
        rol     INDEX+1
        rol     RESULT
        rol     RESULT+1
        lda     RESULT
        sec
        sbc     ARG
        tay
        lda     RESULT+1
        sbc     ARG+1
        bcc     :+
        sta     RESULT+1
        sty     RESULT
        inc     INDEX
:       dex
        bne     @shift
        plp
        bcc     @quot
        lda     DEST            ; MOD: the remainder, the dividend's sign
        sta     DEST+1
        lda     RESULT+1
        ldy     RESULT
        bra     @float
@quot:  lda     INDEX+1
        ldy     INDEX
; A = high, Y = low of the size; DEST+1 bit 7: negative.
@float: sta     FAC+1
        sty     FAC+2
        ora     FAC+2
        beq     @pos            ; 0 has no sign
        bit     DEST+1
        bpl     @pos
        lda     #$00            ; two's complement for FLOAT2's C=0
        sec
        sbc     FAC+2
        sta     FAC+2
        lda     #$00
        sbc     FAC+1
        sta     FAC+1
        clc
        .byte   $24             ; BIT zp: skip the sec
@pos:   sec
        ldx     #$90
        jmp     FLOAT2
; Make the 16-bit number at X (low), X+1 (high) its size.
@abs:   lda     1,x
        bpl     @rts
        lda     #$00
        sec
        sbc     0,x
        sta     0,x
        lda     #$00
        sbc     1,x
        sta     1,x
@rts:   rts

; ----------------------------------------------------------------------------
; PERFORM RELATIONAL OPERATIONS
; ----------------------------------------------------------------------------
RELOPS:
        jsr     CHKVAL
        bcs     STRCMP
.if DOUBLES
        jsr     dbl_relop       ; either a double: compared as doubles
        bcc     :+
        tax
        jmp     NUMCMP
:
.endif
        lda     ARGSIGN
        ora     #$7F
        and     ARG+1
        sta     ARG+1
        lda     #<ARG
        ldy     #$00
        jsr     FCOMP
        tax
        jmp     NUMCMP

; ----------------------------------------------------------------------------
; STRING COMPARISON
; ----------------------------------------------------------------------------
STRCMP:
        lda     #$00
        sta     VALTYP
        dec     CPRTYP
        jsr     FREFAC
        sta     FAC
        stx     FAC+1
        sty     FAC+2
        lda     ARG_LAST-1
        ldy     ARG_LAST
        jsr     FRETMP
        stx     ARG_LAST-1
        sty     ARG_LAST
        tax
        sec
        sbc     FAC
        beq     L2E74
        lda     #$01
        bcc     L2E74
        ldx     FAC
        lda     #$FF
L2E74:
        sta     FACSIGN
        ldy     #$FF
        inx
STRCMP1:
        iny
        dex
        bne     L2E84
        ldx     FACSIGN
NUMCMP:
        bmi     CMPDONE
        clc
        bcc     CMPDONE
L2E84:
        lda     (ARG_LAST-1),y
        cmp     (FAC+1),y
        beq     STRCMP1
        ldx     #$FF
        bcs     CMPDONE
        ldx     #$01
CMPDONE:
        inx
        txa
        rol     a
        and     CPRMASK
        beq     L2E99
        lda     #$FF
L2E99:
        jmp     FLOAT
