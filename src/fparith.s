; ----------------------------------------------------------------------------
; THE ARITHMETIC: + * /, SQR, normalizing, a series' sum, at N mantissa
; bytes. fp.s includes this twice, in scope S (N = 4, singles) and D (N = 8,
; doubles). The last byte is a guard byte: 0 in a finished number, 8 bits
; more while one is worked out. fp_stk is not 0 when anything nonzero was cut
; off below it, so fp_rnd rounds to the nearest, a tie to the even one.
; A double multiplies by columns, each bit of every byte of FAC at once, so the
; total is shifted 8 times and not 64. It pays for 8 bytes, not for 4.
; The busiest steps are written out; the seldom run ones are loops.
; FAC = ARG op FAC. FAC and ARG lie as ram.s has them: the sign, the
; exponent, the mantissa (FACM, ARGM) from its top byte.
; ----------------------------------------------------------------------------
mul:    jsr     fp_mulex
.if N = 8
        ldx     #2*N-1
:       stz     fp_r,x
        dex
        bpl     :-
        lda     #8
        sta     fp_mb
        bra     mul_go
mul_by: .repeat 2*N,I           ; the total one place up
        .if I = 0
        asl     fp_r+2*N-1
        .else
        rol     fp_r+2*N-1-I
        .endif
        .endrepeat
mul_go: ldx     #N-1            ; each byte of FAC whose top bit is set: ARG
                                ; added there
mul_bt: asl     FACM,x
        bcc     mul_no
        clc
        .repeat N,I
        lda     fp_r+N-I,x
        adc     ARGM+N-1-I
        sta     fp_r+N-I,x
        .endrepeat
        bcc     mul_no
        inc     fp_r,x
        bne     mul_no
        stx     fp_t
:       dex
        inc     fp_r,x
        beq     :-
        ldx     fp_t
mul_no: dex
        bpl     mul_bt
        dec     fp_mb
        bne     mul_by
        bit     fp_r
        bmi     mul_n
        .repeat N+1,I
        .if I = 0
        asl     fp_r+N
        .else
        rol     fp_r+N-I
        .endif
        .endrepeat
        lda     FAC
        bne     :+
        dec     fp_eh
:       dec     FAC
mul_n:  lda     fp_r+N          ; the product's next byte, for isplit
        sta     fp_xb
        ldx     #N-2
:       ora     fp_r+N+1,x
        dex
        bpl     :-
        sta     fp_stk
r2a:    ldx     #N-1
:       lda     fp_r,x
        sta     FACM,x
        dex
        bpl     :-
        jmp     fp_chk
.else
        .repeat N,I
        stz     fp_r+I
        .endrepeat
        ldx     #N-1
mul_by: lda     FACM,x
        beq     mul_zb
        lsr     a
        sta     fp_mb
        ldy     #8
mul_bt: bcc     mul_no
        clc
        .repeat N,I
        lda     fp_r+N-1-I
        adc     ARGM+N-1-I
        sta     fp_r+N-1-I
        .endrepeat
mul_no: .repeat N,I
        ror     fp_r+I
        .endrepeat
        ror     fp_mb
        dey
        bne     mul_bt
        lda     fp_mb
mul_nb: dex
        bmi     mul_en
        tsb     fp_stk
        bra     mul_by
mul_zb: lda     fp_r+N-1
        .repeat N-1,I
        ldy     fp_r+N-2-I
        sty     fp_r+N-1-I
        .endrepeat
        stz     fp_r
        bra     mul_nb
mul_en: bit     fp_r            ; A: the product's next byte
        bmi     mul_n
        asl     a
        .repeat N,I
        rol     fp_r+N-1-I
        .endrepeat
        ldx     FAC
        bne     :+
        dec     fp_eh
:       dec     FAC
mul_n:  sta     fp_xb           ; for isplit
        tsb     fp_stk
r2a:    .repeat N,I
        lda     fp_r+I
        sta     FACM+I
        .endrepeat
        jmp     fp_chk
.endif

.if N = 4
cpb:    ldx     #N+1
:       lda     ARGSIGN,x
        sta     FACSIGN,x
        dex
        bpl     :-
artsz:  rts
.else
cpb:    jmp     fp_b2a
artsz:  rts
.endif
add:    stz     fp_stk
        lda     ARG
        beq     artsz
        lda     FAC
        beq     cpb
        sec
        sbc     ARG
        beq     add_al
        bcs     add_sh
        eor     #$FF
        inc     a
.if N > 4
        pha
        ldx     #N+1
:       lda     FACSIGN,x
        ldy     ARGSIGN,x
        sta     ARGSIGN,x
        sty     FACSIGN,x
        dex
        bpl     :-
        pla
.else
        ldx     ARG
        stx     FAC
        ldx     FACSIGN
        ldy     ARGSIGN
        sty     FACSIGN
        stx     ARGSIGN
        .repeat N,I
        ldx     FACM+I
        ldy     ARGM+I
        sty     FACM+I
        stx     ARGM+I
        .endrepeat
.endif
add_sh: cmp     #8
        bcc     add_bits
        cmp     #8*N            ; too small to matter
        bcs     artsz
add_by: ldx     ARGM+N-1
        beq     :+
        stx     fp_stk
:
.if N > 4
        ldx     #N-1
:       ldy     ARGM-1,x
        sty     ARGM,x
        dex
        bne     :-
.else
.repeat N-1,I
        ldx     ARGM+N-2-I
        stx     ARGM+N-1-I
        .endrepeat
.endif
        stz     ARGM
        sec
        sbc     #8
        cmp     #8
        bcs     add_by
add_bits:
        tax
        beq     add_al
:       lsr     ARGM
        .repeat N-1,I
        ror     ARGM+1+I
        .endrepeat
        bcc     :+
        stx     fp_stk          ; (not 0)
:       dex
        bne     :--
add_al: lda     FACSIGN
        eor     ARGSIGN
        bmi     add_sub
        clc
        .repeat N,I
        lda     FACM+N-1-I
        adc     ARGM+N-1-I
        sta     FACM+N-1-I
        .endrepeat
        bcc     add_rts
        .repeat N,I
        ror     FACM+I
        .endrepeat
        bcc     :+
        ror     fp_stk          ; (not 0)
:       inc     FAC
        bne     add_rts
        jmp     OVERFLOW
add_rts:
        rts
add_sub:
        lda     #0              ; C = 0 (a borrow) when bits were lost
        cmp     fp_stk
        .repeat N,I
        lda     FACM+N-1-I
        sbc     ARGM+N-1-I
        sta     FACM+N-1-I
        .endrepeat
        bcs     norm
.if N > 4
        jsr     fp_negm
.else
        lda     FACSIGN
        eor     #$80
        sta     FACSIGN
        sec
        .repeat N,I
        lda     #0
        sbc     FACM+N-1-I
        sta     FACM+N-1-I
        .endrepeat
.endif
norm:   lda     FACM
        bmi     add_rts
        bne     add_nb
        ldy     #N
add_nz:
.if N > 4
        ldx     #0
:       lda     FACM+1,x
        sta     FACM,x
        inx
        cpx     #N-1
        bne     :-
.else
.repeat N-1,I
        lda     FACM+1+I
        sta     FACM+I
        .endrepeat
.endif
        stz     FACM+N-1
        lda     FAC
        sec
        sbc     #8
        bcc     add_z
        sta     FAC
        beq     add_ze
        dey
        beq     add_z
        lda     FACM
        beq     add_nz
        bmi     add_rts
add_nb: asl     FACM+N-1
        .repeat N-1,I
        rol     FACM+N-2-I
        .endrepeat
        dec     FAC
        beq     add_ze
        lda     FACM
        bpl     add_nb
        rts
add_ze: jmp     fp_low          ; exponent 0: the smallest number, or 0
add_z:  stz     FAC
        rts

div:    jsr     fp_divex
        lda     #1              ; a marker: 8 bits a byte
        sta     fp_mb
        jsr     div_cm
        ldx     #0
        bcc     div_shift
        inc     FAC
        bne     div_sub
        inc     fp_eh
        bra     div_sub
div_bit:
        bcs     div_sub         ; a bit past the top: it goes
        lda     ARGM
        cmp     FACM
        bne     :+
        lda     ARGM+1
        cmp     FACM+1
        bne     :+
        phx
        jsr     div_cm
        plx
:       bcc     div_q
div_sub:
        sec
        .repeat N,I
        lda     ARGM+N-1-I
        sbc     FACM+N-1-I
        sta     ARGM+N-1-I
        .endrepeat
        sec
div_q:  rol     fp_mb
        bcs     div_byte
div_shift:
        asl     ARGM+N-1
        .repeat N-1,I
        rol     ARGM+N-2-I
        .endrepeat
        bra     div_bit
div_byte:
        lda     fp_mb
        sta     fp_r,x
        lda     #1
        sta     fp_mb
        inx
        cpx     #N
        bne     div_shift
        jsr     fp_left
        jmp     r2a
div_cm: ldx     #0              ; C: ARG's mantissa at or above FAC's
:       lda     ARGM,x
        cmp     FACM,x
        bne     :+
        inx
        cpx     #N
        bne     :-
:       rts

ldb:    lda     (fp_p)          ; ARG = the constant at (fp_p), fp_p past it
        sta     ARG
        ldy     #1
        lda     (fp_p),y
        sta     ARGSIGN
        ora     #$80
        sta     ARGM
.if N > 4
:       iny
        lda     (fp_p),y
        sta     ARG,y
        cpy     #N
        bne     :-
.else
        .repeat N-1,I
        iny
        lda     (fp_p),y
        sta     ARGM+1+I
        .endrepeat
.endif
        tya
        sec
        adc     fp_p
        sta     fp_p
        bcc     :+
        inc     fp_p+1
:       rts
poly:
.if N > 4
        ldx     #N+1
:       lda     FACSIGN,x
        sta     fp_u,x
        dex
        bpl     :-
.else
        .repeat N+2,I           ; FAC = P(FAC): at (fp_p) the count less
                                ; one, then the coefficients
        lda     FACSIGN+I
        sta     fp_u+I
        .endrepeat
.endif
.if N > 4
        jsr     S::po_go        ; the first few in single: too small to need more
        stz     FACM+4
        stz     FACM+5
        stz     FACM+6
        stz     FACM+7
        jsr     po_n
.else
po_go:  jsr     po_n
        jsr     ldb
        jsr     cpb
.endif
po_t:
.if N > 4
        ldx     #N+1
:       lda     fp_u,x
        sta     ARGSIGN,x
        dex
        bpl     :-
.else
        .repeat N+2,I
        lda     fp_u+I
        sta     ARGSIGN+I
        .endrepeat
.endif
        jsr     mul
        jsr     ldb
        jsr     add
        dec     fp_cn
        bne     po_t
        rts
.if N = 4
po_n:   lda     (fp_p)          ; a count
        sta     fp_cn
        inc     fp_p
        bne     :+
        inc     fp_p+1
:       rts
.else
po_n    = S::po_n
.endif

sq_rts: rts
sqr:    lda     FAC             ; the mantissa to ARG, the root made in its place
        beq     sq_rts
        ldx     #N-1
:       ldy     FACM,x
        sty     ARGM,x
        stz     FACM,x
        dex
        bpl     :-
        inx
        lsr     a               ; e/2, the mantissa .25 to 1
        bcc     sq_ev
        lsr     ARGM            ; odd: (e+1)/2 and the mantissa halved
        .repeat N-1,I
        ror     ARGM+1+I
        .endrepeat
        sec
sq_ev:  adc     #$40
        sta     FAC
        lda     #$40            ; (C=0)
        sta     fp_mb
        bra     sq_bit
sq_m:   asl     ARGM+N-1
        .repeat N-1,I
        rol     ARGM+N-2-I
        .endrepeat
sq_bit: lda     FACM,x          ; C=1: a bit past the top, it goes
        ora     fp_mb
        sta     FACM,x
        bcs     sq_sub
        lda     ARGM
        cmp     FACM
        bne     :+
        lda     ARGM+1
        cmp     FACM+1
        bne     :+
        phx
        jsr     div_cm
        plx
:       bcc     sq_no
sq_sub: sec
        .repeat N,I
        lda     ARGM+N-1-I
        sbc     FACM+N-1-I
        sta     ARGM+N-1-I
        .endrepeat
        clc                     ; the bit stays, one place up
        lda     FACM,x
        adc     fp_mb
        sta     FACM,x
        bcc     sq_next
        inc     FACM-1,x
        bra     sq_next
sq_no:  lda     FACM,x
        eor     fp_mb
        sta     FACM,x
sq_next:
        lsr     fp_mb
        bcc     sq_c
        ror     fp_mb
        inx
sq_c:   cpx     #N-1            ; to two bits past the mantissa
        bne     sq_m
        lda     fp_mb
        cmp     #$20
        bne     sq_m
        jmp     fp_left

shly:   asl     fp_xb           ; the mantissa Y places up, into fp_w,
                                ; fp_xb below it
        .repeat N,I
        rol     FACM+N-1-I
        .endrepeat
        rol     fp_w
        rol     fp_w+1
        dey
        bne     shly
        rts
