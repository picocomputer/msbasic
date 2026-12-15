.segment "CODE"

; ----------------------------------------------------------------------------
; "DIM" STATEMENT
; ----------------------------------------------------------------------------
NXDIM:
        jsr     CHKCOM
DIM:
        ldx     #$40            ; DIMFLG: bit 6, the subscripts are the
        jsr     PTRGET2         ; sizes (array.s)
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
; Both dialects keep their variables the same way (decisions "Variable
; storage: a chained hash table, no legacy layout", and "Dialect 4
; variables into the variables batch"). The table lies in the 64 KB
; (region.s):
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
; string) and the length L in bits 5-0: 1 to 40 in dialect 5, 1 or 2 in
; dialect 4 (two significant characters). kind: 0 a variable, $20 an
; array, $80 an FN name, so A, A() and FNA never match. The value
; starts at var_end = 3 + L: a single's 4 bytes, a double's 8, an
; integer's 2, a string's descriptor (3); an FN entry's value holds the
; DEF's text pointer in its first 2 bytes (0 until DEF runs); an array's
; is its size (2 bytes, from the entry's start to the next entry), its
; number of dimensions, the dimensions (2 bytes each, high first) and
; the elements (array.s).
;
; The name PTRGET reads is at (VARNAM),3, laid out as an entry's: its
; bucket at (VARNAM),2 (the sum of its characters; the chain is the low
; 5 bits), its characters from (VARNAM),3. Dialect 5's cruncher stores
; a name so in the text (NAMPFX, the bucket, the characters), and it is
; read there; dialect 4's text holds the name as typed, and name_scan
; puts it in NAMBUF, where VARNAM always points, working the bucket out
; (its two characters added: decision "Dialect 4 variables into the
; variables batch").
; ----------------------------------------------------------------------------
; name_scan — the name at TXTPTR, A as CHRGOT left it there: not a name
; is a Syntax error. Out: VARNAM at it (as above); var_end, var_key;
; VALTYP and VALTYP+1 as PTRGET leaves them; X = the type, 0 single, 1
; double, 2 integer, 3 string; TXTPTR past the name and any suffix,
; then CHRGOT (A and the flags its). The type: the suffix (! $ %, and #
; in the D builds), else the default the DEF table holds for the first
; letter (DEFINT, DEFSNG, DEFSTR, DEFDBL; the Altair 4.0 manual and
; GW-BASIC). The suffix is not part of the name: TOTAL and TOTAL% are
; two variables, one after DEFINT T. PTRGET and INPUT's first pass
; (input.s inp_check) use it.
; ----------------------------------------------------------------------------
SYNERR3:
        jmp     SYNERR
.if DIALECT = 5
nam_slow_j:                     ; (namecross.s is low in CODE, out of
        jmp     nam_slow        ; reach of the fast reader's branches)
nam_long_j:
        jmp     nam_long
; Dialect 5: a name is NAMPFX, its bucket and up to 40 characters; one
; longer is a Syntax error (GW-BASIC's NAMLEN, BIPTRG.ASM 124-127). It is
; read where it is: VARNAM 1 byte before its NAMPFX, a RAM address in
; CHRGET's frame (PIN0). The name, its suffix and the byte after them
; must all be on TXTPTR's page: the end's add carries when they are not
; (or the name is too long), and nam_slow (namecross.s) takes over. The
; fast reader may have read past the frame's end by then (the next RAM
; page: plain reads, thrown away; if they are all name characters Y
; wraps, and an end below 4 goes to nam_long too); a garbage first
; letter only indexes DEFTBL. With TXTPTR at a page's first byte
; VARNAM is in the RAM page below, which is never read (the name is read
; from Y=1). The lookups that follow (var_find, vs_place, ent_name,
; fn_cmp, ARRAY's find_array, ERASE, COMMON's var_find) read VARNAM
; while TXTPTR is still on that page, whose frame PIN0 holds; ARRAY
; copies the name (nam_copy) before its subscripts move TXTPTR on.
name_scan:
        cmp     #NAMPFX         ; a raw letter is no name (as in "AS K":
        bne     SYNERR3         ; file.s match_word)
        lda     TXTPTR
        sec
        sbc     #1
        sta     VARNAM
        lda     TXTPTR+1
        sbc     #0
        sta     VARNAM+1
        ldy     #3
        lda     (VARNAM),y      ; the first letter, for the DEF table
        pha                     ; (the cruncher starts a name with one)
@ch:    iny                     ; the rest: letters, digits and "."
        lda     (VARNAM),y      ; (the line holds them in upper case; a
        cmp     #'.'            ; "/" is never there as it is: the
        bcc     nam_end         ; cruncher makes it a token)
        cmp     #'Z'+1
        bcs     nam_end
        cmp     #':'
        bcc     @ch             ; "." or a digit
        cmp     #'A'
        bcs     @ch
nam_end:                        ; (namecross.s nam_again comes here, the
        cpy     #3+NAMLEN+1     ; name in NAMBUF, Y at the byte after it)
        bcs     nam_long_j      ; too long, or read past the page
        cpy     #4              ; Y wrapped past 255: read on through a
        bcc     nam_long_j      ; next frame of name characters, it may
        sty     var_end         ; stop at NAMPFX, Y=1 (tests/pager/name_wrap)
.else
; Dialect 4: a name is a letter, then any letters and digits, read as
; Altair BASIC 4.x reads them: a space ends it (decision "Spaces end
; names and numbers"), and only its first two characters count. They go
; to NAMBUF, and their sum, the bucket, before them. Each byte is read
; by stepping TXTPTR (CHRGET's way, onto the next page as need be), so
; a name across a page end costs what one inside a page does.
name_scan:
        jsr     ISLETC
        bcc     SYNERR3
        sta     NAMBUF+3        ; the first letter
        sta     NAMBUF+2        ; (the bucket so far)
        pha                     ; (for the DEF table)
        ldy     #4              ; var_end: 3 + the length
@ch:    inc     TXTPTR          ; the next: a letter or a digit?
        bne     :+
        jsr     chr_page        ; (text.s)
:       lda     (TXTPTR)
        cmp     #'0'
        bcc     @end
        cmp     #'Z'+1
        bcs     @end
        cmp     #':'
        bcc     @two            ; a digit
        cmp     #'A'
        bcc     @end
@two:   cpy     #5
        bcs     @ch             ; past the second: passed over
        sta     NAMBUF+4        ; the second
        clc
        adc     NAMBUF+2
        sta     NAMBUF+2
        iny
        bra     @ch
@end:   sty     var_end
        ldy     #0              ; Y: 1 once past a suffix
.endif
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
        bra     nam_typed
@def:   plx                     ; the first letter's default: the DEF
        lda     DEFTBL-'A',x    ; table holds the type
        tax
nam_typed:
        stz     VALTYP
        cpx     #3
        bne     :+
        dec     VALTYP          ; $FF: a string
:       lda     vt1_tab,x
        sta     VALTYP+1
        lda     var_end         ; the key: the type in bits 7-6, the
        clc                     ; length
        adc     key3_tab,x
        sta     var_key
.if DIALECT = 5
        dey                     ; TXTPTR past it all, on its page
        tya
        clc
        adc     TXTPTR
        bcs     nam_slow_j      ; it ends on the next page
        sta     TXTPTR
        jmp     CHRGOT          ; (X kept)
.else
        tya                     ; TXTPTR past the suffix, if there is
        bne     :+              ; one (X kept)
        jmp     CHRGOT
:       jmp     CHRGET
.endif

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

; PTRNAM — PTRGET for the name only (SUBFLG 1: ERASE, COMMON, an FN
; call's parameter): A the character after it, as CHRGOT.
PTRNAM:
        lda     #$01
        sta     SUBFLG
PTRGET:
        ldx     #$00            ; (no CHRGOT: PTRGET3 has it)
PTRGET2:
        stx     DIMFLG
PTRGET3:
        jsr     CHRGOT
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
o3_sub: stz     SUBFLG          ; (Y holds it)
        dey                     ; PTRNAM (SUBFLG 1) wants the name only:
        beq     L2F3C           ; A the character after it, as before
        iny                     ; $C0: an FN name, kind $80; $80 (FOR,
        tya                     ; DEF's parameters): 0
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
        ; at $0101,X, its name's token (nam_where: where the name is in
        ; the DEF line, dialect 5; its two characters, dialect 4) at
        ; $0102,X, its key, then its value at $0105,X.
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


.if DIALECT = 5
; is_namech — C=1 when A is a name's character: an upper-case letter, a
; digit or "." (GW-BASIC's names, BIPTRG.ASM 88-127). A, X, Y kept. The
; cruncher's (program.s) and nam_copy's (below); name_scan tests
; the same inline.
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
; The entry, var_new bytes (the name's and the value's), is linked in at
; its bucket's head (ent_link).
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
        jsr     nam_link        ; first in its bucket's chain

; ----------------------------------------------------------------------------
; PUT ADDRESS OF VALUE OF VARIABLE IN VARPNT AND Y,A: a 64 KB address,
; the entry's (LOWTR's low byte, lowtr_pg) and its value's offset in
; it. An entry never crosses a page: no carry.
; ----------------------------------------------------------------------------
SET_VARPNT_AND_YA:
        lda     LOWTR
        clc
        adc     var_end
        ldy     lowtr_pg
L2F9E:
        sta     VARPNT
        sty     VARPNT+1
        rts
fn_param:
        txa                     ; the value, at $0105,X
        clc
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
T_DEFSTR        := 3            ; the type (name_scan's sfx_map)
T_DEFINT        := 2
T_DEFDBL        := 1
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
        lda     var_key         ; the size less 1 (the second's key: the
        jsr     val_size        ; types are the same)
        tay
        dey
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
:       pla                     ; the first's address and VALTYP
        pla
        pla
        pla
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
        jsr     PTRNAM          ; the name only
        jsr     find_array      ; LOWTR, lowtr_pg: its entry
        bcc     @fc
        lda     LOWTR
        sta     pk_drop
        lda     lowtr_pg
        sta     pk_drop+1
        jsr     chn_drop1       ; its strings die (chain.s)
        stz     pk_mode
        jsr     ary_pack
        jsr     var_relink      ; (region.s)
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

; The default type of each letter, as name_scan has it: 0 single, 1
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

; ----------------------------------------------------------------------------
; vs_place — where a new simple entry of var_new bytes goes: at VAREND,
; or past a gap: an entry that would cross a page starts the next; the gap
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
        clc                     ; past the page's end? then on the next
        adc     var_new
        bcc     @in
        beq     @in             ; (to the page's end exactly: it fits)
        lda     VAREND          ; the gap: a key of 0 in it, if it is 3
        cmp     #$FE            ; bytes or more
        bcs     :+
        sta     LOWTR
        txa
        jsr     pg_w
        sta     LOWTR+1
        ldy     #2
        lda     #0
        sta     (LOWTR),y
        ldx     VAREND+1
:       inx
        lda     #0
        bra     @fit
@in:    lda     VAREND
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
        jsr     pg_w
        sta     LOWTR+1
        lda     #$80
        sta     var_made
        rts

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

; ent_link — the entry at DEST's low byte, page X, put first in its
; bucket's chain: A is its bucket byte (the sum of its name's letters;
; the head is at VARTAB + 2 * (A AND $1F)). Its link takes the head's,
; and the head points at it. DEST+1 is then its frame (written).
; nam_link: the entry of the name at VARNAM, page lowtr_pg. A, X, Y and
; INDEX changed.
nam_link:
        ldx     lowtr_pg
        ldy     #2
        lda     (VARNAM),y
ent_link:
        stx     el_pg
        and     #$1F
        asl     a
        sta     INDEX
        lda     VARTAB+1
        jsr     pg_w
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
        jsr     pg_w            ; (Y kept)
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

; THE NAME'S TOKEN: two bytes, nam_at, from which the name PTRGET last
; read can be had again (nam_copy) or compared (fn_cmp) after other
; names have been read. ARRAY keeps it over its subscripts; an FN call
; keeps one for each parameter (misc2.s), in its entry on the stack.
; Dialect 5: where the name is in the text, a 64 KB place laid out as
; VARNAM (1 byte before its NAMPFX). Dialect 4: its two characters.
; nam_where — nam_at for the name PTRGET last read, while TXTPTR is
; still on its page (ARRAY before its subscripts, an FN call's
; parameter). A and Y changed; X kept.
; nam_copy — the name back at VARNAM from nam_at (var_end its length,
; as it was read). A, X and Y changed.
; fn_cmp — Z=1 when the token at LOWTR is the name at VARNAM (whose key
; has matched the parameter's); else Z=0. A, X and Y changed.
.if DIALECT = 5
; nam_where: from VARNAM in the text, or as namecross.s or nam_copy
; left it when VARNAM is at NAMBUF.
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

; nam_copy: the name at nam_at copied to NAMBUF through SCN (across a
; page end as need be), VARNAM there: from 1 on, NAMPFX, the bucket and
; the first letter as they are, then letters, digits and "." to the byte
; after them; a letter past the 40th is a Syntax error. Y = that byte's
; place. ARRAY's (a subscript may have read another name, and TXTPTR
; has moved on) and namecross.s's (a name across a page end). nam_key
; cleared: NAMBUF no longer holds namecross.s's name. A and X changed.
nam_copy:
        stz     nam_key+1
        jsr     nam_buf
        lda     nam_at+1
        jsr     scn_at
        ldy     nam_at
        ldx     #1
@c:     SCN_INY
        lda     (SCN),y
        sta     NAMBUF,x
        cpx     #4              ; NAMPFX, the bucket, the first letter
        bcc     @on
        jsr     is_namech       ; then name_scan's letters ("/" is a
        bcc     @end            ; token in the text, never a byte)
        cpx     #3+NAMLEN
        jcs     nam_syn         ; a letter past the 40th
@on:    inx
        bra     @c
@end:   txa
        tay
        rts

; fn_cmp: the parameter's name in the DEF line (its letters from +3) is
; read through SCN, the name at VARNAM through @rd's operand, set here
; (Y is the scan's).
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

.else
; Dialect 4: VARNAM is always NAMBUF (init.s).
nam_where:
        lda     NAMBUF+3
        sta     nam_at
        lda     NAMBUF+4
        sta     nam_at+1
        rts

nam_copy:
        lda     nam_at          ; the bucket: the characters' sum
        sta     NAMBUF+3
        sta     NAMBUF+2
        lda     var_end
        cmp     #5
        bcc     @rts            ; one character
        lda     nam_at+1
        sta     NAMBUF+4
        clc
        adc     NAMBUF+2
        sta     NAMBUF+2
@rts:   rts

fn_cmp:
        lda     LOWTR
        cmp     NAMBUF+3
        bne     @rts
        lda     var_end
        cmp     #5
        bcc     @one
        lda     LOWTR+1
        cmp     NAMBUF+4
@rts:   rts
@one:   lda     #0              ; (Z=1)
        rts
.endif

; ----------------------------------------------------------------------------
; var_clear — no variables: the simple variables' and the arrays'
; regions empty, after the record buffers (the simple ones have a page,
; for the 32 heads, empty: their high bytes 0); the pages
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
        inc     a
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
; var_heads — every chain empty: each head's high byte 0, which ends a
; chain; no reader looks at the low byte then (var_find, ent_link).
; A, Y and INDEX changed.
var_heads:
        lda     VARTAB+1
        jsr     pg_w
        sta     INDEX+1
        stz     INDEX
        lda     #0
        ldy     #VAR_HEADS-1
:       sta     (INDEX),y
        dey
        dey
        bpl     :-
        rts
