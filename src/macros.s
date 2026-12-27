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

; tty_fd — the fd of the RP6502 tty: device, as an operand: "tty_fd lda"
; is lda #fd (cmp and cpy the same). Self-modified: each use adds its
; store to tty_set, in INITFD, which COLD_START calls with the fd in A
; once tty: is open (init.s, which ends it). Resident code only.
tf_n .set 0
.macro tty_fd op
        op      #0
        .ident(.sprintf("@tf%d", tf_n)) = * - 1
        .pushseg
        .segment "INITFD"
        sta     .ident(.sprintf("@tf%d", tf_n))
        .popseg
        tf_n .set tf_n + 1
.endmacro
.pushseg
.segment "INITFD"
tty_set:
.popseg

; ----------------------------------------------------------------------------
; The scratch run's windows (ram.s, THE SCRATCH RUN). Each marks where
; a variable in the run is live. They assemble to nothing unless the
; test build asks for the check (SCRATCH_CHECK, src/scheck.s), so the
; release image has no byte of them. Every one keeps A, X, Y and the
; flags. id is who (SC_, below); first, count name a row of the run's
; bytes; a window may have up to three rows.
;   scr_take id, first, count   a window starts: stop if another id
;                               holds a byte of it. The same id may
;                               take again inside (a count is kept).
;   scr_drop id, first, count   it ends: the bytes are nobody's, and
;                               junk; a count with SCR_KEEP ored in
;                               leaves that row's values (a result the
;                               caller reads).
;   scr_hold id, first, count   as scr_take, for a statement's own: no
;                               count, held till scr_drop or NEWSTT.
;   scr_wrap id, first, count   at a routine's start: take, the routine
;                               as a subroutine, drop, RTS.
;   scr_tail to, id, first, count   a window that ends with a jump to a
;                               routine: JMP to; with the check, JSR to,
;                               drop, RTS.
;   scr_sweep id, first, count  the bytes are dead here: stop if any is
;                               held, and junk in them.
;   scr_all                     every window ends, junk in the whole run
;                               (NEWSTT, the prompt, an error, a start).
;   scr_evl                     at FRMEVL's start and end (scheck.s).
;   scr_mrin, scr_mrout         round mr_name's FRMEVL (mname.inc);
;                               these two change N and Z.
;   scr_kill first, count       whoever holds these lets go: an unwind.
;   scr_hide, scr_show first, count   the holders of these put by and
;                               back, round a save and restore of the
;                               bytes themselves (float.s fp_words).
; ----------------------------------------------------------------------------
.if SCRATCH_CHECK
SCR_KEEP        = $80
; Who: the run's owners (ram.s).
SC_EV           = 1             ; a full FRMEVL's sweep
SC_MR           = 2             ; mr_name's FRMEVL's
SC_FN           = 3             ; FN's FNCNAM
SC_TOK          = 4             ; the tokenizer's TOKBASE, TOKBASE_TOKEN
SC_LIST         = 5             ; list_line's lst_ta, LSTATE
SC_LOC          = 6             ; LOC, LOF
SC_FTELL        = 7             ; OPEN's f_tell
SC_GETPUT       = 8             ; GET and PUT, the file form
SC_FILES        = 9             ; FILES, KILL, NAME: st_u's and fs_pat
SC_FSNUM        = 10            ; FILES, KILL: an entry's size
SC_TIMER        = 11            ; TIMER
SC_PLAYN        = 12            ; PLAY(n)
SC_ONTM         = 13            ; ON TIMER
SC_RL           = 14            ; rb_free, rg_stp: rl_*
SC_RENUM        = 15
SC_USING        = 16            ; PRINT USING
SC_OPEN         = 17
SC_MW           = 18            ; match_word
SC_BLOAD        = 19            ; BLOAD, BSAVE
SC_FIELD        = 20
SC_LSET         = 21            ; LSET, RSET
SC_INF          = 22            ; INPUT #, LINE INPUT #
SC_INP          = 23            ; INPUT, LINE INPUT, RANDOMIZE
SC_FIN          = 24
SC_NUM          = 25            ; FOUT, pu_number
SC_NLIST        = 26            ; num_list
SC_LPRT         = 27            ; LINPRT, LINPRTNS
SC_NTXT         = 28            ; num_txt
SC_POLY         = 29            ; a series
SC_TRIG         = 30            ; SIN, COS, TAN
SC_ATN          = 31
SC_LOG          = 32
SC_EXP          = 33
SC_PWR          = 34            ; ^
SC_WHOLE        = 35            ; fp_whole
SC_MOD          = 36
SC_AR           = 37            ; the arithmetic's own
SC_CR           = 38            ; the cruncher's cells in X
SC_FOR          = 39            ; FOR, WHILE, WEND, NEXT: for_lin, for_depth, for_typ
SC_FOREND       = 40            ; FOR's and WHILE's for_end
SC_LLEN         = 41            ; list_len's list_cnt
SC_PK           = 42            ; ERASE's and CHAIN's ary_pack: pk_
SC_AP           = 43            ; a new array's ap_s, ap_e
SC_CV           = 44            ; MKx$, CVx: cv_num
SC_PS           = 45            ; PUTSTR's and FIELD's ps_old, ps_new
SC_INX          = 46            ; STRCMP's and INSTR's in_x, SWAP's sw_b
SC_LC           = 47            ; LINGET's lc_tok, lc_at, lc_ath
SC_SS           = 48            ; ss_len
SC_PM           = 49            ; pg_shift's pm_p, pm_q, pm_r
SC_DL           = 50            ; dialect_label
SC_INAT         = 51            ; INLIN's in_at
SC_INPTR        = 52            ; INPUT's and READ's INPTR
SC_VAR          = 53            ; PTRGET's var_end, var_key, var_kind
SC_MV           = 54            ; the block moves' mv_cnt, mv_k
SC_CRS          = 55            ; dialect 5's cruncher's cells in S
SC_PTP          = 56            ; PLAY's and SFX's place, pt_bad, and the
                                ; note's and drums' cells in rnd_rec;
                                ; INSTRUMENT's pt_ptr, pt_len
SC_PTE          = 57            ; PLAY's and SFX's pt_e, sn_t, pt_cn
SC_PSN          = 58            ; their ps_n
SC_SNM          = 59            ; sn_nmax's sn_m
SC_SNV          = 60            ; sn_dnum's sn_v
SC_SNI          = 61            ; INSTRUMENT's sn_tg, sn_off
SC_SN1          = 62            ; its sn_one's sn_h, sn_t, sn_m
SC_MRN          = 63            ; mr_name's mr_ng, mr_nb: the sound's; and
                                ; DRAW's, which are its mc_got and mc_val
; The graphics' (gset.s, a mode's drawing code; gfx.s SCREEN).
SC_GFO          = 64            ; fo
SC_GT           = 65            ; t
SC_GU           = 66            ; u, uh
SC_GLD          = 67            ; dline's ld
SC_GOC          = 68            ; clip's oc, oc2
SC_GSUM         = 69            ; dline's sum, sumh
SC_GLS          = 70            ; lsty
SC_GCL          = 71            ; clip's ccnt, ca1, ca2, cb1, ce
SC_GLB          = 72            ; LINE's lbox
SC_GVA          = 73            ; VIEW's and WINDOW's gv_arg
SC_SCV          = 74            ; SCREEN's sc_v
SC_GCS          = 75            ; CIRCLE's crad to cbit
SC_GCX          = 76            ; its csum, cpc
SC_GCM          = 77            ; its cbx, cby
SC_GCT          = 78            ; cangle's ct
SC_GD           = 79            ; DRAW's mc_ptr, mc_len, dflg, dmr
SC_GPS          = 80            ; PAINT's psol, ptlen, pbord, pbg
SC_GPQ          = 81            ; its queue, and sneed0, sneed
SC_GGP          = 82            ; GET's and PUT's, the graphics form
SC_IDS          = 96            ; (room for more)
scr_nr .set 0                   ; (a call's rows; made here, as its
                                ; first .set would end the @ labels
                                ; of the code it is in)

.macro scr_row first, count
    .ifnblank first
        .assert (first) >= ::scr_run && (first) + ((count) & $7F) <= ::scr_end && ((count) & $7F) > 0, error, "scr_: a row outside the scratch run"
        .byte   (first) - ::scr_run, count
    .endif
.endmacro
.macro scr_rows id, a1, n1, a2, n2, a3, n3
        scr_nr .set 1
    .ifnblank a2
        scr_nr .set 2
    .endif
    .ifnblank a3
        scr_nr .set 3
    .endif
        .byte   id, scr_nr
        scr_row a1, n1
        scr_row a2, n2
        scr_row a3, n3
.endmacro
.macro scr_take id, a1, n1, a2, n2, a3, n3
        jsr     ::scr_tk
        scr_rows id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_hold id, a1, n1, a2, n2, a3, n3
        jsr     ::scr_hd
        scr_rows id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_drop id, a1, n1, a2, n2, a3, n3
        jsr     ::scr_dr
        scr_rows id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_sweep id, a1, n1, a2, n2, a3, n3
        jsr     ::scr_sw
        scr_rows id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_wrap id, a1, n1, a2, n2, a3, n3
        scr_take id, a1, n1, a2, n2, a3, n3
        jsr     * + 3 + 5 + 2 * scr_nr + 1      ; (no label: it would end
        scr_drop id, a1, n1, a2, n2, a3, n3     ; the caller's @ labels'
        rts                                     ; scope)
.endmacro
.macro scr_tail to, id, a1, n1, a2, n2, a3, n3
        jsr     to
        scr_drop id, a1, n1, a2, n2, a3, n3
        rts
.endmacro
.macro scr_all
        jsr     ::scr_al
.endmacro
.macro scr_evl
        jsr     ::scr_ev
.endmacro
.macro scr_mrin
        inc     ::sck_mr
.endmacro
.macro scr_mrout
        dec     ::sck_mr
.endmacro
.macro scr_kill first, count
        jsr     ::scr_kl
        scr_rows 0, first, count
.endmacro
.macro scr_hide first, count
        jsr     ::scr_hi
        scr_rows 0, first, count
.endmacro
.macro scr_show first, count
        jsr     ::scr_sh
        scr_rows 0, first, count
.endmacro
.else
.macro scr_take id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_hold id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_drop id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_sweep id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_wrap id, a1, n1, a2, n2, a3, n3
.endmacro
.macro scr_tail to, id, a1, n1, a2, n2, a3, n3
        jmp     to
.endmacro
.macro scr_all
.endmacro
.macro scr_evl
.endmacro
.macro scr_mrin
.endmacro
.macro scr_mrout
.endmacro
.macro scr_kill first, count
.endmacro
.macro scr_hide first, count
.endmacro
.macro scr_show first, count
.endmacro
.endif

; PAGER_ARM — the --More-- pager armed, at LIST's and FILES's start
; (pager.s), inline: each is an overlay (overlay.s), and each group holds
; its own copy. It checks the gates; when they pass it takes the height
; read at start-up (tty_height), less a row for the prompt, as
; more_height and the row budget; a more_height that is not 0 turns the
; pager on (out_col, print.s). The gates:
;   - direct mode only (CURLIN is 65535). LIST from inside a
;     running program keeps upstream's straight-through behavior.
;   - out_fd == tty_fd (not SAVE or LIST to a file: no --More--
;     bytes should land in saved files).
; A, X and Y changed.
.macro PAGER_ARM
        .local  done
        stz     more_height             ; default = disarmed
        jsr     ev_typed                ; (events.s)
        bne     done
        jsr     o6_isterm               ; (console.s)
        bne     done
        lda     tty_height
        dec     a                       ; one row for the prompt
        sta     more_height             ; the pager is on
        sta     more_rows_left
done:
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
.endmacro                       ; 2 functions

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
        .assert kw_stage = 2, error, "functions come last"
        .segment "VECTORS"
        .addr   vec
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
; number, then its words and a 0; another 0 (an entry with no words) ends
; the table. A number with no entry prints as "Unprintable error", as in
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
; skip, a byte before the entry holds $7F + how many are skipped (bit 7
; set). It is in XRAM (segment XERR, the asset dialect-<label>y, which
; INIT reads), so its words are kept whole.
.macro init_error_table
        .segment "XERR"
ERROR_MESSAGES:
        err_prev .set 0
.endmacro

; ew_ch — ew_c = EW_S's character i, as the dialect prints it.
.macro ew_ch i
        ew_c .set .strat(EW_S, i)
    .if DIALECT = 4 && ew_c >= 'a' && ew_c <= 'z'
        ew_c .set ew_c - $20
    .endif
.endmacro

.macro define_error code, num, msg, tail
        .segment "XERR"
        .ifnblank code
            code = num
        .endif
        .assert num > err_prev && num < $80, error, "error numbers rise, 1..127"
    .if num <> err_prev + 1
        .assert num - err_prev - 1 < $80, error, "error numbers: a gap of $80 or more"
        .byte   $7F + num - err_prev - 1
    .endif
        err_prev .set num
.if DIALECT = 4
        .define EW_S msg
.else
    .ifblank tail
        .define EW_S msg
    .else
        .define EW_S .concat(msg, tail)
    .endif
.endif
        .repeat .strlen(EW_S), J
            ew_ch   J
            .assert ew_c >= ' ' && ew_c < $7F, error, "error words: a character from ' ' to $7E"
            .byte   ew_c
        .endrep
        .byte   0
        .undefine EW_S
.endmacro

.macro end_error_table
        .segment "XERR"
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
