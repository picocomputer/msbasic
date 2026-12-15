.segment "CODE"

MANTISSA_BYTES     := BYTES_FP - 1

; ----------------------------------------------------------------------------
; THE S BUILDS' ARITHMETIC: + - * /, normalizing and rounding, for
; singles, written for their 3 mantissa bytes. The D builds have one copy
; for singles and doubles instead, taking the size (double.s); what both
; use (ZERO_FAC, fac_min, OVERFLOW, SHIFT_RIGHT for QINT, the packing,
; FCOMP's ends, ...) is outside the .if blocks.
; ----------------------------------------------------------------------------
.if !DOUBLES
; ----------------------------------------------------------------------------
; FAC = ARG - FAC
; ----------------------------------------------------------------------------
FSUBT:
        jsr     o1_negsgn       ; (A = the new FACSIGN)
        eor     ARGSIGN
        sta     SGNCPR
        lda     FAC             ; Z from FAC for FADDT (bra keeps it)
        bra     FADDT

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
; jsr keeps (FLAGS: FADDX's first instruction tests it; FADD gets it
; from LOAD_ARG_FROM_YA's last lda FAC, FSUBT from its own lda FAC, and
; eval.s op_add calls FADDT by jcc straight after op_flt, which must
; leave Z from FAC).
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
        stz     ARGEXTENSION    ; (Y is not read again before it is set:
        ldx     #FAC            ; SHIFT_RIGHT and the tay below set it)
        bra     L3683
L367F:
        stz     FACEXTENSION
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
.endif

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

.if !DOUBLES
; ----------------------------------------------------------------------------
; ADD MANTISSAS OF FAC AND ARG INTO FAC
; ----------------------------------------------------------------------------
FADD4:
        clc                     ; (C=1 when the exponents were the same)
        adc     ARGEXTENSION
        sta     FACEXTENSION
        ldx     #MANTISSA_BYTES
:       lda     FAC,x
        adc     ARG,x
        sta     FAC,x
        dex                     ; (keeps C)
        bne     :-
        bra     NORMALIZE_FAC5  ; C: the carry out of the top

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
        bcs     norm_low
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

; norm_low — the exponent came to 0 or less (A = how much less, Z set
; for 0): under 2^-129, 0; at exactly 0 (2^-129 up to 2^-128) the
; nearest number is the smallest, 2^-128. (mathfn.s EXP comes here
; with Z set, from its lda FAC.)
; fac_min — exponent 0 (X = the last mantissa byte, FACSIGN the sign):
; FAC = 2^-128, but 0 for 2^-129 itself, halfway.
norm_low:
        bne     ZERO_FAC
        ldx     #BYTES_FP-1
.endif
fac_min:
        lda     FAC+1
        eor     #$80
        ora     FACEXTENSION
        ora     fp_sticky
        sta     FAC+1
:       ora     FAC,x           ; anything below the top bit: not halfway
        stz     FAC,x
        dex
        bne     :-
        stz     FACEXTENSION
        stz     fp_sticky
        tay
        beq     ZERO_FAC
        lda     #$80
        sta     FAC+1
        inx
        stx     FAC
        rts

; ----------------------------------------------------------------------------
; 2'S COMPLEMENT OF FAC
; ----------------------------------------------------------------------------
COMPLEMENT_FAC:
        jsr     o1_negsgn

; ----------------------------------------------------------------------------
; 2'S COMPLEMENT OF FAC MANTISSA ONLY
; ----------------------------------------------------------------------------
; FAC+1 to FAC+3 and FACEXTENSION taken from 0. X kept (QINT holds a
; count in it across the call); Y comes back 0; A and the flags are not
; used by the callers (NORMALIZE_FAC2 sets them, QINT does txa).
; o1_negm — the same for Y mantissa bytes (dneg_mant: a double's 7).
; ----------------------------------------------------------------------------
COMPLEMENT_FAC_MANTISSA:
        ldy     #MANTISSA_BYTES
o1_negm:
        sec
        lda     #$00
        sbc     FACEXTENSION
        sta     FACEXTENSION
:       lda     #$00
        sbc     FAC,y
        sta     FAC,y
        dey
        bne     :-
        rts

.if !DOUBLES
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
.endif
; ----------------------------------------------------------------------------
; OVERFLOW: reached where an rts goes back to whoever asked for the
; arithmetic (JOVP has dropped a level where there is one).
; Armed by X^Y (pw_arm): FAC 0, FACSIGN kept, C=1, back from the routine
; that armed it, with no message or error.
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
        lda     pw_sp           ; X^Y (pw_arm)
        beq     :+
        tax
        txs
        stz     pw_sp
        stz     FAC
        sec
        rts
:
.if DIALECT = 5
        lda     crunch_sp       ; the cruncher's FIN: the number stays
        jne     crunch_unwind   ; as typed (dialect 4 gets there by ERROR)
        phx
        phy
        ldx     #ERR_OVERFLOW
        jsr     fp_report
        lda     input_fin_sp
        beq     ovf_error
.else
        ldx     #ERR_OVERFLOW
        lda     input_fin_sp
        beq     ovf_error
        lda     TRAPPTR+1       ; ON ERROR: trapped (ERROR disarms it)
        bne     ovf_error
        jsr     ovf_words
        lda     input_fin_sp    ; (not 0: tested above)
.endif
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
        lda     #QT_INPUT_OVERFLOW-msgs
        jmp     msg_out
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
; In the D builds a double's too (GW-BASIC's largest double,
; 1.701411834604692D+38). X is lost (no caller needs it). Returns N=1,
; Z=0 (from the dex to $FF), as the lda #$FF it had left them.
fp_saturate:
        lda     #$FF
        ldx     #BYTES_VAL-1
:       sta     FAC,x
        dex
        bpl     :-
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
.if !DOUBLES
SHIFT_RIGHT1:
        ldx     #RESULT-1
.endif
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

.if !DOUBLES
; ----------------------------------------------------------------------------
; FAC = ARG * FAC
; FLAG: FMULTT and FMULX are entered with Z set from FAC: eval.s op_mul
; (op_flt's lda FAC, kept by its clc and the jcc), mathfn.s's g_mul and
; o2_lmul (their lda FAC).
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
        stz     fp_sticky       ; nothing has fallen off yet (FLAGS: stz
        beq     fmul_rts        ; keeps the caller's Z from FAC)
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
        stz     RESULT
        stz     RESULT+1
        stz     RESULT+2
        lda     FACEXTENSION
        jsr     MULTIPLY1
        lda     FAC+3
        jsr     MULTIPLY1
        lda     FAC+2
        jsr     MULTIPLY1
        lda     FAC+1
        jsr     MULTIPLY2
        jmp     o1_mtop         ; (FDIVX's end: a half or more is too big
                                ; after all; div_ovf's FACSIGN = SGNCPR is
                                ; what ADD_EXPONENTS left in it already)
; mul_top (ram.s; 0 at a cold start): bit 7, FMULX took FAC's
; exponent one less.

.endif

; ----------------------------------------------------------------------------
; UNPACK NUMBER AT (Y,A) INTO ARG
; FLAGS: it ends with lda FAC, so Z is set from FAC for FADDX, FMULX and
; FDIVX, which test it first (FADD falls into FADDT).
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
fmul_rts:                       ; (FMULX's 0 * ARG)
        rts

.if !DOUBLES
; MULTIPLY1 and its loop are placed after LOAD_ARG_FROM_YA, not beside
; FMULX, for speed (see msbasic.s on where code sits): the loop from
; L38A7 to its bne stays on one page in 4S and 5S. Each taken branch that
; crosses a page costs a cycle, 24 or more to a multiply.
; ----------------------------------------------------------------------------
; MULTIPLY ARG BY (A) INTO RESULT
; ----------------------------------------------------------------------------
; FLAGS: a 0 byte goes to SHIFT_RIGHT1, whose adc #$08 adds C: C=1, as
; MULTIPLY2 leaves it (its last lsr shifts out the end marker), makes it
; a shift of 8. Only the first call (FACEXTENSION) can come with C=0,
; from ADD_EXPONENTS; RESULT is still 0 then, so the shift of 9 that
; makes changes nothing.
MULTIPLY1:
        beq     mul_zero        ; (falls into MULTIPLY2: a byte is
                                ; seldom 0)
MULTIPLY2:
        lsr     a
        ora     #$80
L38A7:
        tay
        bcc     L38C3
        clc                     ; (left unrolled: a loop here makes the
        lda     RESULT+2        ; maths functions a quarter slower)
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
        bne     L38A7           ; (C=1 at the end: see MULTIPLY1)
        rts
mul_zero:                       ; (C as it came: see above)
        jmp     SHIFT_RIGHT1
.endif

; ----------------------------------------------------------------------------
; ADD EXPONENTS OF ARG AND FAC
; (CALLED BY FMULX)
;
; ALSO CHECK FOR OVERFLOW, AND SET RESULT SIGN
; ----------------------------------------------------------------------------
; add_exp_nz — the same with A = ARG's exponent and no test for a 0 ARG
; (A = 0 is not taken for one): EXP's N+$81 (mathfn.s). The only entry
; in the D builds, which multiply in double.s.
.if !DOUBLES
ADD_EXPONENTS:
        lda     ARG
        beq     ZERO
.endif
add_exp_nz:
        clc
        adc     FAC
        bcc     L393C
        bmi     JOVS
        clc
        .byte   $2C
L393C:
        bpl     ZERO
        adc     #$80            ; (0: the product may still round up to
                                ; the smallest number, norm_low)
o1_setexp:                      ; FAC = A, FACSIGN = SGNCPR (FDIVX too)
        sta     FAC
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
; POP RETURN ADDRESS AND SET FAC=0 (also double.s o1_dsgn, for dmulx and
; ddivx)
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

.if !DOUBLES
; ----------------------------------------------------------------------------
; FAC = ARG / FAC
; FLAG: FDIVT and FDIVX are entered with Z set from FAC (FDIVX's first
; jeq tests it): eval.s op_div (op_flt's lda FAC), mathfn.s's g_div and
; o2_ldiv (their lda FAC).
; ----------------------------------------------------------------------------
FDIVT:
        jsr     FDIVX
        jmp     ROUND_FAC
; FDIVX — the quotient, not rounded. The exponent is worked out whole
; first, as ddiv does: ARG's less FAC's plus $81 (-125 to 383), the
; quotient's when its first bit is 1; a first bit of 0 takes one off
; (NORMALIZE_FAC2). 0 or less: 0. 257 or more: too big. 256 is too big
; only when the first bit is 1 (1E38/.75 fits): then FAC's is taken as
; 255 and the quotient moved up one bit at the end instead (mul_top, as
; FMULX). The sign is SGNCPR's at every exponent (-4E-39/1 stays
; negative).
FDIVX:
        jeq     L3A02
        stz     fp_sticky       ; nothing has fallen off yet
        stz     mul_top
        lda     ARG
        beq     @zero           ; 0 / FAC
        sec
        sbc     FAC
        bcs     @up
        sbc     #$7E            ; C=0: ARG - FAC + 256 - 127, 0 to 255
        bcc     @zero           ; when the exponent fits (0: norm_low)
        bra     @fac
@zero:  jmp     ZERO_FAC
@up:    adc     #$80            ; C=1: ARG - FAC + $81
        bcc     @fac
        bne     div_ovf         ; 257 or more
        dec     a               ; 256: 255, a bit up at the end
        dec     mul_top
@fac:   jsr     o1_setexp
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
        bra     L39C7
L39F2:
        lda     #$01            ; then 8 bits more, FACEXTENSION, so the
        bne     L39C4           ; quotient has 32 bits (LOG inside X^Y
L39F6:                          ; needs them)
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
        bra     o1_mtop
:       sta     fp_sticky
; o1_mtop — the end of FDIVX and FMULX: when mul_top says the exponent
; was taken one less, a result with its first bit 1 is too big after all
; (div_ovf), else it moves up one bit, normal at that exponent.
o1_mtop:
        bit     mul_top
        bpl     COPY_RESULT_INTO_FAC
        lda     RESULT          ; exponent 256: too big after all when
        bmi     div_ovf         ; the first bit is 1
        asl     FACEXTENSION    ; else up one bit, normal at 255
        rol     RESULT+2
        rol     RESULT+1
        rol     RESULT
        bra     COPY_RESULT_INTO_FAC
div_ovf:
        lda     SGNCPR
        sta     FACSIGN
        jmp     OVERFLOW
.endif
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

.if !DOUBLES
; ----------------------------------------------------------------------------
; COPY RESULT INTO FAC MANTISSA, AND NORMALIZE
; ----------------------------------------------------------------------------
COPY_RESULT_INTO_FAC:
        ldx     #MANTISSA_BYTES-1 ; (X is free: NORMALIZE_FAC2 uses it)
:       lda     RESULT,x
        sta     FAC+1,x
        dex
        bpl     :-
        jmp     NORMALIZE_FAC2
.endif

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
; fin_skip — before the number, past a tab or line feed at A (and the
; spaces after it), in VAL only (FM_VAL), as past a space (GW-BASIC's
; CHRGTR skips them). Inside the number they end it, as a space does.
; Return as CHRGET: C=0 for a digit. X and Y kept.
; ----------------------------------------------------------------------------
fin_skip:
        bcc     @rts            ; a digit
        bit     fin_mode
        bpl     @rts
        cmp     #9
        beq     :+
        cmp     #10
        sec
        bne     @rts
:       jsr     CHRGET
        bra     fin_skip
@rts:   rts

; ----------------------------------------------------------------------------
; ROUND FAC, AND STORE WHERE FORPNT POINTS: a RAM address here (NEXT has
; looked it up, eval.s; LET looks it up itself, misc1.s fp_map)
; ----------------------------------------------------------------------------
SETFOR:
        ldx     FORPNT
        ldy     FORPNT+1

; ----------------------------------------------------------------------------
; ROUND FAC, AND STORE AT (Y,X). A 0 is four 0 bytes, whatever the
; arithmetic left in FAC's mantissa (so MKS$ of any 0 is four zeros).
; Returns A = FAC, Y = 0, and the flags of lda FAC (FAC = 0: Z=1, N=0).
; o1_sto — the same at INDEX (misc1.s LET2). o1_pack — FAC packed at
; INDEX, Y = its last byte: 3, or a double's 7 (dstore); the same
; returns.
; ----------------------------------------------------------------------------
STORE_FAC_AT_YX_ROUNDED:
        stx     INDEX
        sty     INDEX+1
o1_sto: jsr     ROUND_FAC
        ldy     #MANTISSA_BYTES
o1_pack:
        lda     FAC
        bne     @byte
@zero:  sta     (INDEX),y
        dey
        bpl     @zero
        iny                     ; Y = 0, Z=1 N=0
        rts
@byte:  lda     FAC,y           ; the mantissa from the end; the first
        cpy     #1              ; byte with the sign in its top bit
        bne     :+
        lda     FACSIGN
        ora     #$7F
        and     FAC+1
:       sta     (INDEX),y
        dey
        bne     @byte
        lda     FAC
        sta     (INDEX)
        rts

.if !DOUBLES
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
.endif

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
RTS15:                          ; FLAG: for FAC > 0, C=0 here (the rol of
        rts                     ; a clear sign bit): mathfn.s's LOGX
                                ; reads it in its sbc #$7F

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
; UNARY checks the argument is a number first. INT and FIX of an integer
; are the integer (GW-BASIC's VINT).
; ----------------------------------------------------------------------------
FIX_FN:
        jsr     CHKNUM
        lda     VALTYP
        cmp     #VT_INT
        beq     CSNG_FN
.if DOUBLES
        cmp     #VT_DBL         ; a double: dfix (double.s)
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
.if DOUBLES
        ldx     #MANTISSA_BYTES ; a single; o1_cmp: DEST set, X the
o1_cmp: stx     fp_l            ; mantissa bytes (double.s dcmpm: a double)
.endif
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
.if DOUBLES
:       iny                     ; the rest, to the size in fp_l
        lda     (DEST),y
        cmp     FAC,y
        bne     L3B0A
        cpy     fp_l
        bcc     :-
        lda     #$00            ; equal: A=0, Z=1, C=1 (the cpy), as the
        rts                     ; S builds' sbc leaves them
.else
        iny
        lda     (DEST),y
        cmp     FAC+2
        bne     L3B0A
        iny
        lda     (DEST),y
        sec
        sbc     FAC_LAST
        beq     L3B32           ; A=0: equal
.endif
L3B0A:                          ; (FLAGS: C from the cmp or sbc before
        lda     FACSIGN         ; it: 1, (DEST) bigger in size)
        bcc     L3B10
        eor     #$FF
L3B10:
        bra     SIGN2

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
        jsr     QINT            ; (it comes back with Y=0, used below)
        sty     FACEXTENSION
        lda     FACSIGN
        sty     FACSIGN
        eor     #$80            ; FLAGS: C = not the sign, for
        rol     a               ; NORMALIZE_FAC1 (C=0: complement)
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
; (X) = THE MODE, FM_* (defines.s): 0 for program text (the cruncher,
; and a number kept there as typed), FM_VAL for VAL, FM_ODD for an
; integer variable, and in the D builds FM_DBL for a double variable and
; VAL, FM_SNG for a single variable. E and e are exponents everywhere; D
; and d too in the D builds (decision "D exponents"): VAL, files and
; DATA may hold e or d.
; A space ends the number, wherever it is read (decisions "Spaces end
; names and numbers" and "A space ends a number in data too"): the
; number is read with NUMGET, which does not skip spaces, so 1 2 is 1
; and then 2, never 12, and - 5 is a minus alone, 0, then 5. The number
; ends with TXTPTR on the byte after it, not past any spaces; the caller
; takes spaces after it as it takes them anywhere (CHRGOT).
; The number is read whole first: its first MAXDIG significant digits
; as one integer N (fin_b), and its power of ten E. Digits past them are
; dropped (decision "Reading numbers: nearest to the last digit, not any
; length"): one before the point still counts in E, one after it changes
; nothing, and no note is kept of whether one was not 0. Then N*10^E is
; made the nearest number it can be, rounding once, at the end, worked
; out exactly as big integers (big_*), a halfway case going to the even
; one. So a number of up to MAXDIG digits reads as the nearest; a longer
; one as the nearest to its first MAXDIG, which can be one step off in
; the last place when its dropped digits sit across a halfway point. Too
; big is OVERFLOW; from 2^-129 up to 2^-128, 2^-128 (but 2^-129 itself
; 0); under that, 0 (decision 191, as for any result).
; What it is (fin_type, for the cruncher): bit 7 set for a single (a "."
; or an exponent, or a "!" after it); 0 for digits alone, or a "%" after
; them; 4 for &H, 3 for &O or &, with the 16 bits in INDEX; and in the D
; builds VT_DBL for a double: more than 7 digits, a D exponent, or a "#"
; after it, as GW-BASIC 3.23 has them. In the D builds a double is made
; (VALTYP VT_DBL) for VT_DBL, and in FM_DBL for anything with no "!";
; else a single (VALTYP 0), and always a single in FM_ODD and FM_SNG.
; ----------------------------------------------------------------------------
; MAXDIG — the significant digits kept. A double's 56-bit mantissa needs
; 18 to name each one (LIST shows up to 18: numout.s); two more are
; guard digits. What is dropped is then under 10^-19 of the number, less
; than a hundredth of a double's last step, so the nearest to the kept
; digits is the nearest to the whole number but where the dropped digits
; straddle a halfway point: rare, and then one step off. N, 20 digits,
; fits 9 bytes.
MAXDIG          = 20
FIN_K           = 39+MAXDIG     ; fin_cvt's k at most
.if DOUBLES
FIN_Q           = 7*8+4         ; fin_cvt's bits wanted, at most
.else
FIN_Q           = 3*8+4
.endif
BIGLEN          = (3*FIN_K + 3*FIN_K/8 + FIN_Q + 7)/8 ; fin_b's bytes
.assert BIGLEN >= 18, error, "fin_b: fin_cvt's E >= 0 reaches 18 bytes"
FIN:
        stx     fin_mode
.if DIALECT = 5
        ; As GW-BASIC's FIN: a number too big prints "Overflow" once
        ; (ovf_mode 1), or with ON ERROR set is error 6. ldy/sty keep A
        ; and C (FLAGS: FIN0 reads C, "C=0 if digit", from the caller's
        ; CHRGET); N and Z are not read (FIN0's ldy #0 sets them).
        ldy     #$01
        sty     ovf_mode
        jsr     FIN0
        stz     ovf_mode
        rts
FIN0:
.endif
        ldy     #$00            ; (A and C kept for fin_skip)
        ldx     #o1_fin0_end-fin_type-1
:       stz     fin_type,x      ; fin_type to fin_e (ram.s, in a row)
        dex
        bpl     :-
        sty     INDX            ; digits after the point
        sty     LOWTR           ; bit 7 a point (bit 6 a second one),
        sty     EXPSGN          ; bit 1 a D, bit 0 an exponent
        sty     SERLEN          ; $FF: a minus
        jsr     fin_skip        ; VAL: a tab or line feed before it
        jcc     FIN9            ; a digit (no hop: the usual way)
        cmp     #'&'
        jeq     fin_amp
        cmp     #'-'
        bne     :+
        dec     SERLEN
        bra     FIN1
:       cmp     #'+'
        bne     FIN3
FIN1:
        jsr     NUMGET
FIN2:
        jcc     FIN9            ; (no hop: a signed number in DATA)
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
        jsr     txt_pk          ; exponent: the number ends before it
        ora     #$20            ; (GW-BASIC's $CHKEL, MATH1.ASM 2972),
        cmp     #'l'            ; so 5ELSE is 5 and ELSE
        beq     FIN7
        cmp     #'q'
        beq     FIN7
@exp:
        lda     #$01            ; an exponent: no suffix after it
        tsb     LOWTR
        jsr     NUMGET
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
        jsr     NUMGET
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
        jsr     NUMGOT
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
.if DOUBLES
        sta     fin_dbl         ; (bit 7: not a double, even in FM_DBL)
.endif
        bra     @eat
@hash:
        cmp     #'#'
        bne     @done
.if DOUBLES
        lda     #VT_DBL         ; "#": a double
        sta     fin_type
.else
        ; The S builds: a "#" where GW-BASIC takes it as a double's
        ; suffix (no exponent, no "!" or "%" before it). The number ends
        ; before it; fin_dbl not 0 (only here in the S builds) tells
        ; crunch_num (program.s) to keep its digits (cn_dbl), so 12345678#
        ; lists as GW-BASIC lists it, not 1.2345678E+07# (decision 188).
        sta     fin_dbl
        bra     @done
.endif
@eat:   jsr     NUMGET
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
        bra     fin_cvt
@zero:  jmp     ZERO_FAC

; ----------------------------------------------------------------------------
; A DIGIT: INTO N, AFTER ANY BEFORE IT
; ----------------------------------------------------------------------------
FIN9:
        sbc     #'0'-1          ; C=0 for a digit: A = its value
        ldx     fin_nd
        bne     @sig
        cmp     #0
        beq     @scale          ; a 0 before the first digit: the scale
@sig:   cpx     #MAXDIG
        bcs     @drop
        inc     fin_nd
        jsr     big_madd
@scale: bit     LOWTR
        bpl     @next
        inc     INDX            ; one more after the point
@next:  jmp     FIN1
@drop:  bit     LOWTR           ; past MAXDIG: after the point nothing,
        bmi     @next           ; before it the scale
        inc     fin_drop
        bra     @next

; ----------------------------------------------------------------------------
; ACCUMULATE DIGIT OF EXPONENT: fin_e = fin_e*10 + the digit, held once
; it is 768 or more: no count of digits typed (under 256) can then
; bring the number into range, so it is 0 or too big.
; ----------------------------------------------------------------------------
GETEXP:
        sbc     #'0'-1          ; C=0 for a digit: A = its value
        ldx     fin_e+1
        cpx     #>1000
        bcs     @held
        ldx     #fin_e
        jsr     o4_x10          ; (misc1.s: under 768, so never refused)
@held:  jmp     FIN4

; ----------------------------------------------------------------------------
; fin_cvt — FAC = N*10^E, N in fin_b, E = +-fin_e - INDX + fin_drop,
; as fin_dbl: a double (VT_DBL) or a single; FM_ODD rounds a single to
; odd. The sign is SERLEN's. With t = E plus N's digits, N*10^E lies
; from 10^(t-1) to 10^t: under -39 it is 0, over 40 too big, whatever N
; is (a number lies from about 2.9E-39 to 1.7E38).
;   E >= 0: N*10^E exactly; past 17 bytes it is too big.
;   E < 0, k = -E: Q = N*2^s/10^k, by s shifts and k divisions by 10,
;   each remainder kept as "a little more" (fin_stk), which a halfway
;   case needs: Q alone can look like one. s is worked out so that Q
;   has at least the bits a number has and three more: 27k/8 is more
;   than k*LOG2(10), the bits 10^k takes. k is FIN_K at most (MAXDIG
;   digits, t >= -39), so N*2^s is BIGLEN bytes at most (N alone, MAXDIG
;   digits, is less).
; The exponent is then from Q's length less s, and the top bits of Q
; are the mantissa, the next byte the rounding byte, and the rest a
; little more (big_fac): rounded once.
; ----------------------------------------------------------------------------
fin_cvt:
        lda     fin_bl
        beq     @to_zero        ; no digit that is not 0
        lda     fin_e+1         ; E, 16 bits, back in fin_e
        ldy     fin_e
        bit     EXPSGN
        bpl     :+
        jsr     o3_neg          ; (a minus; eval.s)
:       tax
        tya
        sec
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
        bne     @to_ovf
        cpy     #41
        bcc     @tok
@to_ovf: jmp     @ovf
@tneg:  inc     a
        beq     @past_zero
@to_zero: jmp     @zero
@past_zero:
        cpy     #<-39
        bcc     @to_zero
@tok:   lda     fin_e+1
        bmi     @neg
        lda     fin_e           ; E >= 0: N*10^E (E is 39 at most)
        beq     @to_exp
        sta     fin_k
:       lda     #0
        jsr     big_madd
        lda     fin_bl
        cmp     #18
        bcs     @to_ovf         ; 2^136 or more
        dec     fin_k
        bne     :-
@to_exp:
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
        lda     #3*8+4          ; (FIN_Q: the most of these)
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
:       ldx     #10             ; numout.s's divider (keeps fin_k)
        jsr     no_div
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
        lda     FAC             ; exponent 0, 2^-129 up to 2^-128: the
        bne     :+              ; nearest is 2^-128, sign kept, but 0
        ldx     big_t           ; for 2^-129 itself (fac_min, as for any
        jsr     fac_min         ; result: decision 191); X = big_fac's
        bra     fin_typ         ; mantissa bytes, the last one's index
:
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
@odd:
.if DOUBLES
        jsr     o1_odd          ; rounded to odd (double.s)
.else
        lda     FACEXTENSION    ; rounded to odd: anything below sets
        ora     fp_sticky       ; the last bit
        beq     :+
        lda     #$01
        tsb     FAC_LAST
:       stz     FACEXTENSION
        stz     fp_sticky
.endif
        bra     fin_typ
@zero:  jsr     ZERO_FAC        ; (a 0's mantissa is never read: o1_pack
        bra     fin_typ         ; stores 0s, as after any arithmetic)
@ovf:   lda     SERLEN
        sta     FACSIGN
        jsr     OVERFLOW        ; dialect 5: the largest number, on
fin_typ:                        ; VALTYP: what it was made
.if DOUBLES
        lda     fin_dbl
        sta     VALTYP
        jeq     o1_zlo          ; a single: no double's bytes (double.s;
.endif                          ; A and the flags kept)
        rts

; ----------------------------------------------------------------------------
; var_fin — FIN for a variable of type VALTYP+1, in its mode (X):
; FM_ODD for an integer, FM_DBL for a double, else FM_SNG. Entered with A
; and C as CHRGET left them (C=0: a digit), which reach FIN unchanged.
; INPUT and READ (input.s), INPUT # (file.s).
; ----------------------------------------------------------------------------
var_fin:
        php                     ; FLAG: the caller's CHRGET flags, for FIN
        pha
        lda     VALTYP+1
        ldx     #FM_ODD
        cmp     #$80
        bcs     @go
        ldx     #FM_SNG
.if DOUBLES
        cmp     #VN_DBL
        bne     @go
        ldx     #FM_DBL
.endif
@go:    pla
        plp
        jmp     FIN

; ----------------------------------------------------------------------------
; Big integers, for FIN and numbers as text (numout.s): fin_b, low byte first,
; fin_bl bytes long (0 is 0 bytes; the top byte is never 0).
; ----------------------------------------------------------------------------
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
        stz     big_h
        txa
        asl     a
        rol     big_h
        asl     a
        rol     big_h
        asl     a
        rol     big_h
        sty     big_t
        clc
        adc     big_t
        ldx     big_h
        bcc     :+
        inx
:       rts

; (big_bits comes before big_madd for speed, for PRINT's numbers: see
; msbasic.s on where code sits.)
; big_madd — fin_b = fin_b*10 + A (A < 10). Y kept.
big_madd:
        sta     big_c
        ldx     #0
@byte:  cpx     fin_bl
        beq     @top
        lda     fin_b,x         ; b*10 + c, big_h:A: (b*4 + b)*2 + c.
        sta     big_t           ; Each rol big_h leaves C=0 (big_h is
        stz     big_h           ; 9 at most), so no clc is needed
        asl     a
        rol     big_h
        asl     a
        rol     big_h
        adc     big_t
        bcc     :+
        inc     big_h
:       asl     a
        rol     big_h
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

; big_shl1 — fin_b = fin_b*2 within its bytes: C = the bit out of the
; top. Y kept.
big_shl1:
        phy
        ldy     fin_bl          ; (not 0 where it is called)
        ldx     #0
        clc
:       rol     fin_b,x
        inx
        dey
        bne     :-
        ply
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
        txa
        bne     @mv             ; (A = 0 at the end, for @zero)
@zero:  dey
        sta     fin_b,y
        bne     @zero           ; (Z from the dey)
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

; fin_type to big_t are in zero page (ram.s). fin_b, the digits,
; is the start of num_u, the number union, plain RAM here in the code.
;
; num_u, the number union: 92 bytes, 118 in the D builds (numout's
; digits reach furthest). From its start:
; - fin_b (float.s): FIN's digits, BIGLEN bytes, while FIN reads a
;   number.
; - numout's big number: fin_b's first NO_BIG bytes (24, or 32 in the D
;   builds; numout.s says why), while no_digits works out a number's
;   digits (FOUT, PRINT USING's digits, LIST's num_list).
; - the maths functions' numbers, g_sv to M_B (mathfn.s, MATH_LEN), while
;   SQR, LOG, EXP, ^, SIN, COS, TAN or ATN runs.
; - PRINT USING's number, pu_sign to pu_buf (using.s), NO_BIG to PU_END,
;   while pu_number lays out one value (and pu_k between two, across no
;   FRMEVL).
; - numout's own numbers (numout.s): LIST's, no_try to no_t, from
;   BIGLEN, over PRINT USING's; the digits, dfo_d to no_r, PU_END to
;   NO_END; while FOUT, num_list or pu_number makes a number's text.
; Why they never meet: a maths function reads and prints no number, and
; FIN and FOUT run no maths function. PRINT USING's number runs FOUT and
; no_digits but no FIN and no maths function. LIST's num_list (no_check)
; reads its text back with FIN while numout's own are live: FIN uses
; at most BIGLEN bytes of fin_b, below LIST's own. The places are
; asserted (here, using.s, numout.s). An error part-way (Overflow in
; dialect 5 prints its words and goes on: fp_report prints no number)
; abandons whatever was using the union.
;
; dfo_t (numout.s), D's digits while no_digits makes them (and no_r
; after), is also the cruncher's number (program.s crunch_num: cn_end, cn_code, cn_tmp,
; cn_val), from FIN's return until the number's bytes are in KBUF. The
; cruncher runs no FOUT (its FIN and QINT touch no dfo_t); LIST's
; numbers (kbuf_fits's list_len) come after the line is crunched.
;
; NUM_U_LEN is the most any of them reaches, written out here because
; .res needs it before the later files say it; the assert below keeps it
; exact.
.if DOUBLES
NUM_U_LEN       = 118
.else
NUM_U_LEN       = 92
.endif
num_u:          .res    NUM_U_LEN
fin_b           = num_u
.assert NUM_U_LEN = .max(.max(BIGLEN, MATH_LEN), .max(PU_END, NO_END)), error, "num_u: set NUM_U_LEN to the most its users reach"
.assert pu_sign >= fin_b + NO_BIG, error, "num_u: PRINT USING's number over numout's"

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
; INDEX: the value; fin_e (0 from FIN): the hex digits.
; ----------------------------------------------------------------------------
; is_hexdig — A, a character: C=0 and A = its value (0 to 15) for a hex
; digit, either case; else C=1 and A = (the character, upper case) less
; 'A', mod 256. X and Y kept. (The cruncher's &H too, program.s.)
is_hexdig:
        jsr     dialect_upper
        sec
        sbc     #'0'
        cmp     #10
        bcc     @rts            ; 0 to 9
        sbc     #'A'-'0'        ; (C=1)
        cmp     #6
        bcs     @rts
        adc     #10             ; A to F: 10 to 15, C=0
@rts:   rts

fin_amp:
        stz     INDEX
        stz     INDEX+1
        jsr     NUMGET
        jsr     dialect_upper   ; VAL and INPUT may hold &h or &o
        ldy     #4              ; bits a digit
        cmp     #'H'
        beq     @hex
        dey
        cmp     #'O'
        beq     @oct
        jsr     NUMGOT          ; "&" alone: this is the first digit
        bra     @oct1
@oct:   jsr     NUMGET
@oct1:  bcs     @end
        cmp     #'8'
        bcs     @bad
        bra     @add
@hex:   jsr     NUMGET          ; the hex digits are read as they come,
        jsr     is_hexdig       ; spaces too (GW-BASIC's LOPHEX); X and
.if DIALECT = 4                 ; Y kept
        bcc     @hdig
        cmp     #'Z'-'A'+1      ; G to Z straight after the digits
        bcc     @bad
        bra     @end
.else
        bcs     @end
.endif
@hdig:  inc     fin_e
        ldx     fin_e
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
        jsr     NUMGOT
        lda     INDEX+1
        ldy     INDEX
        jmp     GIVAYF
@ovf:
        lda     input_fin_sp    ; INPUT: Overflow, ?Redo from start,
        jne     inp_overflow    ; never trapped (GW-BASIC 3.23)
        jmp     o3_iovf         ; eval.s: Overflow
@bad:
        lda     input_fin_sp    ; INPUT: ?Redo from start (CONERR)
        jne     inp_unwind
        jmp     SYNERR

; ----------------------------------------------------------------------------
; PRINT "IN <LINE #>"
; ----------------------------------------------------------------------------
INPRT:
        lda     #QT_IN-msgs
        jsr     msg_out
        lda     CURLIN+1
        ldx     CURLIN

; ----------------------------------------------------------------------------
; PRINT A,X AS DECIMAL INTEGER
; ----------------------------------------------------------------------------
; LINPRTNS is the same without the sign's space in front (FOUT1 with
; Y=0, STR$'s entry): LIST, SAVE and the cold-start banner start their
; numbers in column 0.
LINPRT:
        ldy     #$01            ; FOUT's Y
        .byte   $2C             ; BIT $00A0: skips the ldy #0
LINPRTNS:
        ldy     #$00
        phy                     ; FLOAT2 does not promise to keep Y
        sta     FAC+1
        stx     FAC+2
        ldx     #$90
        sec
        jsr     FLOAT2
        ply
        jsr     FOUT1
        jmp     STROUT

; ----------------------------------------------------------------------------
; C_ZERO — a zero for a variable not found (eval.s var_none): only its first
; two bytes, the exponent 0 and the sign 0, are read as a number; the
; mantissa that LOAD_FAC_FROM_YA picks up after them (NEGOP's first
; bytes) is never looked at in a 0. (It was the tail of CON_HALF, 0.5,
; which nothing else read.)
C_ZERO:
        .byte   $00,$00

; ----------------------------------------------------------------------------
; NEGATE VALUE IN FAC. An integer stays one, but -(-32768) is the single
; 32768, as GW-BASIC's INEG.
; ----------------------------------------------------------------------------
NEGOP:
        lda     VALTYP
        cmp     #VT_INT
        bne     @flt
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jsr     o3_neg          ; (eval.s: V set only for -32768)
        jvc     GIVINT          ; (no hop: the usual way)
        jsr     FRCFLT          ; -32768: as a single, then negated
@flt:   lda     FAC
        beq     L3E0F
; o1_negsgn — FACSIGN turned over; A = it, N and Z from it.
o1_negsgn:
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN
L3E0F:
        rts

; "ABS" FUNCTION. Of an integer an integer, as GW-BASIC's $IABS; of
; -32768 the single 32768 (NEGOP).
ABS:
        lda     VALTYP
        cmp     #VT_INT
        bne     :+
        lda     FAC_LAST-1
        bmi     NEGOP
        rts
:       lsr     FACSIGN
        rts

; "SGN" FUNCTION. An integer, -1, 0 or 1, for any number, as GW-BASIC's
; SGN (CONIA).
SGN:
        lda     VALTYP
        cmp     #VT_INT
        bne     @flt
        lda     FAC_LAST-1
        ora     FAC_LAST
        beq     @give           ; 0
        lda     FAC_LAST-1
        jsr     SIGN2           ; -1 or 1 by the top bit
@give:  tay
        bmi     :+
        lda     #$00
:       jmp     GIVINT
@flt:   jsr     SIGN
        bra     @give

; "INT" FUNCTION: an integer's is itself (GW-BASIC's VINT).
INT_FN:
        lda     VALTYP
        cmp     #VT_INT
        beq     @rts
.if DOUBLES
        cmp     #VT_DBL
        jeq     dint
.endif
        jmp     INT
@rts:   rts
