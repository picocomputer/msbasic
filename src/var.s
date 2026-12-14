.segment "CODE"

; ----------------------------------------------------------------------------
; "DIM" STATEMENT
; ----------------------------------------------------------------------------
NXDIM:
        jsr     CHKCOM
DIM:
.if DIALECT = 5
        ldx     #$40            ; DIMFLG: bit 6, the subscripts are the
                                ; sizes (array.s; dialect 4's is the
                                ; letter, which has bit 6 set)
.else
        tax
.endif
        jsr     PTRGET2
        jsr     CHRGOT
        bne     NXDIM
        rts

; ----------------------------------------------------------------------------
; PTRGET -- GENERAL VARIABLE SCAN
;
; SCANS VARIABLE NAME AT TXTPTR, AND SEARCHES THE
; VARTAB AND ARYTAB FOR THE NAME.
; IF NOT FOUND, CREATE VARIABLE OF APPROPRIATE TYPE.
; RETURN WITH ADDRESS IN VARPNT AND Y,A
;
; ACTUAL ACTIVITY CONTROLLED SOMEWHAT BY TWO FLAGS:
;    DIMFLG -- NONZERO IF CALLED FROM "DIM"
;        ELSE = 0
;
;    SUBFLG -- = $00
;        = $80 NO ARRAYS (FOR, DEF's parameters)
;        = $C0 AN FN NAME (FNC)
;        = $01 THE NAME ONLY (ERASE, AN FN CALL'S PARAMETERS)
; ----------------------------------------------------------------------------
.if DIALECT = 5
; Dialect 5 (decisions "Variable storage: a chained hash table, no legacy
; layout", "Hash stored in the program text"): names up to 40
; characters, kept in the program text as NAMPFX, the bucket byte and
; the characters (defines.s). The table lies in the 64 KB (region.s):
;
;   VARTAB .. +63      the 32 bucket heads, 2 bytes each
;   VARTAB+64 .. VAREND  simple variables and FN entries, each one on a
;                      page: one that does not fit at a page's end
;                      starts the next (vs_place); they never move but
;                      by whole pages (region.s)
;   ARYPG .. STREND    arrays (array.s; ERASE lays them out again)
;
; Each bucket is a chain, newest first: a head, or an entry's first 2
; bytes, holds the next entry's 64 KB address; a high byte of 0 ends it
; (no entry is in page 0). Simple variables, arrays and FN entries
; share the 32 chains. An entry:
;
;   [link lo][link hi][key][c1 OR kind][c2..cL][value]
;
; key: the type in bits 7-6 (00 single, 01 double, 10 integer, 11
; string) and the length L, 1 to 40, in bits 5-0. kind: 0 a variable,
; $20 an array, $80 an FN name, so A, A() and FNA never match. The value
; starts at var_end = 3 + L: a single's 4 bytes, a double's 8, an
; integer's 2, a string's descriptor (3); an FN entry's value holds the
; DEF's text pointer in its first 2 bytes (0 until DEF runs); an array's
; is its size (2 bytes, from the entry's start to the next entry), its
; number of dimensions, the dimensions (2 bytes each, high first) and
; the elements (array.s).
; ----------------------------------------------------------------------------
; name_scan — the name at TXTPTR (its NAMPFX): VARNAM 1 byte before it,
; a RAM address in CHRGET's frame (PIN0), so the name is read where it
; is, as before paging; var_end, var_key; VALTYP and VALTYP+1 as PTRGET
; leaves them; X = the type, 0 single, 1 double, 2 integer, 3 string;
; TXTPTR past the name and any suffix, then CHRGOT (A and the flags its).
; A name longer than 40 characters is a Syntax error (GW-BASIC's NAMLEN,
; BIPTRG.ASM 124-127). The type: the suffix (! $ %, and # in the D
; builds), else the default the DEF table holds for the first letter
; (DEFINT, DEFSNG, DEFSTR, DEFDBL; the Altair 4.0 manual and GW-BASIC).
; The suffix is not part of the name: TOTAL and TOTAL% are two
; variables, one after DEFINT T. PTRGET and INPUT's first pass
; (input.s inp_check) use it.
; The name, its suffix and the byte after them must all be on TXTPTR's
; page: the end's add carries when they are not (or the name is too
; long), and nam_slow reads it again, copied. The fast reader may have
; read past the frame's end by then (the next RAM page: plain reads,
; thrown away; if they are all name characters Y wraps, and an end
; below 4 goes to nam_cp too); a garbage first letter only indexes
; DEFTBL. With TXTPTR at a page's first byte VARNAM is in the RAM page
; below, which is never read (the name is read from Y=1). The lookups
; that follow (var_find, vs_place, ent_name, fn_cmp, ARRAY's find_array,
; ERASE, COMMON's var_unlink) read VARNAM while TXTPTR is still on that
; page, whose frame PIN0 holds; ARRAY copies the name (nam_copy) before
; its subscripts move TXTPTR on.
; ----------------------------------------------------------------------------
name_scan:
        lda     TXTPTR
        sec
        sbc     #1
        sta     VARNAM
        lda     TXTPTR+1
        sbc     #0
        sta     VARNAM+1
nam_rd: ldy     #3
        lda     (VARNAM),y      ; the first letter, for the DEF table
        pha                     ; (the cruncher starts a name with one)
@ch:    iny                     ; the rest: letters, digits and "."
        lda     (VARNAM),y      ; (the line holds them in upper case; a
        cmp     #'.'            ; "/" is never there as it is: the
        bcc     @end            ; cruncher makes it a token)
        cmp     #'Z'+1
        bcs     @end
        cmp     #':'
        bcc     @ch             ; "." or a digit
        cmp     #'A'
        bcs     @ch
@end:   cpy     #3+NAMLEN+1
        bcs     @long           ; too long, or read past the page
        cpy     #4              ; Y wrapped past 255: read on through a
        bcc     @long           ; next frame of name characters, it may
        sty     var_end         ; stop at NAMPFX, Y=1 (tests/pager/name_wrap)
        cmp     #'!'            ; a suffix: ! " # $ % less the quote
        bcc     @def
        cmp     #'%'+1
        bcs     @def
        tax
        lda     sfx_map-'!',x
        bmi     @def
        tax
        pla
        iny                     ; past the suffix
        bra     @typed
@def:   plx                     ; the first letter's default: the DEF
        lda     DEFTBL-'A',x    ; table holds the type in dialect 5
        tax
@typed: stz     VALTYP
        cpx     #3
        bne     :+
        dec     VALTYP          ; $FF: a string
:       lda     vt1_tab,x
        sta     VALTYP+1
        lda     var_end         ; the key: the type in bits 7-6, the
        clc                     ; length
        adc     key3_tab,x
        sta     var_key
        dey                     ; TXTPTR past it all, on its page
        tya
        clc
        adc     TXTPTR
        bcs     nam_slow        ; it ends on the next page
        sta     TXTPTR
        jmp     CHRGOT          ; (X kept)
@long:  pla                     ; (too long, or garbage past the page)
        bra     nam_cp

; nam_slow — a name, its suffix or the byte after them on the next page
; (A: the end's low byte, C=1). The first time, from the text: the name
; is copied to NAMBUF (ram.s), VARNAM 1 byte before it there, nam_at its
; 64 KB place in the text (1 byte before its NAMPFX, laid out as VARNAM
; is), and nam_rd reads it again there. The second time (VARNAM at
; NAMBUF): TXTPTR to its end on the next page (txt_set). The copy takes
; NAMPFX, the bucket, the letters and the byte after them (a suffix, or
; what ends it), read as a scan (SCN, text.s); a name too long is a
; Syntax error. Out as name_scan.
nam_slow:
        pha
        lda     VARNAM+1        ; (NAMBUF's page is above every frame's:
        cmp     #>NAMBUF        ; ram.s)
        bne     @first
        pla                     ; read from NAMBUF: its end
        ldy     TXTPG
        iny
        jsr     txt_set         ; (X kept)
        jmp     CHRGOT
@first: pla
nam_cp: lda     #<NAMBUF
        sta     VARNAM
        lda     #>NAMBUF
        sta     VARNAM+1
        lda     TXTPTR          ; nam_at: TXTPTR - 1, in the 64 KB
        sec
        sbc     #1
        sta     nam_at
        lda     TXTPG
        sbc     #0
        sta     nam_at+1
        jsr     scn_txt         ; Y: TXTPTR's place in SCN
        ldx     #1
@c:     lda     (SCN),y
        sta     NAMBUF,x
        cpx     #4              ; NAMPFX, the bucket, the first letter
        bcc     :+
        jsr     is_namech       ; (A, X, Y kept)
        bcs     @more
        jmp     nam_rd          ; the byte after the letters: copied
@more:  cpx     #3+NAMLEN       ; a letter past the 40th
        bcs     SYNERR3
:       inx
        SCN_INY
        bra     @c
SYNERR3:
        jmp     SYNERR

; By the type, X = 0 single, 1 double, 2 integer, 3 string: VALTYP+1,
; and the key's type bits less 3. sfx_map: the type of each suffix from
; "!" to "%", $FF where there is none (the quote; "#" in the S builds).
sfx_map:
.if DOUBLES
        .byte   0, $FF, 1, 3, 2
.else
        .byte   0, $FF, $FF, 3, 2
.endif
vt1_tab:        .byte   0, VN_DBL, $80, 0
key3_tab:       .byte   <-3, $40-3, $80-3, $C0-3

PTRGET:
        ldx     #$00            ; (no CHRGOT: PTRGET3 has it)
PTRGET2:
        stx     DIMFLG
PTRGET3:
        jsr     CHRGOT
        cmp     #NAMPFX         ; a raw letter is no name (as in "AS K":
        bne     SYNERR3         ; file.s match_word)
        jsr     name_scan       ; A: the byte after it, as CHRGOT
        ldy     SUBFLG          ; FOR and FN names have no arrays
        bne     o3_sub
        ; A subscript opens with ( or [: "Brackets are interchangable
        ; with parentheses as delimiters for array subscripts" (Altair
        ; 4.0 manual, special characters); GW-BASIC's PTRGET takes
        ; either (BIPTRG.ASM 181) and either closer (407).
        cmp     #'('
        beq     :+
        cmp     #'['
        bne     L2F05
:       jmp     ARRAY
o3_sub: dey                     ; ERASE (SUBFLG 1) wants the name only:
        beq     L2F3C           ; A the character after it, as before
        lda     SUBFLG          ; $C0: an FN name, kind $80; $80 (FOR,
        stz     SUBFLG          ; DEF's parameters): 0
        asl     a
        sta     var_kind
        bne     L2F05V          ; an FN name is no parameter
        bra     L2F05P
L2F05:  stz     var_kind        ; (SUBFLG is 0)
L2F05P:
        ; The running FN call's parameters come first, and only its own:
        ; GW-BASIC's PTRGET searches PARM1 (BIPTRG.ASM 188-196). They
        ; are entries on the stack (misc2.s), never in the table, so a
        ; call creates no variable and moves no array. An entry: its link
        ; at $0101,X, the 64 KB place of its name in the DEF line as
        ; nam_at is (DEF is refused in direct mode, so the line stays put
        ; during a call), its key, then its value at $0105,X.
        ldy     fn_cur
        beq     L2F05V
        ldx     fn_blk
@parm:  lda     $0104,x
        cmp     var_key
        bne     @pnext
        lda     $0102,x
        sta     LOWTR
        lda     $0103,x
        sta     LOWTR+1
        phy
        phx
        jsr     fn_cmp          ; (X changed)
        bne     @miss
        plx
        bra     fn_phit
@miss:  plx
        ply
@pnext: txa
        clc
        adc     #FN_ENTRY
        tax
        dey
        bne     @parm
L2F05V:
        jsr     var_find
        bcc     NAMENOTFOUND    ; (at PTRGET's own stack depth)
        bra     SET_VARPNT_AND_YA
fn_phit: ply
        bra     fn_param

.else
PTRGET:
        ldx     #$00
        jsr     CHRGOT
PTRGET2:
        stx     DIMFLG
PTRGET3:
        sta     VARNAM
        jsr     CHRGOT
        jsr     ISLETC
        bcs     NAMOK
SYNERR3:
        jmp     SYNERR
NAMOK:
        ldx     #$00
        stx     VALTYP
        stx     VALTYP+1
        ; The rest of the name, and its suffix, come straight from the
        ; text: a space ends the name (decision "Spaces end names and
        ; numbers"; GW-BASIC's name reader takes letters as they come).
        jsr     NUMGET
        bcc     L2ECD
        jsr     ISLETC
        bcc     L2ED8
L2ECD:
        tax
L2ECE:
        jsr     NUMGET
        bcc     L2ECE
        jsr     ISLETC
        bcs     L2ECE
L2ED8:
        ; The type: the suffix (! $ %, and # in the D builds), else the
        ; default the DEF table holds for the first letter (DEFINT,
        ; DEFSNG, DEFSTR, DEFDBL; the Altair 4.0 manual and GW-BASIC). An
        ; explicit suffix always wins.
        ; Names are kept as before: an integer has bit 7 set in both
        ; bytes, a string in the second, a double VN_DBL in the first. A
        ; function's name (SUBFLG bit 6, from FNC) has bit 7 set in the
        ; first byte, and bit 5 there for a string or integer function,
        ; bit 7 in the second for a string or double one, and bit 6
        ; (always set in a letter) clear in the first for a double one,
        ; so it is never taken for a variable (an integer's bytes are a
        ; double function's but for bit 6), and dsc_walk passes it by.
        ldy     #$00            ; Y=0: a suffix to step over
        cmp     #'!'
        beq     @single
        cmp     #'$'
        beq     @typed
        cmp     #'%'
        beq     @typed
.if DOUBLES
        cmp     #'#'
        beq     @typed
.endif
        lda     VARNAM
        and     #$1F
        tay
        lda     DEFTBL-1,y      ; '$', '%', '#' or 0
        ldy     #$FF            ; no suffix in the text
@typed: cmp     #'$'
        beq     @str
.if DOUBLES
        cmp     #'#'
        bne     @notdbl
        lda     #VN_DBL
        sta     VALTYP+1
        bit     SUBFLG
        bvs     @dfn            ; a double function
        tsb     VARNAM          ; a double variable
        bra     @single
@dfn:   lda     #$40            ; a double function: bit 6 of its first
        trb     VARNAM          ; letter clear, so it is not an integer
        bra     @second         ; variable's name (chain.s's FN walk)
@notdbl:
.endif
        cmp     #'%'
        bne     @single
        lda     #$80
        sta     VALTYP+1
        bit     SUBFLG
        bvs     @fn
        tsb     VARNAM
        bra     @second
@str:   dec     VALTYP          ; $FF
        bit     SUBFLG
        bvc     @second
@fn:    lda     #$20
        tsb     VARNAM
        bit     VALTYP+1
        bmi     @single         ; an integer function
@second:
        txa
        ora     #$80
        tax
@single:
        tya
        bne     @here
        jsr     CHRGET          ; past the suffix
        bra     L2EF9
@here:  jsr     CHRGOT
L2EF9:
        stx     VARNAM+1
        ldy     SUBFLG          ; FOR and FN names have no arrays
        bne     o3_sub
        ; A subscript opens with ( or [: "Brackets are interchangable
        ; with parentheses as delimiters for array subscripts" (Altair
        ; 4.0 manual, special characters); GW-BASIC's PTRGET takes
        ; either (BIPTRG.ASM 181) and either closer (407).
        cmp     #'('
        beq     :+
        cmp     #'['
        bne     L2F05
:       jmp     ARRAY
o3_sub: dey                     ; ERASE (SUBFLG 1) wants the name only:
        beq     L2F3C           ; A the character after it, as before
L2F05:
        stz     SUBFLG
        ; The running FN call's parameters come first, and only its own:
        ; GW-BASIC's PTRGET searches PARM1 (BIPTRG.ASM 188-196). They
        ; are entries on the stack (misc2.s), never in the table, so a
        ; call creates no variable and moves no array.
        ldy     fn_cur
        beq     L2F05V
        ldx     fn_blk
:       lda     $0102,x
        cmp     VARNAM
        bne     :+
        lda     $0103,x
        cmp     VARNAM+1
        jeq     fn_param
:       txa
        clc
        adc     #FN_ENTRY
        tax
        dey
        bne     :--
        ; The simple variables, VARTAB to VAREND, 8 bytes each (a
        ; double's 16, on a multiple of 16), so none crosses a page:
        ; LOWTR walks a page's frame, looked up as it starts (lowtr_pg
        ; its page). Dummy entries (named 0, 0: var.s vs_place) never
        ; match.
L2F05V:
        stz     LOWTR           ; (VARTAB is a page's start)
        lda     VARTAB+1
        ldy     #$00
L2F0F:
        sta     lowtr_pg
        MAPR                    ; (Y kept)
        sta     LOWTR+1
L2F11:
        lda     LOWTR
        cmp     VAREND
        bne     L2F1B
        lda     lowtr_pg
        cmp     VAREND+1
        beq     NAMENOTFOUND
L2F1B:
        lda     VARNAM
        cmp     (LOWTR),y
        bne     L2F29
        lda     VARNAM+1
        iny
        cmp     (LOWTR),y
        beq     SET_VARPNT_AND_YA
        dey
L2F29:
.if DOUBLES
        lda     (LOWTR),y       ; this one's size (Y=0): a double's is
        and     #$A0            ; 16
        eor     #VN_DBL
        beq     :+
        lda     #BYTES_PER_VARIABLE
        .byte   $2C             ; BIT abs: skip the next lda
:       lda     #2*BYTES_PER_VARIABLE
        clc
.else
        clc
        lda     #BYTES_PER_VARIABLE
.endif
        adc     LOWTR
        sta     LOWTR
        bcc     L2F11
        lda     lowtr_pg        ; on to the next page
        inc     a
        bra     L2F0F
.endif

.if DIALECT = 5
; is_namech — C=1 when A is a name's character: an upper-case letter, a
; digit or "." (GW-BASIC's names, BIPTRG.ASM 88-127). A, X, Y kept. The
; cruncher (program.s) uses it too.
is_namech:
        cmp     #'.'
        beq     @yes
        cmp     #'0'
        bcc     @rts
        cmp     #'9'+1
        bcs     ISLETC          ; (just below)
@yes:   sec
@rts:   rts
.endif

; ----------------------------------------------------------------------------
; CHECK IF (A) IS ASCII LETTER A-Z
;
; RETURN CARRY = 1 IF A-Z
;    = 0 IF NOT
; ----------------------------------------------------------------------------
ISLETC:
        cmp     #$41
        bcc     L2F3C
        sbc     #$5B
        sec
        sbc     #$A5
L2F3C:
        rts

; ----------------------------------------------------------------------------
; VARIABLE NOT FOUND, SO MAKE ONE
; ----------------------------------------------------------------------------
; In an expression (PTRGET called from FRM_VARIABLE) a name that is not
; there is not made: it reads as 0, or "" (var_none). So an expression
; never makes a simple variable, and no array moves while it runs
; (region.s).
NAMENOTFOUND:
        pla
        pha
        cmp     #<FRM_VARIABLE_CALL
        bne     MAKENEWVARIABLE
        tsx
        lda     STACK+2,x
        cmp     #>FRM_VARIABLE_CALL
        bne     MAKENEWVARIABLE
LD015:
        pla                     ; not back into FRM_VARIABLE: its value
        pla                     ; is given here, to its caller
        jmp     var_none        ; eval.s

; ----------------------------------------------------------------------------
; MAKE A NEW SIMPLE VARIABLE
;
; It goes at VAREND (vs_place: past a gap, or with the arrays moved up
; a page, as need be), its name and a value of 0; var_made is set
; (SWAP).
; ----------------------------------------------------------------------------
.if DIALECT = 5
; Dialect 5: the entry, var_new bytes (the name's and the value's), is
; linked in at its bucket's head (ent_link).
MAKENEWVARIABLE:
        lda     var_key
        jsr     val_size
        clc
        adc     var_end
        sta     var_new
        jsr     vs_place        ; LOWTR: where it goes, written
        lda     LOWTR
        sta     DEST
        lda     LOWTR+1
        sta     DEST+1
        jsr     ent_name        ; Y = var_end
        lda     #$00            ; its value 0
:       sta     (DEST),y
        iny
        cpy     var_new
        bne     :-
        ldy     #2              ; first in its bucket's chain
        lda     (VARNAM),y
        and     #$1F
        asl     a
        tax
        lda     lowtr_pg
        jsr     ent_link
.else
MAKENEWVARIABLE:
.if DOUBLES
        lda     VARNAM          ; its size: a double's is 16
        jsr     o3_vsize
.else
        lda     #BYTES_PER_VARIABLE
.endif
        sta     var_new
        jsr     vs_place        ; LOWTR: where it goes, written
        ldy     #$00
        lda     VARNAM
        sta     (LOWTR),y
        iny
        lda     VARNAM+1
        sta     (LOWTR),y
        lda     #$00            ; its value 0, and the spare bytes
        iny
:       sta     (LOWTR),y
        iny
        cpy     var_new
        bne     :-
.endif

; ----------------------------------------------------------------------------
; PUT ADDRESS OF VALUE OF VARIABLE IN VARPNT AND Y,A: a 64 KB address,
; the entry's (LOWTR's low byte, lowtr_pg) and its value's offset in
; it. An entry never crosses a page: no carry.
; ----------------------------------------------------------------------------
SET_VARPNT_AND_YA:
        lda     LOWTR
        clc
.if DIALECT = 5
        adc     var_end
.else
        adc     #$02
.endif
        ldy     lowtr_pg
L2F9E:
        sta     VARPNT
        sty     VARPNT+1
        rts
fn_param:
        txa                     ; the value, at $0104,X ($0105,X in
        clc                     ; dialect 5)
        adc     #FN_ENTRY-BYTES_VAL+1
        ldy     #>STACK
        bra     L2F9E

; ----------------------------------------------------------------------------
; "DEFINT", "DEFSNG", "DEFSTR", "DEFDBL" (THE D BUILDS) STATEMENTS:
; DEFxxx r[,r...], r a letter
; or a range of letters A-Z. They set the type a name with no suffix
; has, by its first letter (Altair 4.0 manual, "The table of types";
; GW-BASIC's DEFCON, GWMAIN.ASM 1872-1920: a range that runs backward,
; or no letter, is a Syntax error). RUN, CLEAR, NEW and editing the
; program set every letter back to single precision (CLEARC, as
; GW-BASIC's, BIMISC.ASM 205-228). Dialect 5: a letter is a name (NAMPFX,
; its bucket, its letters): its first letter counts and the rest of it is
; left to the statement's end, a Syntax error, as GW-BASIC's (it too
; sets the first letter's type first: DEFINT AB).
; ----------------------------------------------------------------------------
.if DIALECT = 5
T_DEFSTR        := 3            ; the type (name_scan's sfx_map)
T_DEFINT        := 2
T_DEFDBL        := 1
.else
T_DEFSTR        := '$'
T_DEFINT        := '%'
T_DEFDBL        := '#'
.endif
.if DOUBLES
DEFDBL:
        lda     #T_DEFDBL
        .byte   $2C
.endif
DEFSTR:
        lda     #T_DEFSTR
        .byte   $2C
DEFINT:
        lda     #T_DEFINT
        .byte   $2C
DEFSNG:
        lda     #$00
        sta     CHARAC          ; the type
@range:
        jsr     CHRGOT
.if DIALECT = 5
        jsr     name_step
.endif
        jsr     ISLETC
        bcc     @syn
        sta     ENDCHR          ; the first letter
        sta     EOLPNTR         ; the last
        jsr     CHRGET
        cmp     #TOKEN_MINUS
        bne     @set
        jsr     CHRGET
.if DIALECT = 5
        jsr     name_step
.endif
        jsr     ISLETC
        bcc     @syn
        sta     EOLPNTR
        cmp     ENDCHR
        bcc     @syn            ; backward
        jsr     CHRGET
@set:   ldx     ENDCHR
        lda     CHARAC
:       sta     DEFTBL-'A',x
        cpx     EOLPNTR
        inx
        bcc     :-
        jsr     CHKMORE         ; eval.s
        bcs     @range
        rts
@syn:   jmp     SYNERR

.if DIALECT = 5
; name_step — at a name (A = NAMPFX, as CHRGOT leaves it): TXTPTR to its
; first letter and A = it, read by NUMGET, which skips no space (a
; spare bit set in the bucket byte must never make it one). Else A and
; TXTPTR as they were. The clause letters that are no keyword (DEFINT's
; letters, SAVE's ,A, LOAD's and RUN's ,R, DEF SEG's SEG) are names in
; dialect 5.
name_step:
        cmp     #NAMPFX
        bne     :+
        jsr     NUMGET          ; the bucket
        jmp     NUMGET          ; the first letter
:       rts
.endif

; ----------------------------------------------------------------------------
; "SWAP" STATEMENT: SWAP v,w exchanges two values; either may be an array
; element. Types differ: Type mismatch. A simple variable with no value
; yet: Illegal function call (Altair 4.0 manual, SWAP: "If one or both
; of the variables are non-array variables which have not had values
; assigned to them"). Dialect 5 as GW-BASIC's SWAP (BIMISC.ASM 675-725),
; which finds out only for the second (it notes whether making it moved
; the arrays); the first is made, with 0 or "". var_made (set when
; PTRGET makes one) tells.
; Stack: the first value's 64 KB address (2), its VALTYP (2).
; ----------------------------------------------------------------------------
SWAP:
.if DIALECT = 5
        jsr     PTRGET          ; the first: made if it is not there
.endif
        stz     var_made
.if DIALECT = 4
        jsr     PTRGET
.endif
        pha
        phy
        lda     VALTYP
        pha
        lda     VALTYP+1
        pha
        jsr     CHKCOM
        jsr     PTRGET
        sta     INDEX
        sta     sw_b            ; (its 64 KB address, for the headers)
        sty     sw_b+1
        tsx
        lda     VALTYP+1
        cmp     STACK+1,x
        bne     @tm
        lda     VALTYP
        cmp     STACK+2,x
        bne     @tm
        bit     var_made
        bmi     @fc
        tya                     ; the second, written: its frame pinned
        jsr     pg_vw           ; while the first is looked up (a value
        sta     INDEX+1         ; never crosses a page)
        sta     PIN1
        tsx
        lda     STACK+4,x
        sta     DEST
        lda     STACK+3,x
        jsr     pg_vw
        sta     DEST+1
        ldy     #BYTES_FP-1     ; a number: 4 bytes
        bit     VALTYP+1
        bpl     :+
        ldy     #1              ; an integer: 2
:
.if DOUBLES
        lda     VALTYP+1
        cmp     #VN_DBL
        bne     :+
        ldy     #BYTES_DBL-1    ; a double: 8
:
.endif
        bit     VALTYP
        bpl     @swap
        ldy     #2              ; a string's descriptor: 3
@swap:  lda     (INDEX),y
        pha
        lda     (DEST),y
        sta     (INDEX),y
        pla
        sta     (DEST),y
        dey
        bpl     @swap
        stz     PIN1
        bit     VALTYP          ; strings: each one's header names its
        bpl     :+              ; new descriptor (gc.s)
        tsx
        lda     STACK+4,x
        ldy     STACK+3,x
        jsr     bp_set
        lda     sw_b
        ldy     sw_b+1
        jsr     bp_set
:       tsx
        txa
        clc
        adc     #4
        tax
        txs
        rts
@tm:    jmp     L2C43           ; Type mismatch
@fc:    jmp     IQERR

; ----------------------------------------------------------------------------
; "ERASE" STATEMENT: ERASE a[,b...] removes whole arrays, which may then
; be DIMmed again; a name with no array: Illegal function call (Altair
; 4.0 manual, ERASE; GW-BASIC's ERASE, BIMISC.ASM 725-790). The arrays
; after it are laid out again, each moved down as far as it can go
; (region.s ary_pack).
; ----------------------------------------------------------------------------
ERASE:
        lda     #$01            ; PTRGET: the name only
        sta     SUBFLG
        jsr     PTRGET
        stz     SUBFLG
        jsr     find_array      ; LOWTR, lowtr_pg: its entry
        bcc     @fc
        lda     LOWTR
        sta     pk_drop
        lda     lowtr_pg
        sta     pk_drop+1
        jsr     chn_drop1       ; its strings die (chain.s)
        stz     pk_mode
        jsr     ary_pack
.if DIALECT = 5
        jsr     var_relink      ; (region.s)
.endif
        jsr     sp_rebp         ; the arrays after it moved: their
                                ; strings' headers (gc.s)
        jsr     CHKMORE         ; eval.s
        bcs     ERASE
        rts
@fc:    jmp     IQERR

; ----------------------------------------------------------------------------
; "TRON" AND "TROFF" STATEMENTS: while the trace is on, the number of
; each program line is printed in brackets as the line starts (Altair
; 4.0 manual, TRON, TROFF: "[10] 1"; GW-BASIC's TON/TOFF, BIMISC.ASM
; 664-667, and NEWSTT, GWMAIN.ASM 1658-1669). NEW turns it off.
; ----------------------------------------------------------------------------
TRON:
        lda     #$80
        .byte   $2C
TROFF:
        lda     #$00
        sta     trcflg
        rts
trace_line:
        lda     #'['
        jsr     OUTDO
        lda     CURLIN+1
        ldx     CURLIN
        jsr     LINPRTNS
        lda     #']'
        jmp     OUTDO

; The default type of each letter: 0 single, '%' integer, '$' string,
; '#' double; in dialect 5 the type as name_scan has it, 0 single, 1
; double, 2 integer, 3 string.
DEFTBL: .res    26
; OPTION BASE (flow1.s): opt_base 0 or 1, opt_seen not 0 once one has
; run. FLAG: they follow DEFTBL, so CLEARC's loop that clears DEFTBL
; clears them too (to DEFTBL_END), as GW-BASIC's CLEARC clears OPTVAL and
; OPTFLG beside DEFTBL.
opt_base:       .res    1
opt_seen:       .res    1
DEFTBL_END:
var_new:        .res    1       ; a new simple variable's size
.if DOUBLES && DIALECT = 4

; o3_vsize — A: a simple variable's first name byte; A = the size of its
; entry, a double's 16 (MAKENEWVARIABLE, dsc_walk). X, Y kept.
o3_vsize:
        and     #$A0
        cmp     #VN_DBL
        beq     :+
        lda     #BYTES_PER_VARIABLE
        rts
:       lda     #2*BYTES_PER_VARIABLE
        rts
.endif

; ----------------------------------------------------------------------------
; vs_place — where a new simple entry of var_new bytes goes: at VAREND,
; or past a gap. Dialect 4: a double is on a multiple of 16, a dummy
; entry (8 bytes, named 0, 0, which no name matches) filling the gap.
; Dialect 5: an entry that would cross a page starts the next; the gap
; left (3 bytes or more) has a key of 0 at +2, which the walks over the
; entries pass by (region.s ent_at, string.s dsc_walk). When the simple
; variables have no room left (VAREND at ARYPG), the arrays move up a
; page (rg_grow: Out of memory if none is free). Out: LOWTR at the
; place, a RAM address (written), lowtr_pg its page; VAREND past it;
; var_made set. DEST is kept (region.s var_pack). A, X and Y changed.
; ----------------------------------------------------------------------------
vs_place:
        lda     VAREND
        ldx     VAREND+1
.if DOUBLES && DIALECT = 4
        ldy     var_new         ; a double, at an odd multiple of 8: a
        cpy     #2*BYTES_PER_VARIABLE ; dummy first
        bne     @fit
        bit     #BYTES_PER_VARIABLE
        beq     @fit
        sta     LOWTR
        stx     lowtr_pg
        txa
        MAPW
        sta     LOWTR+1
        lda     #0
        ldy     #BYTES_PER_VARIABLE-1
:       sta     (LOWTR),y
        dey
        bpl     :-
        lda     LOWTR
        clc
        adc     #BYTES_PER_VARIABLE
        ldx     lowtr_pg
        bcc     @fit
        inx
.endif
.if DIALECT = 5
        clc                     ; past the page's end? then on the next
        adc     var_new
        bcc     @in
        beq     @in             ; (to the page's end exactly: it fits)
        lda     VAREND          ; the gap: a key of 0 in it, if it is 3
        cmp     #$FE            ; bytes or more
        bcs     :+
        sta     LOWTR
        txa
        MAPW
        sta     LOWTR+1
        ldy     #2
        lda     #0
        sta     (LOWTR),y
        ldx     VAREND+1
:       inx
        lda     #0
        bra     @fit
@in:    lda     VAREND
.endif
@fit:   cmp     #0              ; at ARYPG's start: the simple variables
        bne     @at             ; are full
        cpx     ARYPG
        bne     @at
        pha
        phx
        jsr     rg_grow         ; (region.s)
        plx
        pla
@at:    sta     LOWTR
        stx     lowtr_pg
        clc
        adc     var_new
        sta     VAREND
        txa
        adc     #0
        sta     VAREND+1
        txa
        MAPW
        sta     LOWTR+1
        lda     #$80
        sta     var_made
        rts

.if DIALECT = 5
; ----------------------------------------------------------------------------
; val_size — A = the size of a value whose key is A: 4 a single, 8 a
; double, 2 an integer, 3 a string (its descriptor). el_size — the same
; for an array's element: a string's is 4 (its descriptor and a spare
; byte, so no element crosses a page). X lost, Y kept.
; ----------------------------------------------------------------------------
val_size:
        jsr     vk_type
        lda     vsz_tab,x
        rts
el_size:
        jsr     vk_type
        lda     esz_tab,x
        rts
vk_type:
        rol     a               ; the type bits, 7-6, to 1-0
        rol     a
        rol     a
        and     #$03
        tax
        rts
vsz_tab:        .byte   BYTES_FP, BYTES_DBL, 2, 3
esz_tab:        .byte   BYTES_FP, BYTES_DBL, 2, 4

; ent_name — a new entry's key and name, at (DEST),2: var_key, then the
; name at (VARNAM),3, its first letter ORed with var_kind. Y = var_end.
ent_name:
        ldy     #2
        lda     var_key
        sta     (DEST),y
        iny
        lda     (VARNAM),y
        ora     var_kind
:       sta     (DEST),y
        iny
        lda     (VARNAM),y
        cpy     var_end
        bcc     :-
        rts

; ent_link — the entry at DEST's low byte, page A, put first in the
; chain whose head is at VARTAB + X: its link takes the head's, and the
; head points at it. DEST+1 is then its frame (written). A, X, Y and
; INDEX changed.
ent_link:
        sta     el_pg
        stx     INDEX
        lda     VARTAB+1
        MAPW
        sta     INDEX+1
        ldy     #1
        lda     (INDEX),y
        pha
        lda     (INDEX)
        pha
        lda     DEST
        sta     (INDEX)
        lda     el_pg
        sta     (INDEX),y
        MAPW                    ; (Y kept)
        sta     DEST+1
        pla
        sta     (DEST)
        pla
        sta     (DEST),y
        rts

; ----------------------------------------------------------------------------
; var_find — the walk: the entry of the name at VARNAM, of kind var_kind,
; in its chain. C=1 found, LOWTR at it (a RAM address, its page in
; lowtr_pg; FLAG: array.s's ARRAY adds with that C, through
; find_array); C=0 none. An entry on the page looked up last is read in
; the same frame (no lookup runs in the walk but its own); one on
; another page is looked up (MAPR). Out (lowtr_pg, LOWTR+1) are a page
; and its frame (eval.s FRM_VARIABLE reads the value by them).
; ----------------------------------------------------------------------------
var_find:
        ldy     #2              ; LOWTR: the head, in VARTAB's page
        lda     (VARNAM),y
        and     #$1F
        asl     a
        sta     LOWTR
        lda     VARTAB+1
        sta     lowtr_pg
        MAPR
        sta     LOWTR+1
@next:  ldy     #1
        lda     (LOWTR),y       ; the link's high byte: the next one's
        beq     @none           ; page
        cmp     lowtr_pg
        bne     @map            ; another page
        lda     (LOWTR)         ; the same page: the same frame
        sta     LOWTR
@key:   iny
        lda     (LOWTR),y       ; the key
        cmp     var_key
        bne     @next
        iny                     ; the name (the busiest path)
        lda     (VARNAM),y
        ora     var_kind
@c:     cmp     (LOWTR),y
        bne     @next
        iny
        cpy     var_end
        beq     @rts            ; C=1 (the CPY)
        lda     (VARNAM),y
        bra     @c
@none:  clc
@rts:   rts
@map:   sta     lowtr_pg
        lda     (LOWTR)
        sta     LOWTR
        lda     lowtr_pg
        MAPR                    ; (Y kept)
        sta     LOWTR+1
        bra     @key

; nam_where — nam_at = the 64 KB place of the name PTRGET last read
; (laid out as VARNAM: 1 byte before its NAMPFX), while TXTPTR is still on
; its page (ARRAY before its subscripts, an FN call's parameter): from
; VARNAM in the text, or as nam_slow or nam_copy left it when VARNAM is
; at NAMBUF. A and Y changed; X kept.
nam_where:
        lda     VARNAM+1        ; (NAMBUF's page is above every frame's:
        cmp     #>NAMBUF        ; ram.s)
        beq     @rts            ; a copy: nam_at is set
        lda     VARNAM
        sta     nam_at
        ldy     TXTPG
        cmp     #$FF            ; NAMPFX at the page's first byte: the
        bne     :+              ; byte before it is the page before's
        dey                     ; last
:       sty     nam_at+1
@rts:   rts

; nam_copy — the name at nam_at (nam_where's) copied to NAMBUF, var_end
; bytes from 1 on, and VARNAM pointed there (ARRAY: a subscript may have
; read another, and TXTPTR has moved on). A, X and Y changed.
nam_copy:
        lda     #<NAMBUF
        sta     VARNAM
        lda     #>NAMBUF
        sta     VARNAM+1
        lda     nam_at+1
        jsr     scn_at
        ldy     nam_at
        ldx     #1
:       SCN_INY
        lda     (SCN),y
        sta     NAMBUF,x
        inx
        cpx     var_end
        bcc     :-
        rts

; fn_cmp — Z=1 when the name of an FN call's parameter, at the 64 KB
; place LOWTR in the DEF line (laid out as VARNAM is: its letters from
; +3), is the one at VARNAM (read through @rd's operand, set here: Y is
; the scan's); else Z=0. A, X and Y changed.
fn_cmp:
        lda     VARNAM
        sta     @rd+1
        lda     VARNAM+1
        sta     @rd+2
        lda     LOWTR+1
        jsr     scn_at
        ldy     LOWTR
        SCN_INY
        SCN_INY
        ldx     #3
@c:     SCN_INY
@rd:    lda     $FFFF,x         ; (VARNAM, set above)
        cmp     (SCN),y
        bne     @rts
        inx
        cpx     var_end
        bne     @c
@rts:   rts

.endif

; ----------------------------------------------------------------------------
; var_clear — no variables: the simple variables' and the arrays'
; regions empty, after the record buffers (dialect 5: the simple ones
; have a page, for the 32 heads, empty: their high bytes 0); the pages
; the arrays had are given up; then the record buffers go to the page
; after the program's text (rg_fit), all with them. CLEARC (RUN, CLEAR,
; NEW, LOAD, every program edit) and prog_empty. LOWTR, LINNUM and
; EOLPNTR are kept (NUMBERED_LINE's setptrs_edit). A, X, Y and INDEX
; changed.
; ----------------------------------------------------------------------------
var_clear:
        lda     VARTAB+1
        sta     VAREND+1
        lda     #VAR_H
        sta     VAREND
        lda     VARTAB+1
.if DIALECT = 5
        inc     a
.endif
        sta     ARYPG
        sta     ARYTAB+1
        sta     STREND+1
        stz     ARYTAB
        stz     STREND
        jsr     ary_end         ; (region.s)
        lda     LOWTR+1
        pha
        lda     LOWTR
        pha
        jsr     rg_fit          ; (region.s)
        pla
        sta     LOWTR
        pla
        sta     LOWTR+1
.if DIALECT = 5
        lda     VARTAB+1        ; each head's high byte: 0 ends a chain,
        MAPW                    ; and no reader looks at the low byte
        sta     INDEX+1         ; then (var_find, var_fixk, ent_link)
        stz     INDEX
        lda     #0
        ldy     #VAR_HEADS-1
:       sta     (INDEX),y
        dey
        dey
        bpl     :-
.endif
        rts
