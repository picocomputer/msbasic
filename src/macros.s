; htasc - set the hi bit on the last byte of a string for termination
; (by Tom Greene)
.macro htasc str
    .repeat    .strlen(str),I
        .assert .strat(str,I) < $80, error, "htasc: character with bit 7 set"
    .endrep
    .repeat    .strlen(str)-1,I
        .byte    .strat(str,I)
    .endrep
    .byte    .strat(str,.strlen(str)-1) | $80
.endmacro

; sig_test — V=1: Ctrl-C was typed since the last look; the latch is
; cleared. G builds read it where the tick keeps it (tick.s sig_get);
; the others read RIA_IRQ, whose read clears it. A, X, Y and C kept.
.macro sig_test
.if GRAPHICS
        jsr     sig_get
.else
        bit     RIA_IRQ
.endif
.endmacro

; TTY_SIZE — the terminal's width and height (the RIA's line editor's:
; RIA_ATTR_RLN_WIDTH and HEIGHT) into tty_width and tty_height; 255, no
; limit, for one under 2. Inline in INIT's start-up (init.s), or G
; builds' tty_size (gfx.s). A, X and Y changed.
.macro TTY_SIZE
        .assert RIA_ATTR_RLN_HEIGHT = RIA_ATTR_RLN_WIDTH | 1, error, "TTY_SIZE: the height's attribute follows the width's"
        ldy #1
:       tya
        ora #RIA_ATTR_RLN_WIDTH
        jsr ria_attr_get          ; (Y kept)
        cmp #2
        bcs :+
        lda #255
:       sta tty_width,y
        dey
        bpl :--
.endmacro

; ansi — a RIA colour (vga.rst, Colors and Palettes: RGB555 and an alpha
; bit) from red, green and blue 0 to 255, opaque when op is 1 (gset.s's
; palettes).
.macro ansi cr, cg, cb, op
        .word   ((cb >> 3) << 11) | ((cg >> 3) << 6) | (op << 5) | (cr >> 3)
.endmacro

; Keyword tokens (GW-BASIC's scheme).
; Statements and syntax words are one-byte tokens, $80 up to $FE.
; Functions are two bytes: $FF, then $80 up to $FF. Both bytes of every
; token have bit 7 set, so no line scanner mistakes one for a colon, a
; quote or a line's end; a scanner that looks for a particular token
; must step over the byte after an $FF.
;
; The names are laid out as Microsoft laid them out: a name's last
; letter has bit 7 set, and a lookup walks the list. One list in
; KEYWORDS: the one-byte tokens in token order (the statements, which
; have an address in TOKEN_ADDRESS_TABLE, then the syntax words), a 0,
; the functions in token order (those with an address in UNFNC, then
; those read like variables), and a 0. The tokenizer tries the names in
; that order and takes the first that matches, so a keyword must come
; before any shorter keyword that begins it (DEFINT before DEF, GOTO
; before GO); kw_order stops the build when one does not.
;
;   keyword_rts  name, vec[, tok]   statement: one byte, its address (the
;                                   name is old: EXECUTE_STATEMENT
;                                   jumps through the table)
;   keyword      name[, tok]        syntax word: one byte, no address
;   keyword_fn   name, vec[, tok]   function: $FF + byte, address in UNFNC
;   keyword_var  name[, tok]        function with no address (ERR, ERL)

.macro init_token_tables
        .segment "VECTORS"
TOKEN_ADDRESS_TABLE:
        .segment "KEYWORDS"
TOKEN_NAME_TABLE:
        .segment "DUMMY_A"
DUMMY_A_START:
        .segment "DUMMY_B"
DUMMY_B_START:
        kw_stage .set 0         ; 0 statements, 1 syntax words,
.endmacro                       ; 2 functions, 3 variable-like functions

; Stop the build if a shorter keyword that begins this one comes before
; it in the list (it would always match first), or if it is there twice.
; Each name's prefixes are kept as symbols kw_<hi>_<lo>_<length>: the
; first four characters in base 128 in hi, the rest in lo.
.macro kw_order key
        kw_hi .set 0
        kw_lo .set 0
    .repeat .strlen(key), I
        .if I < 4
            kw_hi .set kw_hi * 128 + .strat(key, I)
        .else
            kw_lo .set kw_lo * 128 + .strat(key, I)
        .endif
        .if I < .strlen(key) - 1
            .ifdef .ident(.sprintf("kw_%X_%X_%d", kw_hi, kw_lo, I + 1))
                .error .sprintf("keyword %s comes after a shorter keyword that begins it", key)
            .endif
        .endif
    .endrep
    .ifdef .ident(.sprintf("kw_%X_%X_%d", kw_hi, kw_lo, .strlen(key)))
        .error .sprintf("keyword %s is in the list twice", key)
    .endif
        .ident(.sprintf("kw_%X_%X_%d", kw_hi, kw_lo, .strlen(key))) = 1
.endmacro

.macro define_token_a token
        .segment "DUMMY_A"
        .ifnblank token
            token := (*-DUMMY_A_START)+$80
        .endif
        .res 1
.endmacro

.macro define_token_b token
        .segment "DUMMY_B"
        .ifnblank token
            token := (*-DUMMY_B_START)+$80
        .endif
        .res 1
.endmacro

.macro kw_name key
        kw_order key
        .segment "KEYWORDS"
        htasc   key
.endmacro

; a statement: one-byte token and an address (RTS style)
.macro keyword_rts key, vec, token
        .assert kw_stage = 0, error, "statements come before the syntax words and functions"
        .segment "VECTORS"
        .word   vec
        kw_name key
        define_token_a token
.endmacro

; a syntax word or operator: one-byte token, no address
.macro keyword key, token
        .if kw_stage = 0
            .segment "DUMMY_A"
            NUM_TOKENS := (*-DUMMY_A_START)     ; statements with an address
            kw_stage .set 1
            .segment "KEYWORDS"
SYNTAX_NAME_TABLE:                              ; (token_name's start)
        .endif
        .assert kw_stage = 1, error, "syntax words come before the functions"
        kw_name key
        define_token_a token
.endmacro

; a function: $FF and a token byte, address in UNFNC
.macro keyword_fn key, vec, token
        .if kw_stage < 2
            .segment "DUMMY_A"
            NUM_ONE_BYTE := (*-DUMMY_A_START)
            .segment "KEYWORDS"
            .byte   0                           ; the one-byte names end
FUNCTION_NAME_TABLE:
            .segment "VECTORS"
UNFNC:
            kw_stage .set 2
        .endif
        .assert kw_stage = 2, error, "functions with an address come first"
        .segment "VECTORS"
        .addr   vec
        kw_name key
        define_token_b token
.endmacro

; a function read like a variable (ERR, ERL): $FF and a token byte, no
; address; FRM_ELEMENT tests for each
.macro keyword_var key, token
        .assert kw_stage >= 2, error, "variable-like functions come after the others"
        kw_stage .set 3
        kw_name key
        define_token_b token
.endmacro

.macro end_token_tables
        .segment "KEYWORDS"
        .byte   0
        .segment "DUMMY_B"
        NUM_FUNCTIONS := (*-DUMMY_B_START)
        .assert NUM_ONE_BYTE <= $7F, error, "one-byte tokens are $80..$FE"
        .assert NUM_FUNCTIONS <= $80, error, "function tokens are $FF $80..$FF"
.endmacro

; Error messages. A message's entry is its error number, the GW-BASIC
; number, then its words with bit 7 set on the last byte; a 0 ends the
; table. A number with no entry prints as "Unprintable error", as in
; GW-BASIC.
; define_error takes the words in two parts: the first, and the " error"
; that ends some of them (blank when there is none, e.g. "NEXT without
; FOR"). Each dialect's table holds its words exactly as err_words
; (program.s) prints them, so nothing is converted at run time:
; dialect 5 gets both parts joined ("Syntax error"); dialect 4 gets the
; first part in upper case ("SYNTAX"), and the error printer
; (err_line and err_words) prints "?" before it and " ERROR" after it,
; for every entry.
; The table: each entry's words, in order of number; where the numbers
; skip, a byte before the entry holds how many are skipped (1 to 'A'-1:
; the words start with a capital).
.macro init_error_table
        .segment "ERROR"
ERROR_MESSAGES:
        err_prev .set 0
.endmacro

.macro define_error code, num, msg, tail
        .segment "ERROR"
        .ifnblank code
            code = num
        .endif
        .assert num > err_prev && num < $80, error, "error numbers rise, 1..127"
        .assert .strat(msg,0) >= 'A', error, "error words start with a capital"
    .if num <> err_prev + 1
        .assert num - err_prev - 1 < 'A', error, "error numbers: a gap of 'A' or more"
        .byte   num - err_prev - 1
    .endif
        err_prev .set num
.if DIALECT = 4
        upasc msg
.else
    .ifblank tail
        htasc msg
    .else
        htasc .concat(msg, tail)
    .endif
.endif
.endmacro

; upasc — a string in upper case, bit 7 set on its last byte (htasc's
; form). Only a-z change.
.macro upasc str
    .repeat    .strlen(str),I
        .assert .strat(str,I) < $80, error, "upasc: character with bit 7 set"
        .byte    .strat(str,I) - ((.strat(str,I) >= 'a' && .strat(str,I) <= 'z') * $20) | ((I = .strlen(str)-1) * $80)
    .endrep
.endmacro

.macro end_error_table
        .segment "ERROR"
        .byte   0
.endmacro

;---------------------------------------------
; set the MSB of every byte of a string
.macro asc80 str
    .repeat    .strlen(str),I
        .byte    .strat(str,I)+$80
    .endrep
.endmacro

; ----------------------------------------------------------------------------
; The lookups of the paged working memory (paging.s). In: A = a 64 KB page.
; Out: A = the RAM frame that holds it (a page's high byte), X = the page;
; Y kept; the flags mean nothing. A hit is 14 cycles (MAPR) or 19 (MAPW).
; A RAM pointer from a lookup is good only till the next lookup, unless its
; frame is pinned (PIN0 to PIN2).
; MAPR: the page is to be read. It is marked used (PGUSED), so the clock
; keeps it a while.
; MAPW: the page is to be written. It is marked used, and its slot in
; basic.tmp stale (PGSTATE not 0), so it is written out when it leaves.
; Both store the frame, which is never 0, as the mark.
; ----------------------------------------------------------------------------
.macro MAPR
        tax
        lda     PG2FR,x
        bne     *+5             ; (no label: it would end the caller's
        jsr     pg_miss         ; @ labels' scope)
        sta     PGUSED,x
.endmacro

.macro MAPW
        tax
        lda     PG2FR,x
        bne     *+5
        jsr     pg_miss
        sta     PGUSED,x
        sta     PGSTATE,x
.endmacro

; FP_MAPW — MAPW for the 64 KB address of a value or a string descriptor
; whose page is A (paging.s pg_vw, inline): a page below 2 is zero page
; or the stack, left as it is. A = the frame (or the page); X changed;
; Y kept.
.macro FP_MAPW
        cmp     #2
        bcc     *+17            ; (past MAPW's 15 bytes: paging.s pg_w
        MAPW                    ; asserts its size)
.endmacro

; TXT_SET — txt_set inline (text.s): TXTPTR = the 64 KB text address A
; (low), Y (page), txt_pg's lookup only when Y is not TXTPG. A changed;
; X and Y kept; the flags as either way leaves them.
.macro TXT_SET
        sta     TXTPTR
        cpy     TXTPG
        beq     *+5             ; (no label: it would end the caller's
        jsr     txt_pg          ; @ labels' scope)
.endmacro

; SCN_INY — the next byte of a scan in SCN (text.s): iny, and on a page's
; end SCN goes to the next page (scn_next), Y 0. SCN_INYW: the same in a
; scan that writes (scn_nextw). A, X and Y as iny leaves them; Z=0 only
; when Y is not 0 (do not branch on the flags after it).
.macro SCN_INY
        iny
        bne     *+5             ; (no label: it would end the caller's
        jsr     scn_next        ; @ labels' scope)
.endmacro

.macro SCN_INYW
        iny
        bne     *+5
        jsr     scn_nextw
.endmacro
