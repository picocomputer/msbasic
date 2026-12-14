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
; the characters (defines.s). The table lies from VARTAB:
;
;   VARTAB .. +63      the 32 bucket heads, 2 bytes each
;   VARTAB+64 .. ARYTAB  simple variables and FN entries (they never
;                      move while the table lives)
;   ARYTAB .. STREND   arrays (they move up when a simple variable is
;                      made, down when one is ERASEd)
;
; Each bucket is a chain, newest first: a head, or an entry's first 2
; bytes, holds the next entry's address; a high byte of 0 ends it (no
; entry is in zero page). Simple variables, arrays and FN entries share
; the 32 chains. An entry:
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
; name_scan — the name at TXTPTR (its NAMPFX), copied to NAMBUF (ram.s),
; VARNAM pointing 1 byte before it there (the text may be on two pages,
; and the lookups that follow may take its frame: text.s); nam_at = the
; 64 KB place in the text 1 byte before its NAMPFX, laid out as VARNAM
; is (FN's parameters, misc2.s; ARRAY copies the name back from there,
; nam_copy); var_end, var_key; VALTYP and VALTYP+1 as PTRGET leaves
; them; X = the type, 0 single, 1 double, 2 integer, 3 string; TXTPTR
; past the name and any suffix, then CHRGOT (A and the flags its). A
; name longer than 40 characters is a Syntax error (GW-BASIC's NAMLEN,
; BIPTRG.ASM 124-127). The type: the suffix (! $ %, and # in the D
; builds), else the default the DEF table holds for the first letter
; (DEFINT, DEFSNG, DEFSTR, DEFDBL; the Altair 4.0 manual and GW-BASIC).
; The suffix is not part of the name: TOTAL and TOTAL% are two
; variables, one after DEFINT T. PTRGET and INPUT's first pass
; (input.s inp_check) use it. The text is read as a scan (SCN, text.s).
; ----------------------------------------------------------------------------
name_scan:
        lda     #<NAMBUF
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
        lda     (SCN),y         ; NAMPFX, the bucket, the first letter
        sta     NAMBUF+1
        SCN_INY
        lda     (SCN),y
        sta     NAMBUF+2
        SCN_INY
        lda     (SCN),y         ; the first letter, for the DEF table
        sta     NAMBUF+3        ; (the cruncher starts a name with one)
        pha
        ldx     #3
@ch:    inx                     ; the rest: letters, digits and "."
        cpx     #3+NAMLEN+1     ; (the line holds them in upper case; a
        bcs     SYNERR3         ; "/" is never there as it is: the
        SCN_INY                 ; cruncher makes it a token). Past
        lda     (SCN),y         ; NAMBUF's end the name is too long, so
        sta     NAMBUF,x        ; nothing is kept there (ERROR drops
        cmp     #'.'            ; the byte pushed).
        bcc     @end
        cmp     #'Z'+1
        bcs     @end
        cmp     #':'
        bcc     @ch             ; "." or a digit
        cmp     #'A'
        bcs     @ch
@end:   stx     var_end
        cmp     #'!'            ; a suffix: ! " # $ % less the quote
        bcc     @def
        cmp     #'%'+1
        bcs     @def
        tax
        lda     sfx_map-'!',x
        bmi     @def
        tax
        pla
        SCN_INY                 ; past the suffix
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
        jsr     scn_go          ; TXTPTR past it all (X kept)
        jmp     CHRGOT          ; (X kept)
SYNERR3:
        jmp     SYNERR

; nam_copy — the name at nam_at (name_scan's) copied to NAMBUF again,
; var_end bytes from 1 on (ARRAY: a subscript may have read another).
; A, X and Y changed.
nam_copy:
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
; +3), is the one in NAMBUF; else Z=0. A, X and Y changed.
fn_cmp:
        lda     LOWTR+1
        jsr     scn_at
        ldy     LOWTR
        SCN_INY
        SCN_INY
        ldx     #3
@c:     SCN_INY
        lda     NAMBUF,x
        cmp     (SCN),y
        bne     @rts
        inx
        cpx     var_end
        bne     @c
@rts:   rts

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
        jmp     SET_VARPNT_AND_YA
fn_phit: ply
        jmp     fn_param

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
        ; double function's but for bit 6), and GARBAG passes it by.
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
L2F05V:
        lda     VARTAB
        ldx     VARTAB+1
        ldy     #$00
L2F0F:
        stx     LOWTR+1
L2F11:
        sta     LOWTR
        cpx     ARYTAB+1
        bne     L2F1B
        cmp     ARYTAB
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
        and     #$A0            ; 4 bytes more
        eor     #VN_DBL
        beq     :+
        lda     #BYTES_PER_VARIABLE
        .byte   $2C             ; BIT abs: skip the next lda
:       lda     #BYTES_PER_VARIABLE+BYTES_DBL-BYTES_FP
        clc
.else
        clc
        lda     #BYTES_PER_VARIABLE
.endif
        adc     LOWTR
        bcc     L2F11
        inx
        bne     L2F0F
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
        lda     #<C_ZERO
        ldy     #>C_ZERO
        rts

; ----------------------------------------------------------------------------
; MAKE A NEW SIMPLE VARIABLE
;
; MOVE ARRAYS UP 6 BYTES TO MAKE ROOM FOR NEW VARIABLE
; ENTER 6-BYTE VARIABLE DATA IN THE HOLE
; ----------------------------------------------------------------------------
.if DIALECT = 5
; Dialect 5: the entry (var_new bytes: the name's and the value's) goes
; at ARYTAB, the arrays moving up to make room; the links into them move
; with them (var_fix, just before); the entry is linked in at its
; bucket's head. REASON comes first, the only step that can fail.
MAKENEWVARIABLE:
        lda     var_key
        jsr     val_size
        clc
        adc     var_end
        sta     var_new
        sta     DEST            ; var_fix's D
        stz     DEST+1
        lda     ARYTAB
        ldy     ARYTAB+1
        sta     LOWTR
        sty     LOWTR+1
        lda     STREND
        ldy     STREND+1
        sta     HIGHTR
        sty     HIGHTR+1
        clc
        adc     var_new
        bcc     :+
        iny
:       sta     HIGHDS
        sty     HIGHDS+1
        jsr     REASON          ; FLAG: keeps A,Y, LOWTR and DEST (GARBAG
                                ; never writes DEST), not INDEX (memory.s)
        pha
        phy
        lda     LOWTR           ; var_fix's T: ARYTAB, set only now, as
        sta     INDEX           ; GARBAG in REASON walks with INDEX
        lda     LOWTR+1
        sta     INDEX+1
        jsr     var_fix         ; links at or past T gain var_new
        ply
        pla
        jsr     BLTU1
        lda     HIGHDS          ; BLTU leaves HIGHDS 256 below the moved
        ldy     HIGHDS+1        ; arrays' new start
        iny
        sta     ARYTAB
        sty     ARYTAB+1
        lda     LOWTR           ; the entry
        sta     DEST
        lda     LOWTR+1
        sta     DEST+1
        jsr     ent_name        ; Y = var_end
        lda     #$00            ; its value 0
:       sta     (DEST),y
        iny
        cpy     var_new
        bne     :-
        jsr     ent_link        ; (LOWTR is the entry: SET_VARPNT_AND_YA)
.else
MAKENEWVARIABLE:
.if DOUBLES
        lda     VARNAM                  ; its size: a double's is 4
        jsr     o3_vsize                ; bytes more
        sta     var_new
.endif
        lda     ARYTAB
        ldy     ARYTAB+1
        sta     LOWTR
        sty     LOWTR+1
        lda     STREND
        ldy     STREND+1
        sta     HIGHTR
        sty     HIGHTR+1
        clc
.if DOUBLES
        adc     var_new
.else
        adc     #BYTES_PER_VARIABLE
.endif
        bcc     L2F68
        iny
L2F68:
        sta     HIGHDS
        sty     HIGHDS+1
        jsr     BLTU
        lda     HIGHDS
        ldy     HIGHDS+1
        iny
        sta     ARYTAB
        sty     ARYTAB+1
        ldy     #$00
        lda     VARNAM
        sta     (LOWTR),y
        iny
        lda     VARNAM+1
        sta     (LOWTR),y
        lda     #$00            ; its value 0
.if DOUBLES
        iny
:       sta     (LOWTR),y
        iny
        cpy     var_new
        bne     :-
.else
        iny
:       sta     (LOWTR),y
        iny
        cpy     #BYTES_PER_VARIABLE
        bne     :-
.endif
.endif

; ----------------------------------------------------------------------------
; PUT ADDRESS OF VALUE OF VARIABLE IN VARPNT AND Y,A
; ----------------------------------------------------------------------------
SET_VARPNT_AND_YA:
        lda     LOWTR
        clc
.if DIALECT = 5
        adc     var_end
.else
        adc     #$02
.endif
        ldy     LOWTR+1
        bcc     L2F9E
        iny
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
; the arrays); the first is made, with 0 or "".
; Stack: ARYTAB (2), the first value's address (2), its VALTYP (2).
; ----------------------------------------------------------------------------
SWAP:
.if DIALECT = 5
        jsr     PTRGET          ; ARYTAB after the first is made
.endif
        ldx     ARYTAB+1
        phx
        ldx     ARYTAB
        phx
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
        sty     INDEX+1
        tsx
        lda     VALTYP+1
        cmp     STACK+1,x
        bne     @tm
        lda     VALTYP
        cmp     STACK+2,x
        bne     @tm
        lda     ARYTAB
        cmp     STACK+5,x
        bne     @fc
        lda     ARYTAB+1
        cmp     STACK+6,x
        bne     @fc
        lda     STACK+4,x
        sta     DEST
        lda     STACK+3,x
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
        txa
        clc
        adc     #6
        tax
        txs
        rts
@tm:    jmp     L2C43           ; Type mismatch
@fc:    jmp     IQERR

; ----------------------------------------------------------------------------
; "ERASE" STATEMENT: ERASE a[,b...] removes whole arrays, which may then
; be DIMmed again; a name with no array: Illegal function call (Altair
; 4.0 manual, ERASE; GW-BASIC's ERASE, BIMISC.ASM 725-790). The arrays
; above move down over it.
; ----------------------------------------------------------------------------
ERASE:
        lda     #$01            ; PTRGET: the name only
        sta     SUBFLG
        jsr     PTRGET
        stz     SUBFLG
        jsr     find_array
        bcc     @fc
.if DIALECT = 5
        ; Dialect 5: LOWTR is its entry. It leaves its chain (the link
        ; that holds it takes its link), the arrays after it move down
        ; over it, and the links to them move with them (var_fix).
        ldx     #INDEX
        jsr     var_head        ; Y = 2
@hold:  dey                     ; Y = 1
        lda     (INDEX)
        cmp     LOWTR
        bne     :+
        lda     (INDEX),y
        cmp     LOWTR+1
        beq     @unlink
:       lda     (INDEX),y       ; on along the chain (it holds the entry)
        tax
        lda     (INDEX)
        sta     INDEX
        stx     INDEX+1
        iny
        bra     @hold
@unlink:
        lda     (LOWTR)
        sta     (INDEX)
        lda     (LOWTR),y
        sta     (INDEX),y
        ldy     var_end         ; INDEX: the next entry, LOWTR + its size
        clc                     ; (var_fix's T)
        lda     (LOWTR),y
        adc     LOWTR
        sta     INDEX
        iny
        lda     (LOWTR),y
        adc     LOWTR+1
        sta     INDEX+1
        sec                     ; DEST: minus its size, LOWTR - T (D)
        lda     LOWTR
        sbc     INDEX
        sta     DEST
        lda     LOWTR+1
        sbc     INDEX+1
        sta     DEST+1
        jsr     var_fix
        ldx     #STREND         ; the arrays after it move down over it
        jsr     mem_move        ; (typed.s), STREND their new end
.else
        ldy     #$02            ; INDEX: the next array
        lda     (LOWTR),y
        adc     LOWTR           ; FLAG: C=1 from find_array: one too many
        sta     INDEX
        iny
        lda     (LOWTR),y
        adc     LOWTR+1
        sta     INDEX+1
        lda     INDEX
        bne     :+
        dec     INDEX+1
:       dec     INDEX
        ldx     #STREND         ; the arrays after it move down over it
        jsr     mem_move        ; (typed.s), STREND their new end
.endif
        jsr     CHKMORE         ; eval.s
        bcs     ERASE
        rts
@fc:
.if DIALECT = 4
hop_IQERR:
.endif
        jmp     IQERR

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
.if DOUBLES || DIALECT = 5
var_new:        .res    1       ; a new simple variable's size
.endif
.if DOUBLES && DIALECT = 4

; o3_vsize — A: a simple variable's first name byte; A = the size of its
; entry, a double's 4 bytes more (MAKENEWVARIABLE, GARBAG). X, Y kept.
o3_vsize:
        and     #$A0
        cmp     #VN_DBL
        beq     :+
        lda     #BYTES_PER_VARIABLE
        rts
:       lda     #BYTES_PER_VARIABLE+BYTES_DBL-BYTES_FP
        rts
.endif

.if DIALECT = 5
; ----------------------------------------------------------------------------
; val_size — A = the size of a value whose key is A: 4 a single, 8 a
; double, 2 an integer, 3 a string (its descriptor); an array element's
; too. X lost, Y kept.
; ----------------------------------------------------------------------------
val_size:
        rol     a               ; the type bits, 7-6, to 1-0
        rol     a
        rol     a
        and     #$03
        tax
        lda     vsz_tab,x
        rts
vsz_tab:        .byte   BYTES_FP, BYTES_DBL, 2, 3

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

; ent_link — the new entry at DEST into its chain, first: its link takes
; the head's, the head points at it. INDEX is the head; X, Y lost.
ent_link:
        ldx     #INDEX
        jsr     var_head
        ldy     #1
        lda     (INDEX),y
        sta     (DEST),y
        lda     (INDEX)
        sta     (DEST)
        lda     DEST
        sta     (INDEX)
        lda     DEST+1
        sta     (INDEX),y
        rts

; ----------------------------------------------------------------------------
; var_fix — every head and link whose value is INDEX (T) or more gains
; DEST (D, 16 bits, may be negative): just before the arrays from T move
; by D (MAKENEWVARIABLE up, ERASE down). Each chain is walked with TEMP3
; (FNCNAM: FN's value pointer, set by FNC after any PTRGET it runs, and
; GARBAG's, which runs in REASON before this), each link followed at its
; old value, where its entry still is. A, X, Y lost; INDEX, DEST, LOWTR,
; HIGHTR and HIGHDS kept (BLTU's).
; ----------------------------------------------------------------------------
var_fix:
        lda     VARTAB
        ldx     VARTAB+1
@head:  pha
        phx
        sta     TEMP3
        stx     TEMP3+1
@link:  ldy     #1
        lda     (TEMP3),y       ; 0: the chain's end
        beq     @next
        tax
        lda     (TEMP3)
        pha                     ; (followed as it is)
        cmp     INDEX
        txa
        sbc     INDEX+1
        bcc     @go             ; below T: as it is
        pla
        pha
        clc
        adc     DEST
        sta     (TEMP3)
        txa
        adc     DEST+1
        sta     (TEMP3),y
@go:    pla
        sta     TEMP3
        stx     TEMP3+1
        bra     @link
@next:  plx
        pla
        clc
        adc     #2
        bcc     :+
        inx
:       pha
        sec
        sbc     VARTAB
        cmp     #VAR_HEADS
        pla
        bcc     @head
        rts

; ----------------------------------------------------------------------------
; var_clear — no variables: the 32 heads at VARTAB empty (their high
; bytes 0; done twice for each line entered, so half the stores), ARYTAB and
; STREND past them. CLEARC (RUN, CLEAR, NEW, LOAD,
; every program edit) and prog_empty. The 64 bytes are free memory, as
; variables are: NUMBERED_LINE's room test keeps them below FRETOP.
; LOWTR, LINNUM and EOLPNTR are kept (NUMBERED_LINE's setptrs_edit).
; ----------------------------------------------------------------------------
var_clear:
        lda     #0
        ldy     #VAR_HEADS-1    ; each head's high byte: 0 ends a chain,
:       sta     (VARTAB),y      ; and no reader looks at the low byte
        dey                     ; then (var_find, var_fix, ent_link,
        dey                     ; ERASE's unlink)
        bpl     :-
        lda     VARTAB
        clc
        adc     #VAR_HEADS
        sta     ARYTAB
        sta     STREND
        lda     VARTAB+1
        adc     #0
        sta     ARYTAB+1
        sta     STREND+1
        rts
; ----------------------------------------------------------------------------
; var_head — the zero-page pointer at X = the head of the name's bucket,
; VARTAB + 2 * ((VARNAM),2 AND $1F). Y = 2.
; ----------------------------------------------------------------------------
var_head:
        ldy     #2
        lda     (VARNAM),y
        and     #$1F            ; (the 3 spare bits)
        asl     a               ; C=0: 62 at most
        adc     VARTAB
        sta     0,x
        lda     VARTAB+1
        adc     #0
        sta     1,x
        rts

; ----------------------------------------------------------------------------
; var_find — the walk: the entry of the name at VARNAM, of kind var_kind,
; in its chain. C=1 found, LOWTR at it (FLAG: array.s's ARRAY adds
; with that C, through find_array); C=0 none. A key that differs
; costs about 36 cycles an entry passed.
; ----------------------------------------------------------------------------
var_find:
        ldy     #2              ; LOWTR: the head (var_head, inline: the
        lda     (VARNAM),y      ; busiest path)
        and     #$1F
        asl     a
        adc     VARTAB
        sta     LOWTR
        lda     VARTAB+1
        adc     #0
        sta     LOWTR+1
@next:  ldy     #1
        lda     (LOWTR),y       ; the link's high byte
        beq     @none
        tax
        lda     (LOWTR)
        sta     LOWTR
        stx     LOWTR+1
        iny
        lda     (LOWTR),y       ; the key
        cmp     var_key
        bne     @next
        iny                     ; the name: var_cmp, inline (the
        lda     (VARNAM),y      ; busiest path)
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

; var_cmp — Z=1 and C=1 when the name at (LOWTR),3 is the one at
; (VARNAM),3, its first letter ORed with var_kind; else Z=0. Y lost.
var_cmp:
        ldy     #3
        lda     (VARNAM),y
        ora     var_kind
        bra     @c
@l:     lda     (VARNAM),y
@c:     cmp     (LOWTR),y
        bne     @rts
        iny
        cpy     var_end
        bne     @l
@rts:   rts


hop_IQERR:                      ; (array.s's MKINT)
        jmp     IQERR
.else
; var_clear — no variables: ARYTAB and STREND at VARTAB (dialect 5's,
; with its heads, is above). CLEARC, prog_empty.
var_clear:
        lda     VARTAB
        ldy     VARTAB+1
        sta     ARYTAB
        sty     ARYTAB+1
        sta     STREND
        sty     STREND+1
        rts
.endif
