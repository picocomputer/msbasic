; htasc - set the hi bit on the last byte of a string for termination
def htasc(text):
    if max(text) >= "\x80":
        error("htasc: character with bit 7 set")
    return [text[:-1], ord(text[-1]) | 0x80]

; tty_fd — the fd of the RP6502 tty: device, as an operand: "tty_fd lda"
; is lda #fd (cmp and cpy the same). Self-modified: each use adds its
; store to tty_set, in INITPARTS, which COLD_START calls with the fd in A
; once tty: is open (init.asm, which ends it). Resident code only.
.macro tty_fd op
        {op}    fd: #0
.in startup.INITPARTS
        sta     fd
.end
.end
.in startup.INITPARTS
tty_set:
.end

; ----------------------------------------------------------------------------
; The scratch run's windows (ram.asm, THE SCRATCH RUN). Each marks where
; a variable in the run is live. They assemble to nothing unless the
; test build asks for the check (SCRATCH_CHECK, src/scheck.asm), so the
; release image has no byte of them. Every one keeps A, X, Y and the
; flags. who is one of SC_, below; first, count name a row of the run's
; bytes; a window may have up to three rows.
;   scr_take who, first, count  a window starts: stop if another who
;                               holds a byte of it. The same who may
;                               take again inside (a count is kept).
;   scr_drop who, first, count  it ends: the bytes are nobody's, and
;                               junk; a count with SCR_KEEP ored in
;                               leaves that row's values (a result the
;                               caller reads).
;   scr_hold who, first, count  as scr_take, for a statement's own: no
;                               count, held till scr_drop or NEWSTT.
;   scr_wrap who, first, count  at a routine's start: take, the routine
;                               as a subroutine, drop, RTS.
;   scr_tail to, who, first, count  a window that ends with a jump to a
;                               routine: JMP to; with the check, JSR to,
;                               drop, RTS.
;   scr_sweep who, first, count the bytes are dead here: stop if any is
;                               held, and junk in them.
;   scr_all                     every window ends, junk in the whole run
;                               (NEWSTT, the prompt, an error, a start).
;   scr_evl                     at FRMEVL's start and end (scheck.asm).
;   scr_mrin, scr_mrout         round mr_name's FRMEVL (macroname.inc);
;                               these two change N and Z.
;   scr_kill first, count       whoever holds these lets go: an unwind.
;   scr_hide, scr_show first, count   the holders of these put by and
;                               back, round a save and restore of the
;                               bytes themselves (float.asm fp_words).
; ----------------------------------------------------------------------------
.if SCRATCH_CHECK
SCR_KEEP        = $80
; Who: the run's owners (ram.asm).
SC_EV           = 1             ; a full FRMEVL's sweep
SC_MR           = 2             ; mr_name's FRMEVL's
SC_FN           = 3             ; FN's FNCNAM
SC_TOK          = 4             ; the tokenizer's TOKBASE, TOKBASE_TOKEN
SC_LIST         = 5             ; list_line's lst_ta, LSTATE
SC_LOC          = 6             ; LOC, LOF
SC_FTELL        = 7             ; OPEN's f_tell
SC_GETPUT       = 8             ; GET and PUT, the file form
SC_FILES        = 9             ; FILES, KILL, NAME: fs_, but fs_desc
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
; The graphics' (gset.inc, a mode's drawing code; gfx.asm SCREEN).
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
SC_FSD          = 83            ; a file's name: fs_desc, fs_desch
SC_IDS          = 96            ; (room for more)
.macro scr_row first, count
        .assert (first) >= scr_run and (first) + ((count) & $7F) <= scr_end and ((count) & $7F) > 0, "scr_: a row outside the scratch run"
        uint8([(first) - scr_run, count])
.end
.macro scr_rows who, *rows
        .assert len(rows) in (2, 4, 6), "scr_: one to three rows, each first, count"
        uint8([who, len(rows) // 2])
.for first, count in zip(rows[::2], rows[1::2]) ; two at a time
        scr_row first, count
.end
.end
.macro scr_take who, *rows
        jsr     scr_tk
        scr_rows who, *rows
.end
.macro scr_hold who, *rows
        jsr     scr_hd
        scr_rows who, *rows
.end
.macro scr_drop who, *rows
        jsr     scr_dr
        scr_rows who, *rows
.end
.macro scr_sweep who, *rows
        jsr     scr_sw
        scr_rows who, *rows
.end
.macro scr_wrap who, *rows
        scr_take who, *rows
        jsr     routine
        scr_drop who, *rows
        rts
routine:
.end
.macro scr_tail to, who, *rows
        jsr     to
        scr_drop who, *rows
        rts
.end
.macro scr_all
        jsr     scr_al
.end
.macro scr_evl
        jsr     scr_ev
.end
.macro scr_mrin
        inc     sck_mr
.end
.macro scr_mrout
        dec     sck_mr
.end
.macro scr_kill first, count
        jsr     scr_kl
        scr_rows 0, first, count
.end
.macro scr_hide first, count
        jsr     scr_hi
        scr_rows 0, first, count
.end
.macro scr_show first, count
        jsr     scr_sh
        scr_rows 0, first, count
.end
.else
.for name in ("take", "hold", "drop", "sweep", "wrap", "all", "evl", "mrin", "mrout", "kill", "hide", "show")
.macro scr_{name} *nothing
.end
.end
.macro scr_tail to, who, *rows
        jmp     to
.end
.end

; PAGER_ARM — the --More-- pager armed, at LIST's and FILES's start
; (pager.asm), inline: each is an overlay (overlay.asm), and each group holds
; its own copy. It checks the gates; when they pass it takes the height
; read at start-up (tty_height), less a row for the prompt, as
; more_height and the row budget; a more_height that is not 0 turns the
; pager on (out_col, print.asm). The gates:
;   - direct mode only (CURLIN is 65535). LIST from inside a
;     running program keeps upstream's straight-through behavior.
;   - out_fd == tty_fd (not SAVE or LIST to a file: no --More--
;     bytes should land in saved files).
; A, X and Y changed.
.macro PAGER_ARM
        stz     more_height             ; default = disarmed
        jsr     ev_typed                ; (events.asm)
        bne     done
        jsr     out_isterm               ; (console.asm)
        bne     done
        lda     tty_height
        dec     a                       ; one row for the prompt
        sta     more_height             ; the pager is on
        sta     more_rows_left
done:
.end

; ansi — a RIA colour (vga.rst, Colors and Palettes: RGB555 and an alpha
; bit) from red, green and blue 0 to 255, opaque when op is 1 (gset.inc's
; palettes).
def ansi(red, green, blue, op):
    return ((blue >> 3) << 11) | ((green >> 3) << 6) | (op << 5) | (red >> 3)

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

statements = []                 ; each a (name, address)
syntax_words = []               ; names
functions = []                  ; as the statements

; Stop the build if a shorter keyword that begins this one comes before
; it in the list (it would always match first), or if it is there twice.
kw_seen = []

def kw_order(key):
    for name in kw_seen:
        if key == name:
            error(f"keyword {key} is in the list twice")
        elif key.startswith(name):
            error(f"keyword {key} would never match: {name} comes before it")
    kw_seen.append(key)

; a statement: one-byte token and an address (RTS style)
.macro keyword_rts key, vec, token=None
        .assert not syntax_words and not functions, "statements come before the syntax words and functions"
        kw_order key
.if token is not None
{token} = $80 + len(statements)
.end
    statements.append((key, vec))
.end

; a syntax word or operator: one-byte token, no address
.macro keyword key, token=None
        .assert not functions, "syntax words come before the functions"
        kw_order key
.if token is not None
{token} = $80 + len(statements) + len(syntax_words)
.end
    syntax_words.append(key)
.end

; a function: $FF and a token byte, address in UNFNC
.macro keyword_fn key, vec, token=None
        kw_order key
.if token is not None
{token} = $80 + len(functions)
.end
    functions.append((key, vec))
.end

; Error messages. A message's entry is its error number, the GW-BASIC
; number, then its words and a 0; another 0 (an entry with no words) ends
; the table. A number with no entry prints as "Unprintable error", as in
; GW-BASIC.
; define_error takes the words in two parts: the first, and the " error"
; that ends some of them (blank when there is none, e.g. "NEXT without
; FOR"). Each dialect's table holds its words exactly as err_words
; (program.asm) prints them, so nothing is converted at run time:
; dialect 5 gets both parts joined ("Syntax error"); dialect 4 gets the
; first part in upper case ("SYNTAX"), and the error printer
; (err_line and err_words) prints "?" before it and " ERROR" after it,
; for every entry.
; The table: each entry's words, in order of number; where the numbers
; skip, a byte before the entry holds $7F + how many are skipped (bit 7
; set). It is in XRAM (segment XERR, the asset dialect-<label>y, which
; INIT reads), so its words are kept whole.
error_words = {}                ; by number

.macro define_error code, num, msg, tail=""
        .assert max(error_words, default=0) < num < $80, "error numbers rise, 1..127"
        .assert " " <= min(msg + tail) and max(msg + tail) < "\x7F", "error words: a character from ' ' to $7E"
{code} = num
    error_words[num] = msg.upper() if DIALECT == 4 else msg + tail
.end

def error_table():
    table = []
    last = 0
    for num, words in error_words.items():
        skipped = num - last - 1
        if skipped:
            table.append(0x7F + skipped)
        table += [words, 0]
        last = num
    return table + [0]

; ----------------------------------------------------------------------------
; The lookups of the paged working memory (paging.asm). In: A = a 64 KB page.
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
        bne     hit
        jsr     pg_miss
hit:    sta     PGUSED,x
.end

.macro MAPW
        tax
        lda     PG2FR,x
        bne     hit
        jsr     pg_miss
hit:    sta     PGUSED,x
        sta     PGSTATE,x
.end

; FP_MAPW — MAPW for the 64 KB address of a value or a string descriptor
; whose page is A (paging.asm pg_vw, inline): a page below 2 is zero page
; or the stack, left as it is. A = the frame (or the page); X changed;
; Y kept.
.macro FP_MAPW
        cmp     #2
        bcc     done
        MAPW
done:
.end

; TXT_SET — txt_set inline (text.asm): TXTPTR = the 64 KB text address A
; (low), Y (page), txt_pg's lookup only when Y is not TXTPG. A changed;
; X and Y kept; the flags as either way leaves them.
.macro TXT_SET
        sta     TXTPTR
        cpy     TXTPG
        beq     done
        jsr     txt_pg
done:
.end

; SCN_INY — the next byte of a scan in SCN (text.asm): iny, and on a page's
; end SCN goes to the next page (scn_next), Y 0. SCN_INYW: the same in a
; scan that writes (scn_nextw). A, X and Y as iny leaves them; Z=0 only
; when Y is not 0 (do not branch on the flags after it).
.macro SCN_INY
        iny
        bne     done
        jsr     scn_next
done:
.end

.macro SCN_INYW
        iny
        bne     done
        jsr     scn_nextw
done:
.end

; CHKMEM words, full — Out of memory (a jump to full) unless the stack has
; room for that many words and SPACE_FOR_GOSUB bytes over. X changed; C=1.
; ----------------------------------------------------------------------------
.macro CHKMEM words, full=MEMERR
        tsx
        cpx     #2*(words) + SPACE_FOR_GOSUB + 2
        jcc     full
.end
