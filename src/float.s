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
;
; ROUNDING (add, subtract, multiply and divide, both dialects): the body
; (FADDX, FMULX, FDIVX) works out the result with the 8 bits of
; FACEXTENSION below the mantissa and notes in fp_sticky whether any bit
; fell off below those; the result is then rounded to the nearest single
; (ROUND_FAC), and one exactly halfway to the even one, as IEEE 754. So
; FAC always holds a rounded number after arithmetic, as GW-BASIC's
; $NORMS leaves it. Entered with Z set from FAC (FAC = 0), which the
; jsr keeps.
; ----------------------------------------------------------------------------
FADDT:
        jsr     FADDX
        jmp     ROUND_FAC
FADDX:
        bne     L365B
        jmp     COPY_ARG_TO_FAC
L365B:
        ldx     FACEXTENSION
        stx     ARGEXTENSION
        ldx     #ARG
        lda     ARG
FADD2:
        stz     fp_sticky       ; nothing has fallen off yet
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
        pha                     ; bits that fell off the smaller number
        lda     #$00            ; (fp_sticky) make it a little more:
        cmp     fp_sticky       ; borrow one at the bottom, and the
        pla                     ; difference is then a little less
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
        clc                     ; (C=1 when the exponents were the same)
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
        bcc     L3764
        rol     fp_sticky       ; C=1: a bit fell off the end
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
; Armed by X^Y with Y < 0 (pw_arm): 0, back to the power routine's
; caller.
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
        lda     pw_sp           ; X^Y with Y < 0 (pw_arm): 0
        beq     :+
        tax
        txs
        stz     pw_sp
        jmp     ZERO_FAC
:
.if DIALECT = 5
        lda     crunch_sp       ; the cruncher's FIN: the number stays
        jne     crunch_unwind   ; as typed (dialect 4 gets there by ERROR)
        phx
        phy
        ldx     #ERR_OVERFLOW
        jsr     fp_report
.else
        ldx     #ERR_OVERFLOW
        lda     input_fin_sp
        beq     ovf_error
        lda     TRAPPTR+1       ; ON ERROR: trapped (ERROR disarms it)
        bne     ovf_error
        jsr     ovf_words
.endif
        lda     input_fin_sp
        beq     ovf_error
inp_unwind:
        tax
        txs
        stz     input_fin_sp
.if DIALECT = 5
        stz     ovf_mode
.endif
        jmp     RESPERR
ovf_error:
.if DIALECT = 5
        jsr     fp_saturate
        ply
        plx
        rts
.else
        jmp     ERROR
.endif

; ----------------------------------------------------------------------------
; inp_overflow — keyboard INPUT's &H or &O reply over 16 bits: "Overflow",
; then ?Redo from start, even with ON ERROR set (GW-BASIC 3.23 never traps
; it). Nothing has been assigned (inp_check).
; ----------------------------------------------------------------------------
inp_overflow:
.if DIALECT = 5
        ldx     #ERR_OVERFLOW
        jsr     fp_words
.else
        jsr     ovf_words
.endif
        lda     input_fin_sp
        bra     inp_unwind

.if DIALECT = 4
ovf_words:
        lda     #<QT_INPUT_OVERFLOW
        ldy     #>QT_INPUT_OVERFLOW
        jmp     STROUT
QT_INPUT_OVERFLOW:
        .byte   "OVERFLOW",$0D,$0A,$00
.endif

.if DIALECT = 5
; ----------------------------------------------------------------------------
; fp_report — GW-BASIC's DV010 for error X (overflow or division by
; zero): with ON ERROR set, raise the error; else print the words on
; the terminal (fp_words), once only when ovf_mode asks for that, and
; return.
; ----------------------------------------------------------------------------
fp_report:
        lda     TRAPPTR+1
        beq     :+
        jmp     ERROR
:       lda     ovf_mode
        cmp     #$02
        beq     fp_done         ; printed once already
        lsr     a
        bcc     fp_words
        lda     #$02            ; once-only: no more after this one
        sta     ovf_mode
; fp_words — the words of error X on the terminal, on a line of their own
; after them, even in PRINT #.
fp_words:
        lda     INDEX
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
fp_done:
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
.if DOUBLES
        sta     FAC+4           ; a double's too (GW-BASIC's largest
        sta     FAC+5           ; double, 1.701411834604692D+38)
        sta     FAC+6
        sta     FAC+7
.endif
        stz     FACEXTENSION
        rts
.endif

; ----------------------------------------------------------------------------
; SHIFT 1,X THRU 3,X RIGHT
; (A) = NEGATIVE OF SHIFT COUNT
; (X) = POINTER TO BYTES TO BE SHIFTED
;
; RETURN WITH (Y)=0, CARRY=0, EXTENSION BITS IN A-REG
; BITS SHIFTED OUT BELOW THE EXTENSION SET fp_sticky.
; ----------------------------------------------------------------------------
SHIFT_RIGHT1:
        ldx     #RESULT-1
SHIFT_RIGHT2:
        ldy     FACEXTENSION    ; the byte that falls off the end
        beq     :+
        sty     fp_sticky
:       ldy     3,x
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
        bcc     :+
        rol     fp_sticky       ; C=1: a bit fell off the end
:       iny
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
CON_TWO:
        .byte   $82,$00,$00,$00
CON_LOG_TWO:
        .byte   $80,$31,$72,$18

; ----------------------------------------------------------------------------
; "LOG" FUNCTION. LOGX: the same, the last product not rounded (X^Y keeps
; its 8 bits more for EXP).
; ----------------------------------------------------------------------------
LOG:
        jsr     LOGX
        jmp     ROUND_FAC
LOGX:
        jsr     SIGN
        beq     GIQ
        bpl     LOG2
GIQ:
        jmp     IQERR
LOG2:
        ; LOG(X) = (e + LOG2(m)) * LN 2, for X = m * 2^e. As GW-BASIC's
        ; LOG, m is taken from SQR(.5) up to SQR(2) and the series is in
        ; t = (m-1)/(m+1), which is 0 for m = 1, so LOG(1) is exactly 0
        ; (and 1^Y is 1). t is 1 - 2/(m+1).
        lda     FAC
        sbc     #$7F            ; C=0 from SIGN: e, for m from .5 to 1
        pha
        lda     #$80
        sta     FAC
        lda     #<CON_SQR_HALF
        ldy     #>CON_SQR_HALF
        jsr     FCOMP
        bpl     :+              ; m >= SQR(.5)
        inc     FAC             ; m*2, e-1
        pla
        dec     a
        pha
:       lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     FADD
        lda     #<CON_TWO
        ldy     #>CON_TWO
        jsr     FDIV
        lda     #<CON_ONE
        ldy     #>CON_ONE
        jsr     FSUB
        lda     #<POLY_LOG
        ldy     #>POLY_LOG
        jsr     POLYNOMIAL_ODD
        pla
        jsr     ADDACCX
        lda     #<CON_LOG_TWO
        ldy     #>CON_LOG_TWO
        jsr     LOAD_ARG_FROM_YA
        jmp     FMULX

; ----------------------------------------------------------------------------
; FAC = (Y,A) * FAC
; ----------------------------------------------------------------------------
FMULT:
        jsr     LOAD_ARG_FROM_YA

; ----------------------------------------------------------------------------
; FAC = ARG * FAC
; ----------------------------------------------------------------------------
FMULTT:
        jsr     FMULX
        jmp     ROUND_FAC
; FMULX — the product, not rounded (EXP), Z set from FAC.
; The product of two mantissas is a quarter or more, under 1: below a
; half it is one bit short of normal, and the exponent comes out one
; less. Exponents that add up one past the largest are an overflow only
; when it is a half or more (2^62*2^64 is 2^126, which fits): then FAC's
; is taken one less first, and the product moved up one bit at the end
; (mul_top).
FMULX:
        stz     fp_sticky       ; nothing has fallen off yet
        jeq     L3903
        stz     mul_top
        lda     ARG
        clc
        adc     FAC
        bcc     :+
        cmp     #$80            ; ARG + FAC = $180: one past the largest
        bne     :+
        dec     FAC
        dec     mul_top
:       jsr     ADD_EXPONENTS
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
        bit     mul_top
        bpl     :+
        lda     RESULT          ; a half or more: too big after all
        jmi     JOV
        asl     FACEXTENSION    ; else up one bit, normal at FAC's
        rol     RESULT+2        ; exponent
        rol     RESULT+1
        rol     RESULT
:       jmp     COPY_RESULT_INTO_FAC
mul_top:        .byte   0       ; bit 7: FMULX took FAC's exponent one less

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
        bcc     :+
        rol     fp_sticky       ; C=1: a bit fell off the end
:       tya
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
        jmp     ROUND_FAC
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
        jsr     FDIVX
        jmp     ROUND_FAC
FDIVX:
        beq     L3A02
        stz     fp_sticky       ; nothing has fallen off yet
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
        ; Anything left over is fp_sticky. C is the last bit: 1, what is
        ; left is ARG - FAC (ARG is never FAC when it had a bit beyond
        ; its top, so a difference from FAC is something left); 0, ARG.
        plp
        ldx     #MANTISSA_BYTES
:       lda     ARG,x
        bcc     :+
        eor     FAC,x
:       bne     :+
        dex
        bne     :--
        jmp     COPY_RESULT_INTO_FAC
:       sta     fp_sticky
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
        lda     ARG-1,x
        sta     FAC-1,x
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
        lda     FACSIGN
        sta     ARGSIGN
        ldx     #BYTES_FP
L3A89:
        lda     FAC-1,x
        sta     ARG-1,x
        dex
        bne     L3A89
        stx     FACEXTENSION
        rts

; ----------------------------------------------------------------------------
; ROUND FAC TO THE NEAREST SINGLE, USING THE EXTENSION BYTE AND fp_sticky
; (SEE FADDT): ABOVE HALFWAY UP, EXACTLY HALFWAY TO THE EVEN ONE. LEAVES
; FACEXTENSION AND fp_sticky 0. X AND Y KEPT.
; ----------------------------------------------------------------------------
ROUND_FAC:
        lda     FAC
        beq     ROUND_KEEP
        asl     FACEXTENSION    ; C: the half bit
        bcc     ROUND_KEEP
        bne     @up             ; more below it
        lda     fp_sticky
        bne     @up             ; more below the extension
        lda     FAC_LAST        ; exactly halfway: up only if odd
        lsr     a
        bcc     ROUND_KEEP
@up:    stz     FACEXTENSION    ; C=1 for NORMALIZE_FAC6
        stz     fp_sticky

; ----------------------------------------------------------------------------
; INCREMENT MANTISSA AND RE-NORMALIZE IF CARRY (C=1)
; ----------------------------------------------------------------------------
INCREMENT_MANTISSA:
        jsr     INCREMENT_FAC_MANTISSA
        bne     RTS16
        jmp     NORMALIZE_FAC6
ROUND_KEEP:
        stz     FACEXTENSION
        stz     fp_sticky
RTS16:  rts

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
; FIX); a double's by dfix. "CSNG" FUNCTION: X as a single (Altair 4.0
; manual, CSNG): UNARY has made a double the nearest single already.
; UNARY checks the argument is a number after.
; ----------------------------------------------------------------------------
FIX_FN:
        jsr     CHKNUM
.if DOUBLES
        lda     VALTYP          ; a double: dfix (double.s)
        cmp     #VT_DBL
        jeq     dfix
.endif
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
; (FAC IS A ROUNDED SINGLE: ARITHMETIC LEAVES IT SO, SEE FADDT)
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
        lda     (DEST),y
        sec
        sbc     FAC_LAST
        beq     L3B32           ; A=0: equal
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
; (X) = THE MODE, FM_* (defines.s): FM_PROG for program text (the
; cruncher, and a number kept there as typed), FM_VAL for VAL, FM_ODD for
; an integer variable, and in the D builds FM_DBL for a double variable
; and VAL, FM_SNG for a single variable. E and e are exponents
; everywhere; D and d too in the D builds (decision "D exponents"): VAL,
; files and DATA may hold e or d.
; In program text a space ends the number (fin_next); elsewhere spaces
; inside it are skipped, as GW-BASIC skips them. The number ends with
; TXTPTR on the byte after it (fin_got: in program text, not past any
; spaces).
; The number is read whole first: all its digits as one integer N
; (fin_b), and its power of ten E. Then N*10^E is made the nearest
; number it can be, rounding once, at the end (decision "Reading
; numbers: always the nearest"), as GW-BASIC's FIN gets it from all the
; digits: worked out exactly as big integers (big_*), a halfway case
; going to the even one, however many digits are typed. Too big is
; OVERFLOW; too close to zero is 0.
; What it is (fin_type, for the cruncher): bit 7 set for a single (a "."
; or an exponent, or a "!" after it); 0 for digits alone, or a "%" after
; them; 4 for &H, 3 for &O or &, with the 16 bits in INDEX; and in the D
; builds VT_DBL for a double: more than 7 digits, a D exponent, or a "#"
; after it, as GW-BASIC 3.23 has them. In the D builds a double is made
; (VALTYP VT_DBL) for VT_DBL, and in FM_DBL for anything with no "!";
; else a single (VALTYP 0), and always a single in FM_ODD and FM_SNG.
; ----------------------------------------------------------------------------
MAXDIG          := 255          ; digits kept: all a line can hold
BIGLEN          := 136          ; fin_b's bytes (see fin_cvt)
FIN:
        stx     fin_mode
.if DIALECT = 5
        ; As GW-BASIC's FIN: a number too big prints "Overflow" once
        ; (ovf_mode 1), or with ON ERROR set is error 6. php/pha keep A
        ; and C.
        php
        pha
        lda     #$01
        sta     ovf_mode
        pla
        plp
        jsr     FIN0
        stz     ovf_mode
        rts
FIN0:
.endif
        ldy     #$00
        sty     fin_type
        sty     fin_dbl
        sty     fin_bl          ; N = 0
        sty     fin_nd          ; its digits, from the first that is not 0
        sty     fin_drop        ; digits past MAXDIG before the point
        sty     fin_stk         ; not 0: one of them was not 0
        sty     INDX            ; digits after the point
        sty     EXPON
        sty     fin_exh
        sty     LOWTR           ; bit 7 a point (bit 6 a second one),
        sty     EXPSGN          ; bit 1 a D, bit 0 an exponent
        sty     SERLEN          ; $FF: a minus
        jsr     fin_skip        ; VAL: a tab or line feed before it
        jcc     FIN9
        cmp     #'&'
        jeq     fin_amp
        cmp     #'-'
        bne     :+
        dec     SERLEN
        bra     FIN1
:       cmp     #'+'
        bne     FIN3
FIN1:
        jsr     fin_next
FIN2:
        jcc     FIN9
FIN3:
        cmp     #'.'
        beq     FIN10
        ora     #$20            ; E or e; D or d in the D builds
        cmp     #'e'
.if DOUBLES
        beq     @e
        cmp     #'d'
        bne     FIN7
        lda     #$02            ; a D: a double
        tsb     LOWTR
        bra     @exp
.else
        bne     FIN7
.endif
@e:     ldy     #1              ; E then L or Q is ELSE or EQV, not an
        lda     (TXTPTR),y      ; exponent: the number ends before it
        ora     #$20            ; (GW-BASIC's $CHKEL, MATH1.ASM 2972),
        cmp     #'l'            ; so 5ELSE is 5 and ELSE
        beq     FIN7
        cmp     #'q'
        beq     FIN7
@exp:
        lda     #$01            ; an exponent: no suffix after it
        tsb     LOWTR
        jsr     fin_next
        bcc     FIN5
        cmp     #TOKEN_MINUS
        beq     L3BA6
        cmp     #'-'
        beq     L3BA6
        cmp     #TOKEN_PLUS
        beq     FIN4
        cmp     #'+'
        beq     FIN4
        bra     FIN7
L3BA6:
        ror     EXPSGN          ; C=1: a minus
FIN4:
        jsr     fin_next
FIN5:
        jcc     GETEXP
        bra     FIN7

; ----------------------------------------------------------------------------
; FOUND A DECIMAL POINT
; ----------------------------------------------------------------------------
FIN10:
        ror     LOWTR
        bit     LOWTR
        bvc     FIN1            ; a second point ends the number

; ----------------------------------------------------------------------------
; NUMBER TERMINATED: WHAT IT IS, AND WHAT FOLLOWS IT
; ----------------------------------------------------------------------------
FIN7:
        lda     LOWTR           ; a "." or an exponent: a single
        and     #$81
        beq     :+
        dec     fin_type
:
.if DOUBLES
        lda     fin_nd          ; more than 7 digits, or a D: a double
        cmp     #8
        bcs     @dbl
        lda     LOWTR
        and     #$02
        beq     @got
@dbl:   lda     #VT_DBL
        sta     fin_type
@got:
.endif
        ; VAL: a number ended by byte 28, 29 or 31 is 0 (GW-BASIC 3.23,
        ; whose CHRGTR takes those as constants), VAL("12"+CHR$(28)) too.
        ; A % or ! after a number with no exponent is stepped over and
        ; changes nothing (12% is 12, 12.5% is 12.5), everywhere, keyboard
        ; INPUT too, in both dialects, as GW-BASIC 3.23; a ! makes it a
        ; single, and in the D builds a # a double. After an exponent
        ; they are not: the number ends before them, so 1E2% is 100 and
        ; then a Syntax error in program text and DATA, and ?Redo from
        ; start in keyboard INPUT; VAL and INPUT # read 100.
        jsr     fin_got
        bit     fin_mode
        bpl     @suffix
        cmp     #28
        beq     @zero
        cmp     #29
        beq     @zero
        cmp     #31
        beq     @zero
@suffix:
        lsr     LOWTR           ; C: an exponent was read
        bcs     @done
        cmp     #'%'
        beq     @eat
        cmp     #'!'
        bne     @hash
        lda     #$FF            ; "!": a single
        sta     fin_type
        sta     fin_dbl         ; (bit 7: not a double, even in FM_DBL)
        bra     @eat
@hash:
.if DOUBLES
        cmp     #'#'
        bne     @done
        lda     #VT_DBL         ; "#": a double
        sta     fin_type
.else
        bra     @done
.endif
@eat:   jsr     fin_get
@done:
.if DOUBLES
        ldx     #0              ; fin_dbl: VT_DBL to make a double; for
        lda     #FM_ODD|FM_SNG  ; an integer or single variable a single
        bit     fin_mode        ; whatever was typed, so the number is
        bne     @prec           ; rounded once
        ldx     #VT_DBL
        lda     fin_type
        cmp     #VT_DBL
        beq     @prec
        bit     fin_dbl
        bmi     @sng            ; a "!"
        lda     #FM_DBL
        bit     fin_mode
        bne     @prec
@sng:   ldx     #0
@prec:  stx     fin_dbl
.endif
        jmp     fin_cvt
@zero:  jmp     ZERO_FAC

; ----------------------------------------------------------------------------
; A DIGIT: INTO N, AFTER ANY BEFORE IT
; ----------------------------------------------------------------------------
FIN9:
        sbc     #'0'-1          ; C=0 for a digit: A = its value
        bit     LOWTR
        bpl     :+
        inc     INDX            ; one more after the point
:       ldx     fin_nd
        bne     @sig
        cmp     #0
        beq     @next           ; a 0 before the first digit: nothing
@sig:   cpx     #MAXDIG         ; (a line holds no more)
        bcs     @drop
        inc     fin_nd
        jsr     big_madd
@next:  jmp     FIN1
@drop:  ora     fin_stk         ; past MAXDIG: only whether it is 0,
        sta     fin_stk
        bit     LOWTR
        bmi     :+
        inc     fin_drop        ; and before the point, the scale
        bra     @next
:       dec     INDX            ; (after it, no scale)
        bra     @next

; ----------------------------------------------------------------------------
; ACCUMULATE DIGIT OF EXPONENT: EXPON (fin_exh its high byte) = EXPON*10
; + the digit, held once it is 1000 or more: with 255 digits at most, the
; number is then 0 or too big however much more it is.
; ----------------------------------------------------------------------------
GETEXP:
        sbc     #'0'-1          ; C=0 for a digit: A = its value
        sta     fin_t
        lda     fin_exh
        cmp     #>1000
        bcs     @held
        lda     EXPON
        asl     a               ; *2, kept in big_t and big_h
        rol     fin_exh
        sta     big_t
        ldx     fin_exh
        stx     big_h
        asl     a               ; *8
        rol     fin_exh
        asl     a
        rol     fin_exh
        clc                     ; *10
        adc     big_t
        tax
        lda     fin_exh
        adc     big_h
        sta     fin_exh
        txa
        clc                     ; and the digit
        adc     fin_t
        sta     EXPON
        bcc     @held
        inc     fin_exh
@held:  jmp     FIN4

; ----------------------------------------------------------------------------
; fin_cvt — FAC = N*10^E, N in fin_b (fin_stk: a little more), E =
; +-EXPON - INDX + fin_drop, as fin_dbl: a double (VT_DBL) or a single;
; FM_ODD rounds a single to odd. The sign is SERLEN's. With t = E plus
; N's digits, N*10^E lies from 10^(t-1) to 10^t: under -39 it is 0, over
; 40 too big, whatever N is (a number lies from about 2.9E-39 to 1.7E38).
;   E >= 0: N*10^E exactly; past 17 bytes it is too big.
;   E < 0, k = -E: Q = N*2^s/10^k, by s shifts and k divisions by 10,
;   each remainder kept as "a little more". s is worked out so that Q
;   has at least the bits a number has and three more: 27k/8 is more
;   than k*LOG2(10), the bits 10^k takes. k is 294 at most (255 digits,
;   t >= -39), so 1052 bits at most: BIGLEN.
; The exponent is then from Q's length less s, and the top bits of Q
; are the mantissa, the next byte the rounding byte, and the rest a
; little more (big_fac): rounded once.
; ----------------------------------------------------------------------------
fin_cvt:
        lda     fin_bl
        jeq     @zero           ; no digit that is not 0
        lda     EXPON           ; E, 16 bits, in fin_e
        ldx     fin_exh
        bit     EXPSGN
        bpl     :+
        eor     #$FF            ; (a minus)
        clc
        adc     #1
        pha
        txa
        eor     #$FF
        adc     #0
        tax
        pla
:       sec
        sbc     INDX
        bcs     :+
        dex
:       clc
        adc     fin_drop
        bcc     :+
        inx
:       sta     fin_e
        stx     fin_e+1
        stz     fin_s
        stz     fin_s+1
        clc                     ; N*10^E lies from 10^(t-1) to 10^t,
        adc     fin_nd          ; t = E + N's digits: under 10^-39
        tay                     ; when t < -39 (0), 10^39 or more when
        txa                     ; t > 40 (too big)
        adc     #0
        bmi     @tneg
        jne     @ovf
        cpy     #41
        jcs     @ovf
        bra     @tok
@tneg:  inc     a
        jne     @zero
        cpy     #<-39
        jcc     @zero
@tok:   lda     fin_e+1
        bmi     @neg
        lda     fin_e           ; E >= 0: N*10^E (E is 39 at most)
        jeq     @exp
        sta     fin_k
:       lda     #0
        jsr     big_madd
        lda     fin_bl
        cmp     #18
        jcs     @ovf            ; 2^136 or more
        dec     fin_k
        bne     :-
        jmp     @exp
@neg:   lda     #0              ; k = -E, 16 bits (294 at most)
        sec
        sbc     fin_e
        sta     fin_k
        lda     #0
        sbc     fin_e+1
        sta     fin_k+1
        lda     fin_k           ; s = 3k + 3k/8 (27k/8) + the bits
        sta     fin_s           ; wanted, less N's bits
        lda     fin_k+1
        sta     fin_s+1
        asl     fin_s
        rol     fin_s+1
        clc
        lda     fin_s
        adc     fin_k
        sta     fin_s
        sta     fin_t
        lda     fin_s+1
        adc     fin_k+1
        sta     fin_s+1
        lsr     a               ; 3k/8
        ror     fin_t
        lsr     a
        ror     fin_t
        lsr     a
        ror     fin_t
        tax
        lda     fin_t
        clc
        adc     fin_s
        sta     fin_s
        txa
        adc     fin_s+1
        sta     fin_s+1
        lda     #3*8+4
.if DOUBLES
        bit     fin_dbl
        bvc     :+
        lda     #7*8+4
:
.endif
        clc
        adc     fin_s
        sta     fin_s
        bcc     :+
        inc     fin_s+1
:       jsr     big_bits        ; less N's bits
        stx     fin_t
        eor     #$FF
        sec
        adc     fin_s
        sta     fin_s
        lda     fin_s+1
        sbc     fin_t
        sta     fin_s+1
        bcs     :+
        stz     fin_s           ; (no shift)
        stz     fin_s+1
:       jsr     big_shl
:       jsr     big_div10
        ora     fin_stk
        sta     fin_stk
        lda     fin_k
        bne     @dk
        dec     fin_k+1
@dk:    dec     fin_k
        lda     fin_k
        ora     fin_k+1
        bne     :-
@exp:   jsr     big_bits        ; the exponent: $80 + Q's bits - s
        clc
        adc     #$80
        bcc     :+
        inx
:       sec
        sbc     fin_s
        sta     FAC
        txa
        sbc     fin_s+1
        bmi     @zero           ; too close to zero
        bne     @ovf            ; too big
        ldx     #3              ; the mantissa: 3 bytes, or a double's 7
.if DOUBLES
        bit     fin_dbl
        bvc     :+
        ldx     #7
:
.endif
        jsr     big_fac
        lda     SERLEN
        sta     FACSIGN
        lda     FAC             ; under the smallest number: 0 (see
        jeq     @zero           ; above)
.if DOUBLES
        bit     fin_dbl
        bvc     :+
        jsr     dround
        bra     fin_typ
:
.endif
        lda     #FM_ODD
        bit     fin_mode
        bne     @odd
        jsr     ROUND_FAC
        bra     fin_typ
@odd:   lda     FACEXTENSION    ; rounded to odd: anything below sets
        ora     fp_sticky       ; the last bit
        beq     :+
        lda     #$01
        tsb     FAC_LAST
:       stz     FACEXTENSION
        stz     fp_sticky
        bra     fin_typ
@zero:  jsr     ZERO_FAC        ; (its mantissa 0 too, for MKS$)
        stz     FAC+1
        stz     FAC+2
        stz     FAC+3
        bra     fin_typ
@ovf:   lda     SERLEN
        sta     FACSIGN
        jsr     OVERFLOW        ; dialect 5: the largest number, on
fin_typ:                        ; VALTYP: what it was made
.if DOUBLES
        lda     fin_dbl
        sta     VALTYP
        bne     :+
        stz     FAC+4           ; a single: no double's bytes
        stz     FAC+5
        stz     FAC+6
        stz     FAC+7
:
.endif
        rts

; ----------------------------------------------------------------------------
; ADD (A) TO FAC, NOT ROUNDED (LOG).
; ----------------------------------------------------------------------------
ADDACCX:
        pha
        jsr     COPY_FAC_TO_ARG_ROUNDED
        pla
        jsr     FLOAT
        lda     ARGSIGN
        eor     FACSIGN
        sta     SGNCPR
        ldx     FAC
        jmp     FADDX

; ----------------------------------------------------------------------------
; var_fin_mode — X = FIN's mode for a variable of type A (VALTYP+1):
; FM_ODD for an integer, FM_DBL for a double, else FM_SNG. A, Y kept.
; ----------------------------------------------------------------------------
var_fin_mode:
        ldx     #FM_ODD
        cmp     #$80
        bcs     @rts
        ldx     #FM_SNG
.if DOUBLES
        cmp     #VN_DBL
        bne     @rts
        ldx     #FM_DBL
.endif
@rts:   rts

; ----------------------------------------------------------------------------
; fin_get — CHRGET for FIN; in program text (FM_PROG) NUMGET, so a space
; ends the number. fin_got: CHRGOT, or NUMGOT in program text. fin_next:
; fin_get, then fin_skip: past a tab or line feed at A, in VAL only
; (FM_VAL), as past a space (GW-BASIC's CHRGTR skips them). Return as
; CHRGET: C=0 for a digit. X and Y kept.
; ----------------------------------------------------------------------------
fin_next:
        jsr     fin_get
fin_skip:
        bcc     @rts            ; a digit
        bit     fin_mode
        bpl     @rts
        cmp     #9
        beq     fin_next
        cmp     #10
        beq     fin_next
        sec
@rts:   rts
fin_get:
        lda     #FM_PROG
        bit     fin_mode
        jne     NUMGET
        jmp     CHRGET
fin_got:
        lda     #FM_PROG
        bit     fin_mode
        jne     NUMGOT
        jmp     CHRGOT

; ----------------------------------------------------------------------------
; Big integers, for FIN and the D builds' DFOUT: fin_b, low byte first,
; fin_bl bytes long (0 is 0 bytes; the top byte is never 0).
; ----------------------------------------------------------------------------
; big_madd — fin_b = fin_b*10 + A (A < 10). Y kept.
big_madd:
        sta     big_c
        ldx     #0
@byte:  cpx     fin_bl
        beq     @top
        lda     fin_b,x         ; b*10 + c: b*2 into big_h:big_t,
        stz     big_h           ; b*8 into big_h:A, then the sum
        asl     a
        rol     big_h
        sta     big_t
        lda     big_h
        sta     big_u
        lda     big_t
        asl     a
        rol     big_h
        asl     a
        rol     big_h
        clc
        adc     big_t
        sta     big_t
        lda     big_h
        adc     big_u
        sta     big_h
        lda     big_t
        clc
        adc     big_c
        sta     fin_b,x
        lda     big_h
        adc     #0
        sta     big_c
        inx
        bra     @byte
@top:   lda     big_c           ; a new top byte
        beq     @rts
        sta     fin_b,x
        inc     fin_bl
@rts:   rts

; big_div10 — fin_b = fin_b/10, A = the remainder; the top byte goes when
; it comes to 0.
big_div10:
        lda     #0
        ldx     fin_bl
        beq     @rts
@byte:  dex
        ldy     #8
@bit:   asl     fin_b,x         ; a bit of the dividend in, a bit of
        rol     a               ; the quotient back in its place
        cmp     #10
        bcc     :+
        sbc     #10
        inc     fin_b,x
:       dey
        bne     @bit
        cpx     #0
        bne     @byte
        ldx     fin_bl
        ldy     fin_b-1,x
        bne     @rts
        dec     fin_bl
@rts:   rts

; big_bits — A (low), X (high) = the bits fin_b takes (it is not 0).
big_bits:
        ldx     fin_bl
        lda     fin_b-1,x
        ldy     #8
:       asl     a
        bcs     :+
        dey
        bra     :-
:       dex                     ; 8*(fin_bl-1) + Y
        stx     big_t
        stz     big_h
        asl     big_t
        rol     big_h
        asl     big_t
        rol     big_h
        asl     big_t
        rol     big_h
        tya
        clc
        adc     big_t
        ldx     big_h
        bcc     :+
        inx
:       rts

; big_shl1 — fin_b = fin_b*2 within its bytes: C = the bit out of the
; top. Y kept.
big_shl1:
        ldx     #0
        clc
@byte:  php
        cpx     fin_bl
        beq     @end
        plp
        rol     fin_b,x
        inx
        bra     @byte
@end:   plp
        rts

; big_shl — fin_b = fin_b * 2^fin_s: the whole bytes moved up, then the
; bits one at a time.
big_shl:
        lda     fin_s+1         ; the bytes: fin_s/8
        sta     big_h
        lda     fin_s
        lsr     big_h
        ror     a
        lsr     big_h
        ror     a
        lsr     big_h
        ror     a
        beq     @bits
        clc
        adc     fin_bl
        tay                     ; the new length
        ldx     fin_bl
        phy
@mv:    dex
        dey
        lda     fin_b,x
        sta     fin_b,y
        cpx     #0
        bne     @mv
@zero:  dey
        lda     #0
        sta     fin_b,y
        cpy     #0
        bne     @zero
        pla
        sta     fin_bl
@bits:  lda     fin_s
        and     #7
        beq     @rts
        sta     big_t
@bit:   jsr     big_shl1
        bcc     :+
        ldx     fin_bl          ; the bit out: a new top byte
        lda     #1
        sta     fin_b,x
        inc     fin_bl
:       dec     big_t
        bne     @bit
@rts:   rts

; big_fac — FAC+1 on: X bytes of fin_b, from its top bit, then the next
; byte to FACEXTENSION and whether anything below it, or fin_stk, is not
; 0 to fp_sticky.
big_fac:
        stx     big_t
        ldy     fin_bl
@top:   lda     fin_b-1,y       ; the top bit to bit 7
        bmi     :+
        jsr     big_shl1
        bra     @top
:       ldx     #0
@m:     jsr     @next
        sta     FAC+1,x
        inx
        cpx     big_t
        bne     @m
        jsr     @next
        sta     FACEXTENSION
        lda     fin_stk
:       cpy     #0
        beq     :+
        dey
        ora     fin_b,y
        bra     :-
:       sta     fp_sticky
        rts
@next:  lda     #0              ; the next byte down: Y of them are left
        cpy     #0
        beq     :+
        dey
        lda     fin_b,y
:       rts

fin_mode:
        .byte   0
fin_type:
        .byte   0

.segment "BUFFERS"
fin_dbl:        .res    1       ; VT_DBL: make a double
fin_nd:         .res    1
fin_drop:       .res    1
fin_stk:        .res    1
fin_exh:        .res    1       ; the exponent's high byte (EXPON low)
fin_e:          .res    2       ; E (fin_cvt)
fin_k:          .res    2
fin_t:          .res    1
fin_s:          .res    2       ; the shift
big_c:          .res    1
big_h:          .res    1
big_t:          .res    1
big_u:          .res    1
fin_bl:         .res    1
fin_b:          .res    BIGLEN
.segment "CODE"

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
        jsr     fin_get
        jsr     dialect_upper   ; VAL and INPUT may hold &h or &o
        ldy     #4              ; bits a digit
        cmp     #'H'
        beq     @hex
        dey
        cmp     #'O'
        beq     @oct
        jsr     fin_got         ; "&" alone: this is the first digit
        bra     @oct1
@oct:   jsr     fin_get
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
        sty     fin_type        ; 4 hex, 3 octal; INDEX keeps the 16 bits
        jsr     fin_got
        lda     INDEX+1
        ldy     INDEX
        jmp     GIVAYF
@ovf:
        lda     input_fin_sp    ; INPUT: Overflow, ?Redo from start,
        jne     inp_overflow    ; never trapped (GW-BASIC 3.23)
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
; FOUTV, FOUT1V — FOUT and FOUT1 for an expression's value: a double
; (VALTYP VT_DBL, the D builds) by DFOUT. FOUT itself takes FAC as a
; single, whatever VALTYP holds.
; ----------------------------------------------------------------------------
FOUTV:
        ldy     #$01
FOUT1V:
.if DOUBLES
        lda     VALTYP
        cmp     #VT_DBL
        jeq     DFOUT1
.endif
        bra     FOUT1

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
.if DIALECT = 5
; ----------------------------------------------------------------------------
; DIALECT 5 (GW-BASIC 3.23): BELOW .1, PLAIN DECIMAL WHEN THE PLACES AFTER
; THE POINT, ITS ZEROS AND THE DIGITS LESS TRAILING ZEROS, ARE NO MORE
; THAN THE 6 DIGITS A NUMBER HAS (GW-BASIC'S 7 OF ITS 7): .000001 AND
; .000123, BUT 1E-07 AND 1.234E-04. TRIED PLAIN FIRST: THE ZEROS ARE
; KNOWN, THE DIGITS ONLY ONCE THE TRAILING ZEROS ARE GONE (FOUT_TRY).
; ----------------------------------------------------------------------------
        lda     INDX
        cmp     #<-6
        bpl     FOUT_STD        ; .1 or more
        cmp     #<-11
        bmi     FOUT_STD        ; 6 zeros or more: E form
        sta     fout_x
        lda     FAC+1
        sta     fout_d
        lda     FAC+2
        sta     fout_d+1
        lda     FAC+3
        sta     fout_d+2
        ldy     STRNG2
        sty     fout_sign
        iny
        lda     #'.'
        sta     FOUTBUF,y
        sty     fout_pt
        lda     #<-6            ; -6-INDX zeros
        sec
        sbc     INDX
        tax
        lda     #'0'
:       iny
        sta     FOUTBUF,y
        dex
        bne     :-
        sty     STRNG2
        stz     INDX            ; no point among the digits
        stz     EXPON
        dec     fout_try
        jmp     L3CF2
FOUT_STD:
.endif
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
.if DIALECT = 5
        bit     fout_try        ; plain tried: more than 6 places?
        bpl     FOUT_EXP
        stz     fout_try
        tya
        sec
        sbc     fout_pt
        cmp     #7
        bcc     FOUT_EXP        ; no: it stays
        lda     fout_d          ; yes: E form after all
        sta     FAC+1
        lda     fout_d+1
        sta     FAC+2
        lda     fout_d+2
        sta     FAC+3
        lda     fout_sign
        sta     STRNG2
        ldx     #$01
        lda     fout_x
        clc
        adc     #3*BYTES_FP-5
        jmp     L3CD3
FOUT_EXP:
.endif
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

.if DIALECT = 5
fout_try:       .byte   0       ; bit 7: plain decimal tried
fout_x:         .byte   0       ; INDX, the digits, the sign's and the
fout_d:         .res    3       ; point's places, for E form after all
fout_sign:      .byte   0
fout_pt:        .byte   0
.endif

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
; ARG ^ FAC (Y = 0: 1)
; ----------------------------------------------------------------------------
FPWRT:
        jeq     EXP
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
        ; As GW-BASIC's $FPWR (MATH1.ASM 2238-2398), ARG = X and FAC = Y,
        ; neither 0. A whole |Y| under 32768 is worked out by multiplying
        ; (XTON: Knuth's binary method), so 2^N and N^2 are exact; any
        ; other by EXP(LOG(|X|)*|Y|), negated for X < 0 and Y odd. X < 0
        ; and Y not whole, or |Y| 2^24 or more (too big to tell odd from
        ; even), is Illegal function call. Y < 0 is 1/X^|Y|: an X^|Y| that
        ; overflows on the way makes it 0 (2^-200, 10^-39: too close to
        ; zero, where GW-BASIC 3.23's Overflow is its power routine failing
        ; part-way), and one that comes to 0 is an overflow.
        lda     ARGSIGN
        sta     pw_xsign
        lda     FACSIGN
        sta     pw_ysign
        stz     FACSIGN
        ldx     #TEMP3          ; |Y|
        ldy     #$00
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     FAC
        cmp     #$98
        bcc     @int
        lda     FAC_LAST        ; 2^23 or more: whole, the units last
        bra     @whole
@int:   jsr     INT
        lda     #TEMP3
        ldy     #$00
        jsr     FCOMP
        bne     @frac
        lda     FAC
        cmp     #$90
        bcc     @xton           ; whole and under 32768
        lda     CHARAC
@whole: sta     pw_odd          ; bit 0: Y is odd
        bit     pw_xsign
        bpl     @log
        lda     TEMP3
        cmp     #$99
        bcc     @log
        jmp     IQERR           ; X < 0, |Y| 2^24 or more
@frac:  bit     pw_xsign
        jmi     IQERR           ; X < 0, Y not whole
        stz     pw_odd
@log:   jsr     pw_arm
        lda     #$00
        jsr     MFA             ; |X|
        jsr     LOGX            ; LOG(|X|)*|Y|, not rounded on the way,
        lda     #TEMP3          ; as EXP keeps Y's 8 bits more
        ldy     #$00
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULX
        jsr     EXP
        jsr     pw_sign
        bcc     @inv
        jsr     NEGOP
        bra     @inv
@xton:  jsr     pw_arm
        jsr     QINT            ; N = |Y|
        lda     FAC_LAST
        sta     pw_n
        sta     pw_odd
        lda     FAC_LAST-1
        sta     pw_n+1
        lda     ARGSIGN         ; Z = X
        jsr     MFA
        ldx     #<pw_z
        ldy     #>pw_z
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #<CON_ONE       ; R = 1
        ldy     #>CON_ONE
        jsr     LOAD_FAC_FROM_YA
@mul:   lsr     pw_n+1          ; N = N/2; was it odd: R = R*Z
        ror     pw_n
        bcc     :+
        lda     #<pw_z
        ldy     #>pw_z
        jsr     FMULT           ; to single, each time, as GW-BASIC's
:       lda     pw_n
        ora     pw_n+1
        beq     @inv
        ldx     #<pw_r          ; Z = Z*Z
        ldy     #>pw_r
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #<pw_z
        ldy     #>pw_z
        jsr     LOAD_FAC_FROM_YA
        lda     #<pw_z
        ldy     #>pw_z
        jsr     FMULT
        ldx     #<pw_z
        ldy     #>pw_z
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #<pw_r
        ldy     #>pw_r
        jsr     LOAD_FAC_FROM_YA
        bra     @mul
@inv:   stz     pw_sp
        bit     pw_ysign
        bpl     @rts
        lda     FAC
        beq     @under
        lda     #<CON_ONE       ; 1/X^|Y|
        ldy     #>CON_ONE
        jmp     FDIV
@under: lda     #$00            ; X^|Y| came to 0: overflow, signed as
        jsr     pw_sign         ; X^Y would be
        bcc     :+
        lda     #$FF
:       sta     FACSIGN
        jmp     OVERFLOW
@rts:   rts

; pw_arm — for Y < 0, an overflow from here on (OVERFLOW) returns 0 from
; the routine that called pw_arm, at once, with no message or error.
pw_arm:
        bit     pw_ysign
        bpl     :+
        tsx
        inx
        inx
        stx     pw_sp
:       rts

; pw_sign — C=1 when X^Y is negative: X < 0 and Y odd. A kept.
pw_sign:
        pha
        clc
        bit     pw_xsign
        bpl     :+
        lda     pw_odd
        lsr     a               ; bit 0: odd
:       pla
        rts

pw_xsign:       .byte   0
pw_ysign:       .byte   0
pw_odd:         .byte   0
pw_n:           .word   0
pw_z:           .res    BYTES_FP
pw_r:           .res    BYTES_FP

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
; 2^Z for Z from 0 to 1: Hart #1302, GW-BASIC's $EXPCN (MATH1.ASM).
POLY_EXP:
        .byte   $06
        .byte   $74,$59,$88,$7C         ; .00020745577403
        .byte   $77,$26,$97,$E0         ; .00127100574569
        .byte   $7A,$1E,$1D,$C4         ; .00965065093202
        .byte   $7C,$63,$50,$5E         ; .05549656508324
        .byte   $7E,$75,$FE,$1A         ; .24022713817633
        .byte   $80,$31,$72,$18         ; .69314717213716
        .byte   $81,$00,$00,$00         ; 1

; ----------------------------------------------------------------------------
; "EXP" FUNCTION
;
; FAC = E ^ FAC = 2^Y, Y = FAC * LOG2(E): 2^INT(Y) times 2^(Y-INT(Y)) by
; POLY_EXP. Y is kept with its extension byte, not rounded, so the
; fraction has those 8 bits more.
; ----------------------------------------------------------------------------
EXP:
        lda     #<CON_LOG_E
        ldy     #>CON_LOG_E
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULX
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
        ldx     #BYTES_FP-1
L3E6C:
        lda     ARG,x
        ldy     FAC,x
        sta     FAC,x
        sty     ARG,x
        dex
        bpl     L3E6C
        lda     ARGSIGN
        ldy     FACSIGN
        sta     FACSIGN
        sty     ARGSIGN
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
        jsr     SERMAIN
        jmp     ROUND_FAC
; SERMAIN — P(FAC), STRNG2 at the table, not rounded at the end: the sums
; and products keep their 8 bits more all the way (POLYNOMIAL_ODD's
; last product too).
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
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULX
        lda     STRNG2
        ldy     STRNG2+1
        clc
        adc     #BYTES_FP
        bcc     L3ECB
        iny
L3ECB:
        sta     STRNG2
        sty     STRNG2+1
        jsr     LOAD_ARG_FROM_YA
        jsr     FADDX
        lda     #TEMP2
        ldy     #$00
        dec     SERLEN
        bne     L3EBE
        rts
