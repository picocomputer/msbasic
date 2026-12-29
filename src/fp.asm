.segment CODE

; ----------------------------------------------------------------------------
; FLOATING POINT: the arithmetic and the maths functions, for singles and
; doubles, in both dialects.
;
; A number is Microsoft's: an exponent byte and a mantissa of 24 bits (a
; single) or 56 (a double), the value m*2^(e-128), m from .5 to just under 1;
; exponent 0 is zero. So both run from 2^-128 to just under 2^127, and
; epsilon is 2^-23 and 2^-55. Otherwise the rules are IEEE 754's: + - * /,
; SQR and the conversions give the nearest number, a tie the even one. There
; are no infinities, NaNs or denormals: past the top is Overflow, and under
; the smallest number the nearest of it and 0.
;
; While a result is worked out, every number in FAC, in ARG, put by and in
; the constants has 8 bits more, the guard byte, and is cut, not rounded.
; It is rounded once, at the end (fp_rnd). A finished number's guard byte is
; 0, and a number anywhere outside this file is a finished one.
; The functions are within about half an epsilon to .8 of one of the true
; value. SIN, COS and TAN lose accuracy as X grows past about 1000, and
; near a multiple of PI the error is small but the result is smaller.
;
; The arithmetic is there twice, once for each size (fparith.s), for speed.
; The rest is there once and works at the size in use: fp_mode, bit 7 set
; for doubles, and fp_len, the mantissa's bytes with the guard byte, 4 or 8.
; fp_sng, fp_dbl or fp_val sets them before anything here is called.
;
; X, Y and A are lost everywhere unless it says so.
; ----------------------------------------------------------------------------
; The size: fp_sng singles, fp_dbl doubles, fp_val as VALTYP has it. X and Y
; kept.
fp_val: bit     VALTYP
        bvs     fp_dbl
fp_sng: stz     fp_mode
        lda     #4
        sta     fp_len
        rts
fp_dbl: lda     #$80
        sta     fp_mode
        lda     #8
        sta     fp_len
        rts

; Division by zero. Dialect 5, as GW-BASIC's DIV0S: an error if ON ERROR
; is set, else print "Division by zero" and go on with the largest
; number, sign as the dividend's (0/0: positive).
div0:
        ldx     #ERR_ZERODIV
.if DIALECT == 5
        jsr     fp_report
        lda     ARG
        beq     :+
        lda     ARGSIGN
:       sta     FACSIGN
        jmp     fp_saturate
.else
        jmp     ERROR
.end

; fp_mulex, fp_divex — what * and / begin with: the sign, and the exponent in
; fp_eh (high) and FAC. When a 0 settles it they go back past the caller.
fp_divex:
        stz     fp_stk
        lda     FAC
        beq     dx_0
        ldx     ARG
        beq     mx_0
        eor     #$FF            ; ARG-FAC+128 = ARG+(255-FAC)+1-128
        sec
        bra     mx_go
fp_mulex:
        stz     fp_stk
        lda     ARG
        beq     mx_0
        lda     FAC
        beq     mx_0
        clc
mx_go:  ldx     #0
        adc     ARG
        bcc     :+
        inx
:       eor     #$80            ; less 128
        bpl     :+
        dex
:       sta     FAC
        stx     fp_eh
        lda     FACSIGN
        eor     ARGSIGN
        sta     FACSIGN
        rts
mx_0:   pla
        pla
        stz     FAC
        rts
fp_left:
        ldx     fp_len          ; fp_stk: not 0 when ARG's mantissa is not
        lda     #0
:       ora     ARGM-1,x
        dex
        bne     :-
        sta     fp_stk
        rts
dx_0:   pla
        pla
        bra     div0
.namespace S
N = 4
.include "fparith.asm"
.end
.namespace D
N = 8
.include "fparith.asm"
.end

; fp_add, fp_mul and the rest: at the size in use, not rounded.
.macro fp_both name, op
{name}: scr_wrap SC_AR, fp_stk, 1 | SCR_KEEP, fp_mb, 5
        bit     fp_mode
        bmi     :+
        jmp     S.{op}
:       jmp     D.{op}
.end
        fp_both fp_add, add
        fp_both fp_div, div
; fp_chk — the exponent, 16 bits while it was worked out: past the top,
; OVERFLOW; below the smallest number, fp_low.
fp_chk: lda     fp_eh
        bmi     fp_zero
        bne     hop_OVERFLOW
        lda     FAC
        bne     ck_rts
; fp_low — exponent 0, below the smallest number, 2^-128, but half of it or
; more: the nearest is the smallest, and from exactly half the even one, 0.
fp_low: lda     FACM
        bpl     fp_zero         ; (norm: not even half)
        asl     a
        ora     fp_stk
        ldx     fp_len
        dex
:       ora     FACM,x
        stz     FACM,x
        dex
        bne     :-
        tax
        beq     fp_zero
        lda     #$80
        sta     FACM
        stz     fp_stk
        inc     FAC
ck_rts: rts
fp_zero:
        stz     FAC
        rts

; ----------------------------------------------------------------------------
; + - * / AND SQR, rounded: FAC = ARG op FAC.
; ----------------------------------------------------------------------------
FSUBT:  jsr     fp_neg
FADDT:  jsr     fp_add
        bra     fp_rnd
FMULTT: jsr     fp_mul
        bra     fp_rnd
FDIVT:  jsr     fp_div
        bra     fp_rnd
SQR:    lda     FACSIGN
        bpl     :+
        lda     FAC
        beq     :+
        jmp     bad
:       bit     fp_mode
        bmi     :+
        jsr     S.sqr
        bra     fp_rnd
:       jsr     D.sqr
fp_rnd: lda     FAC             ; FAC to the nearest, a tie to the even one
        beq     rnd_0
        ldx     fp_len
        lda     FACM-1,x
        stz     FACM-1,x
        asl     a
        bcc     rnd_rts
        bne     rnd_up
        lda     fp_stk
        bne     rnd_up
        lda     FACM-2,x
        lsr     a
        bcc     rnd_rts
rnd_up: dex
:       inc     FACM-1,x
        bne     rnd_rts
        dex
        bne     :-
        ror     FACM            ; (C=1)
        inc     FAC
        bne     rnd_rts
hop_OVERFLOW:
        jmp     OVERFLOW
rnd_0:  stz     FACSIGN         ; a 0 has no sign
rnd_rts:
        rts
; fp_negm — FAC's mantissa taken from 1, and the sign turned; fp_neg, only
; the sign.
fp_negm:
        ldx     fp_len
        sec
:       lda     #0
        sbc     FACM-1,x
        sta     FACM-1,x
        dex
        bne     :-
fp_neg: lda     FACSIGN
        eor     #$80
        sta     FACSIGN
        rts

; ----------------------------------------------------------------------------
; MOVING NUMBERS ABOUT, with their guard byte. fp_t0 to fp_t3 are in num_u
; (float.s); X says which, as an offset from fp_t0.
; ----------------------------------------------------------------------------
.macro fp_to n
        ldx     #n-fp_t0
        jsr     fp_sta
.end
.macro fp_from n
        ldx     #n-fp_t0
        jsr     fp_ldfacx
.end
.macro fp_arg n
        ldx     #n-fp_t0
        jsr     fp_ldargx
.end
fp_stt0:
        ldx     #0
fp_sta: ldy     #0              ; FAC put by, fp_stb: ARG
        .byte $2C
fp_stb: ldy     #ARGSIGN-FACSIGN
        scr_take SC_AR, fp_stk, 6
        lda     fp_len
        inc     a
        sta     fp_cn
:       lda     FACSIGN,y
        sta     fp_t0,x
        inx
        iny
        dec     fp_cn
        bpl     :-
        scr_drop SC_AR, fp_stk, 6
        rts
fp_ldt0:
        ldx     #0
fp_ldargx:
        ldy     #ARGSIGN-FACSIGN ; ARG had back, fp_ldfacx: FAC
        .byte $2C
fp_ldfacx:
        ldy     #0
        scr_take SC_AR, fp_stk, 6
        lda     fp_len
        inc     a
        sta     fp_cn
:       lda     fp_t0,x
        sta     FACSIGN,y
        inx
        iny
        dec     fp_cn
        bpl     :-
        scr_drop SC_AR, fp_stk, 6
        rts
fp_sqt0:
        jsr     fp_stt0         ; FAC put by, then squared
fp_sq:  jsr     fp_a2b          ; FAC*FAC
        bra     fp_mul
fp_polt0:
        jsr     fp_polyk        ; FAC = P(FAC)*fp_t0, P the series X
        jsr     fp_ldt0
        bra     fp_mul
fp_mulk:
        jsr     fp_ldk          ; FAC*constant X
        fp_both fp_mul, mul
fp_polyk:
        bit     fp_mode         ; FAC = P(FAC)
        bpl     :+
        inx
:       lda     ktl,x           ; (XRAM: portal 1 steps through it)
        sta     RIA_ADDR1
        lda     kth,x
        sta     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        fp_both fp_poly, poly
fp_a2b: ldx     #9
:       lda     FACSIGN,x
        sta     ARGSIGN,x
        dex
        bpl     :-
        rts
fp_b2a: ldx     #9
:       lda     ARGSIGN,x
        sta     FACSIGN,x
        dex
        bpl     :-
        rts
; fp_ldk — ARG = constant X (fpconst.s, k_).
fp_one: ldx     #k_one          ; ARG = 1
fp_ldk: scr_wrap SC_AR, fp_stk, 6
        txa                     ; 5 or 9 bytes each
        stx     fp_t
        asl     a
        asl     a
        bit     fp_mode
        bpl     :+
        asl     a
        adc     fp_t
        adc     #<unsafe(k_d)
        ldy     #>unsafe(k_d)
        bra     :++
:       adc     fp_t
        adc     #<unsafe(k_s)
        ldy     #>unsafe(k_s)
:       sta     RIA_ADDR1       ; (XRAM: portal 1, set at each use)
        bcc     :+
        iny
:       sty     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        fp_both fp_ldb, ldb
; fp_byte — FAC = the signed byte in A.
fp_byte:
        stz     FACSIGN
        tax
        bpl     :+
        dec     FACSIGN
        eor     #$FF
        inc     a
:       ldy     #0
        ldx     #$88
fp_iv:  stx     FAC
        sta     FACM
        ldx     #7
:       stz     FACM,x
        dex
        bne     :-
        sty     FACM+1
        fp_both fp_norm, norm

; ----------------------------------------------------------------------------
; fp_split — the whole number nearest FAC added to fp_ik, FAC = the rest, -.5
; to .5: SIN, COS and TAN take off quarter turns with it, ATN quarters, EXP
; and X^Y eighths. Straight after a multiply it takes in the product's byte
; below the guard byte, fp_xb; fp_split0 has none.
; ----------------------------------------------------------------------------
fp_split0:
        stz     fp_xb
fp_split:
        lda     FAC             
        sec
        sbc     #$80
        bcc     is_rts
        stz     fp_w
        stz     fp_w+1
        tay
        beq     is_0
        lsr     a
        lsr     a
        lsr     a
        cmp     fp_len
        bcs     is_no           ; no fraction left
        jsr     fp_shl
is_0:   lda     FACSIGN
        pha
        bit     FACM
        bpl     is_s
        inc     fp_w            ; a half or more: up, and the rest the other way
        bne     :+
        inc     fp_w+1
:       jsr     fp_negm
is_s:   pla
        asl     a               ; fp_ik plus or minus fp_w
        bcs     :+
        lda     fp_ik
        adc     fp_w
        sta     fp_ik
        lda     fp_ik+1
        adc     fp_w+1
        bra     :++
:       lda     fp_ik
        sbc     fp_w
        sta     fp_ik
        lda     fp_ik+1
        sbc     fp_w+1
:       sta     fp_ik+1
        lda     #$80
        sta     FAC
        stz     fp_stk
        bra     fp_norm
is_no:  stz     FAC
is_rts: rts

; ----------------------------------------------------------------------------
; SIN, COS, TAN: X in quarter turns, the nearest whole one taken off, then a
; series in what is left, 1/8 turn at most. Below 2^-30 SIN and TAN are X.
; ----------------------------------------------------------------------------
fp_quars:
        lda     FAC             ; below 2^-30: X itself, and that is all
        cmp     #$62
        bcc     qu_x
        lda     #0
fp_quart:
        sta     fp_ik
        ldx     #k_2pi
        jsr     fp_mulk
        jsr     fp_split
        jmp     fp_sqt0
qu_x:   pla
        pla
        rts
SIN:    scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_TRIG, fp_w, 4
        jsr     fp_quars
        bra     sc_g
COS:    scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_TRIG, fp_w, 4
        lda     #1
        jsr     fp_quart
sc_g:
        lda     fp_ik
        lsr     a
        bcs     sc_c
        ldx     #p_sin-ktl
        jsr     fp_polt0
        bra     sc_s
sc_c:   ldx     #p_cos-ktl
        jsr     fp_polyk
sc_s:   lda     fp_ik
        and     #2
        beq     :+
        jsr     fp_neg
:       jmp     fp_rnd
TAN:    scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_TRIG, fp_w, 4
        jsr     fp_quars        ; f/Q(f^2), or past 1/8 turn -Q/f
        ldx     #p_tan-ktl
        jsr     fp_polyk
        lda     fp_ik
        lsr     a
        bcs     :+
        jsr     fp_ldt0
        jmp     FDIVT
:       jsr     fp_a2b
        fp_from fp_t0
        jsr     fp_neg
        jmp     FDIVT

; ----------------------------------------------------------------------------
; ATN: PI/2 - ATN(1/X) above 1; then with c the nearest quarter, ATN X =
; ATN c + ATN((X-c)/(1+X*c)), the last by its series.
; ----------------------------------------------------------------------------
ATN:    scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_ATN, fp_w, 4, fp_fl, 2
        lda     FACSIGN
        sta     fp_sg
        stz     FACSIGN
        lda     FAC
        cmp     #$81
        ror     fp_fl           ; bit 7: above 1
        bpl     :+
        jsr     fp_one
        jsr     fp_div
:       jsr     fp_stt0
        stz     fp_ik
        lda     FAC
        cmp     #3
        bcc     at_p            ; (too small to matter)
        inc     FAC
        inc     FAC
        jsr     fp_split0
        lda     FAC
        beq     :+
        dec     FAC
        dec     FAC
:       lda     fp_ik
        beq     at_p
        fp_to fp_t1
        lda     fp_ik
        jsr     fp_byte
        dec     FAC
        dec     FAC
        jsr     fp_ldt0
        jsr     fp_mul
        jsr     fp_one
        jsr     fp_add
        fp_arg fp_t1
        jsr     fp_div
at_p:   jsr     fp_sqt0
        ldx     #p_atn-ktl
        jsr     fp_polt0
        lda     fp_ik
        beq     :+
        clc
        adc     #k_at1-1
        tax
        jsr     fp_ldk
        jsr     fp_add
:       bit     fp_fl
        bpl     :+
        jsr     fp_neg
        ldx     #k_at1+3        ; PI/4, doubled
        jsr     fp_ldk
        inc     ARG
        jsr     fp_add
:       lda     FACSIGN
        eor     fp_sg
        sta     FACSIGN
        jmp     fp_rnd

; ----------------------------------------------------------------------------
; LOG: X = m*2^e, m from .707 to 1.414; LOG2(m) is a series in
; s = (m-1)/(m+1); LOG X = (LOG2(m) + e)*LN 2.
; fp_log2 — FAC = LOG2(m), fp_ex = e.
; ----------------------------------------------------------------------------
fp_log2:
        lda     FAC
        eor     #$80            ; (less 128)
        sta     fp_ex
        lda     #$80
        sta     FAC
        lda     FACM
        cmp     #$B5
        bcs     :+
        inc     FAC
        dec     fp_ex
:       jsr     fp_one
        dec     ARGSIGN
        jsr     fp_add          ; m-1
        fp_to fp_t1
        jsr     fp_one
        inc     ARG
        jsr     fp_add          ; m+1
        fp_arg fp_t1
        jsr     fp_div
        jsr     fp_sqt0
        ldx     #p_log-ktl
        jmp     fp_polt0
LOG:    scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_LOG, fp_ex, 1
        lda     FAC
        beq     bad
        lda     FACSIGN
        bpl     :+
bad:    jmp     IQERR           ; not a number this function takes
:       jsr     fp_log2
        lda     fp_ex
        beq     :+
        jsr     fp_stt0
        lda     fp_ex
        jsr     fp_byte
        jsr     fp_ldt0
        jsr     fp_add
:       ldx     #k_ln2
        jsr     fp_mulk
        jmp     fp_rnd

; ----------------------------------------------------------------------------
; EXP: X*LOG2(E) = k + j/8 + f; 2^f is a series, 2^(j/8) one of 8 constants.
; ----------------------------------------------------------------------------
EXP:    scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_EXP, fp_w, 4, fp_sg, 1
        stz     fp_sg
        lda     FAC             ; from 512 up: far out of range
        cmp     #$8A
        bcs     ex_big
        stz     fp_ik
        stz     fp_ik+1
        ldx     #k_l2e
        jsr     fp_mulk
        jsr     fp_acc8
ex_fin: lda     FAC             ; FAC = f in eighths
        beq     :+
        sec
        sbc     #3
        bcs     :+
        lda     #0
:       sta     FAC
        jsr     fp_stt0
        ldx     #p_exp-ktl      ; 2^f - 1
        jsr     fp_polt0
        lda     fp_ik
        and     #7
        .assert k_ex0 == 0
        tax
        jsr     fp_ldk          ; t = 2^(j/8): t*(2^f-1) + t
        ldx     #fp_t1-fp_t0    ; (put by from ARG)
        jsr     fp_stb
        jsr     fp_mul
        fp_arg fp_t1
        jsr     fp_add
        ldx     #3
:       lda     fp_ik+1
        asl     a
        ror     fp_ik+1
        ror     fp_ik
        dex
        bne     :-
        clc
        lda     FAC
        adc     fp_ik
        sta     FAC
        lda     #0
        adc     fp_ik+1
        sta     fp_eh
        jsr     fp_chk
        jmp     fp_rnd
fp_acc8y:  fp_arg fp_t2                 ; FAC*Y, then
        jsr     fp_mul
fp_acc8:
        lda     FAC             ; fp_ik = the whole eighths, FAC the rest; far out of
                                ; range: past the caller
        beq     a8_rts
        cmp     #$80+11
        bcs     a8_big
        adc     #3
        sta     FAC
        jmp     fp_split
a8_big: pla                     ; 0, or too big, SG its sign
        pla
ex_big: lda     FACSIGN
        bpl     :+
        stz     FAC
        stz     FACSIGN
        rts
:       jsr     OVERFLOW
        lda     fp_sg
        sta     FACSIGN
a8_rts: rts

; ----------------------------------------------------------------------------
; X^Y, X in ARG and Y in FAC. A whole Y under 64 in size is multiplied out;
; else 2^(Y*LOG2(X)), with Y times LOG2's whole part worked out exactly. A
; negative X needs a whole Y.
; ----------------------------------------------------------------------------
FPWRT:  scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_PWR, fp_w, 7
        lda     FAC
        bne     :+
        jsr     fp_one          ; X^0
        jmp     fp_b2a
:       lda     ARG
        bne     :+
        lda     FACSIGN
        stz     FAC             ; 0^Y
        asl     a
        bcc     a8_rts
        stz     ARGSIGN
        jmp     div0
:       ldx     #fp_t3-fp_t0    ; X
        jsr     fp_stb
        fp_to fp_t2                 ; Y
        stz     fp_ik
        stz     fp_ik+1
        jsr     fp_split0
        stz     fp_sg
        lda     FAC
        bne     pw_fr
        lda     fp_ik
        lsr     a
        ror     a
        and     fp_t3           ; X under 0 and Y odd
        sta     fp_sg
        lda     fp_t2+1
        cmp     #$87
        bcs     pw_g
        fp_from fp_t3
        stz     FACSIGN
        lda     fp_ik
        bit     fp_t2
        bpl     :+
        eor     #$FF
        inc     a
        pha
        jsr     fp_one
        jsr     fp_div
        pla
:       sta     fp_ex
        stz     fp_fl
pw_l:   lsr     fp_ex
        bcc     pw_s
        jsr     fp_stt0
        lda     fp_fl
        beq     :+
        fp_arg fp_t1
        jsr     fp_mul
:       fp_to fp_t1
        inc     fp_fl
        lda     fp_ex
        beq     pw_e
        fp_from fp_t0
pw_s:   jsr     fp_sq
        bra     pw_l
pw_fr:  lda     fp_t3
        bpl     pw_g
        jmp     bad
pw_g:   lda     fp_t2+1         ; Y from 2^80 up is as good as 2^80
        cmp     #$D1
        bcc     :+
        lda     #$D0
        sta     fp_t2+1
:       fp_from fp_t3
        stz     FACSIGN
        jsr     fp_log2
        jsr     fp_stt0
        stz     fp_ik
        stz     fp_ik+1
        lda     fp_ex
        jsr     fp_byte
        jsr     fp_acc8y
        fp_to fp_t1
        fp_from fp_t0
        jsr     fp_acc8y
        fp_arg fp_t1
        jsr     fp_add
        jsr     fp_split0
        jsr     ex_fin
pw_e:   lda     fp_sg
        sta     FACSIGN
        jmp     fp_rnd

; ----------------------------------------------------------------------------
; INT: the whole number at or below FAC.
; ----------------------------------------------------------------------------
INT:    scr_wrap SC_AR, fp_stk, 6
        lda     FAC
        sec
        sbc     #$81
        bcs     :+
        lda     FAC
        beq     in_rts
        lda     FACSIGN
        bpl     in_z
        jsr     fp_one          ; -1 to 0: -1
        dec     ARGSIGN
        jmp     fp_b2a
in_z:   stz     FAC
in_rts: rts
:       inc     a               ; whole places
        pha
        lsr     a
        lsr     a
        lsr     a
        tax                     ; the byte they end in
        pla
        inx
        cpx     fp_len
        dex
        bcs     in_rts
        and     #7
        tay
        stz     fp_t
        lda     #$FF            ; the fraction's bits
:       dey
        bmi     in_cl
        lsr     a
        bra     :-
in_cl:  and     FACM,x          ; out, and T not 0 if there were any
        tsb     fp_t
        eor     FACM,x
        sta     FACM,x
        lda     #$FF
        inx
        cpx     fp_len
        bcc     in_cl
        lda     fp_t
        beq     in_rts
        lda     FACSIGN
        bpl     in_rts
        jsr     fp_one
        dec     ARGSIGN
        jmp     fp_add

; fp_cmp — A = 1, 0 or $FF as FAC is above, equal to or below ARG.
fp_cmp: lda     FAC
        ora     ARG
        beq     cm_rts
        lda     FAC
        bne     :+
        lda     ARGSIGN
        eor     #$80
        bra     cm_s
:       lda     ARG
        beq     cm_as
        lda     FACSIGN
        eor     ARGSIGN
        bmi     cm_as
        ldx     #0
        lda     FAC
        cmp     ARG
        bne     cm_d
:       lda     FACM,x
        cmp     ARGM,x
        bne     cm_d
        inx
        cpx     fp_len
        bcc     :-
        lda     #0
cm_rts: rts
cm_d:   ror     a               ; C=1: FAC the bigger in size
        eor     FACSIGN
        eor     #$80
        bra     cm_s
cm_as:  lda     FACSIGN
cm_s:   asl     a               ; bit 7: below
        lda     #1
        bcc     cm_rts
        lda     #$FF
        rts

; ----------------------------------------------------------------------------
; TO WHOLE NUMBERS
; fp_whole — fp_w = FAC's size (its sign not looked at) as a whole number,
; C=1 when it is 65536 or more. C on entry: 1, the fraction rounded, a half
; up; 0, dropped, but a negative number's up to the next one when there is
; any, so it is INT's.
; ----------------------------------------------------------------------------
fp_whole:
        scr_wrap SC_AR, fp_stk, 6
        scr_wrap SC_WHOLE, fp_w, 2 | SCR_KEEP
        php
        stz     fp_w
        stz     fp_w+1
        jsr     fp_val
        lda     FAC
        beq     @done           ; 0
        sec
        sbc     #$80            ; the bits before the point
        bcc     @small          ; under a half
        cmp     #17
        bcs     @big
        tay
        beq     @rest
        stz     fp_xb
        jsr     fp_shl
@rest:  plp
        bcc     @int
        asl     FACM            ; the half
        bcc     @rts
@up:    inc     fp_w
        bne     @ok
        inc     fp_w+1
        beq     @over           ; 65536
@ok:    clc
@rts:   rts
@small: plp
        bcs     @ok
@int:   bit     FACSIGN
        bpl     @ok
        ldx     fp_len
        lda     #0
:       ora     FACM-1,x
        dex
        bne     :-
        tax
        beq     @ok
        bra     @up
@big:   plp
@over:  sec
        rts
@done:  plp
        clc
        rts
fp_shl: bit     fp_mode
        bmi     :+
        jmp     S.shly
:       jmp     D.shly

; ----------------------------------------------------------------------------
; BETWEEN THE SIZES
; FRCSNG — a double (VALTYP VT_DBL) made the nearest single, as GW-BASIC's
; CSNG; anything else is left as it is. VALTYP 0.
; CDBLF — FAC made a double: a single gains four 0 bytes (exactly the same
; number, as GW-BASIC's CDBL). X and Y kept.
; ----------------------------------------------------------------------------
FRCSNG:
        scr_wrap SC_AR, fp_stk, 6
        lda     VALTYP
        cmp     #VT_DBL
        bne     frc_rts
        stz     VALTYP
        stz     fp_stk
; frc_low — FAC, worked out as a double, made the nearest single: FACM+3 is
; the guard byte now.
frc_low:
        lda     FACM+4
        ora     FACM+5
        ora     FACM+6
        ora     FACM+7
        tsb     fp_stk
        jsr     fp_sng
        jmp     fp_rnd
CDBLF:
        lda     VALTYP
        cmp     #VT_DBL
        beq     frc_rts
        lda     #VT_DBL
        sta     VALTYP
fp_wide:                        ; (numout.s: a single's bytes as a double's)
        stz     FACM+3
        stz     FACM+4
        stz     FACM+5
        stz     FACM+6
        stz     FACM+7
frc_rts:
        rts

; ----------------------------------------------------------------------------
; MKD$ AND CVD (file.s has MKS$ and CVS).
; ----------------------------------------------------------------------------
MKD_FN:
        scr_wrap SC_CV, cv_num, BYTES_VAL
        jsr     CHKNUM
        jsr     CDBLF
        ldx     #<cv_num
        ldy     #>cv_num
        jsr     dstore
        ldy     #BYTES_DBL-1
        jmp     mk_copy         ; file.s

CVD_FN:
        scr_wrap SC_CV, cv_num, BYTES_VAL
        ldy     #BYTES_DBL-1
        jsr     cv_copy         ; file.s
        jmp     dload_fac

.include "fpconst.asm"
