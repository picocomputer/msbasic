.segment "CODE"

; ----------------------------------------------------------------------------
; "FRE" FUNCTION: the bytes free, 0 to 65535, as GW-BASIC's FRE
; (BISTRS.ASM). The bytes are those strings can take (gc.s fre_sum): a
; string's are free the moment it dies. A string argument merges the
; string pages first (gc.s sp_merge): the partly filled ones go together
; at the top, and the pages that empty are given back to the arrays and
; variables; a number does not.
; ----------------------------------------------------------------------------
FRE:
        bit     VALTYP
        bpl     L3188
        jsr     FREFAC
        jsr     sp_merge
L3188:
        jsr     fre_sum         ; float it unsigned
        jmp     o3_uflt         ; (float.s)
; CSRLIN (UNARY: no argument): the terminal's cursor row, from 1, in
; both dialects (tty_row, print.s out_col), counted on the whole text
; area in a text window too, as GW-BASIC's. After a row filled to the
; width it is the next row, as POS's column is that row's: where the next
; character goes (but not past the last row: the screen scrolls there).
; POS(x): the column count, from 0 in dialect 4 (Altair BASIC 4.x:
; "Leftmost position =0"), from 1 in dialect 5 (GW-BASIC). It stops at 255.
CSRLIN_FN:
        ldy     tty_row
        bit     tty_wrap
        bpl     :+
        iny
        cpy     tty_height
        bcc     :+
        dey
:       lda     vp_on           ; in a text window (VIEW PRINT): the
        beq     :+              ; screen's line, as GW-BASIC's (tty_row
        tya                     ; counts from the window's top line)
        clc
        adc     vp_t
        tay
        dey
:
.if DIALECT = 5
        .byte   $2C             ; BIT abs: skips the LDY (POSX: zero page)
.else
        iny
        bra     SNGFLT
.endif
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
        jsr     ev_typed        ; (events.s)
        bne     ed_rts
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
; DEFINED-FUNCTIONS"; Altair 4.0 manual, DEF;
; dialect 4 takes one with no parameters too).
; As GW-BASIC's DEF and FNDOER (GWEVAL.ASM 1209-1440): DEF keeps where
; the text after the name is and makes the parameters; nothing after
; the list is read until the function is called. The function's
; variable entry (var.s: FN names) holds that text pointer, 0 until DEF
; has run.
; ----------------------------------------------------------------------------
DEF:
        cmp     #TOKEN_FN
        bne     DEFSEG
        jsr     FNC
        jsr     ERRDIR
        ldx     #FNCNAM         ; the function's entry (in the variable
        ldy     #0              ; table), written: the text after the
        lda     TXTPTR          ; name, a 64 KB place (string.s wr64)
        jsr     wr64
        iny
        lda     TXTPG
        jsr     wr64
        scr_drop SC_FN, FNCNAM, 2
        jsr     CHRGOT
        cmp     #'('
        bne     @end
        jsr     CHRGET
@param: lda     #$80            ; no arrays: A(1) is a Syntax error here,
        sta     SUBFLG          ; in the DEF's line (GW-BASIC takes it, and
                                ; makes the array, but no call of the
                                ; function can work)
        jsr     PTRGET
        jsr     CHRGOT
        cmp     #')'
        beq     @end
        jsr     CHKCOM
        bra     @param
@end:   jmp     DATA

; ----------------------------------------------------------------------------
; DEF SEG [=n]: which memory PEEK, POKE and WAIT reach (poke.s). DEF SEG
; selects XRAM, in both dialects; DEF SEG=0 selects the 6502's memory.
; Any other number, 1 included, is Illegal function call: numbers are
; kept for real segments on a future machine. A string is a Type
; mismatch (FRMNUM). CLEARC selects XRAM again (program.s), so RUN,
; CLEAR, NEW, LOAD, CHAIN, a program edit and a dialect switch all do.
; As GW-BASIC's DEF (GWEVAL.ASM 1208-1226): SEG is the letters S, E, G
; after DEF, not a keyword; it may be typed; n is read as an address is
; (FRMADR: FRMQNT, GWMAIN.ASM 3076-3082).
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
        beq     seg_xram        ; DEF SEG alone (FLAG: Z from CHRGET)
        jsr     CHKEQ
        jsr     FRMADR          ; a number: 0 only
        lda     LINNUM
        ora     LINNUM+1
        bne     seg_iq
        .byte   $2C             ; BIT abs: skips the LDA ($80A9: RAM); A = 0,
                                ; the 6502's memory
; seg_xram — DEF SEG: XRAM (CLEARC too).
seg_xram:
        lda     #$80            ; bit 7 set: XRAM
        sta     def_seg
ed_rts: rts                     ; (ERRDIR's too)
seg_iq: jmp     IQERR

; FNC — FN and a name: FNCNAM = the function's value, VALTYP its type,
; TXTPTR at what follows the name.
FNC:
        lda     #TOKEN_FN
        jsr     SYNCHR          ; (and any spaces: FN A is FNA, as GW-BASIC)
        ldx     #$C0            ; a function's name, no arrays (PTRGET)
        stx     SUBFLG
        jsr     PTRGET3
        scr_take SC_FN, FNCNAM, 2
        sta     FNCNAM
        sty     FNCNAM+1
        rts

; ----------------------------------------------------------------------------
; A CALL OF A USER FUNCTION (FRM_ELEMENT). The arguments are worked out
; first, each in the caller's place and made its parameter's type, and
; put on the stack, FN_ENTRY bytes each (12): a link, the token of the parameter's name (var.s nam_where:
; dialect 5's is its place in the DEF line, which stays put, as DEF runs
; only in a program; dialect 4's its two characters), its key (typed by
; the DEF table now, as GW-BASIC's call does), and its value, laid out
; as a variable's. Then the formula runs with those entries as the
; parameters: PTRGET looks there first (var.s), as GW-BASIC's looks in
; PARM1 (BIPTRG.ASM 188-196). So no variable is made or changed by a
; call, and a call inside the formula hides this one's parameters, as
; in GW-BASIC. Every entry, from its push to its drop, is linked from
; FNSTK, so dsc_walk (string.s) sees its string; each string argument is
; the entry's own (a variable's is copied, a temporary taken over, as
; LET does: PUTSTR), so no other descriptor shares it. An error drops
; the entries with the stack (ERROR).
; Stack: the function's type (2), TEMPPT (1), the entries, the caller's
; TXTPTR (2), the outer call's fn_blk and fn_cur (2) and the entries'
; count (1). While an argument is worked out the stack also holds the
; count, P, the parameter's name token, its key and its kind.
; fn_p (P): the definition's text, at the "(" or "," or ")" just read.
; ----------------------------------------------------------------------------
L31F3:
        jsr     FNC
        lda     VALTYP+1
        pha
        lda     VALTYP
        pha
        lda     FNCNAM+1        ; its entry: the definition's place
        jsr     pg_vr
        sta     INDEX+1
        lda     FNCNAM
        sta     INDEX
        scr_drop SC_FN, FNCNAM, 2
        ldy     #$01
        lda     (INDEX),y
        bne     :+
        jmp     LD288           ; never defined
:       sta     fn_p+1
        lda     (INDEX)
        sta     fn_p
        lda     TEMPPT
        pha
        stz     fn_n
        jsr     fn_pk           ; (fn_p): a 64 KB place
        cmp     #'('
        jne     @bind           ; no parameters
        jsr     SYNCHR          ; the caller's "("
@arg:   lda     #FN_ENTRY
        jsr     CHKMEM
        lda     fn_p            ; the parameter (fn_p, a 64 KB place);
        ldy     fn_p+1          ; the caller's place kept in STRNG2,
        jsr     txt_from        ; which CHRGET, PTRNAM and nam_where
                                ; leave alone (text.s)
        jsr     CHRGET          ; past the "(" or ","
        jsr     PTRNAM          ; its name and type only (var.s)
        ldx     fn_n
        phx
        ldx     TXTPG
        phx
        ldx     TXTPTR
        phx
        jsr     nam_where       ; the name's token (var.s; Y changed, X
        lda     nam_at          ; kept)
        pha
        lda     nam_at+1
        pha
        lda     var_key
        pha
        scr_drop SC_VAR, var_end, 1, var_key, 2
        lda     VALTYP          ; its kind: $FF string, $80 integer,
        ora     VALTYP+1        ; VN_DBL double, 0 single
        pha
        jsr     txt_s2          ; the argument
        jsr     FRMEVL
        plx
        pla                     ; the key: fn_c is free now
        sta     fn_c
        pla
        sta     fn_ah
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
@sng:   jsr     sng_fit
        jsr     fn_pad
@pack:                          ; single: packed, as in a variable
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
        jsr     fn_pad          ; (A = 0)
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
        stz     fn_sdsc         ; its last value is an entry's: not freed
        lda     #<fn_sdsc
        sta     FORPNT
        stz     FORPNT+1
        jsr     PUTSTR
        pla
        sta     FORPNT
        pla
        sta     FORPNT+1
        jsr     fn_pad          ; (A = 0)
        pha
        lda     fn_sdsc+2
        pha
        lda     fn_sdsc+1
        pha
        lda     fn_sdsc
@push:  pha
        lda     #$00            ; the key (self-modified: fn_c)
@key = * - 1
        pha
        lda     #$00            ; the name (fn_ah, then fn_a)
        pha
        lda     #$00
        pha
        lda     FNSTK           ; the link: dsc_walk sees it from now on
        pha
        tsx
        stx     FNSTK
        jsr     fn_bp           ; a string's header names its entry now
        inc     fn_n
        jsr     CHRGOT          ; "," in both lists, or ")" in both
        cmp     #','
        bne     @close
        jsr     fn_pk
        cmp     #','
        bne     @syn
        jsr     CHRGET
        jmp     @arg
@close: lda     #')'
        jsr     SYNCHR
        jsr     fn_pk
        cmp     #')'
        beq     @bind
@syn:   jmp     SYNERR
@bind:  lda     TXTPTR          ; the caller's place (64 KB)
        pha
        lda     TXTPG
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
        tax                     ; are dropped, and their strings (gc.s)
        jsr     tmp_drop
        lda     fn_p            ; the formula, after the "=" (GW-BASIC's
        ldy     fn_p+1          ; FRMEQL)
        jsr     txt_set
        lda     (TXTPTR)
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
        tay
        lda     FAC_LAST-1
        jsr     dsc_get         ; (string.s) A: its length
        jsr     o3_strcpy
        jsr     PUTNEW
@unbind:
        pla                     ; the count (fn_n is free now: an
        sta     fn_n            ; outer call keeps its own on the stack)
        pla                     ; the outer call's parameters shown
        sta     fn_cur          ; again
        pla
        sta     fn_blk
        ply                     ; the caller's place
        pla
        jsr     txt_set
        ldy     fn_n
        tsx                     ; drop the entries; FNSTK as before the
        tya                     ; call: the oldest one's link. Each
        beq     @dropped        ; string dies once it is out of FNSTK's
:       lda     $0101,x         ; chain (fn_free)
        sta     FNSTK
        jsr     fn_free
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
        cpx     #VN_DBL
        jeq     CDBLF           ; a double function
        jmp     sng_fit         ; a single one (misc1.s)
@ires:  jsr     FRCINT          ; an integer function: an integer, as
        jmp     o3_setint       ; GW-BASIC's
@sres:  pla
        jmp     CHKSTR
fn_c = @key                     ; L31F3's operands: lda # and pha, 3 times
fn_ah = fn_c+3
fn_a = fn_c+6

FN_VAL = 5                      ; an FN entry's value at $0105,X
; fn_bp — the FN entry at $0101,X (FNSTK's newest), if it is a string's:
; its string's header names the entry (gc.s bp_set). A and Y changed; X
; kept.
; fn_free — the same entry's string dies (gc.s sp_free). A changed; X and
; Y kept.
fn_bp:  jsr     fn_kind
        bcc     fn_rts
        phx
        txa
        clc
        adc     #FN_VAL
        ldy     #>STACK
        jsr     bp_set
        plx
fn_rts: rts
fn_free:
        jsr     fn_kind
        bcc     fn_rts
        phx
        phy
        lda     $0100+FN_VAL+1,x
        pha
        ldy     $0100+FN_VAL+2,x
        lda     $0100+FN_VAL,x
        plx
        jsr     sp_free
        ply
        plx
        rts
; fn_kind — C=1 when the FN entry at $0101,X holds a string (as dsc_walk
; tells, string.s). A changed.
fn_kind:
        lda     $0104,x         ; the key: $C0 up, a string
        cmp     #$C0
        rts
; fn_err — ERROR or a Break inside an FN call: every entry still linked from FNSTK
; drops out of the chain, and its string dies. The stack is whole (SP
; is below the entries: inside an expression, never in RETURN), so a
; jsr is safe; VAL's byte is back first (val_back). A, X
; and Y changed.
fn_err: jsr     val_back
        ldx     FNSTK
        beq     fn_rts
:       lda     $0101,x
        sta     FNSTK
        jsr     fn_free
        ldx     FNSTK
        bne     :-
        rts

; fn_pad — 4 bytes of 0 on the stack under the caller's return: an FN
; entry's value is a double's 8 bytes, and a single's, integer's or
; string's takes 4. A = 0 (two callers push it next); X and Y lost.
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
