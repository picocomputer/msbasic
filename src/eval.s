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
next_at:                        ; TXTPTR at the NEXT's place (64 KB)
        lda     TXTPTR
        sta     next_txt
        lda     TXTPG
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
; FRCFLT — an integer (VT_INT) made a single, exactly; anything else is
; left as it is. X and Y are lost.
FRCFLT:
        lda     VALTYP
        cmp     #VT_INT
        bne     :+
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jmp     GIVAYF
:       rts

; GIVINT — the integer A (high), Y (low) as FAC's value, VT_INT. X kept.
; o3_setint — FAC_LAST-1, FAC_LAST (an integer already there) made
; VT_INT. Both return A = VT_INT; X and Y kept.
GIVINT:
        sta     FAC_LAST-1
        sty     FAC_LAST
o3_setint:
        lda     #VT_INT
        sta     VALTYP
        rts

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
        ; From here FORPNT is the variable's RAM address, looked up once
        ; (written): the step's add, the store and the compare make no
        ; other lookup. (The frame keeps its 64 KB address; dialect 4's
        ; for_isint reads the name by it first.)
.if DIALECT = 5
        lda     STACK+FR_STEP+1,x ; the variable's type (for_isint): bit
        eor     #$80            ; 7 clear there for an integer (FLAG:
        sta     for_typ         ; flow1.s's for_lim)
        lda     FORPNT+1
        FP_MAPW                 ; (macros.s: pg_vw inline)
        sta     FORPNT+1
        bit     for_first
        bmi     @step
        lda     #<for_val       ; the first pass: the start value (an
        ldy     #>for_val       ; integer already for an integer
        jsr     LOAD_FAC_FROM_YA ; variable: for_int)
        jsr     for_isint
        bpl     @set
        jsr     FRCINT
        lda     FAC_LAST-1      ; (LETINT's store, at the RAM address)
        sta     (FORPNT)
        ldy     #$01
        lda     FAC_LAST
        sta     (FORPNT),y
        bra     o3_icmp
@step:
        jsr     for_isint
.else
        jsr     for_isint
        pha
        lda     FORPNT+1
        FP_MAPW                 ; (macros.s: pg_vw inline)
        sta     FORPNT+1
        pla                     ; (N: for_isint's)
.endif
        bmi     next_int
        tsx
        txa
        clc
        adc     #FR_STEP
        ldy     #>STACK
        jsr     LOAD_FAC_FROM_YA
        tsx
        lda     STACK+FR_SIGN,x
        sta     FACSIGN
        lda     FORPNT          ; the variable, a packed number
        ldy     FORPNT+1
        jsr     FADD
@set:   jsr     SETFOR
        tsx
        txa
        clc
        adc     #FR_LIMIT
        sta     DEST
        ldy     #>STACK
        jsr     FCOMP2
next_cmp:                       ; A: 1, 0 or $FF as the variable is past,
        tsx                     ; at or short of the limit
        sec
        sbc     STACK+FR_SIGN,x
        beq     L2C22
        lda     STACK+FR_LINE,x
        sta     CURLIN
        lda     STACK+FR_LINE+1,x
        sta     CURLIN+1
        lda     STACK+FR_TEXT+1,x
        ldy     STACK+FR_TEXT,x
        TXT_SET
L2C1F:
        jmp     NEWSTT
L2C22:                          ; C=1: the sbc above came out 0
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
        jsr     NEXT            ; (never returns: NEXT drops the stack
.else                           ; to the frame; the return is for GTFORPNT)
        jsr     NEXT1
.endif

; An integer variable counts in integers (decision "Integers stay
; integers in expressions"; GW-BASIC's INTNXT, NEXT86.ASM 118-121): FOR
; made the step and the limit integers (for_lim), their 16 bits at
; FR_STEP+2 and FR_LIMIT+2, high first. A step that takes the variable
; outside -32768 to 32767 is Overflow, in NEXT's line, the variable
; keeping its value (Altair 3.2 supplement, integer FOR; GW-BASIC 3.23).
next_int:
        tsx
        ldy     #$01
        lda     (FORPNT),y      ; the variable: high byte first
        clc
        adc     STACK+FR_STEP+3,x
        sta     INDEX
        lda     (FORPNT)
        adc     STACK+FR_STEP+2,x
        bvs     o3_iovf
        sta     (FORPNT)
        lda     INDEX
        sta     (FORPNT),y
o3_icmp:                        ; (dialect 5's first pass comes here)
        tsx
        ldy     #$01
        sec
        lda     (FORPNT),y
        sbc     STACK+FR_LIMIT+3,x
        sta     INDEX
        lda     (FORPNT)
        sbc     STACK+FR_LIMIT+2,x
        bvs     @v
        bmi     @lt
        ora     INDEX
        beq     @to             ; A = 0: at the limit
@gt:    lda     #$01
@to:    bra     next_cmp
@v:     bmi     @gt             ; overflowed: the sign is the other way
@lt:    lda     #$FF
        bra     @to
o3_iovf:                        ; Overflow (also array.s, float.s, string.s)
        ldx     #ERR_OVERFLOW
        jmp     ERROR

; next_txt, this NEXT's place, is in ram.s.

; int_both — C=1 when both operands are integers (VT_INT).
int_both:
        lda     VALTYP
        cmp     #VT_INT
        bne     :+
        lda     ARGTYP
        cmp     #VT_INT
        beq     :++             ; C=1
:       clc
:       rts

; op_flt — the operands as floats: an integer side made a single
; (exactly), SGNCPR set from the signs. In the D builds, when either side
; is a double both are made doubles and C=1; else C=0. A = FAC, Z set
; for 0, as the single routines are entered.
op_flt:
        lda     ARGTYP
        cmp     #VT_INT
        bne     @fac
        stz     ARGTYP          ; ARG's integer made a single
        ldy     ARG_LAST
        lda     ARG_LAST-1      ; the sign
        sta     ARGSIGN
        bpl     @pos
        jsr     o3_neg          ; negative: its size
@pos:   sta     ARG+1           ; ARG+1, ARG+2: the size, shifted up
        sty     ARG+2           ; until its top bit is set
        stz     ARG+3
        ldx     #$90
        ora     ARG+2
        bne     @norm
        tax                     ; 0
        bra     @exp
@norm:  bit     ARG+1
        bmi     @exp
        asl     ARG+2
        rol     ARG+1
        dex
        bra     @norm
@exp:   stx     ARG
@fac:   jsr     FRCFLT
        lda     ARGSIGN
        eor     FACSIGN
        sta     SGNCPR
.if DOUBLES
        lda     VALTYP
        cmp     #VT_DBL
        beq     @dbl
        lda     ARGTYP
        cmp     #VT_DBL
        beq     @dbl
.endif
        lda     FAC             ; FLAG: Z from FAC, which FADDT, FSUBT,
        clc                     ; FMULTT and FDIVT need on entry in the
        rts                     ; S builds (float.s; the D builds'
                                ; double.s ones do not); clc keeps it
                                ; (op_add's jcc)
.if DOUBLES
@dbl:   jsr     CDBLF
        jsr     arg_dbl
        sec
        rts
.endif

; imul — ARG times FAC, two integers: C=0 and A (high), Y (low) when the
; product is -32768 to 32767, else C=1. The sizes are multiplied, 16 by
; 16 bits into RESULT (4 bytes, low first), then the sign is put on.
; INDEX, DEST and RESULT are used.
imul:
        lda     ARG_LAST-1
        eor     FAC_LAST-1
        php                     ; N: the product's sign
        lda     ARG_LAST
        sta     INDEX
        lda     ARG_LAST-1
        sta     INDEX+1
        ldx     #INDEX
        jsr     iabs
        lda     FAC_LAST
        sta     DEST
        lda     FAC_LAST-1
        sta     DEST+1
        ldx     #DEST
        jsr     iabs
        stz     RESULT+2
        stz     RESULT+3
        ldx     #16
@loop:  lsr     DEST+1
        ror     DEST
        bcc     @rot
        clc
        lda     RESULT+2
        adc     INDEX
        sta     RESULT+2
        lda     RESULT+3
        adc     INDEX+1
        sta     RESULT+3
@rot:   ror     RESULT+3
        ror     RESULT+2
        ror     RESULT+1
        ror     RESULT
        dex
        bne     @loop
        lda     RESULT+3
        ora     RESULT+2
        bne     @big
        plp
        bmi     @neg
        lda     RESULT+1
        bmi     @ovf            ; 32768 or more
        ldy     RESULT
        clc
        rts
@neg:   lda     RESULT+1        ; 32768 at most
        ldy     RESULT
        jsr     o3_neg
        bmi     @ok
        bne     @ovf
        cpy     #$00
        bne     @ovf
@ok:    clc
        rts
@big:   plp
@ovf:   sec
        rts

; iabs — the 16-bit number at X (low), X+1 (high) made its size.
iabs:   lda     1,x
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
; EVALUATE EXPRESSION, MAKE SURE IT IS NUMERIC
; ----------------------------------------------------------------------------
FRMNUM:
        jsr     FRMEVL
        bra     CHKNUM

; FRMNUMT — FRMNUM for a place that takes an integer: VT_INT kept.
FRMNUMT:
        jsr     FRMTYP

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
;
; Integers stay integers inside a formula (decision "Integers stay
; integers in expressions", as GW-BASIC 3.23's typed evaluator): an
; integer constant, % variable or integer function is VT_INT, and
; + - * \ MOD, unary minus, the relations and the logical operators work
; in 16 bits when both sides are integers; a side becomes a single (or
; double) only where the other is one. FRMEVL gives a single for an
; integer result (FRCFLT), so a statement that does not look for
; VT_INT never sees one; FRMTYP, for the places that take an integer
; (LET, subscripts, GETBYT, IF, RANDOMIZE, a function's argument),
; leaves it. Both return A = FAC (Z set for 0, or for an integer FRMTYP
; leaves, whatever).
; ----------------------------------------------------------------------------
FRMEVL:
        jsr     FRMTYP
        jsr     FRCFLT
        lda     FAC
        rts

FRMTYP:
        ldx     TXTPTR
        bne     L2C4E
        jsr     txt_prev        ; back onto the page before (text.s)
L2C4E:
        dec     TXTPTR
        ldx     #$00
        .byte   $24
FRMEVL1:
        pha
        phx
        lda     #$01
        jsr     CHKMEM
        jsr     FRM_ELEMENT
.if DIALECT = 5
        stz     ovf_mode        ; overflow messages print again (GW-
.endif                          ; BASIC's LPOPER clears FLGOVC here)
        stz     CPRTYP          ; (flags: CHRGOT sets them)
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
        bra     L2C65
L2C81:                          ; FLAG: C=0, A = the token - TOKEN_GREATER
        ldx     CPRTYP          ; when below the relations; C=1 above
        bne     FRM_RELATIONAL
        bcs     L2D02           ; above them: not an operator (no hop:
                                ; the end of most expressions)
        adc     #TOKEN_GREATER-TOKEN_PLUS
        bcc     L2D02           ; below +: not an operator (no hop)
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
        bcs     FRM_PERFORM1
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
        bne     FRM_PERFORM2
.endif

; ----------------------------------------------------------------------------
; FOUND ONE OR MORE RELATIONAL OPERATORS <,=,>
; ----------------------------------------------------------------------------
FRM_RELATIONAL:
        jsr     rel_type        ; C = the left operand is a string
        rol     a
        ldx     TXTPTR
        bne     L2CBB
        jsr     txt_prev        ; (keeps A)
L2CBB:
        dec     TXTPTR
        ldy     #MATH_REL
        sta     CPRTYP
        bne     FRM_PRECEDENCE_TEST
PREFNC:
        cmp     MATHTBL,y
.if DIALECT = 5
        bcc     chknum_left     ; the left operand of the next operator
        bcs     perform_stacked ; the stacked one's right operand (no hop)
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
@float: jsr     o3_setint       ; stacked as an integer (VT_INT)
@done:  ply
        pla
        rts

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
        lsr     a               ; FLAG: C = the left operand is a string
        sta     CPRMASK         ; (FRM_RELATIONAL's rol). Nothing below
                                ; changes C, and EXIT's rts goes to the
                                ; operator's routine: RELOPS's CHKVAL
                                ; tests the right operand against it.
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
        stz     ARGTYP
        bit     #$20            ; an integer (FRM_STACK1)
        beq     :+
        ldx     #VT_INT
        stx     ARGTYP
:
.if DOUBLES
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
        stz     VALTYP          ; (flags: CHRGET sets them)
L2D31:
        jsr     CHRGET
FRM_ELEMENT_GOT:                ; entry with the first character got and
        bcs     L2D39           ; VALTYP clear (CAT)
L2D36:                          ; a number the cruncher kept as typed: the
        ldx     #0              ; number reader gives its error (1E39,
.if DOUBLES                     ; &H10000 Overflow; &O8 Syntax error)
        jmp     FIN
.else
        jsr     FIN
        jsr     CHRGOT          ; no D exponents without doubles: 1D2
        cmp     #'D'            ; is a Syntax error, not 1 and D2
        beq     SYNERR          ; (decision "D exponents")
        rts
.endif
L2D39:
        beq     MOERR           ; the statement ends where an operand
.if DIALECT = 5                 ; should be (GW-BASIC's MOERR)
        cmp     #NAMPFX         ; a name (a raw letter is none: on to
        jeq     FRM_VARIABLE    ; PARCHK's Syntax error). Before L2D7C,
                                ; whose code range holds NAMPFX.
.else
        jsr     ISLETC
        jcs     FRM_VARIABLE
.endif
        cmp     #$2E
        beq     L2D36
        cmp     #'&'            ; &H, &O, & constants
.if DOUBLES
        beq     L2D36           ; (no D check there)
.else
        bne     :+
        ldx     #0
        jmp     FIN
:
.endif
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
; FLAG: entered with C=1, from every caller's cmp #'"' that matched (here,
; input.s's LINPUT/INPUT prompt, file.s): the string starts after it.
STRTXT:
        lda     TXTPTR          ; its 64 KB address (STRLT2)
        ldy     TXTPG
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
; el_tok — an element that is no number's code (L2D7C, past CONST_EL, so
; a constant pays nothing for it): a formula in parentheses, its "(" read
; here (faster than CHKOPN), else INPUT$ (the INPUT token, then "$", as
; GW-BASIC's EVAL reads it: inputs.s), else a Syntax error, as PARCHK's
; CHKOPN would give.
el_inp: cmp     #TOKEN_INPUT
        bne     SYNERR
        jmp     INPUTS_FN
el_tok:
        cmp     #'('
        bne     el_inp
        jsr     CHRGET
        bra     par_in
; (FRMTYP: an integer stays one, inside a formula and for a function)
PARCHK:
        jsr     CHKOPN
par_in: jsr     FRMTYP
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
; COMPARISON FOR EQUALITY (= OPERATOR)
; ALSO USED TO EVALUATE "NOT" FUNCTION
; ----------------------------------------------------------------------------
EQUOP:                          ; (not between the branches over PARCHK,
                                ; which it would put out of reach)
        jsr     AYINT
        lda     FAC_LAST
        eor     #$FF
        tay
        lda     FAC_LAST-1
        eor     #$FF
        jmp     GIVINT

; ----------------------------------------------------------------------------
MIN:
        ldy     #MATH_NEG
EQUL:
        pla
        pla
        jmp     L2CA4
; CHKEQ — SYNCHR for "=": LET, FOR, DEF SEG, DEF FN, LSET, MID$=, OPEN's
; LEN=.
CHKEQ:
        lda     #TOKEN_EQUAL
        bra     SYNCHR
; CHKEND — Syntax error unless the statement ends here (CHRGOT's Z=1).
; Returns CHRGOT's A and flags.
CHKEND:
        jsr     CHRGOT
        bne     SYNERR
        rts
; CHKMORE — at a ",": skipped, C=1, A and Z from the CHRGET after it.
; Else C=0, A and Z from CHRGOT. CLOSE, DEFINT.., ERASE.
CHKMORE:
        jsr     CHRGOT
        cmp     #','
        clc
        bne     :+
        jsr     CHRGET
        sec
:       rts
; ----------------------------------------------------------------------------
; ERR AND ERL: THE LAST ERROR'S NUMBER AND LINE (65535: A TYPED LINE)
; ----------------------------------------------------------------------------
ERR_FN:
        ldy     ERRNUM
        jsr     SNGFLT
        jmp     CHRGET
L2D7C:
        cmp     #OCTCON         ; a number in binary (defines.s), or a
        bcc     PARCHK          ; line number (IF ERL=100)
        cmp     #CON_LAST+1
        bcs     el_tok
; CONST_EL — the number whose code is A, at TXTPTR: into FAC, then
; CHRGET after its bytes.
CONST_EL:
        cmp     #SNGCON
        beq     @sng
.if DOUBLES
        cmp     #DBLCON
        beq     @sng
.endif
        ldx     #0              ; X: the high byte
        cmp     #INTCON
        beq     @two
        cmp     #DIGCON
        bcs     @digit
        cmp     #INT1CON
        beq     @one
; Its bytes follow the code; when they cross onto the next page, txt_pk
; reads them there (@far, text.s).
@two:   pha                     ; OCTCON, HEXCON, LINCON, INTCON
        ldy     TXTPTR
        cpy     #$FE
        bcs     @far2
        ldy     #1
        lda     (TXTPTR),y
        pha
        iny
        lda     (TXTPTR),y
        tax
        bra     @add
@far2:  ldy     #1
        jsr     txt_pk
        pha
        iny
        jsr     txt_pk
        tax
        bra     @add
@one:   pha
        ldy     #1
        jsr     txt_pk
        pha
@add:   jsr     ADDON           ; at the number's last byte
        ply                     ; Y = the low byte
        txa                     ; A = the high
        plx                     ; X = the code
        cpx     #LINCON
        beq     uint_el         ; 0 to 65529
@give:  jsr     GIVINT          ; -32768 to 32767, an integer
        jmp     CHRGET
@digit: sbc     #DIGCON         ; C=1: 0 to 9
        tay
        txa
        bra     @give
@sng:
        ldy     #4              ; its 4 bytes (a double's 8), packed: in
.if DOUBLES                     ; place, or copied to cst_b when they
        tax                     ; cross onto the next page
        cpx     #DBLCON         ; SNGCON or DBLCON
        bne     :+
        ldy     #BYTES_DBL
:
.endif
        tya
        clc
        adc     TXTPTR
        bcs     @far
        lda     TXTPTR
        ldy     TXTPTR+1
        inc     a               ; (no carry: on this page)
        bra     @load
@far:   jsr     txt_pk          ; Y down to 1
        sta     cst_b-1,y
        dey
        bne     @far
        lda     #<cst_b
        ldy     #>cst_b
@load:
.if DOUBLES
        cpx     #DBLCON
        bne     :+
        jsr     dload_fac
        ldy     #BYTES_DBL
        bra     @addon
:
.endif
        jsr     LOAD_FAC_FROM_YA
        ldy     #4
@addon: jsr     ADDON
        jmp     CHRGET
ERL_FN:
        lda     ERRLIN+1
        ldy     ERRLIN
uint_el:                        ; A,Y (high, low) as a number; CHRGET
        jsr     o3_uflt
        jmp     CHRGET

; ----------------------------------------------------------------------------
; A variable's value. A string's: its descriptor's 64 KB address in
; FAC_LAST-1 (string.s reads it). A number's: read in the frame PTRGET
; looked up last when it is on that page (lowtr_pg; LOWTR+1 its frame),
; else looked up (an array's element on a later page); an FN parameter
; (page 1, the stack) is read as it is. FLAG: so every way PTRGET
; returns here leaves (lowtr_pg, LOWTR+1) a page and its frame, with no
; lookup since: var_find, dialect 4's walk and find_array, and ARRAY
; (array.s), which looks the array's page up again after the subscripts
; or after MAKE_NEW_ARRAY. lowtr_pg is never 0 or 1.
FRM_VARIABLE:
        jsr     PTRGET
FRM_VARIABLE_CALL    = *-1
        ldx     VALTYP
        bne     var_str
        sta     FAC_LAST-1
        cpy     lowtr_pg
        bne     var_look
.if PAGER_TEST
        jsr     pgt_vchk        ; (pgtest.s: stops if it is not so)
.endif
        ldy     LOWTR+1         ; its frame
var_ny: sty     FAC_LAST        ; (Y,A a RAM address)
        ldx     VALTYP+1
        bpl     L2DC2
        ldy     #$01
        lda     (FAC_LAST-1),y
        tay
        lda     (FAC_LAST-1)
        jmp     GIVINT          ; an integer variable
L2DC2:
.if DOUBLES
        cpx     #VN_DBL
        jeq     dload_fac       ; a double variable
.endif
        jmp     LOAD_FAC_FROM_YA
var_look:
        cpy     #2              ; the stack's FN parameters as they are
        bcc     var_ny
        tya                     ; another page
        MAPR
        tay
        lda     FAC_LAST-1      ; (Y,A for the loads)
        bra     var_ny
var_str:
        sta     FAC_LAST-1
        sty     FAC_LAST
        stz     STRNG1+1        ; (FRMEVL1 and CAT, the callers, read no
        rts                     ; flags and no X from here)

; var_none — a name that is not there, in an expression (var.s
; NAMENOTFOUND, at FRM_VARIABLE's level): 0 of its type, or "", a
; descriptor in zero page whose length is 0 (LASTPT+1, always 0).
var_none:
        lda     VALTYP
        bne     :+
        lda     #<C_ZERO
        ldy     #>C_ZERO
        sta     FAC_LAST-1
        bra     var_ny
:       lda     #<(LASTPT+1)
        ldy     #0
        bra     var_str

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
        plx
        lda     FAC_LAST
        pha
        lda     FAC_LAST-1
        pha
        phx
        jsr     GETBYT
        ply
        phx
        bra     L2DF4
L2DEF:
        jsr     PARCHK
        pla
        tay
L2DF4:
        ; The argument's type is checked before the function runs: a
        ; string goes only to FRE and POS (any argument, as GW-BASIC
        ; 3.23), LEN to ASC and CVI to CVD (which check it themselves),
        ; else Type mismatch (SQR("X")).
        bit     VALTYP
        bpl     @argok
        cpy     #<(TOKEN_FRE*2)
        bcc     @argtm
        cpy     #<(TOKEN_POS*2+1)
        bcc     @argok
        cpy     #<(TOKEN_LEN*2)
        bcc     @argtm
        cpy     #<(TOKEN_ASC*2+1)
        bcc     @argok
        cpy     #<(TOKEN_CVI*2)
        bcc     @argtm
        cpy     #<(TOKEN_CVD*2+1)
        bcc     @argok
@argtm: jmp     CHKNUM          ; (a string: Type mismatch)
@argok:
        ; An integer argument: CDBL up to MKS$, which work on a float,
        ; get it as a single; INT, ABS, FIX and the rest from SGN take
        ; the integer (SGN, CINT, FRE, POS and those that want a whole
        ; number: AYINT, FRCINT, GETADR and CONINT take it as it is).
        lda     VALTYP
        cmp     #VT_INT
        bne     @numtyp
        cpy     #<(TOKEN_CDBL*2)
        bcc     @int
        cpy     #<(TOKEN_SGN*2)
        bcs     @int
        phy
        jsr     FRCFLT
        ply
@int:
.if DOUBLES
        bra     @keep
.endif
@numtyp:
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
        ; The function is called, and returns here. Its argument's type
        ; was checked above and a number function gives a number, so its
        ; result is not checked again (it was a jmp CHKNUM, batch F). A
        ; string function may still drop this return (pla, pla:
        ; SUBSTRING_SETUP for LEFT$, RIGHT$ and MID$) and go straight
        ; back to UNARY's caller; nothing there reads the flags or the
        ; registers this rts leaves (FRMEVL1 and CAT set them first).
        ; It is entered with X = Y = the function's offset, A and the
        ; flags as plx leaves them: no function reads them.
        jsr     o3_unfn
        rts
o3_unfn:
        phy
unary_self:             ; A: the character after the name, kept; the
        plx             ; stack: the function's offset
        jmp     (UNFNC-TOKEN_FN1-TOKEN_FN1+$100,x)

; ----------------------------------------------------------------------------
; STACK (FAC)
; THREE ENTRY POINTS:
;     1, FROM FRMEVL
;     2, FROM "STEP"
;     3, FROM "FOR"
; ----------------------------------------------------------------------------
FRM_STACK1:
        ldx     MATHTBL,y       ; X: the precedence, which FRM_RECURSE's
                                ; FRMEVL1 pushes
        ; An integer: its 16 bits where a single's last two bytes go, not
        ; rounded (FRM_STACK2 skips ROUND_FAC for it), and the sign byte
        ; $20, which FRM_PERFORM2 takes for VT_INT (a number's sign byte
        ; has bit 5 clear, so it is never $20; nor is STEP's 0, 1, 2 or
        ; $FF). The two bytes under them are FAC+1 and FAC, which nothing
        ; reads.
        lda     VALTYP
        cmp     #VT_INT
        bne     @num
        lda     #$20
        bra     FRM_STACK2
@num:
.if DOUBLES
        ; A double's low bytes go first, under the sign and the single's
        ; bytes FRM_STACK2 and FRM_STACK3 push (FOR pushes only singles),
        ; and the sign byte has bit 6 set for it: a single takes no more
        ; room than in the S builds. FRM_PERFORM2 takes them back to ARG
        ; and ARGTYP.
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
        lda     FACSIGN
        and     #$9F
        ora     #$40
        tay
        bra     o3_stk2
@sng:   lda     FACSIGN
        and     #$9F
.else
        lda     FACSIGN
        and     #$DF
.endif

; ----------------------------------------------------------------------------
; ENTER HERE FROM "STEP", TO PUSH STEP SIGN AND VALUE
; ----------------------------------------------------------------------------
FRM_STACK2:
        tay
        pla
        sta     INDEX
        pla
        sta     INDEX+1
o3_stk2:                        ; Y: the sign byte; INDEX: the return - 1
        inc     INDEX
        bne     LEB69
        inc     INDEX+1
LEB69:
        phy
        cpy     #$20            ; an integer (FRM_STACK1): not rounded
        beq     o3_stk3

; ----------------------------------------------------------------------------
; ENTER HERE FROM "FOR", WITH (INDEX) = STEP,
; TO PUSH INITIAL VALUE OF "FOR" VARIABLE
; ----------------------------------------------------------------------------
FRM_STACK3:
        jsr     ROUND_FAC
o3_stk3:
        lda     FAC+3
        pha
        lda     FAC+2
        pha
        lda     FAC+1
        pha
        lda     FAC
        pha
        jmp     (INDEX)
; ----------------------------------------------------------------------------
; AND, OR, XOR, EQV, IMP: 16-bit signed, as the Altair 4.0 manual has
; them ("convert their arguments into sixteen bit, signed, two's
; complement integers"; out of range: ILLEGAL FUNCTION CALL in dialect
; 4, AYINT; Overflow in dialect 5, GW-BASIC's FRCINT). IMP is
; NOT(A AND NOT B), as GW-BASIC's DANDOR (GWEVAL.ASM 1064-1106).
; ----------------------------------------------------------------------------
; One routine for the five (self-modifying): the result is
; (left EOR P) op right, 16 bits, where op is AND, ORA or EOR and P is 0,
; or $FFFF for EQV (NOT(A XOR B) = (NOT A) XOR B) and IMP ((NOT A) OR B).
; Each entry loads X: the op's opcode (zp form), bit 7 set for P = $FFFF;
; the next entry's ldx is skipped as a BIT abs operand (reading RAM at
; $xxA2, no I/O).
TAND:
        ldx     #$25            ; AND zp
        .byte   $2C
OR:
        ldx     #$05            ; ORA zp
        .byte   $2C
XOR_OP:
        ldx     #$45            ; EOR zp
        .byte   $2C
EQV_OP:
        ldx     #$45|$80        ; NOT, EOR zp
        .byte   $2C
IMP_OP:
        ldx     #$05|$80        ; NOT, ORA zp
        phx
        jsr     AYINT           ; the right operand (FAC); the left (ARG)
        pla                     ; is an integer since int_left
        ldx     #$00
        asl     a               ; C: NOT the left one first
        bcc     :+
        dex
:       stx     EOLPNTR         ; P
        lsr     a
        sta     @lo             ; the op
        sta     @hi
        lda     ARG_LAST
        eor     EOLPNTR
@lo:    and     z:FAC_LAST      ; (patched)
        tay
        lda     ARG_LAST-1
        eor     EOLPNTR
@hi:    and     z:FAC_LAST-1    ; (patched)
        jmp     GIVINT

; ----------------------------------------------------------------------------
; \ AND MOD: integer division of the operands made integers as CINT
; does (Overflow out of range; dialect 4 floors, dialect 5 rounds, as
; GW-BASIC's FRCINT). The quotient is truncated (Altair 4.0 manual: A\B
; = FIX(INT(A)/INT(B))); the remainder has the dividend's sign
; (A MOD B = A-B*(A\B); GW-BASIC's IDIV and IMOD, MATH1.ASM 2487-2520,
; 2774-2806). The result is an integer, except -32768\-1, which is 32768,
; a single, as GW-BASIC's IDIV gives.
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
        lda     ARG_LAST-1      ; the dividend, an integer since int_left
        sta     INDEX+1
        sta     DEST            ; its sign
        eor     RESULT+1
        sta     DEST+1          ; the quotient's sign
        lda     ARG_LAST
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
        stz     VALTYP          ; a single
        jmp     fp_saturate
.else
        jmp     ERROR
.endif
@nonzero:
        ldx     #INDEX          ; sizes
        jsr     iabs
        ldx     #RESULT
        jsr     iabs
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
@float: bit     DEST+1
        bmi     @neg
        cmp     #$80
        jcc     GIVINT          ; (no hop: the usual result)
        jmp     o3_uflt         ; 32768 (-32768\-1): a single
@neg:   jsr     o3_neg          ; 32768 at most: an integer
        jmp     GIVINT
; o3_neg — A (high), Y (low) negated, 16 bits; N and Z from the high
; byte (imul tests them). X kept, no memory used.
o3_neg: pha
        tya
        eor     #$FF
        clc
        adc     #$01
        tay
        pla
        eor     #$FF
        adc     #$00
        rts
; ----------------------------------------------------------------------------
; + - * / ^: the operators' entries in MATHTBL (token.s). The left operand
; is ARG (its VALTYP in ARGTYP), the right FAC. Two integers are added,
; subtracted and multiplied as integers, and the result is an integer
; when it fits in -32768 to 32767; when it does not, the two are made
; singles and it is worked out as singles, as GW-BASIC's IADD, ISUB and
; IMULT do (MATH1.ASM 2440-2486): 32767+1 is the single 32768 (GW-BASIC
; 3.23's ISUB stops with Overflow for 0-(-32768), a slip in its -32768
; case; here it is 32768, as 0+32768 and -1*-32768 are there). / and ^
; always work on floats (GW-BASIC's INTDIV and EXPSTK): 7/2 is 3.5. A
; double on either side makes both doubles (D builds), else an integer
; side is made a single.
; ----------------------------------------------------------------------------
op_add:
        jsr     int_both
        bcc     @flt
        clc
        lda     ARG_LAST
        adc     FAC_LAST
        tay
        lda     ARG_LAST-1
        adc     FAC_LAST-1
        bvc     op_int
@flt:   jsr     op_flt
.if DOUBLES
        jcc     FADDT
        jsr     dadd
        bra     op_done
.else
        jmp     FADDT
.endif
op_sub:
        jsr     int_both
        bcc     @flt
        sec
        lda     ARG_LAST
        sbc     FAC_LAST
        tay
        lda     ARG_LAST-1
        sbc     FAC_LAST-1
        bvc     op_int
@flt:   jsr     op_flt
.if DOUBLES
        jcc     FSUBT
        jsr     dsub
        bra     op_done
.else
        jmp     FSUBT
.endif
op_int: jmp     GIVINT
op_mul:
        jsr     int_both
        bcc     @flt
        jsr     imul
        bcc     op_int
@flt:   jsr     op_flt
.if DOUBLES
        jcc     FMULTT
        jsr     dmul
        bra     op_done
.else
        jmp     FMULTT
.endif
op_div:
        jsr     op_flt
.if DOUBLES
        jcc     FDIVT
        jsr     ddiv
op_done:
        lda     #VT_DBL
        sta     VALTYP
        rts
.else
        jmp     FDIVT
.endif
; ^ as /: in doubles when either side is one (decision "Maths functions
; in double precision"), FPWRT working in VALTYP's precision.
op_pwr:
        jsr     op_flt
        lda     FAC             ; FLAG: Z from FAC for FPWRT's jeq EXP
        jmp     FPWRT           ; (mathfn.s)

; ----------------------------------------------------------------------------
; PERFORM RELATIONAL OPERATIONS
; ----------------------------------------------------------------------------
RELOPS:
        jsr     CHKVAL          ; FLAG: C from FRM_PERFORM2's lsr (the
        bcs     STRCMP          ; left operand is a string); C kept
        jsr     int_both
        bcc     @flt
        sec                     ; two integers: A = 1, 0 or $FF as ARG
        lda     ARG_LAST        ; is less than, equal to or more than FAC
        sbc     FAC_LAST
        sta     INDEX
        lda     ARG_LAST-1
        sbc     FAC_LAST-1
        bvs     @v
        bmi     @lt
        ora     INDEX
        beq     @cmp
@gt:    lda     #$FF            ; (C is no matter: NUMCMP sets it)
        bra     @cmp
@v:     bmi     @gt             ; overflowed: the sign is the other way
@lt:    lda     #$01
@cmp:   tax
        bra     NUMCMP
@flt:   jsr     op_flt
.if DOUBLES
        bcc     :+
        jsr     dcmp            ; either a double: compared as doubles
        bra     @cmp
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
        bra     NUMCMP

; ----------------------------------------------------------------------------
; STRING COMPARISON
; ----------------------------------------------------------------------------
; Both strings are freed once they are compared (a free may slide its
; page's newer strings: gc.s sp_free): the second first, the later
; temporary (fr_dsc and in_x, string.s).
STRCMP:
        stz     VALTYP
        dec     CPRTYP
        jsr     FREFAK
        sta     FAC
        stx     FAC+1
        sty     FAC+2
        lda     ARG_LAST-1
        ldy     ARG_LAST
        sta     in_x
        sty     in_x+1
        jsr     dsc_get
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
        stx     sc_n            ; the shorter's length: the bytes compared
        lda     ARG_LAST-1      ; (string.s str_cmp: both strings are in
        sta     sc_a            ; the 64 KB, and either may cross a page)
        lda     ARG_LAST
        sta     sc_a+1
        lda     FAC+1
        sta     sc_b
        lda     FAC+2
        sta     sc_b+1
        jsr     str_cmp
        php
        jsr     fr_late
        lda     in_x
        ldy     in_x+1
        jsr     FRETMP
        plp
        bne     L2E84
        ldx     FACSIGN
        bra     NUMCMP
L2E84:
        ldx     #$FF
        bcs     CMPDONE         ; (C=1 with X=$FF, as NUMCMP's cpx sets)
        ldx     #$01
; NUMCMP: X = 1, 0 or $FF as ARG is less than, equal to or more than FAC.
; CMPDONE rotates C into bit 0, the ">" bit of CPRMASK: the cpx makes
; C=1 exactly when X=$FF, whatever C the caller had. (It used to be the
; caller's C, which RELOPS's integer compare left 0 for ARG >= 0 and FAC
; < 0, so 1>-1, A%<>B% and A%>=B% came out false.)
NUMCMP:
        cpx     #$FF
CMPDONE:
        inx
        txa
        rol     a
        and     CPRMASK
        beq     L2E99
        lda     #$FF
L2E99:
        tay                     ; -1 or 0, an integer
        jmp     GIVINT
