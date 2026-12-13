.segment "CODE"

; ----------------------------------------------------------------------------
; FLOAT THE SIGNED INTEGER IN A,Y
; o3_uflt: the same for 0 to 65535 (FRE, ERL, a line number, 32768).
; Both make VALTYP a single (0); X is lost.
; ----------------------------------------------------------------------------
GIVAYF:
        pha
        eor     #$FF            ; C = positive, as FLOAT1 works it out
        asl     a
        pla
        bra     o3_flt2

; ----------------------------------------------------------------------------
; "FRE" FUNCTION: the bytes free, 0 to 65535, as GW-BASIC's FRE
; (BISTRS.ASM): a string argument collects the garbage first, a number
; does not.
; ----------------------------------------------------------------------------
FRE:
        bit     VALTYP
        bpl     L3188
        jsr     FREFAC
        jsr     GARBAG
L3188:
        sec
        lda     FRETOP
        sbc     STREND
        tay
        lda     FRETOP+1
        sbc     STREND+1        ; float it unsigned
o3_uflt:
        sec                     ; positive
o3_flt2:
        stz     VALTYP
        sta     FAC+1
        sty     FAC+2
        ldx     #$90
        jmp     FLOAT2
; POS(x): the column count, from 0 in dialect 4 (Altair BASIC 4.x:
; "Leftmost position =0"), from 1 in dialect 5 (GW-BASIC). It stops at 255.
POS:
        ldy     POSX
.if DIALECT = 5
        iny
        bne     SNGFLT
        dey
.endif

; ----------------------------------------------------------------------------
; (Y), 0 TO 255, AS AN INTEGER (VT_INT): a function's value
; ----------------------------------------------------------------------------
SNGFLT:
        lda     #$00
        jmp     GIVINT

; ----------------------------------------------------------------------------
; CHECK FOR DIRECT OR RUNNING MODE
; GIVING ERROR IF DIRECT MODE
; ----------------------------------------------------------------------------
ERRDIR:
        ldx     CURLIN+1
        inx
        bne     RTS9
        ldx     #ERR_ILLDIR
        .byte   $2C ; BIT past 2 bytes
LD288:
        ldx     #ERR_UNDEFFN
L31AF:
        jmp     ERROR
; ----------------------------------------------------------------------------
; USER FUNCTIONS: DEF FNname[(p1,p2...)]=formula, called FNname[(a1,
; a2...)]. Any type, any number of parameters of any type, none at all
; (DEF FNR=RND(1), called FNR); the arguments are made the parameters'
; types and the result the function's (Altair 3.2 supplement, "USER-
; DEFINED-FUNCTIONS"; Altair 4.0 manual, DEF; decision "Remaining
; questions settled by the split rule" for no parameters in dialect 4).
; As GW-BASIC's DEF and FNDOER (GWEVAL.ASM 1209-1440): DEF keeps where
; the text after the name is and makes the parameters; nothing after
; the list is read until the function is called. The function's
; variable entry (var.s: FN names) holds that text pointer, 0 until DEF
; has run.
; ----------------------------------------------------------------------------
DEF:
.if EXTRAS
        cmp     #TOKEN_FN
        bne     DEFSEG
.endif
        jsr     FNC             ; not FN: Syntax error (no DEF SEG)
        jsr     ERRDIR
        lda     TXTPTR
        sta     (FNCNAM)
        ldy     #$01
        lda     TXTPTR+1
        sta     (FNCNAM),y
        jsr     CHRGOT
        cmp     #'('
        bne     @end
        jsr     CHRGET
.if DIALECT = 5
@param: stz     SUBFLG          ; any name, an array element too: GW-BASIC's
                                ; DEF takes A(1) (and makes the array A)
                                ; with its PTRGET (GWEVAL.ASM 1238-1246);
                                ; a call of the function is then a Syntax
                                ; error (fn_call reads names only)
.else
@param: lda     #$80            ; no arrays
        sta     SUBFLG
.endif
        jsr     PTRGET
        jsr     CHRGOT
        cmp     #')'
        beq     @end
        jsr     CHKCOM
        bra     @param
@end:   jmp     DATA

.if EXTRAS
; ----------------------------------------------------------------------------
; DEF SEG [=n] (EXTRAS): which memory PEEK, POKE and WAIT reach (decisions
; "Extended RAM", "Dialect 4 and XRAM", "Dialects are self-contained").
; DEF SEG=1 is XRAM, through the RIA's portal 0; DEF SEG=0, or DEF SEG
; alone, is the 6502's RAM; any other n is Illegal function call. As
; GW-BASIC's DEF (GWEVAL.ASM 1208-1226): SEG is the letters S, E, G after
; DEF, not a keyword; it may be typed; n is read as an address is
; (GETADR: FRMQNT, GWMAIN.ASM 3076-3082). CLEARC sets it back to RAM, so
; RUN, CLEAR, NEW, LOAD, a program edit and a dialect switch all do.
; ----------------------------------------------------------------------------
; Dialect 5: SEG is a name (var.s name_step), and so is each letter of
; DEF S E G, which GW-BASIC also takes (its SYNCHR skips spaces).
DEFSEG:
.if DIALECT = 5
        jsr     name_step
.endif
        lda     #'S'
        jsr     SYNCHR
.if DIALECT = 5
        jsr     name_step
.endif
        lda     #'E'
        jsr     SYNCHR
.if DIALECT = 5
        jsr     name_step
.endif
        lda     #'G'
        jsr     SYNCHR
        beq     @ram            ; DEF SEG alone (FLAG: Z from CHRGET)
        jsr     CHKEQ
        jsr     FRMADR
        lda     LINNUM          ; 0 or 1 only
        lsr     a
        ora     LINNUM+1
        jne     IQERR
        bcc     @set            ; 0 (A = 0)
        lda     #$FF
        .byte   $2C             ; BIT abs: skip the next lda (it reads
                                ; zero page $A9; nothing reads its
                                ; flags: DEF SEG returns to NEWSTT)
@ram:   lda     #0
@set:   sta     def_seg
        rts

def_seg:        .byte   0       ; $FF: PEEK, POKE and WAIT reach XRAM
.endif

; FNC — FN and a name: FNCNAM = the function's value, VALTYP its type,
; TXTPTR at what follows the name.
FNC:
        lda     #TOKEN_FN
        jsr     SYNCHR          ; (and any spaces: FN A is FNA, as GW-BASIC)
.if DIALECT = 4
        ora     #$80
.endif
        ldx     #$C0            ; a function's name, no arrays (PTRGET)
        stx     SUBFLG
        jsr     PTRGET3
        sta     FNCNAM
        sty     FNCNAM+1
        rts

; ----------------------------------------------------------------------------
; A CALL OF A USER FUNCTION (FRM_ELEMENT). The arguments are worked out
; first, each in the caller's place and made its parameter's type, and
; put on the stack, FN_ENTRY bytes each (7; 11 in the D builds, for a
; double): a link, the parameter's name (typed by
; the DEF table now, as GW-BASIC's call does) and its value, laid out as
; a variable's. Dialect 5 (8; 12 in the D builds): a link, where the
; parameter's name is in the DEF line (its VARNAM: misc2.s's DEF runs only
; in a program, so the line stays put), its key, and its value. Then the
; formula runs with those entries as the
; parameters: PTRGET looks there first (var.s), as GW-BASIC's looks in
; PARM1 (BIPTRG.ASM 188-196). So no variable is made or changed by a
; call, and a call inside the formula hides this one's parameters, as
; in GW-BASIC. Every entry, from its push to its drop, is linked from
; FNSTK, so GARBAG keeps and moves its string; each string argument is
; the entry's own (a variable's is copied, a temporary taken over, as
; LET does: PUTSTR), so no other descriptor shares it. An error drops
; the entries with the stack (ERROR).
; Stack: the function's type (2), TEMPPT (1), the entries, the caller's
; TXTPTR (2), the outer call's fn_blk and fn_cur (2) and the entries'
; count (1). While an argument is worked out the stack also holds the
; count, P, the parameter's name (and its key in dialect 5) and its
; kind.
; fn_p (P): the definition's text, at the "(" or "," or ")" just read.
; ----------------------------------------------------------------------------
L31F3:
        jsr     FNC
        lda     VALTYP+1
        pha
        lda     VALTYP
        pha
        ldy     #$01
        lda     (FNCNAM),y
        bne     :+
        jmp     LD288           ; never defined
:       sta     fn_p+1
        lda     (FNCNAM)
        sta     fn_p
        lda     TEMPPT
        pha
        stz     fn_n
        lda     (fn_p)
        cmp     #'('
        jne     @bind           ; no parameters
        jsr     SYNCHR          ; the caller's "("
@arg:   lda     #FN_ENTRY
        jsr     CHKMEM
        lda     TXTPTR          ; the parameter
        sta     fn_c
        lda     TXTPTR+1
        sta     fn_c+1
        lda     fn_p
        sta     TXTPTR
        lda     fn_p+1
        sta     TXTPTR+1
        jsr     CHRGET          ; past the "(" or ","
        lda     #$01            ; its name and type only
        sta     SUBFLG
        jsr     PTRGET
        stz     SUBFLG
        ldx     fn_n
        phx
        ldx     TXTPTR+1
        phx
        ldx     TXTPTR
        phx
        lda     VARNAM
        pha
        lda     VARNAM+1
        pha
.if DIALECT = 5
        lda     var_key
        pha
.endif
        lda     VALTYP          ; its kind: $FF string, $80 integer,
        ora     VALTYP+1        ; VN_DBL double, 0 single
        pha
        lda     fn_c            ; the argument
        sta     TXTPTR
        lda     fn_c+1
        sta     TXTPTR+1
        jsr     FRMEVL
        plx
.if DIALECT = 5
        pla                     ; the key: fn_c is free now
        sta     fn_c
.endif
        pla
        sta     fn_a+1
        pla
        sta     fn_a
        pla
        sta     fn_p
        pla
        sta     fn_p+1
        pla
        sta     fn_n
        txa
        bmi     @notsng
        jsr     CHKNUM
.if DOUBLES
        cpx     #VN_DBL
        bne     @sng
        jsr     CDBLF           ; double: its last 4 bytes, then as a
        lda     FAC+7           ; single's
        pha
        lda     FAC+6
        pha
        lda     FAC+5
        pha
        lda     FAC+4
        pha
        bra     @pack
@sng:   jsr     FRCSNG
        jsr     fn_pad
@pack:
.endif
        jsr     ROUND_FAC       ; single: packed, as in a variable
        lda     FAC+3
        pha
        lda     FAC+2
        pha
        lda     FACSIGN
        ora     #$7F
        and     FAC+1
        pha
        lda     FAC
        bra     @push
@notsng:
        inx
        beq     @str
        jsr     CHKNUM          ; integer: Overflow out of range
        jsr     FRCINT
.if DOUBLES
        jsr     fn_pad
.endif
        lda     #$00
        pha
        pha
        lda     FAC_LAST
        pha
        lda     FAC_LAST-1
        bra     @push
@str:   jsr     CHKSTR          ; string: a descriptor of its own
        lda     FORPNT+1        ; (a LET under way holds FORPNT)
        pha
        lda     FORPNT
        pha
        lda     #<fn_sdsc
        sta     FORPNT
        stz     FORPNT+1
        jsr     PUTSTR
        pla
        sta     FORPNT
        pla
        sta     FORPNT+1
.if DOUBLES
        jsr     fn_pad
.endif
        lda     #$00
        pha
        lda     fn_sdsc+2
        pha
        lda     fn_sdsc+1
        pha
        lda     fn_sdsc
@push:  pha
.if DIALECT = 5
        lda     fn_c            ; the key
        pha
.endif
        lda     fn_a+1          ; the name
        pha
        lda     fn_a
        pha
        lda     FNSTK           ; the link: GARBAG sees it from now on
        pha
        tsx
        stx     FNSTK
        inc     fn_n
        jsr     CHRGOT          ; "," in both lists, or ")" in both
        cmp     #','
        bne     @close
        lda     (fn_p)
        cmp     #','
        bne     @syn
        jsr     CHRGET
        jmp     @arg
@close: lda     #')'
        jsr     SYNCHR
        lda     (fn_p)
        cmp     #')'
        beq     @bind
@syn:   jmp     SYNERR
@bind:  lda     TXTPTR          ; the caller's place
        pha
        lda     TXTPTR+1
        pha
        lda     fn_blk          ; the outer call's parameters, hidden
        pha
        lda     fn_cur
        pha
        lda     fn_n
        pha
        tsx                     ; X: the first entry, at $0101,X
        inx
        inx
        inx
        inx
        inx
        stx     fn_blk
        sta     fn_cur          ; these are the parameters now
        tay
        beq     @temps
:       txa
        clc
        adc     #FN_ENTRY
        tax
        dey
        bne     :-
@temps: lda     $0101,x         ; the temporaries the arguments made
        sta     TEMPPT          ; are dropped
        sec
        sbc     #$03
        sta     LASTPT
        lda     fn_p            ; the formula, after the "=" (GW-BASIC's
        sta     TXTPTR          ; FRMEQL)
        lda     fn_p+1
        sta     TXTPTR+1
        lda     (fn_p)
        cmp     #')'
        bne     :+
        jsr     CHRGET
:       jsr     CHKEQ
        jsr     FRMEVL
        jsr     CHRGOT          ; more after the formula
        bne     @syn
        bit     VALTYP          ; a string that is not a temporary (a
        bpl     @unbind         ; parameter's or a variable's): a copy
        lda     FAC_LAST        ; in a temporary, so nothing else shares
        beq     @unbind         ; it (GW-BASIC's NOCPRS and STRCPY)
        lda     (FAC_LAST-1)
        jsr     o3_strcpy
        jsr     PUTNEW
@unbind:
        ply                     ; the count
        pla                     ; the outer call's parameters shown
        sta     fn_cur          ; again
        pla
        sta     fn_blk
        pla
        sta     TXTPTR+1
        pla
        sta     TXTPTR
        tsx                     ; drop the entries; FNSTK as before the
        tya                     ; call: the oldest one's link
        beq     @dropped
:       lda     $0101,x
        sta     FNSTK
        txa
        clc
        adc     #FN_ENTRY
        tax
        dey
        bne     :-
        txs
@dropped:
        pla                     ; TEMPPT at the call
        pla                     ; the function's type
        bmi     @sres
        pla
        jsr     CHKNUM
        tax
        bmi     @ires
.if DOUBLES
        cpx     #VN_DBL
        jeq     CDBLF           ; a double function
        jmp     FRCSNG          ; a single one
.else
        rts
.endif
@ires:  jsr     FRCINT          ; an integer function: an integer, as
        jmp     o3_setint       ; GW-BASIC's
@sres:  pla
        jmp     CHKSTR

.if DOUBLES
; fn_pad — 4 bytes of 0 on the stack under the caller's return: an FN
; entry's value is a double's 8 bytes, and a single's, integer's or
; string's takes 4. A = 0; X and Y lost. (It kept A once; no caller
; reads it.)
fn_pad:
        ply                     ; the return
        plx
        lda     #0
        pha
        pha
        pha
        pha
        phx
        phy
        rts
.endif
