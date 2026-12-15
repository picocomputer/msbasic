.segment "CODE"

; ----------------------------------------------------------------------------
; THE MATHS FUNCTIONS: SQR, LOG, EXP and X^Y here; SIN, COS, TAN and ATN
; in trig.s. Decision "Maths functions: correct to about one step": SQR,
; LOG and EXP give the true value to within about one step in the last
; bit. Decision "Maths functions in double precision": in the D builds
; they and SIN, COS, TAN, ATN and ^ work in double precision when given
; a double, giving a double, by the same methods as for singles (as
; GW-BASIC's /D switch); a single still gets a single. Decision "S
; dialect for speed, D dialect for accuracy": in the D builds a single's
; SIN, COS, TAN and X^Y are worked out as doubles and rounded once
; (sng_go, trig.s), and SQR is the exact root for both sizes; the S
; builds' are tuned for speed (Newton SQR, trig.s's single series).
;
; So the functions are written once, with the g_ primitives below: in
; the S builds these are the single routines themselves; in the D builds
; each picks the single or the double one by VALTYP (bit 6, VT_DBL), so
; VALTYP says which precision a function is working in. For singles the
; arithmetic is the unrounded kind (FADDX, FMULX, FDIVX; for doubles
; daddx, dmulx, ddivx), which keeps FACEXTENSION's 8 bits more in FAC
; between steps; g_round rounds. Numbers in memory are
; packed, 4 bytes or 8: the temporaries here are BYTES_VAL long, and a
; constant is named by its single (ldk), which o2_k turns into its double.
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; The functions' numbers. Only one function runs at a time, but X^Y runs
; LOG and EXP, TAN runs SIN and COS, and every function the polynomials:
; so M_A holds SQR's, trig_reduce's, or LOG's and EXP's; M_B X^Y's, or
; TAN's and ATN's; g_sv, poly_x and poly_w are their own. All of them
; are in num_u, the number union (float.s), over the conversions'
; numbers (FIN's and numout's): a maths function reads and prints no
; number, and FIN and FOUT run no maths function. PRINT USING's number
; (pu_sign to pu_buf, using.s) is there too, clear of numout's part.
; ----------------------------------------------------------------------------
; trig_reduce's mantissa and constant: a single's are 3 bytes by 12 (the
; S builds); in the D builds a double's 7 by 24 (a single runs as a
; double there).
.if DOUBLES
TRIG_N  = DMB
TRIG_C  = 24
.else
TRIG_N  = MANTISSA_BYTES
TRIG_C  = 12
.endif
TRIG_P  = TRIG_N+TRIG_C         ; the product
TT_LEN  = 2*BYTES_VAL           ; TAN's X and SIN(X)
.if DOUBLES
SQ_N    = DMB                   ; SQR's exact root, a double's at most
SQ_ALL  = 3*SQ_N+4 + 2*(SQ_N+2) ; sq_b, sq_t and sq_u
SQ_LEN  = SQ_ALL+5
.else
SQ_LEN  = 2*BYTES_VAL+1         ; Newton's sq_x, sq_y, sq_c
.endif
TRIG_LEN = TRIG_P+TRIG_N+3
M_LEN   = 5*BYTES_VAL+1
PW_LEN  = ARGSIGN-ARG+1+3*BYTES_VAL+6+XM_LEN
.if DOUBLES
XM_LEN  = 0
.else
XM_LEN  = 30                    ; the S builds' xm_ (X^N in 48 bits)
.endif

g_sv    = num_u                         ; g_save: FAC and FACEXTENSION
poly_x  = g_sv+FACSIGN-FAC+2            ; g_polyodd's X
poly_w  = poly_x+BYTES_VAL              ; g_sermain's X
M_A     = poly_w+BYTES_VAL
M_B     = M_A+.max(SQ_LEN, .max(TRIG_LEN, M_LEN))
MATH_LEN = M_B+.max(PW_LEN, TT_LEN)-num_u ; the maths' bytes of num_u

; SQR's
.if DOUBLES
sq_b    = M_A                           ; R and the radicand, 3N+4
sq_t    = sq_b+3*SQ_N+4                 ; T (4Q), N+2
sq_u    = sq_t+SQ_N+2                   ; R - (T+1), N+2
sq_n    = sq_u+SQ_N+2                   ; N
sq_l    = sq_n+1                        ; L, 3N+4
sq_r    = sq_n+2                        ; R's bytes, N+2
sq_e    = sq_n+3                        ; the root's exponent
sq_c    = sq_n+4                        ; bits to go
.else
sq_x    = M_A                           ; X
sq_y    = sq_x+BYTES_VAL                ; y
sq_c    = sq_y+BYTES_VAL                ; rounds to go
.endif
; trig_reduce's (trig.s)
trig_p  = M_A                           ; the product
trig_m  = trig_p+TRIG_P                 ; the multiplier (the mantissa)
trig_add = trig_m+TRIG_N                ; A
trig_q  = trig_add+1                    ; the quarter
trig_t  = trig_add+2                    ; trig_mul's bits to go; then
                                        ; (S builds) trig_sc's choice
trig_t4 = trig_p                        ; trig_sc's number, after trig_fac
                                        ; (S builds)
; LOG's and EXP's
m_t1    = M_A
m_t2    = m_t1+BYTES_VAL
m_t3    = m_t2+BYTES_VAL
m_t4    = m_t3+BYTES_VAL
m_t5    = m_t4+BYTES_VAL
m_e     = m_t5+BYTES_VAL                ; LOG's e, EXP's N+$81
; X^Y's
pw_x    = M_B                           ; X, unpacked
pw_y    = pw_x+ARGSIGN-ARG+1            ; |Y|
pw_z    = pw_y+BYTES_VAL                ; Z
pw_r    = pw_z+BYTES_VAL                ; R
pw_xsign = pw_r+BYTES_VAL
pw_ysign = pw_xsign+1
pw_odd  = pw_xsign+2
pw_lim  = pw_xsign+3
pw_n    = pw_xsign+4                    ; 2 bytes
; The S builds' whole powers (xm_mul): R and Z, each a 16-bit exponent e
; (low byte first) then a 6-byte mantissa m, its top bit set: m*2^e, m
; from .5 to 1.
xm_r    = pw_n+2                        ; R, 8
xm_z    = xm_r+8                        ; Z, 8
xm_q    = xm_z+8                        ; the multiplier, 6
xm_p    = xm_q+6                        ; the product or the remainder, 6
xm_t    = xm_p+6
xm_d    = xm_t+1
; TAN's and ATN's (trig.s)
trig_x  = M_B
trig_s  = trig_x+BYTES_VAL

; g_ldf: FAC = (Y,A). g_lda: ARG = (Y,A), SGNCPR set, A = FAC.
; g_st: FAC rounded, packed at (Y,X). g_add: FAC = ARG + FAC; g_sub:
; ARG - FAC; g_mul: ARG * FAC; g_div: ARG / FAC; not rounded.
; o2_lsub, o2_ladd, o2_lmul, o2_ldiv: o2_lda (below), then g_sub,
; g_add, g_mul, g_div (not inside g_polyodd and g_sermain, where the
; stack is deepest: they hold o2_lda's return one level down).
; g_round: FAC rounded. g_cmp: compare (Y,A) with FAC, as FCOMP. g_int:
; INT. The k entries take a constant (X, o2_k) and load it first: g_ldfk,
; g_ldak, g_cmpk, and g_addk and g_mulk (FAC = K + FAC, K * FAC).
.if DOUBLES
; (the D builds: the arithmetic takes the size, A, at o1_add, o1_mul,
; o1_div and o1_rnda, double.s; o2_sz gives it from VALTYP)
g_ldfk: jsr     o2_k
g_ldf:  bit     VALTYP
        jvc     LOAD_FAC_FROM_YA
        jmp     dload_fac
g_ldak: jsr     o2_k
g_lda:  bit     VALTYP
        jvc     LOAD_ARG_FROM_YA
        jmp     dload_arg
g_st:   bit     VALTYP
        jvc     STORE_FAC_AT_YX_ROUNDED
        jsr     dround          ; (X and Y kept)
        jmp     dstore
o2_lsub:
        jsr     o2_lda
g_sub:  jsr     g_neg_s
        bra     g_add
g_addk: jsr     g_ldak
        bra     g_add
o2_ladd:
        jsr     o2_lda
g_add:  jsr     o2_sz
        jmp     o1_add
g_mulk: jsr     g_ldak
        bra     g_mul
o2_lmul:
        jsr     o2_lda
g_mul:  jsr     o2_sz
        jmp     o1_mul
o2_ldiv:
        jsr     o2_lda
g_div:  jsr     o2_sz
        jmp     o1_div
g_round:
        jsr     o2_sz
        jmp     o1_rnda
g_cmpk: jsr     o2_k
g_cmp:  bit     VALTYP
        jvc     FCOMP
        jmp     dcmpm
g_int:  bit     VALTYP
        jvc     INT
        jmp     dint
; o2_sz — A = the size in use, the mantissa bytes: a single's, or for
; VALTYP VT_DBL a double's. X and Y kept.
o2_sz:  lda     #MANTISSA_BYTES
        bit     VALTYP
        bvc     :+
        lda     #DMB
:       rts
.else
g_ldf           := LOAD_FAC_FROM_YA
g_lda           := LOAD_ARG_FROM_YA
g_st            := STORE_FAC_AT_YX_ROUNDED
g_round         := ROUND_FAC
g_cmp           := FCOMP
g_int           := INT
g_ldfk: jsr     o2_k
        jmp     LOAD_FAC_FROM_YA
g_ldak: jsr     o2_k
        jmp     LOAD_ARG_FROM_YA
g_cmpk: jsr     o2_k
        jmp     FCOMP
o2_lsub:
        jsr     o2_lda
g_sub:  jsr     g_neg_s
        bra     g_add
g_addk: jsr     g_ldak
        bra     g_add
o2_ladd:
        jsr     o2_lda
g_add:  lda     FAC             ; (Z for FADDX: FAC = 0)
        jmp     FADDX
g_mulk: jsr     g_ldak
        bra     g_mul
o2_lmul:
        jsr     o2_lda
g_mul:  lda     FAC             ; (Z for FMULX: FAC = 0)
        jmp     FMULX
o2_ldiv:
        jsr     o2_lda
g_div:  lda     FAC             ; (Z for FDIVX: FAC = 0)
        jmp     FDIVX
.endif
; o2_addkr — g_addk, then g_round.
o2_addkr:
        jsr     g_addk
        jmp     g_round

; o2_k — (Y,A) at constant X (ldk: its offset in KS, under 128): its
; single in KS, or when the precision is double, its double in KD, in the
; same order. X kept.
o2_k:   txa
.if DOUBLES
        bit     VALTYP
        bvc     :+
        asl     a               ; (C=0: X is under 128)
        adc     #<KD
        ldy     #>KD
        bra     @c
:
.endif
        clc
        adc     #<KS
        ldy     #>KS
@c:     bcc     :+
        iny
:       rts

; The functions' numbers in memory (g_sv to M_B's end) are within 256
; bytes of o2_base, so one of them is named by X, its offset there.
; o2_st: FAC rounded, packed at o2_base+X (g_st); o2_lda: ARG = it
; (g_lda); o2_ldf: FAC = it (g_ldf). Each tail-jumps, so the stack is no
; deeper than calling the g_ routine itself. o2_ya: (Y,A) = o2_base+X.
o2_base = g_sv
o2_st:  jsr     o2_ya
        tax
        jmp     g_st
; pw_par — pw_odd bit 0 = the units bit of FAC, a whole number of 1 or
; more; past the mantissa (FAC above pw_lim) it is 0, even.
pw_par: stz     pw_odd
        lda     pw_lim
        cmp     FAC
        bcc     @rts            ; past the mantissa
        lda     FAC
        sec
        sbc     #$81            ; the units bit's place from the top
        pha
        lsr     a
        lsr     a
        lsr     a
        tax                     ; its byte
        pla
        and     #$07
        tay
        lda     #$80
:       dey
        bmi     :+
        lsr     a
        bra     :-
:       and     FAC+1,x
        beq     @rts
        inc     pw_odd
@rts:   rts

o2_lda: jsr     o2_ya
        jmp     g_lda
o2_ldf: jsr     o2_ya
        jmp     g_ldf
o2_ya:  txa
        clc
        adc     #<o2_base
        ldy     #>o2_base
        bcc     :+
        iny
:       rts

; g_neg_s — FAC negated for ARG - FAC, SGNCPR set (as FSUBT).
g_neg_s:
        lda     FACSIGN
        eor     #$FF
        sta     FACSIGN
        eor     ARGSIGN
        sta     SGNCPR
        rts

; g_save — FAC, with FACEXTENSION, put by; g_restore — back again.
g_save:
        ldx     #FACSIGN-FAC
:       lda     FAC,x
        sta     g_sv,x
        dex
        bpl     :-
        lda     FACEXTENSION
        sta     g_sv+FACSIGN-FAC+1
        rts
; t1_rest — FAC to m_t1, the FAC g_save kept back, and X = m_t1 for the
; o2_l operation that follows (LOG, EXP).
t1_rest:
        ldx     #m_t1-o2_base
        jsr     o2_st
        jsr     g_restore
        ldx     #m_t1-o2_base
        rts
g_restore:
        ldx     #FACSIGN-FAC
:       lda     g_sv,x
        sta     FAC,x
        dex
        bpl     :-
        lda     g_sv+FACSIGN-FAC+1
        sta     FACEXTENSION
        rts

; g_float — FAC = A, -128 to 127, in the precision in use.
.if DOUBLES
g_float:
        jsr     FLOAT
        jmp     o1_zlo          ; (double.s: FAC+4 to FAC+7 0)
.else
g_float         := FLOAT
.endif

; ldpoly — (Y,A) at the single's polynomial, or the double's.
.macro ldpoly sng, dbl
        lda     #<sng
        ldy     #>sng
.if DOUBLES
        bit     VALTYP
        bvc     :+
        lda     #<dbl
        ldy     #>dbl
:
.endif
.endmacro

; o2_zero — a polynomial's last coefficient, 0, as its exponent byte
; alone: g_sermain loads it as a packed number whose other bytes are the
; start of the table after it, and a number with exponent 0 is 0 whatever
; they are (o1_pack stores a 0 as 0s; the sign, read only when the sum
; before is 0 too, is that table's first byte, its count, under $80).
; The table after it must start there: asserted.
.macro o2_zero next
        .byte   $00
        .assert * = next, error, "o2_zero: the next table straight after"
.endmacro

; ldk — X names a constant, for the k entries (o2_k).
.macro ldk name
        ldx     #name-KS
.endmacro

; ----------------------------------------------------------------------------
; g_poly — FAC = P(FAC), rounded; g_polyodd — FAC = X*P(X^2), rounded, X
; the value in FAC. (Y,A) at the table: its first byte N, then N+1
; coefficients, packed, highest power first. Horner's way; for singles
; the sums and products keep their 8 bits more all the way (only X, X^2
; and the coefficients are rounded, being in memory), as the Microsoft
; 6502 source's SERMAIN. Both leave poly_w holding P's X, packed (X^2
; for g_polyodd): the S builds' TAN (trig.s trig_sc) reads it there.
; ----------------------------------------------------------------------------
g_polyodd:
        sta     STRNG2
        sty     STRNG2+1
        ldx     #poly_x-o2_base
        jsr     o2_st
        ldx     #poly_x-o2_base
        jsr     o2_lda
        jsr     g_mul           ; X^2 (rounded by g_sermain)
        jsr     g_sermain
        ldx     #poly_x-o2_base
        jsr     o2_lda
        jsr     g_mul
        jmp     g_round
g_poly:
        sta     STRNG2
        sty     STRNG2+1
        jsr     g_sermain
        jmp     g_round
g_sermain:
        ldx     #poly_w-o2_base
        jsr     o2_st
        lda     (STRNG2)
        sta     SERLEN
        inc     STRNG2
        bne     :+
        inc     STRNG2+1
:       lda     STRNG2
        ldy     STRNG2+1
@term:  jsr     g_lda           ; times the coefficient (first) or X
        jsr     g_mul
.if DOUBLES
        jsr     o2_sz           ; on to the next coefficient: its
        inc     a               ; bytes, the size and the exponent
.else
        lda     #BYTES_FP       ; on to the next coefficient
.endif
        clc
        adc     STRNG2
        sta     STRNG2
        bcc     :+
        inc     STRNG2+1
:       ldy     STRNG2+1
        jsr     g_lda           ; plus it
        jsr     g_add
        lda     #<poly_w
        ldy     #>poly_w
        dec     SERLEN
        bne     @term
        rts

.if DOUBLES
; ----------------------------------------------------------------------------
; "SQR" FUNCTION: the square root, bit by bit, exactly, then rounded to
; the nearest (halfway to even), so a perfect square gives its root
; exactly (SQR(26569) is 163). One routine for singles and doubles: N is
; the mantissa's bytes, M its 8N bits as a whole number. FAC =
; M/2^8N*2^p; for p even the root is SQR(M*2^(8N+16))/2^(8N+8)*2^(p/2),
; for p odd SQR(M*2^(8N+15))/2^(8N+8)*2^((p+1)/2); either way the root Q
; has 8N+8 bits, its top bit set: the mantissa, FACEXTENSION, and what
; is left over (any) fp_sticky. The exponent, $80+p, becomes
; ($80+p+129)/2. Q is found as on paper, two bits of the radicand at a
; time: R = 4R + the two bits; if R >= 4Q+1, R = R-(4Q+1) and the bit is
; 1; Q = 2Q + the bit. T holds 4Q. The D builds' (decision "S dialect
; for speed, D dialect for accuracy": Newton's method, the S builds'
; below, is not always the nearest, 0.504 steps worst for a single,
; 0.502 for a double, where this one always is).
; ----------------------------------------------------------------------------
SQR:    lda     FAC
        bne     :+
        rts                     ; SQR(0) = 0
:
        bit     FACSIGN
        jmi     IQERR
        jsr     o2_sz           ; N
        tax
        stx     sq_n
        txa                     ; L = 3N+4 bytes of R and the radicand,
        asl     a               ; R first: N+2 bytes
        adc     sq_n
        adc     #4
        sta     sq_l
        txa
        inc     a
        inc     a
        sta     sq_r
        ldx     #SQ_ALL-1       ; all 0, T and U too
:       stz     sq_b,x
        dex
        bpl     :-
        ldx     sq_n            ; M after R
        txa
        asl     a
        tay
        iny                     ; at 2N+1, M's last byte
:       lda     FAC,x
        sta     sq_b,y
        dey
        dex
        bne     :-
        lda     FAC             ; the exponent
        clc
        adc     #129
        ror     a
        sta     sq_e
        lda     FAC
        lsr     a
        bcc     @even
        ldx     sq_r            ; p odd: M*2^(8N+15)
        ldy     sq_n
        iny
        clc
:       ror     sq_b,x
        inx
        dey
        bne     :-
@even:  lda     sq_n            ; 8N+8 bits
        inc     a
        asl     a
        asl     a
        asl     a
        sta     sq_c
@bit:   jsr     sq_shl          ; R = 4R + the next two bits
        jsr     sq_shl
        ldx     sq_r            ; U = R - (T+1)
        dex
        clc
:       lda     sq_b,x
        sbc     sq_t,x
        sta     sq_u,x
        dex
        bpl     :-
        bcc     @zero           ; R < 4Q+1: the bit is 0
        ldx     sq_r
        dex
:       lda     sq_u,x
        sta     sq_b,x
        dex
        bpl     :-
@zero:  php                     ; C: the bit
        ldx     sq_r            ; T = 2T, + 4 for the bit
        clc
:       rol     sq_t-1,x
        dex                     ; (dex keeps C)
        bne     :-
        plp
        bcc     :+
        ldx     sq_r
        lda     #4
        ora     sq_t-1,x
        sta     sq_t-1,x
:       dec     sq_c
        bne     @bit
        lda     #2              ; Q = T/4
        sta     sq_c
@quarter:
        ldx     #0
        ldy     sq_r
        clc
:       ror     sq_t,x
        inx
        dey
        bne     :-
        dec     sq_c
        bne     @quarter
        ldx     sq_n            ; Q's top N bytes, the mantissa
:       lda     sq_t,x
        sta     FAC,x
        dex
        bne     :-
        ldx     sq_n
        lda     sq_t+1,x        ; the next, FACEXTENSION
        sta     FACEXTENSION
        lda     #0              ; R not 0: fp_sticky
        ldx     sq_r
:       ora     sq_b-1,x
        dex
        bne     :-
        sta     fp_sticky
        lda     sq_e
        sta     FAC
        jmp     g_round
; sq_shl — R and the radicand, L bytes, one bit left.
sq_shl: ldx     sq_l
        clc
:       rol     sq_b-1,x
        dex                     ; (dex keeps C)
        bne     :-
        rts

.else
; ----------------------------------------------------------------------------
; "SQR" FUNCTION, the S builds', by Newton's method (decision "Newton
; SQR"): y = (y + X/y)/2, starting from X with its exponent halved
; (within a factor of SQR(2) of the root), 4 rounds. Each y is rounded as
; it is stored; X/y and the sum keep their bits more, and the last y is
; rounded once. Within about half a step (worst 0.504 measured); a
; perfect square gives its root exactly (SQR(26569) is 163). (The bmi
; below reaches LOGX's jmp IQERR.)
; ----------------------------------------------------------------------------
SQR:    lda     FAC
        bne     :+
        rts                     ; SQR(0) = 0
:
        bit     FACSIGN
        bmi     :+
        ldx     #sq_x-o2_base   ; X
        jsr     o2_st
        lda     FAC             ; y: the exponent $80+p made ($80+p+129)/2
        clc
        adc     #129
        ror     a
        sta     FAC
        lda     #4              ; rounds
        sta     sq_c
@it:    ldx     #sq_y-o2_base   ; y, rounded
        jsr     o2_st
        ldx     #sq_x-o2_base   ; X/y
        jsr     o2_lda
        jsr     g_div
        ldx     #sq_y-o2_base   ; + y
        jsr     o2_ladd
        dec     FAC             ; halved (never 0: y and X/y are over 0)
        dec     sq_c
        bne     @it
        jmp     g_round
.endif

; ----------------------------------------------------------------------------
; "LOG" FUNCTION. LOGX: the same, not rounded (X^Y keeps a single's 8
; bits more for EXP). X = m*2^e, m from SQR(.5) up to SQR(2); LOG(X) =
; e*LN 2 + LOG(m), and LOG(m) = 2*ATANH(t) = 2*(t + t*P(t^2)), t =
; (m-1)/(m+1), worked out directly: m-1 is exact, so nothing is lost
; near 1, and LOG(1) is exactly 0. P is a minimax polynomial. LN 2 is
; split in two: e times its high part (16 bits; a double's 48) is exact,
; and the low part's product is added to LOG(m) first.
; ----------------------------------------------------------------------------
LOG:    jsr     LOGX
        jmp     g_round
LOGX:   jsr     SIGN
        beq     @iq
        bpl     @pos
.if .not DOUBLES
:                               ; (the S builds' SQR of X < 0 comes here)
.endif
@iq:    jmp     IQERR
@pos:   lda     FAC
        sbc     #$7F            ; C=0 from SIGN: e, for m from .5 to 1
        sta     m_e
        lda     #$80
        sta     FAC
        ldk     KS_SQR_HALF
        jsr     g_cmpk
        bpl     :+              ; m >= SQR(.5)
        inc     FAC             ; m*2, e-1
        dec     m_e
:       ldx     #m_t1-o2_base   ; m
        jsr     o2_st
        lda     m_e
        beq     @m
        jsr     g_float         ; e*LN2LO, e*LN2HI
        ldk     KS_LN2LO
        jsr     g_mulk
        ldx     #m_t3-o2_base
        jsr     o2_st
        lda     m_e
        jsr     g_float
        ldk     KS_LN2HI
        jsr     g_mulk
        ldx     #m_t4-o2_base
        jsr     o2_st
        ldx     #m_t1-o2_base
        jsr     o2_ldf
@m:     ldk     KS_MONE         ; m-1, exact (-1 + m)
        jsr     g_addk
        ldx     #m_t2-o2_base
        jsr     o2_st
        ldx     #m_t1-o2_base   ; d = m+1, rounded
        jsr     o2_ldf
        ldk     KS_ONE
        jsr     o2_addkr
        ldx     #m_t5-o2_base
        jsr     o2_st
        ldk     KS_ONE          ; r = m+1-d, what the rounding lost:
        jsr     g_ldak          ; 1-d and m+(1-d) are exact
        jsr     g_sub
        ldx     #m_t1-o2_base
        jsr     o2_ladd
        jsr     ld_d            ; r/d
        ldx     #m_t1-o2_base
        jsr     o2_ldiv
        jsr     ld_d            ; q = (m-1)/d
        ldx     #m_t2-o2_base
        jsr     o2_ldiv
        jsr     g_save
        ldx     #m_t1-o2_base   ; t = q - q*r/d, as (m-1)/(m+1) is
        jsr     o2_lmul         ; q*(1-r/d) to well past the last bit
        jsr     t1_rest
        jsr     o2_lsub
        jsr     NEGOP
        jsr     g_save
        ldpoly  POLY_LOG, POLY_LOG_D
        jsr     g_polyodd       ; t*P(t^2)
        jsr     t1_rest
        jsr     o2_ladd         ; t + t*P(t^2)
        lda     FAC             ; times 2
        beq     :+
        inc     FAC
:       lda     m_e
        beq     @rts
        ldx     #m_t3-o2_base   ; + e*LN2LO, + e*LN2HI
        jsr     o2_ladd
        ldx     #m_t4-o2_base
        jmp     o2_ladd
@rts:   rts
; ld_d — FAC stored at m_t1, then FAC = LOG's d (m+1, rounded).
ld_d:   ldx     #m_t1-o2_base
        jsr     o2_st
        ldx     #m_t5-o2_base
        jmp     o2_ldf

; ----------------------------------------------------------------------------
; "EXP" FUNCTION. E^X = 2^N * 2^Z: N = INT(X*LOG2(E)), Z = (X - N*LN 2) *
; LOG2(E), from 0 to 1, and 2^Z by POLY_EXP. LN 2 is split in two as for
; LOG: X - N*LN2HI is exact, so the error does not grow with X. LOG2(E)
; is split in two too (the number in use, and what it leaves), so Z is
; good to the 8 bits more. X may come with those 8 bits more (from X^Y),
; which are kept; only 2^Z is rounded. A result from 2^-129 up to 2^-128
; (X from about -89.416 to -88.723) is 2^-128, the nearest (decision 191).
; ----------------------------------------------------------------------------
EXP:    jsr     g_save
        ldk     KS_LOG2E
        jsr     g_mulk
        jsr     g_round
        lda     FAC
        cmp     #$89
        bcc     :+
        jsr     OUTOFRNG        ; X*LOG2(E) 256 or more: overflow, or 0
:                               ; (OUTOFRNG drops its own return and
                                ; returns from EXP: the stack holds
                                ; nothing more of EXP's here); 128 to
                                ; 255 are taken by N below
.if DOUBLES
        lda     VALTYP          ; N from the single (it only sets where
        pha                     ; Z starts)
        jsr     FRCSNG
.endif
        jsr     INT
.if DOUBLES
        pla
        sta     VALTYP
.endif
        ; N from -256 to 255 (FACSIGN its sign, CHARAC its low byte).
        ; N+$81 carries for N from -129 to -1 and from 127 up, so a carry
        ; that is not the sign is out of range: N of 127 or more,
        ; overflow; -130 or less, 0 (X*LOG2(E) under -129: E^X is under
        ; 2^-129, nearer 0 than the smallest number).
        lda     CHARAC
        clc
        adc     #$81
        sta     m_e             ; N+$81: 0 (N = -129) to 255
        ror     a               ; bit 7: the carry, against the sign
        eor     FACSIGN
        bpl     :+
        jsr     OUTOFRNG        ; (FACSIGN: overflow, or 0)
:
        ldx     #m_t1-o2_base
        jsr     o2_st
        ldk     KS_LN2LO        ; N*LN2LO
        jsr     g_mulk
        ldx     #m_t2-o2_base
        jsr     o2_st
        ldx     #m_t1-o2_base   ; N*LN2HI
        jsr     o2_ldf
        ldk     KS_LN2HI
        jsr     g_mulk
        jsr     t1_rest         ; N*LN2HI - X, exact
        jsr     o2_lsub
        ldx     #m_t2-o2_base   ; + N*LN2LO: -(X - N*LN 2)
        jsr     o2_ladd
        jsr     NEGOP
        jsr     g_save          ; Z = that times LOG2E, its two parts:
        ldk     KS_LOG2ELO      ; the low part's product first
        jsr     g_mulk
        ldx     #m_t2-o2_base
        jsr     o2_st
        jsr     g_restore
        ldk     KS_LOG2E
        jsr     g_mulk
        ldx     #m_t2-o2_base
        jsr     o2_ladd
        ldpoly  POLY_EXP, POLY_EXP_D
        jsr     g_poly          ; 2^Z, 1 to 2
        dec     FAC             ; times 2^N: halved, and N+$81 added
        stz     SGNCPR          ; add_exp_nz: no test for a 0 ARG, so
        lda     m_e             ; N = -129 (m_e 0) is not taken for a
        jsr     add_exp_nz      ; 0 (EXP(-88.5) is 3.672E-39). jsr, not
                                ; jmp: its ZERO and JOVS drop this
                                ; return (float.s), so return from EXP.
        lda     FAC             ; exponent 0, 2^-129 up to 2^-128: the
.if DOUBLES                     ; nearest, 2^-128 (fac_min; decision
        jmp     o1_dfmin        ; 191: EXP(-89) is 2.938736E-39). FLAG:
.else                           ; Z from FAC; o1_dfmin takes fp_l, the
        bne     :+              ; size g_poly's last g_add set, and the
        jmp     norm_low        ; S builds' norm_low a single's (Z set:
:       rts                     ; exponent 0, not under it)
.endif

; ----------------------------------------------------------------------------
; EXPONENTIATION OPERATION
;
; ARG ^ FAC (Y = 0: 1), in the precision of VALTYP (op_pwr: a double
; when either is one). In the D builds a single X^Y is worked out in
; doubles and rounded to a single once at the end, with the single's
; rules (X < 0 and |Y| 2^24 or more is Illegal function call).
; ----------------------------------------------------------------------------
FPWRT:
        jeq     EXP             ; (Z from op_pwr's lda FAC, eval.s: Y = 0)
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
.if DOUBLES
        bit     VALTYP
        bvs     @dbl            ; a double
        bit     ARGSIGN         ; a single: X < 0 and |Y| 2^24 or more
        bpl     @sng
        lda     FAC
        cmp     #$99
        bcs     @to_iqerr
@sng:   jsr     arg_dbl         ; both made doubles (exactly the same
        jsr     sng_go          ; numbers), the rest run, and the result
@dbl:                           ; the nearest single (trig.s)
.endif
        ; As GW-BASIC's $FPWR (MATH1.ASM 2238-2398), ARG = X and FAC = Y,
        ; neither 0. A whole |Y| under 32768 is worked out by multiplying
        ; (XTON: Knuth's binary method): in the D builds while every
        ; product is exact, so 2^N, N^2 and 10^N are exact, then 1/X^|Y|
        ; for Y < 0, rounded once; in the S builds in 48 bits (below). Any
        ; other Y, or (D builds) a product that is not exact, or one too
        ; big or too small, goes to EXP(LOG(|X|)*Y), Y with its sign,
        ; negated for X < 0 and Y odd: a result too close to zero is 0,
        ; one too big an overflow, as for any arithmetic. X < 0 and Y not whole, or |Y|
        ; too big to tell odd from even (2^24, a double's 2^56), is Illegal
        ; function call.
        ldx     #ARGSIGN-ARG    ; X, as it is
:       lda     ARG,x
        sta     pw_x,x
        dex
        bpl     :-
        lda     ARGSIGN
        sta     pw_xsign
        lda     FACSIGN
        sta     pw_ysign
        stz     FACSIGN
        ldx     #pw_y-o2_base   ; |Y|
        jsr     o2_st
        lda     #$98            ; the units bit at the mantissa's end:
.if DOUBLES                     ; 2^23 (a double's 2^55)
        bit     VALTYP
        bvc     :+
        lda     #$B8
:
.endif
        sta     pw_lim
        lda     FAC
        cmp     pw_lim
        bcs     @whole          ; 2^23 or more: whole
        jsr     g_int
        lda     #<pw_y
        ldy     #>pw_y
        jsr     g_cmp
        bne     @frac
        lda     FAC
        cmp     #$90
        bcc     @xton           ; whole and under 32768
@whole: jsr     pw_par
        bit     pw_xsign
        bpl     @log
        lda     pw_lim
        cmp     FAC
        bcs     @log
@to_iqerr:
        jmp     IQERR           ; X < 0, |Y| 2^24 or more (2^56)
@frac:  bit     pw_xsign
        bmi     @to_iqerr       ; X < 0, Y not whole
        stz     pw_odd
@log:   jsr     pw_getx         ; |X|
        stz     FACSIGN
        jsr     LOGX            ; LOG(|X|)*Y, not rounded on the way,
        jsr     pw_ly           ; as EXP keeps a single's 8 bits more
        bcs     @big
        jsr     EXP
        jsr     pw_sign
        jcs     NEGOP
        rts
@big:   lda     FACSIGN         ; LOG(|X|)*Y too big for a number: X^Y
        eor     pw_ysign        ; too big, or too close to zero (FACSIGN
        jpl     pw_ovf          ; is LOG(|X|)*|Y|'s)
        jmp     ZERO_FAC
@xton:  jsr     QINT            ; N = |Y| (a double's is in its first 4
        lda     FAC_LAST        ; bytes)
        sta     pw_n
        sta     pw_odd
        lda     FAC_LAST-1
        sta     pw_n+1
.if DOUBLES
        bit     pw_ysign        ; Y < 0 and X a power of 2: X^Y is
        bpl     @mul            ; (1/X)^N, exactly (2^-128 is the
        ldx     #ARGSIGN-ARG-1  ; smallest number, not 0)
:       lda     pw_x,x
        cpx     #1
        beq     :+
        cmp     #0
        bne     @mul
        dex
        bra     :-
:       cmp     #$80
        bne     @mul
        lda     pw_x            ; 1/X fits unless X is 2^-127 or less
        cmp     #$03
        bcc     @mul
        lda     #$02            ; its exponent: 258 less X's
        sbc     pw_x
        sta     pw_x
        stz     pw_ysign
@mul:   jsr     pw_mul          ; X^N, or 0 when it is not exact
        lda     FAC
        beq     @log
        bit     pw_ysign
        bmi     o2_recip
        rts
; o2_recip — FAC = 1/FAC, rounded: 1/X^N here, and ATN's 1/X (trig.s).
o2_recip:
        ldk     KS_ONE
        jsr     g_ldak
        jsr     g_div
        jmp     g_round
.else
        ; The S builds: X^N by Knuth's binary method in 48 bits (xm_mul),
        ; then for Y < 0 1/X^N by long division, rounded once: within a
        ; tiny part of a step of the true value, so a power that is a
        ; single (2^N, N^2, 10^N to 10^10) is exact and any other the
        ; nearest single but for a near tie (every 10^N is). Out of range
        ; on the way (an exponent past 255), or at the end: the EXP(LOG)
        ; path, which gives the overflow or the 0.
        ldx     #15             ; R = 1, Z = |X|
:       stz     xm_r,x
        dex
        bpl     :-
        lda     #$80
        sta     xm_r+2
        inc     xm_r
        lda     pw_x
        sec
        sbc     #$80
        sta     xm_z
        bcs     :+
        dec     xm_z+1
:       ldx     #2
:       lda     pw_x+1,x
        sta     xm_z+2,x
        dex
        bpl     :-
@xloop: lsr     pw_n+1          ; N = N/2; was it odd: R = R*Z
        ror     pw_n
        bcc     :+
        ldx     #xm_r-xm_r
        jsr     xm_mul
        bcs     @log
:       lda     pw_n
        ora     pw_n+1
        beq     @xdone
        ldx     #xm_z-xm_r      ; Z = Z*Z
        jsr     xm_mul
        bcc     @xloop
        bra     @log
@xdone: bit     pw_ysign
        bmi     @xinv
        ldx     #2              ; X^N: the top 3 bytes, the next to
:       lda     xm_r+2,x        ; FACEXTENSION, the rest to fp_sticky
        sta     FAC+1,x
        dex
        bpl     :-
        lda     xm_r+5
        sta     FACEXTENSION
        lda     xm_r+6
        ora     xm_r+7
        sta     fp_sticky
        ldx     xm_r
        lda     xm_r+1
        bra     @xfin
@xinv:  ldx     #5              ; 1/X^N = (.5/m)*2^(1-e), .5/m from .5
:       stz     xm_p,x          ; to 1 (1 itself, when m is .5, comes as
        dex                     ; 1 less a little, which rounds to it):
        bpl     :-              ; 32 bits of it, a bit at a time
        lda     #$80
        sta     xm_p
        ldy     #32
@xdbit: ldx     #5              ; the remainder twice; at least m: take
        clc                     ; m from it, and the bit is 1
:       rol     xm_p,x
        dex                     ; (dex keeps C)
        bpl     :-
        bcs     @xsub
        ldx     #0
@xcmp:  lda     xm_p,x
        cmp     xm_r+2,x
        bne     @xless
        inx
        cpx     #6
        bne     @xcmp
@xless: bcc     @xbit
@xsub:  ldx     #5
        sec
:       lda     xm_p,x
        sbc     xm_r+2,x
        sta     xm_p,x
        dex
        bpl     :-
        sec
@xbit:  rol     FACEXTENSION
        rol     FAC+3
        rol     FAC+2
        rol     FAC+1
        dey
        bne     @xdbit
        tya                     ; what is left: fp_sticky
        ldx     #5
:       ora     xm_p,x
        dex
        bpl     :-
        sta     fp_sticky
        sec                     ; the exponent, 1 - e
        lda     #1
        sbc     xm_r
        tax
        lda     #0
        sbc     xm_r+1
@xfin:  cpx     #$80            ; (A,X) the exponent: -128 to 127 (-128
        adc     #0              ; is 0 unless it rounds up to the
        jne     @log            ; smallest number, norm_low)
        jsr     pw_fsign
        txa
        eor     #$80
        sta     FAC
        jne     ROUND_FAC
        jmp     norm_low
.endif

.if !DOUBLES
; xm_mul — the S builds' X^N: R (X = 0) or Z (X = 8) times Z, kept to 48
; bits (what falls off is dropped); C=1 when its exponent is now past
; -256 to 255 (the result is then out of range).
xm_mul:
        clc                     ; the exponents added
        lda     xm_r,x
        adc     xm_z
        sta     xm_r,x
        lda     xm_r+1,x
        adc     xm_z+1
        sta     xm_r+1,x
        stx     xm_d
        ldy     #0              ; the multiplier to xm_q, the product 0
@cp:    lda     xm_r+2,x
        sta     xm_q,y
        lda     #0
        sta     xm_p,y
        inx
        iny
        cpy     #6
        bne     @cp
        ldy     #5              ; the multiplier's bytes, the lowest
@byte:  lda     xm_q,y          ; first, and their bits; a 1 above them
        sec                     ; marks the end
        ror     a
@bit:   sta     xm_t
        bcc     @shift
        clc                     ; the bit is 1: + Z
        ldx     #5
:       lda     xm_p,x
        adc     xm_z+2,x
        sta     xm_p,x
        dex
        bpl     :-
@shift: ror     xm_p
        ror     xm_p+1
        ror     xm_p+2
        ror     xm_p+3
        ror     xm_p+4
        ror     xm_p+5
        lda     xm_t
        lsr     a
        bne     @bit
        dey
        bpl     @byte
        ldx     xm_d
        lda     xm_p            ; under a half: a bit up, the exponent
        bmi     @put            ; one less
        ldx     #5
        clc
:       rol     xm_p,x
        dex                     ; (dex keeps C)
        bpl     :-
        ldx     xm_d
        lda     xm_r,x
        bne     :+
        dec     xm_r+1,x
:       dec     xm_r,x
@put:   ldy     #0
:       lda     xm_p,y
        sta     xm_r+2,x
        inx
        iny
        cpy     #6
        bne     :-
        ldx     xm_d
        lda     xm_r+1,x        ; the high byte 0 or $FF: in range
        inc     a
        cmp     #2
        rts
.endif

.if DOUBLES
; pw_mul — (D builds) FAC = X^N, N in pw_n, by multiplying (Knuth's
; binary method) while every product is exact; FAC = 0 at once when one
; is not exact, is too close to zero, or too big (pw_arm).
pw_mul: jsr     pw_arm
        jsr     pw_getx         ; Z = X
        ldx     #pw_z-o2_base
        jsr     o2_st
        ldk     KS_ONE          ; R = 1
        jsr     g_ldfk
@mul:   lsr     pw_n+1          ; N = N/2; was it odd: R = R*Z
        ror     pw_n
        bcc     :+
        ldx     #pw_z-o2_base
        jsr     o2_lmul
        jsr     pw_exact
        bne     @no
:       lda     pw_n
        ora     pw_n+1
        beq     @yes
        ldx     #pw_r-o2_base   ; Z = Z*Z
        jsr     o2_st
        ldx     #pw_z-o2_base
        jsr     o2_ldf
        ldx     #pw_z-o2_base
        jsr     o2_lmul
        jsr     pw_exact
        bne     @no
        ldx     #pw_z-o2_base
        jsr     o2_st
        ldx     #pw_r-o2_base
        jsr     o2_ldf
        bra     @mul
@no:    stz     FAC
@yes:   stz     pw_sp
        rts
; pw_exact — Z set when FAC is not 0 and nothing fell off the product.
pw_exact:
        lda     FAC
        beq     :+
        lda     FACEXTENSION
        ora     fp_sticky
        rts
:       lda     #$01
        rts
.endif

; pw_ly — FAC = LOG(|X|) (in FAC) times Y, with Y's sign, not rounded;
; C=1 when it is too big for a number (pw_arm), FACSIGN then the sign of
; LOG(|X|)*|Y|.
pw_ly:  jsr     pw_arm
        ldx     #pw_y-o2_base
        jsr     o2_lmul
        lda     FACSIGN
        eor     pw_ysign
        sta     FACSIGN
        stz     pw_sp
        clc
        rts

; pw_ovf — X^Y too big: OVERFLOW, signed as X^Y would be.
pw_ovf: jsr     pw_fsign
        jmp     OVERFLOW
; pw_fsign — FACSIGN X^Y's sign.
pw_fsign:
        lda     #$00
        jsr     pw_sign
        bcc     :+
        lda     #$FF
:       sta     FACSIGN
        rts

; pw_getx — FAC = X.
pw_getx:
        ldx     #FACSIGN-FAC
:       lda     pw_x,x
        sta     FAC,x
        dex
        bpl     :-
        stz     FACEXTENSION
.if DOUBLES
        bit     VALTYP          ; a single: FAC+4 to FAC+7 0
        jvc     o1_zlo
.endif
        rts

; pw_arm — an overflow from here on (OVERFLOW) returns from the routine
; that called pw_arm, at once, with FAC 0 (FACSIGN the sign the result
; would have had) and C=1, no message or error. That routine disarms it
; (pw_sp 0) before it returns.
pw_arm:
        tsx
        inx
        inx
        stx     pw_sp
        rts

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

; ----------------------------------------------------------------------------
; The constants, singles in KS; in the D builds their doubles in KD, in
; the same order (o2_k).
; ----------------------------------------------------------------------------
; ATANH(t)/t - 1 = P(t^2), t up to (SQR(2)-1)/(SQR(2)+1): minimax, the
; error under 2^-30.
POLY_LOG:
        .byte   $03
        .byte   $7E,$18,$F1,$A5         ; .1493593
        .byte   $7E,$4C,$AF,$5B         ; .1998877
        .byte   $7F,$2A,$AA,$BD         ; .3333339
        o2_zero POLY_EXP                ; 0
; 2^Z for Z from 0 to 1: Hart #1302, GW-BASIC's $EXPCN (MATH1.ASM). Its
; last coefficient, 1, is KS_ONE, just after it.
POLY_EXP:
        .byte   $06
        .byte   $74,$59,$88,$7C         ; .00020745577403
        .byte   $77,$26,$97,$E0         ; .00127100574569
        .byte   $7A,$1E,$1D,$C4         ; .00965065093202
        .byte   $7C,$63,$50,$5E         ; .05549656508324
        .byte   $7E,$75,$FE,$1A         ; .24022713817633
        .byte   $80,$31,$72,$18         ; .69314717213716
KS:
CON_ONE:
KS_ONE:         .byte   $81,$00,$00,$00         ; 1
KS_SQR_HALF:    .byte   $80,$35,$04,$F3         ; SQR(.5)
KS_LN2HI:       .byte   $80,$31,$72,$00         ; LN 2, 16 bits
KS_LN2LO:       .byte   $6D,$3F,$BE,$8E         ; LN 2 - LN2HI
KS_LOG2E:       .byte   $81,$38,$AA,$3B         ; LOG2(E), 1/LN 2
KS_LOG2ELO:     .byte   $67,$25,$70,$60         ; LOG2(E) - KS_LOG2E
KS_PI_HALF:     .byte   $81,$49,$0F,$DB         ; PI/2
KS_TAN_PI12:    .byte   $7F,$09,$30,$A2         ; TAN(PI/12)
KS_PI_SIXTH:    .byte   $80,$06,$0A,$92         ; PI/6
KS_SQR3:        .byte   $81,$5D,$B3,$D7         ; SQR(3)
KS_MONE:        .byte   $81,$80,$00,$00         ; -1
; The powers of ten that numbers are read and printed with (float.s
; ten_scale), each exact but 10^16, which is exact only as a double.
KS_E1:          .byte   $84,$20,$00,$00         ; 10
KS_E2:          .byte   $87,$48,$00,$00         ; 100
KS_E4:          .byte   $8E,$1C,$40,$00         ; 10^4
KS_E8:          .byte   $9B,$3E,$BC,$20         ; 10^8
KS_E16:         .byte   $B6,$0E,$1B,$CA         ; 10^16 (PRINT USING's limit)
KS_END:
.assert KS_END - KS < 128, error, "o2_k: KS is under 128 bytes"
.assert KS_ONE = POLY_EXP+1+6*4, error, "POLY_EXP ends in KS_ONE"

.if DOUBLES
; The doubles' polynomials, minimax for the same functions; the error,
; with the coefficients rounded, under 2^-57 (LOG's under 2^-66, so the
; error in LOG(X) is not multiplied up in X^Y).
POLY_LOG_D:                     ; ATANH(t)/t - 1, error 2^-66 (for X^Y)
        .byte   $08
        .byte   $7D,$07,$A5,$B2,$94,$2B,$EA,$C1
        .byte   $7D,$07,$AF,$DD,$93,$2F,$FB,$D7
        .byte   $7D,$1D,$90,$42,$92,$12,$C6,$B0
        .byte   $7D,$3A,$2E,$6F,$9E,$94,$3A,$46
        .byte   $7D,$63,$8E,$39,$2A,$83,$A9,$08
        .byte   $7E,$12,$49,$24,$92,$17,$BB,$0B
        .byte   $7E,$4C,$CC,$CC,$CC,$CC,$ED,$BE
        .byte   $7F,$2A,$AA,$AA,$AA,$AA,$AA,$A7
        o2_zero POLY_EXP_D              ; 0
POLY_EXP_D:                     ; 2^Z, Z from 0 to 1, error 2^-58; its
        .byte   $0C             ; last coefficient, 1, is KD's first
        .byte   $5E,$1F,$5F,$2C,$B7,$28,$AF,$3D
        .byte   $61,$62,$F6,$28,$6D,$46,$05,$FD
        .byte   $65,$74,$40,$E1,$82,$1A,$DC,$BB
        .byte   $69,$5A,$72,$AD,$36,$3C,$EC,$5A
        .byte   $6D,$31,$61,$82,$E5,$6C,$12,$10
        .byte   $70,$7F,$E5,$E7,$57,$4A,$7C,$38
        .byte   $74,$21,$84,$89,$F7,$25,$47,$E8
        .byte   $77,$2E,$C3,$FF,$38,$DF,$FC,$78
        .byte   $7A,$1D,$95,$5B,$7D,$E2,$4B,$44
        .byte   $7C,$63,$58,$46,$B8,$24,$AF,$CF
        .byte   $7E,$75,$FD,$EF,$FC,$16,$2D,$68
        .byte   $80,$31,$72,$17,$F7,$D1,$CF,$79
KD:             .byte   $81,$00,$00,$00,$00,$00,$00,$00
                .byte   $80,$35,$04,$F3,$33,$F9,$DE,$65
                .byte   $80,$31,$72,$17,$F7,$D1,$CF,$00 ; 48 bits
                .byte   $4F,$73,$57,$93,$C7,$67,$30,$08
                .byte   $81,$38,$AA,$3B,$29,$5C,$17,$F1
                .byte   $48,$88,$82,$F0,$02,$5F,$2D,$C6
                .byte   $81,$49,$0F,$DA,$A2,$21,$68,$C2
                .byte   $7F,$09,$30,$A2,$F4,$F6,$6A,$B2
                .byte   $80,$06,$0A,$91,$C1,$6B,$9B,$2C
                .byte   $81,$5D,$B3,$D7,$42,$C2,$65,$54
                .byte   $81,$80,$00,$00,$00,$00,$00,$00
                .byte   $84,$20,$00,$00,$00,$00,$00,$00
                .byte   $87,$48,$00,$00,$00,$00,$00,$00
                .byte   $8E,$1C,$40,$00,$00,$00,$00,$00
                .byte   $9B,$3E,$BC,$20,$00,$00,$00,$00
KD_E16:         .byte   $B6,$0E,$1B,$C9,$BF,$04,$00,$00
KD_END:
.assert KD_END - KD = 2 * (KS_END - KS), error, "KD: a double for each single in KS"
.assert KD = POLY_EXP_D+1+12*8, error, "POLY_EXP_D ends in KD's 1"
.endif
