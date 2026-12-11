.segment "CODE"

MANTISSA_BYTES     := BYTES_FP - 1

; ----------------------------------------------------------------------------
; ADD 0.5 TO FAC
; ----------------------------------------------------------------------------
FADDH:
        lda     #<CON_HALF
        ldy     #>CON_HALF
        jmp     FADD

; ----------------------------------------------------------------------------
; FAC = (Y,A) - FAC
; ----------------------------------------------------------------------------
FSUB:
        jsr     LOAD_ARG_FROM_YA

; ----------------------------------------------------------------------------
; FAC = ARG - FAC
; ----------------------------------------------------------------------------
FSUBT:
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN
        eor     ARGSIGN
        sta     SGNCPR
        lda     FAC
        jmp     FADDT

; ----------------------------------------------------------------------------
; SHIFT SMALLER ARGUMENT MORE THAN 7 BITS
; ----------------------------------------------------------------------------
FADD1:
        jsr     SHIFT_RIGHT
        bcc     FADD3

; ----------------------------------------------------------------------------
; FAC = (Y,A) + FAC
; ----------------------------------------------------------------------------
FADD:
        jsr     LOAD_ARG_FROM_YA

; ----------------------------------------------------------------------------
; FAC = ARG + FAC
; ----------------------------------------------------------------------------
FADDT:
        bne     L365B
        jmp     COPY_ARG_TO_FAC
L365B:
        ldx     FACEXTENSION
        stx     ARGEXTENSION
        ldx     #ARG
        lda     ARG
FADD2:
        tay
        beq     RTS3
        sec
        sbc     FAC
        beq     FADD3
        bcc     L367F
        sty     FAC
        ldy     ARGSIGN
        sty     FACSIGN
        eor     #$FF
        adc     #$00
        ldy     #$00
        sty     ARGEXTENSION
        ldx     #FAC
        bne     L3683
L367F:
        ldy     #$00
        sty     FACEXTENSION
L3683:
        cmp     #$F9
        bmi     FADD1
        tay
        lda     FACEXTENSION
        lsr     1,x
        jsr     SHIFT_RIGHT4
FADD3:
        bit     SGNCPR
        bpl     FADD4
        ldy     #FAC
        cpx     #ARG
        beq     L369B
        ldy     #ARG
L369B:
        sec
        eor     #$FF
        adc     ARGEXTENSION
        sta     FACEXTENSION
        lda     3,y
        sbc     3,x
        sta     FAC+3
        lda     2,y
        sbc     2,x
        sta     FAC+2
        lda     1,y
        sbc     1,x
        sta     FAC+1

; ----------------------------------------------------------------------------
; NORMALIZE VALUE IN FAC
; ----------------------------------------------------------------------------
NORMALIZE_FAC1:
        bcs     NORMALIZE_FAC2
        jsr     COMPLEMENT_FAC
NORMALIZE_FAC2:
        ldy     #$00
        tya
        clc
L36C7:
        ldx     FAC+1
        bne     NORMALIZE_FAC4
        ldx     FAC+2
        stx     FAC+1
        ldx     FAC+3
        stx     FAC+2
        ldx     FACEXTENSION
        stx     FAC+3
        sty     FACEXTENSION
        adc     #$08
        cmp     #(MANTISSA_BYTES+1)*8
        bne     L36C7

; ----------------------------------------------------------------------------
; SET FAC = 0
; (ONLY NECESSARY TO ZERO EXPONENT AND SIGN CELLS)
; ----------------------------------------------------------------------------
ZERO_FAC:
        lda     #$00
STA_IN_FAC_SIGN_AND_EXP:
        sta     FAC
STA_IN_FAC_SIGN:
        sta     FACSIGN
        rts

; ----------------------------------------------------------------------------
; ADD MANTISSAS OF FAC AND ARG INTO FAC
; ----------------------------------------------------------------------------
FADD4:
        adc     ARGEXTENSION
        sta     FACEXTENSION
        lda     FAC+3
        adc     ARG+3
        sta     FAC+3
        lda     FAC+2
        adc     ARG+2
        sta     FAC+2
        lda     FAC+1
        adc     ARG+1
        sta     FAC+1
        jmp     NORMALIZE_FAC5

; ----------------------------------------------------------------------------
; FINISH NORMALIZING FAC
; ----------------------------------------------------------------------------
NORMALIZE_FAC3:
        adc     #$01
        asl     FACEXTENSION
        rol     FAC+3
        rol     FAC+2
        rol     FAC+1
NORMALIZE_FAC4:
        bpl     NORMALIZE_FAC3
        sec
        sbc     FAC
        bcs     ZERO_FAC
        eor     #$FF
        adc     #$01
        sta     FAC
NORMALIZE_FAC5:
        bcc     L3764
NORMALIZE_FAC6:
        inc     FAC
        beq     OVERFLOW
        ror     FAC+1
        ror     FAC+2
        ror     FAC+3
        ror     FACEXTENSION
L3764:
        rts

; ----------------------------------------------------------------------------
; 2'S COMPLEMENT OF FAC
; ----------------------------------------------------------------------------
COMPLEMENT_FAC:
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN

; ----------------------------------------------------------------------------
; 2'S COMPLEMENT OF FAC MANTISSA ONLY
; ----------------------------------------------------------------------------
COMPLEMENT_FAC_MANTISSA:
        lda     FAC+1
        eor     #$FF
        sta     FAC+1
        lda     FAC+2
        eor     #$FF
        sta     FAC+2
        lda     FAC+3
        eor     #$FF
        sta     FAC+3
        lda     FACEXTENSION
        eor     #$FF
        sta     FACEXTENSION
        inc     FACEXTENSION
        bne     RTS12

; ----------------------------------------------------------------------------
; INCREMENT FAC MANTISSA
; ----------------------------------------------------------------------------
INCREMENT_FAC_MANTISSA:
        inc     FAC+3
        bne     RTS12
        inc     FAC+2
        bne     RTS12
        inc     FAC+1
RTS12:
        rts
; ----------------------------------------------------------------------------
; OVERFLOW: reached where an rts goes back to whoever asked for the
; arithmetic (JOVP has dropped a level where there is one).
; Armed by keyboard INPUT's first pass around FIN (input.s inp_check):
; unless ON ERROR is set, print "Overflow" (dialect 4:
; OVERFLOW) on a line of its own, drop FIN's frames and go to RESPERR,
; which asks again with ?Redo from start, as GW-BASIC's CKOVER
; (GWEVAL.ASM 844-852, GWMAIN.ASM 2830-2833). With ON ERROR set it is
; trapped. Not armed: dialect 4, an error, as Altair BASIC had it.
; Dialect 5, as GW-BASIC's OVFLS: an error if ON ERROR is set, else
; print "Overflow" and go on with the largest number of the right sign.
; X, Y and INDEX are kept: ROUND_FAC's callers need them.
; ----------------------------------------------------------------------------
OVERFLOW:
.if DIALECT = 5
        phx
        phy
        ldx     #ERR_OVERFLOW
        jsr     fp_report
.else
        ldx     #ERR_OVERFLOW
        lda     input_fin_sp
        beq     @error
        lda     TRAPPTR+1       ; ON ERROR: trapped (ERROR disarms it)
        bne     @error
        lda     #<QT_INPUT_OVERFLOW
        ldy     #>QT_INPUT_OVERFLOW
        jsr     STROUT
.endif
        lda     input_fin_sp
        beq     @error
        tax
        txs
        stz     input_fin_sp
.if DIALECT = 5
        stz     ovf_mode
.endif
        jmp     RESPERR
@error:
.if DIALECT = 5
        jsr     fp_saturate
        ply
        plx
        rts
.else
        jmp     ERROR
QT_INPUT_OVERFLOW:
        .byte   "OVERFLOW",$0D,$0A,$00
.endif

.if DIALECT = 5
; ----------------------------------------------------------------------------
; fp_report — GW-BASIC's DV010 for error X (overflow or division by
; zero): with ON ERROR set, raise the error; else print the words on the
; terminal, once only when ovf_mode asks for that, and return.
; ----------------------------------------------------------------------------
fp_report:
        lda     TRAPPTR+1
        beq     :+
        jmp     ERROR
:       lda     ovf_mode
        cmp     #$02
        beq     @done           ; printed once already
        lsr     a
        bcc     :+
        lda     #$02            ; once-only: no more after this one
        sta     ovf_mode
:       lda     INDEX
        pha
        lda     INDEX+1
        pha
        lda     out_fd          ; to the terminal, even in PRINT #
        pha
        lda     POSX
        pha
        lda     tty_fd
        sta     out_fd
        jsr     err_words
        jsr     CRDO
        pla
        tax                     ; POSX of the redirected output
        pla
        sta     out_fd
        cmp     tty_fd
        beq     :+              ; not redirected: CRDO set POSX
        stx     POSX
        stz     tty_posx        ; the terminal is at a new line
:       pla
        sta     INDEX+1
        pla
        sta     INDEX
@done:
        rts

; ----------------------------------------------------------------------------
; fp_saturate — FAC = the largest number, sign as FACSIGN (GW-BASIC's
; DOINF: "machine infinity").
; ----------------------------------------------------------------------------
fp_saturate:
        lda     #$FF
        sta     FAC
        sta     FAC+1
        sta     FAC+2
        sta     FAC+3
        stz     FACEXTENSION
        rts
.endif

; ----------------------------------------------------------------------------
; SHIFT 1,X THRU 3,X RIGHT
; (A) = NEGATIVE OF SHIFT COUNT
; (X) = POINTER TO BYTES TO BE SHIFTED
;
; RETURN WITH (Y)=0, CARRY=0, EXTENSION BITS IN A-REG
; ----------------------------------------------------------------------------
SHIFT_RIGHT1:
        ldx     #RESULT-1
SHIFT_RIGHT2:
        ldy     3,x
        sty     FACEXTENSION
        ldy     2,x
        sty     3,x
        ldy     1,x
        sty     2,x
        ldy     SHIFTSIGNEXT
        sty     1,x

; ----------------------------------------------------------------------------
; MAIN ENTRY TO RIGHT SHIFT SUBROUTINE
; ----------------------------------------------------------------------------
SHIFT_RIGHT:
        adc     #$08
        bmi     SHIFT_RIGHT2
        beq     SHIFT_RIGHT2
        sbc     #$08
        tay
        lda     FACEXTENSION
        bcs     SHIFT_RIGHT5
LB588:
        asl     1,x
        bcc     LB58E
        inc     1,x
LB58E:
        ror     1,x
        ror     1,x

; ----------------------------------------------------------------------------
; ENTER HERE FOR SHORT SHIFTS WITH NO SIGN EXTENSION
; ----------------------------------------------------------------------------
SHIFT_RIGHT4:
        ror     2,x
        ror     3,x
        ror     a
        iny
        bne     LB588
SHIFT_RIGHT5:
        clc
        rts

; ----------------------------------------------------------------------------
CON_ONE:
        .byte   $81,$00,$00,$00
POLY_LOG:
        .byte   $02
        .byte   $80,$19,$56,$62
        .byte   $80,$76,$22,$F3
        .byte   $82,$38,$AA,$40
CON_SQR_HALF:
        .byte   $80,$35,$04,$F3
CON_SQR_TWO:
        .byte   $81,$35,$04,$F3
CON_NEG_HALF:
        .byte   $80,$80,$00,$00
CON_LOG_TWO:
        .byte   $80,$31,$72,$18

; ----------------------------------------------------------------------------
; "LOG" FUNCTION
; ----------------------------------------------------------------------------
LOG:
        jsr     SIGN
        beq     GIQ
        bpl     LOG2
GIQ:
        jmp     IQERR
LOG2:
        lda     FAC
        sbc     #$7F
        pha
        lda     #$80
        sta     FAC
        lda     #<CON_SQR_HALF
        ldy     #>CON_SQR_HALF
        jsr     FADD
        lda     #<CON_SQR_TWO
        ldy     #>CON_SQR_TWO
        jsr     FDIV
        lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     FSUB
        lda     #<POLY_LOG
        ldy     #>POLY_LOG
        jsr     POLYNOMIAL_ODD
        lda     #<CON_NEG_HALF
        ldy     #>CON_NEG_HALF
        jsr     FADD
        pla
        jsr     ADDACC
        lda     #<CON_LOG_TWO
        ldy     #>CON_LOG_TWO

; ----------------------------------------------------------------------------
; FAC = (Y,A) * FAC
; ----------------------------------------------------------------------------
FMULT:
        jsr     LOAD_ARG_FROM_YA

; ----------------------------------------------------------------------------
; FAC = ARG * FAC
; ----------------------------------------------------------------------------
FMULTT:
        jeq     L3903
        jsr     ADD_EXPONENTS
        lda     #$00
        sta     RESULT
        sta     RESULT+1
        sta     RESULT+2
        lda     FACEXTENSION
        jsr     MULTIPLY1
        lda     FAC+3
        jsr     MULTIPLY1
        lda     FAC+2
        jsr     MULTIPLY1
        lda     FAC+1
        jsr     MULTIPLY2
        jmp     COPY_RESULT_INTO_FAC

; ----------------------------------------------------------------------------
; MULTIPLY ARG BY (A) INTO RESULT
; ----------------------------------------------------------------------------
MULTIPLY1:
        bne     MULTIPLY2
        jmp     SHIFT_RIGHT1
MULTIPLY2:
        lsr     a
        ora     #$80
L38A7:
        tay
        bcc     L38C3
        clc
        lda     RESULT+2
        adc     ARG+3
        sta     RESULT+2
        lda     RESULT+1
        adc     ARG+2
        sta     RESULT+1
        lda     RESULT
        adc     ARG+1
        sta     RESULT
L38C3:
        ror     RESULT
        ror     RESULT+1
        ror     RESULT+2
        ror     FACEXTENSION
        tya
        lsr     a
        bne     L38A7
L3903:
        rts

; ----------------------------------------------------------------------------
; UNPACK NUMBER AT (Y,A) INTO ARG
; ----------------------------------------------------------------------------
LOAD_ARG_FROM_YA:
        sta     INDEX
        sty     INDEX+1
        ldy     #BYTES_FP-1
        lda     (INDEX),y
        sta     ARG+3
        dey
        lda     (INDEX),y
        sta     ARG+2
        dey
        lda     (INDEX),y
        sta     ARGSIGN
        eor     FACSIGN
        sta     SGNCPR
        lda     ARGSIGN
        ora     #$80
        sta     ARG+1
        dey
        lda     (INDEX),y
        sta     ARG
        lda     FAC
        rts

; ----------------------------------------------------------------------------
; ADD EXPONENTS OF ARG AND FAC
; (CALLED BY FMULT AND FDIV)
;
; ALSO CHECK FOR OVERFLOW, AND SET RESULT SIGN
; ----------------------------------------------------------------------------
ADD_EXPONENTS:
        lda     ARG
ADD_EXPONENTS1:
        beq     ZERO
        clc
        adc     FAC
        bcc     L393C
        bmi     JOVS
        clc
        .byte   $2C
L393C:
        bpl     ZERO
        adc     #$80
        sta     FAC
        bne     L3947
        jmp     STA_IN_FAC_SIGN
L3947:
        lda     SGNCPR
        sta     FACSIGN
        rts

; ----------------------------------------------------------------------------
; IF (FAC) IS POSITIVE, GIVE "OVERFLOW" ERROR
; IF (FAC) IS NEGATIVE, SET FAC=0, POP ONE RETURN, AND RTS
; CALLED FROM "EXP" FUNCTION
; ----------------------------------------------------------------------------
OUTOFRNG:
        lda     FACSIGN
        eor     #$FF
        bmi     JOVP

; ----------------------------------------------------------------------------
; POP RETURN ADDRESS AND SET FAC=0
; ----------------------------------------------------------------------------
ZERO:
        pla
        pla
        jmp     ZERO_FAC
; Overflow in ADD_EXPONENTS: the sign is SGNCPR's. It and OUTOFRNG are
; called by FMULT, FDIV and EXP: drop that return, so OVERFLOW returns
; from FMULT, FDIV or EXP.
JOVS:
        lda     SGNCPR
        sta     FACSIGN
JOVP:
        pla
        pla
JOV:
        jmp     OVERFLOW

; ----------------------------------------------------------------------------
; MULTIPLY FAC BY 10
; ----------------------------------------------------------------------------
MUL10:
        jsr     COPY_FAC_TO_ARG_ROUNDED
        tax
        beq     L3970
        clc
        adc     #$02
        bcs     JOV
LD9BF:
        ldx     #$00
        stx     SGNCPR
        jsr     FADD2
        inc     FAC
        beq     JOV
L3970:
        rts

; ----------------------------------------------------------------------------
CONTEN:
        .byte   $84,$20,$00,$00

; ----------------------------------------------------------------------------
; DIVIDE FAC BY 10
; ----------------------------------------------------------------------------
DIV10:
        jsr     COPY_FAC_TO_ARG_ROUNDED
        lda     #<CONTEN
        ldy     #>CONTEN
        ldx     #$00

; ----------------------------------------------------------------------------
; FAC = ARG / (Y,A)
; ----------------------------------------------------------------------------
DIV:
        stx     SGNCPR
        jsr     LOAD_FAC_FROM_YA
        jmp     FDIVT

; ----------------------------------------------------------------------------
; FAC = (Y,A) / FAC
; ----------------------------------------------------------------------------
FDIV:
        jsr     LOAD_ARG_FROM_YA

; ----------------------------------------------------------------------------
; FAC = ARG / FAC
; ----------------------------------------------------------------------------
FDIVT:
        beq     L3A02
        jsr     ROUND_FAC
        lda     #$00
        sec
        sbc     FAC
        sta     FAC
        jsr     ADD_EXPONENTS
        inc     FAC
        beq     JOV
        ldx     #<-MANTISSA_BYTES
        lda     #$01
L39A1:
        ldy     ARG+1
        cpy     FAC+1
        bne     L39B7
        ldy     ARG+2
        cpy     FAC+2
        bne     L39B7
        ldy     ARG+3
        cpy     FAC+3
L39B7:
        php
        rol     a
        bcc     L39C4
        inx
        sta     RESULT_LAST-1,x
        beq     L39F2
        bpl     L39F6
        lda     #$01
L39C4:
        plp
        bcs     L39D5
L39C7:
        asl     ARG_LAST
        rol     ARG+2
        rol     ARG+1
        bcs     L39B7
        bmi     L39A1
        bpl     L39B7
L39D5:
        tay
        lda     ARG+3
        sbc     FAC+3
        sta     ARG+3
        lda     ARG+2
        sbc     FAC+2
        sta     ARG+2
        lda     ARG+1
        sbc     FAC+1
        sta     ARG+1
        tya
        jmp     L39C7
L39F2:
        lda     #$40
        bne     L39C4
L39F6:
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        sta     FACEXTENSION
        plp
        jmp     COPY_RESULT_INTO_FAC
; Division by zero. Dialect 5, as GW-BASIC's DIV0S: an error if ON ERROR
; is set, else print "Division by zero" and go on with the largest
; number, sign as the dividend's.
L3A02:
        ldx     #ERR_ZERODIV
.if DIALECT = 5
        jsr     fp_report
        lda     ARGSIGN
        sta     FACSIGN
        jmp     fp_saturate
.else
        jmp     ERROR
.endif

; ----------------------------------------------------------------------------
; COPY RESULT INTO FAC MANTISSA, AND NORMALIZE
; ----------------------------------------------------------------------------
COPY_RESULT_INTO_FAC:
        lda     RESULT
        sta     FAC+1
        lda     RESULT+1
        sta     FAC+2
        lda     RESULT+2
        sta     FAC+3
        jmp     NORMALIZE_FAC2

; ----------------------------------------------------------------------------
; UNPACK (Y,A) INTO FAC
; ----------------------------------------------------------------------------
LOAD_FAC_FROM_YA:
        sta     INDEX
        sty     INDEX+1
        ldy     #MANTISSA_BYTES
        lda     (INDEX),y
        sta     FAC+3
        dey
        lda     (INDEX),y
        sta     FAC+2
        dey
        lda     (INDEX),y
        sta     FACSIGN
        ora     #$80
        sta     FAC+1
        dey
        lda     (INDEX),y
        sta     FAC
        sty     FACEXTENSION
        rts

; ----------------------------------------------------------------------------
; ROUND FAC, STORE IN TEMP2
; ----------------------------------------------------------------------------
STORE_FAC_IN_TEMP2_ROUNDED:
        ldx     #TEMP2
        .byte   $2C

; ----------------------------------------------------------------------------
; ROUND FAC, STORE IN TEMP1
; ----------------------------------------------------------------------------
STORE_FAC_IN_TEMP1_ROUNDED:
        ldx     #TEMP1X
        ldy     #$00
        beq     STORE_FAC_AT_YX_ROUNDED

; ----------------------------------------------------------------------------
; ROUND FAC, AND STORE WHERE FORPNT POINTS
; ----------------------------------------------------------------------------
SETFOR:
        ldx     FORPNT
        ldy     FORPNT+1

; ----------------------------------------------------------------------------
; ROUND FAC, AND STORE AT (Y,X)
; ----------------------------------------------------------------------------
STORE_FAC_AT_YX_ROUNDED:
        jsr     ROUND_FAC
        stx     INDEX
        sty     INDEX+1
        ldy     #MANTISSA_BYTES
        lda     FAC+3
        sta     (INDEX),y
        dey
        lda     FAC+2
        sta     (INDEX),y
        dey
        lda     FACSIGN
        ora     #$7F
        and     FAC+1
        sta     (INDEX),y
        dey
        lda     FAC
        sta     (INDEX),y
        sty     FACEXTENSION
        rts

; ----------------------------------------------------------------------------
; COPY ARG INTO FAC
; ----------------------------------------------------------------------------
COPY_ARG_TO_FAC:
        lda     ARGSIGN
MFA:
        sta     FACSIGN
        ldx     #BYTES_FP
L3A7A:
        lda     SHIFTSIGNEXT,x
        sta     EXPSGN,x
        dex
        bne     L3A7A
        stx     FACEXTENSION
        rts

; ----------------------------------------------------------------------------
; ROUND FAC AND COPY TO ARG
; ----------------------------------------------------------------------------
COPY_FAC_TO_ARG_ROUNDED:
        jsr     ROUND_FAC
MAF:
        ldx     #BYTES_FP+1
L3A89:
        lda     EXPSGN,x
        sta     SHIFTSIGNEXT,x
        dex
        bne     L3A89
        stx     FACEXTENSION
RTS14:
        rts

; ----------------------------------------------------------------------------
; ROUND FAC USING EXTENSION BYTE
; ----------------------------------------------------------------------------
ROUND_FAC:
        lda     FAC
        beq     RTS14
        asl     FACEXTENSION
        bcc     RTS14

; ----------------------------------------------------------------------------
; INCREMENT MANTISSA AND RE-NORMALIZE IF CARRY
; ----------------------------------------------------------------------------
INCREMENT_MANTISSA:
        jsr     INCREMENT_FAC_MANTISSA
        bne     RTS14
        jmp     NORMALIZE_FAC6

; ----------------------------------------------------------------------------
; TEST FAC FOR ZERO AND SIGN
;
; FAC > 0, RETURN +1
; FAC = 0, RETURN  0
; FAC < 0, RETURN -1
; ----------------------------------------------------------------------------
SIGN:
        lda     FAC
        beq     RTS15
L3AA7:
        lda     FACSIGN
SIGN2:
        rol     a
        lda     #$FF
        bcs     RTS15
        lda     #$01
RTS15:
        rts

; ----------------------------------------------------------------------------
; "SGN" FUNCTION
; ----------------------------------------------------------------------------
SGN:
        jsr     SIGN

; ----------------------------------------------------------------------------
; CONVERT (A) INTO FAC, AS SIGNED VALUE -128 TO +127
; ----------------------------------------------------------------------------
FLOAT:
        sta     FAC+1
        lda     #$00
        sta     FAC+2
        ldx     #$88

; ----------------------------------------------------------------------------
; FLOAT UNSIGNED VALUE IN FAC+1,2
; (X) = EXPONENT
; ----------------------------------------------------------------------------
FLOAT1:
        lda     FAC+1
        eor     #$FF
        rol     a

; ----------------------------------------------------------------------------
; FLOAT UNSIGNED VALUE IN FAC+1,2
; (X) = EXPONENT
; C=0 TO MAKE VALUE NEGATIVE
; C=1 TO MAKE VALUE POSITIVE
; ----------------------------------------------------------------------------
FLOAT2:
        lda     #$00
        sta     FAC+3
LDB21:
        stx     FAC
        sta     FACEXTENSION
        sta     FACSIGN
        jmp     NORMALIZE_FAC1

; ----------------------------------------------------------------------------
; "FIX" FUNCTION: SGN(X)*INT(ABS(X)), the whole part (Altair 4.0 manual,
; FIX). "CSNG" FUNCTION: X, a number; every number is single here
; (Altair 4.0 manual, CSNG). UNARY checks the argument is a number after.
; ----------------------------------------------------------------------------
FIX_FN:
        jsr     CHKNUM
        lda     FACSIGN
        pha
        stz     FACSIGN
        jsr     INT
        pla
        ldx     FAC
        beq     CSNG_FN         ; 0 has no sign
        sta     FACSIGN
CSNG_FN:
        rts

; ----------------------------------------------------------------------------
; "ABS" FUNCTION
; ----------------------------------------------------------------------------
ABS:
        lsr     FACSIGN
        rts

; ----------------------------------------------------------------------------
; COMPARE FAC WITH PACKED # AT (Y,A)
; RETURN A=1,0,-1 AS (Y,A) IS <,=,> FAC
; ----------------------------------------------------------------------------
FCOMP:
        sta     DEST

; ----------------------------------------------------------------------------
; SPECIAL ENTRY FROM "NEXT" PROCESSOR
; "DEST" ALREADY SET UP
; ----------------------------------------------------------------------------
FCOMP2:
        sty     DEST+1
        ldy     #$00
        lda     (DEST),y
        iny
        tax
        beq     SIGN
        lda     (DEST),y
        eor     FACSIGN
        bmi     L3AA7
        cpx     FAC
        bne     L3B0A
        lda     (DEST),y
        ora     #$80
        cmp     FAC+1
        bne     L3B0A
        iny
        lda     (DEST),y
        cmp     FAC+2
        bne     L3B0A
        iny
        lda     #$7F
        cmp     FACEXTENSION
        lda     (DEST),y
        sbc     FAC_LAST
        beq     L3B32
L3B0A:
        lda     FACSIGN
        bcc     L3B10
        eor     #$FF
L3B10:
        jmp     SIGN2

; ----------------------------------------------------------------------------
; QUICK INTEGER FUNCTION
;
; CONVERTS FP VALUE IN FAC TO INTEGER VALUE
; IN FAC+1...FAC+3, BY SHIFTING RIGHT WITH SIGN
; EXTENSION UNTIL FRACTIONAL BITS ARE OUT.
;
; THIS SUBROUTINE ASSUMES THE EXPONENT < 24.
; ----------------------------------------------------------------------------
QINT:
        lda     FAC
        beq     QINT3
        sec
        sbc     #120+8*BYTES_FP
        bit     FACSIGN
        bpl     L3B27
        tax
        lda     #$FF
        sta     SHIFTSIGNEXT
        jsr     COMPLEMENT_FAC_MANTISSA
        txa
L3B27:
        ldx     #FAC
        cmp     #$F9
        bpl     QINT2
        jsr     SHIFT_RIGHT
        sty     SHIFTSIGNEXT
L3B32:
        rts
QINT2:
        tay
        lda     FACSIGN
        and     #$80
        lsr     FAC+1
        ora     FAC+1
        sta     FAC+1
        jsr     SHIFT_RIGHT4
        sty     SHIFTSIGNEXT
        rts

; ----------------------------------------------------------------------------
; "INT" FUNCTION
;
; USES QINT TO CONVERT (FAC) TO INTEGER FORM,
; AND THEN REFLOATS THE INTEGER.
; ----------------------------------------------------------------------------
INT:
        lda     FAC
        cmp     #120+8*BYTES_FP
        bcs     RTS17
        jsr     QINT
        sty     FACEXTENSION
        lda     FACSIGN
        sty     FACSIGN
        eor     #$80
        rol     a
        lda     #120+8*BYTES_FP
        sta     FAC
        lda     FAC_LAST
        sta     CHARAC
        jmp     NORMALIZE_FAC1
QINT3:
        sta     FAC+1
        sta     FAC+2
        sta     FAC+3
        tay
RTS17:
        rts

; ----------------------------------------------------------------------------
; CONVERT STRING TO FP VALUE IN FAC
;
; STRING POINTED TO BY TXTPTR
; FIRST CHAR ALREADY SCANNED BY CHRGET
; (A) = FIRST CHAR, C=0 IF DIGIT.
; ----------------------------------------------------------------------------
FIN:
.if DIALECT = 5
        ; As GW-BASIC's FIN: a number too big prints "Overflow" once
        ; however many times it overflows. pha/pla keep A and C.
        pha
        lda     #$01
        sta     ovf_mode
        pla
        jsr     FIN0
        stz     ovf_mode
        rts
FIN0:
.endif
        ldy     #$00
        ldx     #SERLEN-TMPEXP
L3B6F:
        sty     TMPEXP,x
        dex
        bpl     L3B6F
        bcc     FIN2
        cmp     #'&'
        jeq     fin_amp
        cmp     #$2D
        bne     L3B7E
        stx     SERLEN
        beq     FIN1
L3B7E:
        cmp     #$2B
        bne     FIN3
FIN1:
        jsr     CHRGET
FIN2:
        bcc     FIN9
FIN3:
        cmp     #$2E
        beq     FIN10
        cmp     #$45
        bne     FIN7
        lda     #$01            ; an exponent: no suffix after it
        tsb     LOWTR           ; (L3BEE)
        jsr     CHRGET
        bcc     FIN5
        cmp     #TOKEN_MINUS
        beq     L3BA6
        cmp     #$2D
        beq     L3BA6
        cmp     #TOKEN_PLUS
        beq     FIN4
        cmp     #$2B
        beq     FIN4
        bne     FIN6
L3BA6:
        ror     EXPSGN
FIN4:
        jsr     CHRGET
FIN5:
        bcc     GETEXP
FIN6:
        bit     EXPSGN
        bpl     FIN7
        lda     #$00
        sec
        sbc     EXPON
        jmp     FIN8

; ----------------------------------------------------------------------------
; FOUND A DECIMAL POINT
; ----------------------------------------------------------------------------
FIN10:
        ror     LOWTR
        bit     LOWTR
        bvc     FIN1

; ----------------------------------------------------------------------------
; NUMBER TERMINATED, ADJUST EXPONENT NOW
; ----------------------------------------------------------------------------
FIN7:
        lda     EXPON
FIN8:
        sec
        sbc     INDX
        sta     EXPON
        beq     L3BEE
        bpl     L3BE7
L3BDE:
        jsr     DIV10
        inc     EXPON
        bne     L3BDE
        beq     L3BEE
L3BE7:
        jsr     MUL10
        dec     EXPON
        bne     L3BE7
L3BEE:
        ; A % after a number is stepped over and changes nothing, also
        ; after an exponent (12% is 12, 12.5% is 12.5, 1E2% is 100), in
        ; both dialects, as PC-BASIC's _read_dec. A keyboard INPUT reply
        ; (inp_check: input_fin_sp set) keeps it, so 12% there is a bad
        ; number and asks again, as PC-BASIC's INPUT (from_repr with
        ; allow_nonnum=False). A ! after the number is single precision,
        ; which it is, and is stepped over too, but not after an
        ; exponent, so 1E2! is 100 and then the ! (PC-BASIC: '!#' only
        ; when not have_exp).
        jsr     CHRGOT
        cmp     #'%'
        bne     @bang
        ldx     input_fin_sp
        bne     @done
        bra     @eat
@bang:  lsr     LOWTR           ; C: an exponent was read
        bcs     @done
        cmp     #'!'
        bne     @done
@eat:   jsr     CHRGET
@done:  lda     SERLEN
        bmi     L3BF3
        rts
L3BF3:
        jmp     NEGOP

; ----------------------------------------------------------------------------
; ACCUMULATE A DIGIT INTO FAC
; ----------------------------------------------------------------------------
FIN9:
        pha
        bit     LOWTR
        bpl     L3BFD
        inc     INDX
L3BFD:
        jsr     MUL10
        pla
        sec
        sbc     #$30
        jsr     ADDACC
        jmp     FIN1

; ----------------------------------------------------------------------------
; ADD (A) TO FAC
; ----------------------------------------------------------------------------
ADDACC:
        pha
        jsr     COPY_FAC_TO_ARG_ROUNDED
        pla
        jsr     FLOAT
        lda     ARGSIGN
        eor     FACSIGN
        sta     SGNCPR
        ldx     FAC
        jmp     FADDT

; ----------------------------------------------------------------------------
; ACCUMULATE DIGIT OF EXPONENT
; ----------------------------------------------------------------------------
GETEXP:
        lda     EXPON
        cmp     #10 ; MAX_EXPON
        bcc     L3C2C
        lda     #$64
.if DIALECT = 5
        bra     L3C3A           ; 1E100: overflows, so 100 is plenty
.else
        bit     EXPSGN
        bmi     L3C3A
        jmp     OVERFLOW
.endif
L3C2C:
        asl     a
        asl     a
        clc
        adc     EXPON
        asl     a
        clc
        ldy     #$00
        adc     (TXTPTR),y
        sec
        sbc     #$30
L3C3A:
        sta     EXPON
        jmp     FIN4

; ----------------------------------------------------------------------------
; ----------------------------------------------------------------------------
; &H HEX AND &O OR & OCTAL CONSTANTS, 16 BITS: &H8000 TO &HFFFF ARE
; -32768 TO -1 (Altair 4.0 manual; GW-BASIC's OCTCNS, GWEVAL.ASM
; 811-890). As GW-BASIC: at most four hex digits, an octal value over
; &O177777, Overflow; an 8 or 9 in an octal constant, Syntax error (in
; INPUT, ?Redo from start); no digits, 0. Dialect 4: a letter straight
; after a hex constant's digits is a Syntax error (Altair 4.0 manual:
; "The constant may not contain any characters other than the digits
; 0 - 9 or letters A - F, or a SYNTAX ERROR will occur"; in INPUT,
; ?REDO FROM START); GW-BASIC stops before it.
; INDEX: the value; EXPON (0 from FIN): the hex digits.
; ----------------------------------------------------------------------------
fin_amp:
        stz     INDEX
        stz     INDEX+1
        jsr     CHRGET
        jsr     dialect_upper   ; VAL and INPUT may hold &h or &o
        ldy     #4              ; bits a digit
        cmp     #'H'
        beq     @hex
        dey
        cmp     #'O'
        beq     @oct
        jsr     CHRGOT          ; "&" alone: this is the first digit
        bra     @oct1
@oct:   jsr     CHRGET
@oct1:  bcs     @end
        cmp     #'8'
        bcs     @bad
        bra     @add
@hex:   inc     TXTPTR          ; the hex digits are read as they come,
        bne     :+              ; spaces too (GW-BASIC's LOPHEX)
        inc     TXTPTR+1
:       lda     (TXTPTR)
        jsr     dialect_upper
        cmp     #'0'
        bcc     @end
        cmp     #'9'+1
        bcc     @hdig
        cmp     #'A'
        bcc     @end
        cmp     #'F'+1
.if DIALECT = 4
        bcc     :+
        jsr     ISLETC          ; G to Z straight after the digits
        bcs     @bad
        bra     @end
:
.else
        bcs     @end
.endif
        sbc     #'A'-10-1       ; C=0: A = 10 to 15
@hdig:  inc     EXPON
        ldx     EXPON
        cpx     #5
        bcs     @ovf            ; a fifth hex digit
@add:   and     #$0F
        phy
        plx
:       asl     INDEX
        rol     INDEX+1
        bcs     @ovf
        dex
        bne     :-
        ora     INDEX
        sta     INDEX
        cpy     #4
        beq     @hex
        bra     @oct
@end:
        jsr     CHRGOT
        lda     INDEX+1
        ldy     INDEX
        jmp     GIVAYF
@ovf:
        lda     input_fin_sp    ; INPUT: Overflow, ?Redo from start
        jne     OVERFLOW        ; (CKOVER)
        ldx     #ERR_OVERFLOW
        jmp     ERROR
@bad:
        ldx     input_fin_sp    ; INPUT: ?Redo from start (CONERR)
        beq     :+
        txs
        stz     input_fin_sp
        jmp     RESPERR
:       jmp     SYNERR

; These are /1000 of what the labels say: 99999.9375, 999999.4375
; and 1E6 (upstream CONFIG_SMALL).
CON_99999999_9:
        .byte   $91,$43,$4F,$F8
CON_999999999:
        .byte   $94,$74,$23,$F7
CON_BILLION:
        .byte   $94,$74,$24,$00

; ----------------------------------------------------------------------------
; PRINT "IN <LINE #>"
; ----------------------------------------------------------------------------
INPRT:
        lda     #<QT_IN
        ldy     #>QT_IN
        jsr     GOSTROUT2
        lda     CURLIN+1
        ldx     CURLIN

; ----------------------------------------------------------------------------
; PRINT A,X AS DECIMAL INTEGER
; ----------------------------------------------------------------------------
LINPRT:
        sta     FAC+1
        stx     FAC+2
        ldx     #$90
        sec
        jsr     FLOAT2
        jsr     FOUT
GOSTROUT2:
        jmp     STROUT

; ----------------------------------------------------------------------------
; SCALE (FAC), NOT 0 AND POSITIVE, UNTIL 99999.9375 < (FAC) <= 999999.4375,
; SO THAT ROUNDED IT HAS 6 DIGITS; THE NUMBER IS (FAC)*10^(INDX).
; BELOW 1 IT IS FIRST MULTIPLIED BY 1E6, SO THAT FEWER MUL10s ADD THEIR
; ERROR. FOUT AND PRINT USING SCALE ALIKE, SO THEIR DIGITS AGREE.
; (THE UPSTREAM LOOP LEFT 999999.4375 ITSELF UNROUNDED; ROUNDED, QINT
; GIVES THE SAME 999999.)
; ----------------------------------------------------------------------------
FOUT_SCALE:
        lda     #$00
        ldx     FAC
        cpx     #$81
        bcs     @set            ; 1 or more
        lda     #<CON_BILLION
        ldy     #>CON_BILLION
        jsr     FMULT
        lda     #<-6
@set:   sta     INDX
@hi:    lda     #<CON_999999999
        ldy     #>CON_999999999
        jsr     FCOMP
        beq     @rts
        bpl     @div
@lo:    lda     #<CON_99999999_9
        ldy     #>CON_99999999_9
        jsr     FCOMP
        beq     @mul
        bpl     @rts
@mul:   jsr     MUL10
        dec     INDX
        bra     @lo
@div:   jsr     DIV10
        inc     INDX
        bra     @hi
@rts:   rts

; ----------------------------------------------------------------------------
; CONVERT (FAC) TO STRING STARTING AT FOUTBUF+1
; RETURN WITH (Y,A) POINTING AT STRING
; ----------------------------------------------------------------------------
FOUT:
        ldy     #$01

; ----------------------------------------------------------------------------
; "STR$" FUNCTION ENTERS HERE, WITH (Y)=0
; SO THAT RESULT STRING STARTS AT FOUTBUF
; (THIS IS USED AS A FLAG)
; ----------------------------------------------------------------------------
FOUT1:
        lda     #$20
        bit     FACSIGN
        bpl     L3C73
        lda     #$2D
L3C73:
        sta     FOUTBUF,y
        sta     FACSIGN
        sty     STRNG2
        iny
        lda     #$30
        ldx     FAC
        bne     L3C84
        jmp     FOUT4
L3C84:
        jsr     FOUT_SCALE
        jsr     FADDH
        jsr     QINT
; ----------------------------------------------------------------------------
; FAC+1...FAC+3 IS NOW IN INTEGER FORM
; WITH POWER OF TEN ADJUSTMENT IN TMPEXP
;
; IF TMPEXP IS IN THE RANGE THE ADC/CMP BELOW TEST (3*BYTES_FP-5 AND
; 3*BYTES_FP-4), PRINT IN DECIMAL FORM; OTHERWISE IN EXPONENTIAL FORM
; ----------------------------------------------------------------------------
        ldx     #$01
        lda     INDX
        clc
        adc     #3*BYTES_FP-5
        bmi     L3CD3
        cmp     #3*BYTES_FP-4
        bcs     L3CD4
        adc     #$FF
        tax
        lda     #$02
L3CD3:
        sec
L3CD4:
        sbc     #$02
        sta     EXPON
        stx     INDX
        txa
        beq     L3CDF
        bpl     L3CF2
L3CDF:
        ldy     STRNG2
        lda     #$2E
        iny
        sta     FOUTBUF,y
        txa
        beq     L3CF0
        lda     #$30
        iny
        sta     FOUTBUF,y
L3CF0:
        sty     STRNG2
; ----------------------------------------------------------------------------
; NOW DIVIDE BY POWERS OF TEN TO GET SUCCESSIVE DIGITS
; ----------------------------------------------------------------------------
L3CF2:
        ldy     #$00
LDD3A:
        ldx     #$80
L3CF6:
        lda     FAC_LAST
        clc
        adc     DECTBL+2,y
        sta     FAC+3
        lda     FAC+2
        adc     DECTBL+1,y
        sta     FAC+2
        lda     FAC+1
        adc     DECTBL,y
        sta     FAC+1
        inx
        bcs     L3D1A
        bpl     L3CF6
        bmi     L3D1C
L3D1A:
        bmi     L3CF6
L3D1C:
        txa
        bcc     L3D23
        eor     #$FF
        adc     #$0A
L3D23:
        adc     #$2F
        iny
        iny
        iny
        sty     VARPNT
        ldy     STRNG2
        iny
        tax
        and     #$7F
        sta     FOUTBUF,y
        dec     INDX
        bne     L3D3E
        lda     #$2E
        iny
        sta     FOUTBUF,y
L3D3E:
        sty     STRNG2
        ldy     VARPNT
        txa
        eor     #$FF
        and     #$80
        tax
        cpy     #DECTBL_END-DECTBL
        bne     L3CF6
; ----------------------------------------------------------------------------
; SIX DIGITS HAVE BEEN STORED IN STRING.  NOW LOOK
; BACK AND LOP OFF TRAILING ZEROES AND A TRAILING
; DECIMAL POINT.
; ----------------------------------------------------------------------------
LDD96:
        ldy     STRNG2
L3D4E:
        lda     FOUTBUF,y
        dey
        cmp     #$30
        beq     L3D4E
        cmp     #$2E
        beq     L3D5B
        iny
L3D5B:
        lda     #$2B
        ldx     EXPON
        beq     L3D8F
        bpl     L3D6B
        lda     #$00
        sec
        sbc     EXPON
        tax
        lda     #$2D
L3D6B:
        sta     FOUTBUF+2,y
        lda     #$45
        sta     FOUTBUF+1,y
        txa
        ldx     #$2F
        sec
L3D77:
        inx
        sbc     #$0A
        bcs     L3D77
        adc     #$3A
        sta     FOUTBUF+4,y
        txa
        sta     FOUTBUF+3,y
        lda     #$00
        sta     FOUTBUF+5,y
        beq     L3D94
FOUT4:
        sta     FOUTBUF,y
L3D8F:
        lda     #$00
        sta     FOUTBUF+1,y
L3D94:
        lda     #<(FOUTBUF+1)
        ldy     #>(FOUTBUF+1)
        rts

; ----------------------------------------------------------------------------
CON_HALF:
        .byte   $80,$00,$00,$00

; ----------------------------------------------------------------------------
; POWERS OF 10 FROM 1E5 DOWN TO 1,
; AS 24-BIT INTEGERS, WITH ALTERNATING SIGNS
; ----------------------------------------------------------------------------
DECTBL:
        .byte    $FE,$79,$60        ; -100000
        .byte    $00,$27,$10        ; 10000
        .byte    $FF,$FC,$18        ; -1000
        .byte    $00,$00,$64        ; 100
        .byte    $FF,$FF,$F6        ; -10
        .byte    $00,$00,$01        ; 1
DECTBL_END:
C_ZERO = CON_HALF + 2

; ----------------------------------------------------------------------------
; "SQR" FUNCTION
; ----------------------------------------------------------------------------
SQR:
        jsr     COPY_FAC_TO_ARG_ROUNDED
        lda     #<CON_HALF
        ldy     #>CON_HALF
        jsr     LOAD_FAC_FROM_YA

; ----------------------------------------------------------------------------
; EXPONENTIATION OPERATION
;
; ARG ^ FAC  =  EXP( LOG(ARG) * FAC )
; ----------------------------------------------------------------------------
FPWRT:
        beq     EXP
        lda     ARG
        bne     L3DD5
        ; 0 ^ y: 0, but division by zero for y < 0, as Altair BASIC 4.0
        ; and GW-BASIC both have it (GW-BASIC: positive "infinity").
        bit     FACSIGN
        bmi     :+
        jmp     STA_IN_FAC_SIGN_AND_EXP
:       stz     ARGSIGN
        jmp     L3A02
L3DD5:
.if DIALECT = 5
        lda     #$01            ; one overflow message at most, as
        sta     ovf_mode        ; GW-BASIC's FPWR
        jsr     L3DD6
        stz     ovf_mode
        rts
L3DD6:
.endif
        ldx     #TEMP3
        ldy     #$00
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     ARGSIGN
        bpl     L3DEF
        jsr     INT
        lda     #TEMP3
        ldy     #$00
        jsr     FCOMP
        bne     L3DEF
        tya
        ldy     CHARAC
L3DEF:
        jsr     MFA
        tya
        pha
        jsr     LOG
        lda     #TEMP3
        ldy     #$00
        jsr     FMULT
        jsr     EXP
        pla
        lsr     a
        bcc     L3E0F

; ----------------------------------------------------------------------------
; NEGATE VALUE IN FAC
; ----------------------------------------------------------------------------
NEGOP:
        lda     FAC
        beq     L3E0F
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN
L3E0F:
        rts

; ----------------------------------------------------------------------------
CON_LOG_E:
        .byte   $81,$38,$AA,$3B
POLY_EXP:
        .byte   $06
        .byte   $74,$63,$90,$8C
        .byte   $77,$23,$0C,$AB
        .byte   $7A,$1E,$94,$00
        .byte   $7C,$63,$42,$80
        .byte   $7E,$75,$FE,$D0
        .byte   $80,$31,$72,$15
        .byte   $81,$00,$00,$00

; ----------------------------------------------------------------------------
; "EXP" FUNCTION
;
; FAC = E ^ FAC
; ----------------------------------------------------------------------------
EXP:
        lda     #<CON_LOG_E
        ldy     #>CON_LOG_E
        jsr     FMULT
        lda     FACEXTENSION
        adc     #$50
        bcc     L3E4E
        jsr     INCREMENT_MANTISSA
L3E4E:
        sta     ARGEXTENSION
        jsr     MAF
        lda     FAC
        cmp     #$88
        bcc     L3E5C
L3E59:
        jsr     OUTOFRNG
L3E5C:
        jsr     INT
        lda     CHARAC
        clc
        adc     #$81
        beq     L3E59
        sec
        sbc     #$01
        pha
        ldx     #BYTES_FP
L3E6C:
        lda     ARG,x
        ldy     FAC,x
        sta     FAC,x
        sty     ARG,x
        dex
        bpl     L3E6C
        lda     ARGEXTENSION
        sta     FACEXTENSION
        jsr     FSUBT
        jsr     NEGOP
        lda     #<POLY_EXP
        ldy     #>POLY_EXP
        jsr     POLYNOMIAL
        lda     #$00
        sta     SGNCPR
        pla
        jsr     ADD_EXPONENTS1
        rts

; ----------------------------------------------------------------------------
; ODD POLYNOMIAL SUBROUTINE
;
; F(X) = X * P(X^2)
;
; WHERE:  X IS VALUE IN FAC
;    Y,A POINTS AT COEFFICIENT TABLE
;    FIRST BYTE OF COEFF. TABLE IS N
;    COEFFICIENTS FOLLOW, HIGHEST POWER FIRST
;
; P(X^2) COMPUTED USING NORMAL POLYNOMIAL SUBROUTINE
; ----------------------------------------------------------------------------
POLYNOMIAL_ODD:
        sta     STRNG2
        sty     STRNG2+1
        jsr     STORE_FAC_IN_TEMP1_ROUNDED
        lda     #TEMP1X
        jsr     FMULT
        jsr     SERMAIN
        lda     #TEMP1X
        ldy     #$00
        jmp     FMULT

; ----------------------------------------------------------------------------
; NORMAL POLYNOMIAL SUBROUTINE
;
; P(X) = C(0)*X^N + C(1)*X^(N-1) + ... + C(N)
;
; WHERE:  X IS VALUE IN FAC
;    Y,A POINTS AT COEFFICIENT TABLE
;    FIRST BYTE OF COEFF. TABLE IS N
;    COEFFICIENTS FOLLOW, HIGHEST POWER FIRST
; ----------------------------------------------------------------------------
POLYNOMIAL:
        sta     STRNG2
        sty     STRNG2+1
SERMAIN:
        jsr     STORE_FAC_IN_TEMP2_ROUNDED
        lda     (STRNG2),y
        sta     SERLEN
        ldy     STRNG2
        iny
        tya
        bne     L3EBA
        inc     STRNG2+1
L3EBA:
        sta     STRNG2
        ldy     STRNG2+1
L3EBE:
        jsr     FMULT
        lda     STRNG2
        ldy     STRNG2+1
        clc
        adc     #BYTES_FP
        bcc     L3ECB
        iny
L3ECB:
        sta     STRNG2
        sty     STRNG2+1
        jsr     FADD
        lda     #TEMP2
        ldy     #$00
        dec     SERLEN
        bne     L3EBE
RTS19:
        rts
