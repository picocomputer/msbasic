.segment CODE

hop_SYNERR2:                    ; (in reach of ON, flow2.asm)
        jmp     SYNERR

; ----------------------------------------------------------------------------
; CONVERT LINE NUMBER
; ----------------------------------------------------------------------------
; LINGET — a line number in a statement (crunched text), entered as after
; CHRGET: LINCON's number (the cruncher's), or PTRCON's pointer (a jump
; has used it: defines.asm), then A and the flags from CHRGET after it.
; Digits there are a number the cruncher could not take as a line
; number (past 65534, or 10.5), kept as typed: Syntax error.
; Anything else is no number: LINNUM = 0,
; A kept, C=1. X and Y are changed. linget_con: the same when TXTPTR is
; known to be at a LINCON or PTRCON (GOTO, GOSUB, ON TIMER). lc_tok keeps
; the code (0: no number) and lc_at its 64 KB place, for lc_put and
; lc_line (below): in zero page's scratch run (ram.asm).
LINGET:
        bcc     hop_SYNERR2     ; typed digits: Syntax error
        cmp     #LINCON
        beq     linget_con
        cmp     #PTRCON
        beq     linget_con
        scr_hold SC_LC, lc_tok, 3
        stz     lc_tok
        stz     LINNUM          ; no number
        stz     LINNUM+1
        sec
        rts
linget_con:
        scr_hold SC_LC, lc_tok, 3
        lda     (TXTPTR)
        sta     lc_tok
        ldy     TXTPG
        sty     lc_ath
        ldy     TXTPTR          ; its 2 bytes: on this page when
        sty     lc_at
        cpy     #$FE            ; the code is at $FD or lower (C=0)
        bcs     @far
        ldy     #1
        lda     (TXTPTR),y
        sta     LINNUM
        iny
        lda     (TXTPTR),y
        sta     LINNUM+1
        lda     TXTPTR          ; at the number's last byte, on this
        adc     #2              ; page (C=0 from the CPY); CHRGET's inc
        sta     TXTPTR          ; may step to the next
        jmp     CHRGET
@far:   ldy     #1              ; else the next page's (text.asm)
        jsr     txt_pk
        sta     LINNUM
        iny
        jsr     txt_pk
        sta     LINNUM+1
        jsr     ADDON           ; at the number's last byte
        jmp     CHRGET

; linget_digits — the typed digits of a line's own number, at TXTPTR in
; INBUF (A and C from CHRGET; C=1, no digit, is 0). A space ends the
; number, as it ends every number.
; Past 65534: Syntax error (the Altair 4.0 manual's and GW-BASIC's LINGET
; stop at 65529; 65535 is CURLIN's mark of a typed line). Returns LINNUM,
; TXTPTR at the byte after the digits, and A and the flags from NUMGOT
; there. X and Y are changed.
linget_digits:
        stz     LINNUM
        stz     LINNUM+1
@digit: bcs     on_rts          ; C from CHRGET, then NUMGET: no digit
        sbc     #$2F            ; C=0 here: A - "0"
        ldx     #LINNUM         ; line numbers are 0 to 65534: past
        jsr     o4_xln          ; it, no more digits
        bcs     hop_SYNERR2
        jsr     NUMGET
        bra     @digit

; lc_line — the line LINGET read (lc_tok, LINNUM): A (low), Y (page) =
; the byte before it (a pointer is that already); no such line is
; Undefined line number. A number found becomes a pointer (lc_put). ON
; ERROR GOTO, RESTORE and ON TIMER's (FNDLIN and o6_lowm1 before). X
; changed.
; lc_line0 — the same, but line 0 gives A=Y=0 and Z=1 (else Z=0).
lc_line0:
        lda     #0
        tay
        ldx     LINNUM
        bne     lc_line
        ldx     LINNUM+1
        bne     lc_line
        rts
lc_line:
        lda     lc_tok
        cmp     #PTRCON
        bne     @find
        lda     LINNUM
        ldy     LINNUM+1
        scr_drop SC_LC, lc_tok, 3
        rts
@find:  jsr     FNDLIN
        jcc     UNDERR
        jsr     o6_lowm1        ; C=1
        bra     lc_put

; lc_put — the LINCON that linget_con read (lc_tok, at lc_at) becomes
; PTRCON and A (low), Y (page), the byte before its line, in place, and
; ptr_flg says pointers are in the program (program.asm ptr_off). A typed
; line's too (KBUF, as GW-BASIC's): no statement that changes the program
; lets a typed line run on after it. A and Y kept; X, ln_h, SCN and SCNPG
; changed.
lc_put:
        ldx     lc_tok
        cpx     #LINCON
        bne     @rts
        sta     ln_h+2
        sty     ln_h+3
        lda     #$80
        sta     ptr_flg
        lda     #PTRCON
        jsr     lc_wr
        lda     ln_h+2
        ldy     ln_h+3
@rts:   scr_drop SC_LC, lc_tok, 3
        rts

; lc_wr — A, then ln_h+2 and ln_h+3, to the 3 bytes at lc_at (lc_put,
; ptr_off). They may cross a page's end: each page is looked up to be
; written (MAPW), so it goes back to basic.tmp. SCN is left at the last
; byte's page, Y at its place. A, X and ln_h+1 (A) changed.
lc_wr:
        sta     ln_h+1                  ; hdr_wr's loop from ln_h+1
        lda     lc_ath                  ; lc_ath and lc_at: the code's
        jsr     scn_atw                 ; 64 KB place (Y kept)
        ldy     lc_at
        ldx     #1
        jmp     hdr_wb                  ; (text.asm)

; ----------------------------------------------------------------------------
; "LET" STATEMENT
;
; LET <VAR> = <EXP>
; <VAR> = <EXP>
; ----------------------------------------------------------------------------
LET:
        jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
LET_EQ:                         ; FOR: the variable found already
        jsr     CHKEQ
        lda     VALTYP+1
        pha
        lda     VALTYP
        pha
        jsr     FRMTYP
        scr_evl
        pla
        rol     a
        jsr     CHKVAL
        bne     LETSTRING
        ply
; LET2 — FAC to the variable at FORPNT, of type Y (VALTYP+1): an
; integer by FRCINT (an integer, VT_INT, as it is), a single the nearest
; (sng_fit: a whole number it can't hold exactly, Overflow), a double made
; one. FORPNT is a 64 KB address (PTRGET's): looked up first, as fp_map
; does, inline, into INDEX (X changed); the conversions make no lookup, and
; keep INDEX.
LET2:
        lda     FORPNT+1
        FP_MAPW                 ; (Y kept)
        sta     INDEX+1
        lda     FORPNT
        sta     INDEX
        ldx     VALTYP
        tya
        bpl     LETREAL
        cpx     #VT_INT
        beq     LETINT
        jsr     FRCINT          ; out of range: Overflow
; LETINT — the integer in FAC_LAST-1, FAC_LAST to the variable at INDEX.
; (Left unrolled: a loop saves 1 byte and costs every integer LET about
; 8 cycles.)
LETINT:
        lda     FAC_LAST-1
        sta     (INDEX)
        ldy     #$01
        lda     FAC_LAST
        sta     (INDEX),y
        rts
; ----------------------------------------------------------------------------
; REAL VARIABLE = EXPRESSION
; ----------------------------------------------------------------------------
LETREAL:
        cpx     #VT_INT
        bne     :+
        pha
        jsr     FRCFLT          ; an integer: a single first
        pla
:       cmp     #VN_DBL
        beq     @dbl
        bit     VALTYP          ; (a single is one already)
        bvc     :+
        jsr     sng_fit
:       jmp     o1_sto          ; (float.asm)
@dbl:   jsr     CDBLF
        ldy     #BYTES_DBL-1    ; (float.asm dstore, at INDEX)
        jmp     o1_pack
; sng_fit — FRCSNG for a single variable (LET, a single FN's parameter and
; its answer, FOR): a whole double from 2^24 to 2^56 that a single can't
; hold exactly is Overflow (GW-BASIC rounds it). X and Y changed.
; sng_chk: C=1 when it would be. X and Y changed.
sng_fit:
        jsr     sng_chk
        jcs     o3_iovf
        jmp     FRCSNG
sng_chk:
        bit     VALTYP          ; a double?
        bvc     @fit
        jsr     dbl_big         ; (eval.asm)
        bne     @fit
        lda     FACM+3
        ora     FACM+4
        ora     FACM+5
        ora     FACM+6
        cmp     #1              ; C=1: bits a single hasn't
        rts
@fit:   clc
        rts
; ps_copy — PUTSTR's copy (here, so the taken-over temporary falls into
; its share).
ps_copy:
        pla                             ; A: the length
        jsr     o3_strcpy               ; string.asm: STRINI, then MOVINS
        lda     #FAC
        ldy     #$00
        bra     ps_dsc
LETSTRING:
        pla

; ----------------------------------------------------------------------------
; INSTALL STRING, DESCRIPTOR ADDRESS IS AT FAC_LAST-1,FAC_LAST
; ----------------------------------------------------------------------------
; Empty, or its text in the program (below TXTEND): shared. Below the
; strings (sp_lo, gc.asm), in a record buffer (FIELD): copied. In the
; strings, and its descriptor the newest temporary (LASTPT, which
; FRETMS pops): taken over, its page's lock gone (gc.asm sp_unlock). Else
; copied: a string in string space has one owner, so a variable's, an
; FN parameter's (a nested call's argument) or an older temporary's is
; never shared. The variable's old value then dies (gc.asm sp_free), after
; the new one's header names the variable (bp_set), so a slide puts the
; variable right.
PUTSTR:
        lda     FAC_LAST-1
        ldy     FAC_LAST
        jsr     dsc_get                 ; (string.asm) A: the length, Y,X:
        cmp     #0                      ; the text
        beq     @desc                   ; empty
        pha
        cpx     TXTEND
        tya
        sbc     TXTEND+1
        bcc     @share                  ; in the program
        cpy     sp_lo
        bcc     ps_copy                 ; below the strings: FIELD's
        lda     FAC_LAST
        bne     ps_copy
        lda     FAC_LAST-1
        cmp     LASTPT
        bne     ps_copy
        jsr     sp_unlock               ; the newest temporary: taken over
@share: pla
@desc:  lda     FAC_LAST-1
        ldy     FAC_LAST
ps_dsc:
        sta     DSCPTR
        sty     DSCPTR+1
        jsr     FRETMS
        lda     DSCPTR+1                ; the descriptor's 3 bytes (A, X,
        jsr     pg_vr                   ; Y and the flags changed: every
        sta     DSCPTR+1                ; caller goes on to CHRGOT, pulls,
        ldy     #$02                    ; or the next statement), read (a
:       lda     (DSCPTR),y              ; variable's is in the 64 KB),
        pha                             ; then written at FORPNT, the old
        dey                             ; value kept in ps_old
        bpl     :-
        jsr     fp_map
        scr_take SC_PS, ps_old, 6
        ldy     #0
:       lda     (INDEX),y
        sta     ps_old,y
        pla
        sta     (INDEX),y
        sta     ps_new,y
        iny
        cpy     #3
        bne     :-
        lda     ps_new                  ; the new string's header names
        beq     :+                      ; the variable (gc.asm), when it is
        ldy     ps_new+2                ; in string space
        cpy     sp_lo
        bcc     :+
        lda     FORPNT
        sta     bp_dl
        lda     FORPNT+1
        jsr     bp_code
        sta     bp_h
        ldx     ps_new+1
        jsr     sp_whd
:       lda     ps_old                  ; then the old value dies
        ldx     ps_old+1
        ldy     ps_old+2
        scr_drop SC_PS, ps_old, 6
        jmp     sp_free
; fp_map — INDEX = the RAM address of the variable at FORPNT, a 64 KB
; address, to be written (a descriptor in zero page, such as FN's
; fn_sdsc, as it is: pg_vw). A and X changed.
fp_map:
        lda     FORPNT
        sta     INDEX
        lda     FORPNT+1
        jsr     pg_vw
        sta     INDEX+1
        rts

; o4_x10 — the word in zero page at X (0,X and 1,X) times 10, plus the
; digit A (0 to 9), with C=0; but C=1 and the word left as it was when
; that would pass 65535. Y kept. DRAW's and PLAY's numbers (gset.asm,
; snd.asm) and the line numbers' readers share it.
; o4_xln — the same, for a line number: C=1 at 65535 too, which no line
; may have (CURLIN's mark of a typed line): linget_digits, the
; cruncher's line numbers, tab completion.
o4_xln:
        cmp     #5              ; (word, digit) past (6553, 4): C=1
        .byte   $2C             ; BIT abs: skips the cmp #6
o4_x10:
        cmp     #6              ; (word, digit) past (6553, 5): C=1
        pha
        lda     0,x             ; the three bytes less 6553 and the
        sbc     #<6553          ; digit's limit (the cmp gave the first
        lda     1,x             ; borrow): no borrow, too big
        sbc     #>6553
        bcs     @big
        lda     1,x             ; word * 4: A low, 1,X high
        pha
        lda     0,x
        asl     a
        rol     1,x
        asl     a
        rol     1,x
        clc                     ; + the word: * 5
        adc     0,x
        sta     0,x
        pla
        adc     1,x
        sta     1,x
        asl     0,x             ; * 10 (6553 at most: 65530, C=0 after)
        rol     1,x
        pla                     ; + the digit (65535 at most)
        adc     0,x
        sta     0,x
        bcc     @rts
        inc     1,x
        clc
@rts:   rts
@big:   pla
        rts
