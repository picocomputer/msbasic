.segment "CODE"

; ----------------------------------------------------------------------------
; OVERFLOW: a result is too big. In dialect 5 it returns (fp.s jumps here).
; Armed by keyboard INPUT's first pass around FIN (input.s inp_check):
; unless ON ERROR is set, print "Overflow" (dialect 4:
; OVERFLOW) on a line of its own, drop FIN's frames and go to RESPERR,
; which asks again with ?Redo from start, as GW-BASIC's CKOVER
; (GWEVAL.ASM 844-852, GWMAIN.ASM 2830-2833). With ON ERROR set it is
; trapped. Not armed: dialect 4, an error, as Altair BASIC had it.
; Dialect 5, as GW-BASIC's OVFLS: an error if ON ERROR is set, else
; print "Overflow" and go on with the largest number of the right sign.
; INDEX is kept (LET2's FRCSNG, misc1.s).
; ----------------------------------------------------------------------------
OVERFLOW:
        lda     crunch_sp       ; the cruncher's FIN: the largest number,
        beq     :+              ; and the line says so once it is in
        sta     cr_ovf          ; (program.s)
        bra     fp_saturate
:
.if DIALECT = 5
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
        bra     fp_saturate
.else
        jmp     ERROR
.endif

; ----------------------------------------------------------------------------
; fp_saturate — FAC = the largest number of the size in use, sign as FACSIGN
; (GW-BASIC's DOINF: "machine infinity").
; ----------------------------------------------------------------------------
fp_saturate:
        scr_wrap SC_AR, fp_stk, 1 | SCR_KEEP, fp_mb, 5
        ldx     fp_len
        lda     #$FF
:       sta     FACM-1,x
        dex
        bne     :-
        sta     FAC
        ldx     fp_len
        stz     FACM-1,x        ; (the guard byte)
        stz     fp_stk
        rts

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
        lda     #QT_OVERFLOW-msgs
        jsr     msg_out
        jmp     CRDO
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
; fp_words — the words of error X on the terminal, even in PRINT #, on a
; line of their own, with " in" the line that is running (not for a reply
; to INPUT). The number's digits are made in bytes that X^Y and FIN go on
; with (ts_c to dfo_y): kept past the digits in FOUTBUF.
fp_words:
        lda     INDEX
        pha
        lda     INDEX+1
        pha
        lda     out_fd
        pha
        tty_fd  lda             ; in PRINT #, the terminal's output and
        sta     out_fd          ; column for now
        phx
        jsr     fp_swap
        plx
        jsr     err_line
        lda     input_fin_sp
        bne     @nl
        ldx     #dfo_y-ts_c
:       lda     ts_c,x
        sta     fp_keep,x
        dex
        bpl     :-
        scr_hide ts_c, dfo_y-ts_c+1
        jsr     INPRT
        ldx     #dfo_y-ts_c
:       lda     fp_keep,x
        sta     ts_c,x
        dex
        bpl     :-
        scr_show ts_c, dfo_y-ts_c+1
@nl:    jsr     CRDO
        pla
        sta     out_fd
        jsr     fp_swap         ; the file's column back, the terminal's
        pla                     ; at a new line
        sta     INDEX+1
        pla
        sta     INDEX
fp_done:
        rts
fp_swap:
        ldx     CURDVC          ; (file.s)
        bmi     fp_done
        jmp     col_swap

fp_keep         = FOUTBUF+8     ; past a space, 5 digits and the 0
.assert fp_keep+dfo_y-ts_c < FOUTBUF_END, error, "fp_words: FOUTBUF is too short"
.endif

; ----------------------------------------------------------------------------
; PLAY_FN — PLAY(n) (token.s; UNARY, with n in FAC): the sound code's
; (snd.s SND_PLAYN), or 0 while it is not read (sound.s snd_on). Here
; beside ZERO_FAC, which it branches to.
; ----------------------------------------------------------------------------
PLAY_FN:
        lda     snd_on
        beq     ZERO_FAC
        jmp     SND_PLAYN

; ----------------------------------------------------------------------------
; ZERO_FAC — FAC = 0.
; LOAD_ARG_FROM_YA — ARG = the packed single at (Y,A). LOAD_FAC_FROM_YA —
; FAC the same. Finished numbers: the guard byte 0. INDEX is used; Y comes
; back 0, X is kept.
; ----------------------------------------------------------------------------
ZERO_FAC:
        stz     FAC
        stz     FACSIGN
        rts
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
        ora     #$80
        sta     ARG+1
        dey
        lda     (INDEX),y
        sta     ARG
        sty     ARG+4
        rts
LOAD_FAC_FROM_YA:
        sta     INDEX
        sty     INDEX+1
        ldy     #BYTES_FP-1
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
        sty     FAC+4
        rts

; dload_fac — FAC = the packed double at (Y,A); VALTYP VT_DBL. INDEX is
; used; X is kept.
dload_fac:
        sta     INDEX
        sty     INDEX+1
        ldy     #BYTES_DBL-1
:       lda     (INDEX),y
        sta     FAC,y
        dey
        bne     :-
        lda     (INDEX)
        sta     FAC
        lda     FAC+1
        sta     FACSIGN
        ora     #$80
        sta     FAC+1
        stz     FAC+BYTES_DBL
        lda     #VT_DBL
        sta     VALTYP
        rts

; FADD — FAC = (Y,A) + FAC, singles (NEXT).
FADD:
        jsr     LOAD_ARG_FROM_YA
        jsr     fp_sng
        jmp     FADDT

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
; STORE FAC, A SINGLE, WHERE FORPNT POINTS: a RAM address here (NEXT has
; looked it up, eval.s; LET looks it up itself, misc1.s fp_map)
; ----------------------------------------------------------------------------
SETFOR:
        ldx     FORPNT
        ldy     FORPNT+1

; ----------------------------------------------------------------------------
; STORE FAC, A SINGLE, AT (Y,X). A 0 is four 0 bytes, whatever is in FAC's
; mantissa (so MKS$ of any 0 is four zeros).
; o1_sto — the same at INDEX (misc1.s LET2). dstore — FAC, a double, at
; (Y,X). o1_pack — FAC packed at INDEX, Y = its last byte: 3, or a double's
; 7.
; ----------------------------------------------------------------------------
STORE_FAC_AT_YX:
        stx     INDEX
        sty     INDEX+1
o1_sto: ldy     #BYTES_FP-1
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
dstore:
        stx     INDEX
        sty     INDEX+1
        ldy     #BYTES_DBL-1
        bra     o1_pack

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

; con_one — 1, a packed single (FOR's STEP).
con_one:
        .byte   $81,$00,$00,$00

; o3_uflt — FAC = the whole number of A (high) and Y (low), 0 to 65535, a
; single (FRE, ERL, a line number, 32768). o3_flt2: FACSIGN set already
; (GIVAYF, array.s). VALTYP 0.
; ERL_FN — ERL, the last error's line (65535: a typed line; eval.s).
ERL_FN:
        lda     ERRLIN+1
        ldy     ERRLIN
o3_uflt:
        stz     FACSIGN
o3_flt2:
        stz     VALTYP
        sta     FAC+1
        sty     FAC+2
        stz     FAC+3
        stz     FAC+4
        lda     #$90
        sta     FAC
        jmp     S::norm

; ----------------------------------------------------------------------------
; "FIX" FUNCTION: SGN(X)*INT(ABS(X)), the whole part (Altair 4.0 manual,
; FIX). "CSNG" FUNCTION: X as a single (Altair 4.0
; manual, CSNG): UNARY has made a double the nearest single already.
; UNARY checks the argument is a number first. INT and FIX of an integer
; are the integer (GW-BASIC's VINT).
; ----------------------------------------------------------------------------
FIX_FN:
        jsr     CHKNUM
        lda     VALTYP
        cmp     #VT_INT
        beq     CSNG_FN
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
; (FAC IS A SINGLE)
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
        sbc     FAC+3
        bne     L3B0A
        rts                     ; A=0: equal
L3B0A:                          ; (FLAGS: C from the cmp or sbc before
        lda     FACSIGN         ; it: 1, (DEST) bigger in size)
        bcc     L3B10
        eor     #$FF
L3B10:
        bra     SIGN2

; ----------------------------------------------------------------------------
; CONVERT STRING TO FP VALUE IN FAC
;
; STRING POINTED TO BY TXTPTR
; FIRST CHAR ALREADY SCANNED BY CHRGET
; (A) = FIRST CHAR, C=0 IF DIGIT.
; ----------------------------------------------------------------------------
; (X) = THE MODE, FM_* (defines.s): 0 for program text (the cruncher,
; and a number kept there as typed), FM_VAL for VAL, FM_INT for an
; integer variable, FM_DBL for a double variable and
; VAL, FM_SNG for a single variable. E and e are exponents everywhere; D
; and d too: VAL, files and
; DATA may hold e or d. Only with a digit next, or a sign and a digit:
; else the number ends before the letter, which is left for the caller.
; A space ends the number, wherever it is read:
; the
; number is read with NUMGET, which does not skip spaces, so 1 2 is 1
; and then 2, never 12, and - 5 is a minus alone, 0, then 5. The number
; ends with TXTPTR on the byte after it, not past any spaces; the caller
; takes spaces after it as it takes them anywhere (CHRGOT).
; The digits are taken as a whole number N, times ten and add, in the 8 bytes
; of FAC's mantissa, with no size limit on what is typed: once N has no room
; for one more, after 19 or 20 digits, digits are dropped, and one before the
; point still counts in the power of ten. N, its first 32 bits for a single,
; is then multiplied or divided by a power of ten (ten_scale) and rounded: the
; last bit can be one off. Too big is OVERFLOW; too close to zero is 0 or the
; smallest number, as for any result.
; What it is (fin_type, for the cruncher): bit 7 set for a single (a "."
; or an exponent, or a "!" after it); 0 for digits alone, or a "%" after
; them; 4 for &H, 3 for &O or &, with the 16 bits in INDEX; and in the D
; builds VT_DBL for a double: more than 7 digits, a D exponent, or a "#"
; after it, as GW-BASIC 3.23 has them. A double is made
; (VALTYP VT_DBL) for VT_DBL, and in FM_DBL for anything with no "!";
; else a single (VALTYP 0), and always a single in FM_INT and FM_SNG.
; ----------------------------------------------------------------------------
FIN:
        scr_wrap SC_FIN, fin_type, 1 | SCR_KEEP, fin_dbl, 8
        stx     fin_mode
.if DIALECT = 5
        ; As GW-BASIC's FIN: a number too big prints "Overflow" once
        ; (ovf_mode 1), or with ON ERROR set is error 6. ldy/sty keep A
        ; and C (FLAGS: FIN0 reads C, "C=0 if digit", from the caller's
        ; CHRGET); N and Z are not read (FIN0's ldx sets them).
        ldy     #$01
        sty     ovf_mode
        jsr     FIN0
        stz     ovf_mode
        rts
FIN0:
.endif
        ; (A and C kept for fin_skip)
        ldx     #FAC+BYTES_DBL-LOWTR
:       stz     LOWTR,x         ; LOWTR: bit 7 a point (bit 6 a second
        dex                     ; one), bit 1 a D, bit 0 an exponent;
        bpl     :-              ; EXPSGN; FAC to FACSIGN: N (ram.s: in a
        stz     INDX            ; row). INDX: the power of ten the digits
        stz     SERLEN          ; give; SERLEN: $FF a minus (fin_cvt's)
        stz     fin_type
        stz     fin_dbl
        stz     fin_e
        stz     fin_nd
        ldx     #BYTES_VAL      ; N has no bytes yet
        stx     fin_l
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
        ora     #$20            ; E or e, D or d: an exponent only when a
        cmp     #'e'            ; digit comes next, or a sign and a digit.
        beq     @e              ; Else the number ends before the letter:
        cmp     #'d'            ; 5ELSE is 5 and ELSE, 5E+X is 5 and E+X.
        bne     FIN7            ; Nothing is taken until that is known
@e:     tax                     ; (crunch_typed, program.s, does the same)
        ldy     #1
        jsr     txt_pk
        cmp     #'+'
        beq     @sign
        cmp     #'-'
        bne     @digit
@sign:  iny
        jsr     txt_pk
@digit: eor     #'0'            ; a digit: 0 to 9
        cmp     #10
        bcs     FIN7
        lda     #$01            ; an exponent: no suffix after it
        cpx     #'d'
        bne     :+
        lda     #$03            ; a D: a double
:       tsb     LOWTR
        jsr     NUMGET
        bcc     FIN5
        cmp     #'-'
        bne     FIN4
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
:       lda     LOWTR           ; an exponent's letter says which, however
        lsr     a               ; many digits: E a single, D a double
        bcs     @letter
        lda     fin_nd          ; none: more than 7 digits, a double
        cmp     #8
        bcc     @got
        bra     @dbl
@letter:
        lsr     a
        bcc     @got
@dbl:   lda     #VT_DBL
        sta     fin_type
@got:
        ; VAL: a number ended by byte 28, 29 or 31 is 0 (GW-BASIC 3.23,
        ; whose CHRGTR takes those as constants), VAL("12"+CHR$(28)) too.
        ; A % or ! after a number with no exponent is stepped over and
        ; changes nothing (12% is 12, 12.5% is 12.5), everywhere, keyboard
        ; INPUT too, in both dialects, as GW-BASIC 3.23; a ! makes it a
        ; single, and a # a double. After an exponent
        ; they are not: the number ends before them, so 1E2% is 100 and
        ; then a Syntax error in program text and DATA, and ?Redo from
        ; start in keyboard INPUT; VAL and INPUT # read 100.
        jsr     NUMGOT
        bit     fin_mode
        bpl     @suffix
        cmp     #28
        beq     fin_zero
        cmp     #29
        beq     fin_zero
        cmp     #31
        beq     fin_zero
@suffix:
        lsr     LOWTR           ; C: an exponent was read
        bcs     fin_done
        cmp     #'%'
        beq     @eat
        cmp     #'!'
        bne     @hash
        lda     #$FF            ; "!": a single
        sta     fin_type
        sta     fin_dbl         ; (bit 7: not a double, even in FM_DBL)
        bra     @eat
@hash:
        cmp     #'#'
        bne     fin_done
        lda     #VT_DBL         ; "#": a double
        sta     fin_type
@eat:   jsr     NUMGET
fin_done:                       ; (fin_amp comes here)
        ldx     #0              ; fin_dbl: VT_DBL to make a double; for
        lda     #$00            ; self-modified: fin_mode. An integer
fin_mode = * - 1
        and     #FM_INT         ; variable: a single whatever was typed
        bne     @prec
        ldx     #VT_DBL
        lda     fin_type
        cmp     #VT_DBL
        bne     @nod
        lda     #FM_SNG         ; a double for a single variable: a whole
        bit     fin_mode        ; one stays a double, which LET2 (misc1.s
        beq     @prec           ; sng_fit) takes only when it fits
        lda     INDX
        beq     @prec
        bra     @sng
@nod:
        bit     fin_dbl
        bmi     @sng            ; a "!"
        lda     #FM_DBL
        bit     fin_mode
        bne     @prec
@sng:   ldx     #0
@prec:  stx     fin_dbl
        jmp     fin_cvt         ; (too far for a bra)
fin_zero:  jmp     ZERO_FAC

; ----------------------------------------------------------------------------
; A DIGIT: N = N*10 + IT
; N is FAC+1 to FAC+BYTES_VAL (FACSIGN is its lowest byte), the highest
; byte first; its bytes in use are those past fin_l. Once the top byte is
; 25 or more there may be no room for another digit.
; ----------------------------------------------------------------------------
FIN9:
        sbc     #'0'-1          ; C=0 for a digit: A = its value
        jsr     fin_dig
        bcs     @drop
        lda     fin_l           ; the digits from the first that is not 0
        cmp     #BYTES_VAL      ; (more than 7: a double)
        beq     :+
        inc     fin_nd
:       bit     LOWTR
        bpl     @next
        dec     INDX            ; one more after the point
@next:  jmp     FIN1
@drop:  lda     ts_c            ; no room: N is odd when anything but 0s
        beq     :+              ; goes, so it is never taken for a tie
        lda     #1
        tsb     FACM+BYTES_VAL-1
:       bit     LOWTR           ; after the point nothing more,
        bmi     @next           ; before it ten times as much
        inc     INDX
        bra     @next
; fin_dig — N = N*10 + A (0 to 9), C=0; C=1, and A in ts_c, when there may
; be no room. Y kept.
fin_dig:
        sta     ts_c
        ldx     FACM
        cpx     #25
        bcs     @rts
        ldx     #BYTES_VAL
@byte:  cpx     fin_l
        beq     @end
        lda     FAC,x           ; b*10 + c, ts_h:A: (b*4 + b)*2 + c.
        sta     ts_t            ; Each rol ts_h leaves C=0 (ts_h is 9
        stz     ts_h            ; at most), so no clc is needed
        asl     a
        rol     ts_h
        asl     a
        rol     ts_h
        adc     ts_t
        bcc     :+
        inc     ts_h
:       asl     a
        rol     ts_h
        adc     ts_c
        sta     FAC,x
        lda     ts_h
        adc     #0
        sta     ts_c
        dex
        bra     @byte
@end:   lda     ts_c            ; what carries out: a new top byte
        beq     :+
        sta     FAC,x
        dec     fin_l
:       clc
@rts:   rts

; ----------------------------------------------------------------------------
; A DIGIT OF THE EXPONENT: fin_e = fin_e*10 + IT, held at 100 (0, or too
; big)
; ----------------------------------------------------------------------------
GETEXP:
        sbc     #'0'-1          ; C=0 for a digit: A = its value
        sta     ts_c
        lda     fin_e
        cmp     #10
        bcs     @big
        asl     a
        asl     a
        adc     fin_e
        asl     a
        adc     ts_c
        .byte   $2C             ; BIT abs: skips the lda #100
@big:   lda     #100
        sta     fin_e
        jmp     FIN4

; ----------------------------------------------------------------------------
; fin_cvt — FAC = N*10^E, E = +-fin_e + INDX, the sign SERLEN's, as
; fin_dbl: a double (VT_DBL) or a single. E fits a byte: only a number typed
; with over a hundred zeros could pass it.
; ----------------------------------------------------------------------------
fin_cvt:
        lda     #$00            ; self-modified: SERLEN, the sign
SERLEN = * - 1
        sta     FACSIGN
        lda     fin_dbl
        sta     VALTYP
        lda     fin_e
        bit     EXPSGN
        bpl     :+
        eor     #$FF
        inc     a
:       clc
        adc     #$00            ; self-modified: INDX
INDX = * - 1
; ten_num — FAC = N*10^A, N the whole number in all 8 bytes of FAC's
; mantissa, FACSIGN its sign: the nearest number of VALTYP's type. The one
; way from digits to a number: FIN's, and LIST's check of its own digits
; (numout.s). When N and the power of ten are exact in the size it is worked
; out in, one multiply or divide gives the nearest, always; a single that
; they are not is worked out as a double. Only a double with a power of ten
; past 27 takes two, and can then be the next number to the nearest.
ten_num:
        scr_wrap SC_AR, fp_stk, 6
        pha
        lda     #$80+8*BYTES_VAL
        sta     FAC
        stz     fp_stk
        jsr     fp_dbl
        jsr     D::norm
        bit     VALTYP
        bvs     @go
        lda     FACM+4          ; a single: N in 32 bits
        ora     FACM+5
        ora     FACM+6
        ora     FACM+7
        bne     @go
        pla                     ; and 10^-13 to 10^13
        pha
        jsr     ten_fit
        bcs     @go
        jsr     fp_sng
@go:    pla
        jsr     ten_scale
        bit     VALTYP
        bvs     :+
        bit     fp_mode
        jmi     frc_low         ; (fp.s) a single, worked out as a double
:       jmp     fp_rnd

; ----------------------------------------------------------------------------
; var_fin — FIN for a variable of type VALTYP+1, in its mode (X):
; FM_INT for an integer, FM_DBL for a double, else FM_SNG. Entered with A
; and C as CHRGET left them (C=0: a digit), which reach FIN unchanged.
; INPUT and READ (input.s), INPUT # (file.s).
; ----------------------------------------------------------------------------
var_fin:
        php                     ; FLAG: the caller's CHRGET flags, for FIN
        pha
        lda     VALTYP+1
        ldx     #FM_INT
        cmp     #$80
        bcs     @go
        ldx     #FM_SNG
        cmp     #VN_DBL
        bne     @go
        ldx     #FM_DBL
@go:    pla
        plp
        jmp     FIN

; ----------------------------------------------------------------------------
; ten_scale — FAC = FAC*10^A, A signed, not rounded, in the size in use: one
; multiply or divide by a power of ten for each 27 (a single, 13), the most
; that is exact with the guard byte, 5^27 being under 2^64 and 5^13 under
; 2^32. The power is made from 10, 100, 1E4, 1E8 and 1E16 (k_e1 on).
; ----------------------------------------------------------------------------
TEN_SNG         = 13
TEN_DBL         = 27
ten_fit:                        ; C=0 when A is from -13 to 13; A kept
        pha
        clc
        adc     #TEN_SNG
        cmp     #2*TEN_SNG+1
        pla
        rts
ten_scale:
        scr_wrap SC_AR, fp_stk, 6
        sta     ts_c            ; what is left
@step:  lda     ts_c
        beq     @rts
        bpl     :+
        eor     #$FF
        inc     a
:       ldx     #TEN_SNG
        bit     fp_mode
        bpl     :+
        ldx     #TEN_DBL
:       stx     ts_n
        cmp     ts_n
        bcs     :+
        sta     ts_n
:       lda     fp_stk          ; what the step before cut off: FAC is odd,
        beq     :+              ; so it is never taken for a tie
        ldx     fp_len
        lda     #1
        ora     FACM-1,x
        sta     FACM-1,x
:       jsr     fp_stt0
        lda     ts_c            ; its sign, and what is left after this
        php
        bmi     :+
        sec
        sbc     ts_n
        bra     :++
:       clc
        adc     ts_n
:       sta     ts_c
        ldx     #k_e1           ; the power: the first constant as it is,
        ldy     #0              ; times the others
@bit:   lsr     ts_n
        bcc     @next
        phx
        cpy     #0
        bne     @times
        jsr     fp_ldk
        jsr     fp_b2a
        bra     :+
@times: jsr     fp_mulk
:       plx
        ldy     #1
@next:  inx
        lda     ts_n
        bne     @bit
        jsr     fp_ldt0
        plp
        bmi     :+
        jsr     fp_mul
        bra     @step
:       jsr     fp_div
        bra     @step
@rts:   rts

; num_u, the number union, plain RAM here in the code. From its start:
; - ten_scale's number, fp_t0, to TS_END: while FIN reads a number and
;   while no_digits works out a number's digits.
; - the maths functions' numbers, fp_t0 to fp_t3 (fp.s, MATH_LEN), while
;   SQR, LOG, EXP, ^, SIN, COS, TAN or ATN runs.
; - PRINT USING's number, pu_sign to pu_buf (using.s), TS_END to
;   PU_END, while pu_number lays out one value (its busiest bytes are in
;   zero page, over FIN's: ram.s fp_u).
; - a number's digits, dfo_d (numout.s), PU_END to NO_END; while FOUT,
;   num_list or pu_number makes its text.
; Why they never meet: a maths function reads and prints no number, and
; FIN and FOUT run no maths function. PRINT USING's number runs FOUT and
; no_digits but no FIN and no maths function. The places are asserted
; (here, using.s, numout.s).
; An error part-way (Overflow in dialect 5 prints its words and its line
; and goes on: fp_words touches none of this) abandons whatever was using
; the union.
;
; From dfo_d on it is also the cruncher's number (program.s crunch_num:
; cn_end, cn_code, cn_tmp, cn_val), from FIN's return until the number's
; bytes are in KBUF. The cruncher runs no FOUT; LIST's numbers
; (kbuf_fits's list_len) come after the line is crunched.
;
; NUM_U_LEN is the most any of them reaches, written out here because
; .res needs it before the later files say it; the assert below keeps it
; exact.
NUM_U_LEN       = 67
num_u:          .res    NUM_U_LEN
fp_t0           = num_u         ; the maths functions' numbers (fp.s: the
fp_t1           = fp_t0+10      ; sign, the exponent, the mantissa);
fp_t2           = fp_t1+10      ; fp_t0 is ten_scale's too
fp_t3           = fp_t2+10
MATH_LEN        = 40
TS_END          = 10
.assert NUM_U_LEN = .max(.max(TS_END, MATH_LEN), .max(PU_END, NO_END)), error, "num_u: set NUM_U_LEN to the most its users reach"
.assert pu_sign >= num_u + TS_END, error, "num_u: PRINT USING's number over the conversions'"

; ----------------------------------------------------------------------------
; ----------------------------------------------------------------------------
; &H HEX AND &O OR & OCTAL CONSTANTS. UP TO FOUR HEX DIGITS, OR SIX OCTAL
; ONES THAT FIT, ARE 16 BITS: &H8000 TO &HFFFF ARE -32768 TO -1 (Altair 4.0
; manual; GW-BASIC's OCTCNS, GWEVAL.ASM 811-890). More are a whole number
; that is never negative (&H0FFFF is 65535; Overflow in GW-BASIC), a single up
; to 24 bits, a double to 56, then Overflow; the cruncher keeps those as
; typed. An 8 or 9 in an octal constant, Syntax error (in
; INPUT, ?Redo from start); no digits, 0. Dialect 4: a letter straight
; after a hex constant's digits is a Syntax error (Altair 4.0 manual:
; "The constant may not contain any characters other than the digits
; 0 - 9 or letters A - F, or a SYNTAX ERROR will occur"; in INPUT,
; ?REDO FROM START); GW-BASIC stops before it.
; The value is FIN's N; fin_nd (0 from FIN): the digits.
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
@add:   and     #$0F
        inc     fin_nd
        pha
        phy
@bit:   clc
        ldx     #BYTES_VAL-1
:       rol     FACM,x
        dex
        bpl     :-
        dey
        bne     @bit
        ply
        pla
        tsb     FACM+BYTES_VAL-1
        lda     FACM            ; over 56 bits
        bne     fin_ovf
        cpy     #4
        bne     @oct
@hex:   jsr     NUMGET          ; the hex digits are read as they come,
        jsr     is_hexdig       ; spaces too (GW-BASIC's LOPHEX); X and
        bcc     @add            ; Y kept
.if DIALECT = 4
        cmp     #'Z'-'A'+1      ; G to Z straight after the digits
        bcc     @bad
.endif
@end:   lda     @lim-3,y        ; more digits than 16 bits take?
        cmp     fin_nd
        bcc     @wide
        lda     FACM+BYTES_VAL-3
        bne     @wide
        sty     fin_type        ; 4 hex, 3 octal; INDEX keeps the 16 bits
        jsr     NUMGOT
        lda     FACM+BYTES_VAL-2
        ldy     FACM+BYTES_VAL-1
        sta     INDEX+1
        sty     INDEX
        jmp     GIVAYF
@lim:   .byte   6, 4            ; octal, hex
@wide:  lda     crunch_sp       ; the cruncher keeps it as typed
        bne     fin_ovf
        ldx     #BYTES_VAL-4    ; over 24 bits: a double
:       ora     FACM,x
        dex
        bpl     :-
        tax
        beq     :+
        lda     #VT_DBL
        sta     fin_type
:       jmp     fin_done
@bad:
        lda     input_fin_sp    ; INPUT: ?Redo from start (CONERR)
        jne     inp_unwind
        jmp     SYNERR
fin_ovf:
        lda     input_fin_sp    ; INPUT: Overflow, ?Redo from start,
        jne     inp_overflow    ; never trapped (GW-BASIC 3.23)
        jmp     o3_iovf         ; eval.s: Overflow

; ----------------------------------------------------------------------------
; PRINT "IN <LINE #>", nothing in a typed line
; ----------------------------------------------------------------------------
INPRT:
        jsr     ev_typed        ; (events.s)
        beq     inp_rts
        lda     CURLIN+1
        ldx     CURLIN

; in_num — " in" and the number A,X (as LINPRT). msg_num — message Y
; (its offset from msgs), then the number A,X.
in_num:
        ldy     #QT_IN-msgs
msg_num:
        pha
        phx
        tya
        jsr     msg_out
        plx
        pla

; ----------------------------------------------------------------------------
; PRINT A,X AS DECIMAL INTEGER: A the high byte, unsigned (numout.s
; no_dec16 makes the digits; no float arithmetic).
; ----------------------------------------------------------------------------
; LINPRTNS is the same without the sign's space in front (FOUT1 with
; Y=0, STR$'s entry): LIST, SAVE and the cold-start banner start their
; numbers in column 0. FAC is not touched.
LINPRT:
        ldy     #$01            ; FOUT's Y
        .byte   $2C             ; BIT $00A0: skips the ldy #0
LINPRTNS:
        ldy     #$00
        scr_wrap SC_LPRT, ts_c, 3, dfo_y, 1
        sta     ts_h
        stx     ts_t
        lda     #' '
        sta     FOUTBUF,y       ; (Y=0: the byte before the text)
        sty     dfo_y
        jsr     no_dec16
        jsr     no_end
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
        jne     fp_neg
inp_rts:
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
        jmp     INT
@rts:   rts
