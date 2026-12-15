; ----------------------------------------------------------------------------
; BASIC's RAM, in address order: zero page; the 6502 stack; INBUF, KBUF
; and the five paging tables at $0200-$08FF; the pager's frames from
; SPFREE ($0900); FRAMES ($0A00) up to the image; and the cold
; variables at the top of
; the image (BUFFERS). A few RAM variables sit in the code beside their
; routines (file.s's tables, numout.s's FOUTBUF, float.s's num_u and the
; like).
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; ZERO PAGE
;
; $00 up to $E6 is ours (the ZP memory area in dialect.cfg); CHRGET runs at
; $E7-$FF (chrget.s). The loader and the OS use no zero page. Nothing
; outside BASIC reads or patches any of it: there are no vectors here for
; machine code to change (decision: this BASIC is not mixed with machine
; code), so what lives here is only what pays for itself.
;
; A variable here costs 1 byte less per reference than one in plain RAM,
; and a cycle less per plain access (lda, sta, inc, bit and the like;
; an indexed load costs the same either way). So zero page holds what
; the speed benchmark (/home/rumble/scratch/opt/speed) runs most, then
; what the most instructions name; the rest is in BUFFERS (the end of
; this file). In order of what it buys: the maths' work areas (FAC, ARG,
; RESULT, DRES and the arithmetic's scratch); the interpreter's main
; loop (TXTPTR in CHRGET, CURLIN, SAVTXT, SAVSTK), variable lookup
; (VARNAM, VARPNT, VARTAB, VAREND, lowtr_pg, SUBFLG), FOR/NEXT and GOSUB (FORPNT,
; next_txt, for_first), the expression evaluator (LASTOP, CPRTYP,
; CPRMASK, ARGTYP); PRINT's and numout.s's busiest; then use count.
;
; One layout for every build (decision, batch G): the same variables
; are here in 4S, 4D, 5S and 5D; one that only a build's own code has
; (the D builds' DRES and o1_cur, the S builds' mul_top, dialect 5's
; ovf_mode, next_txt and for_first) is only in that build. 5D's is
; full (to $E6); the other builds have bytes free. The last bytes went
; to the paging's and the walks' busiest (the pins, PTRGET's var_end,
; the block moves' counts, dsc_walk's page, bp_dl, rg_k). Before
; adding a variable here, move a colder one out to BUFFERS (or share a
; union): what the benchmark never runs and few instructions name is
; out there already.
;
; What must stay in zero page, whatever its use count:
; - anything used as a pointer, (zp),y or (zp): LINNUM, INDEX, DEST,
;   FRESPC, INPTR, FORPNT, FNCNAM/TOKBASE, DSCPTR, HIGHDS, HIGHTR, LOWTR,
;   FAC_LAST-1, ARG_LAST-1, STRNG1, STRNG2, fn_p, val_end, rb_ptr, TXTPTR.
; - anything whose address is passed in X as a one-byte pointer (0,x):
;   LINNUM (misc1.s, tabcomp.s), INDEX, DEST, RESULT (eval.s iabs), FAC
;   and ARG (float.s SHIFT_RIGHT, double.s dload), TEMPST (string.s).
; - the string temporaries TEMPST and FN's fn_sdsc: a descriptor's address
;   is kept as one byte with a high byte of 0 (TEMPPT, LASTPT, FAC_LAST-1
;   with FAC_LAST = 0, FORPNT+1 = 0 in misc2.s FN).
; A variable moved out must have no instruction in a mode only zero page
; has ((zp),y, (zp), stx zp,y, sty zp,x): the assembler stops on one.
;
; The order matters in the blocks marked "IN THIS ORDER"; each says why.
; Elsewhere a variable may move freely. Several bytes have two or more
; users at different times (unions); each union says who and when.
; ----------------------------------------------------------------------------

.zeropage

; RNDSEED: RND's state, GW-BASIC's 24-bit X (rnd.s), 3 bytes. Kept at
; $00: PEEK(0) and POKE 0 reach it.
RNDSEED:       .res 3
; LINNUM: a line number or a 16-bit argument (GETADR, LINGET), and a
; pointer ((LINNUM): WAIT, PEEK and POKE). Its address
; goes in X to the line-number readers (misc1.s, tabcomp.s: ldx #LINNUM).
LINNUM:        .res 2
; CHARAC, ENDCHR: the two characters that end a string being scanned
; (STRLIT, DATA and REM skipping, file.s INPUT #).
CHARAC:        .res 1
ENDCHR:        .res 1
; EOLPNTR: a union. The cruncher's place in the line; DIM and a
; subscript's count of dimensions (array.s); eval.s's integer operators
; (the P of AND/OR/XOR, eval.s 952-961). Never live across each other.
EOLPNTR:       .res 1
DIMFLG:        .res 1
; VALTYP: the expression's type ($FF string, 0 single, VT_INT, VT_DBL);
; VALTYP+1: PTRGET's variable type ($80 integer, VN_DBL, 0 single).
VALTYP:        .res 2
DATAFLG:       .res 1
SUBFLG:        .res 1
; Z14: bit 7 set: OUTDO prints nothing (print.s); RESTART's lsr clears it.
Z14:           .res 1
CURDVC:        .res 1           ; $FF: no PRINT # under way (file.s)
POSX:          .res 1
; The string temporaries, IN THIS ORDER only in that TEMPPT and LASTPT
; hold addresses inside TEMPST: TEMPPT the next free descriptor (TEMPST
; to TEMPST+3*NUMTMP, PUTNEW), LASTPT the last one made; LASTPT+1 is
; always 0 (a zero-page address). Descriptors are reached as 0,x.
TEMPPT:        .res 1
LASTPT:        .res 2
TEMPST:        .res 3*NUMTMP
; INDEX, DEST: pointers ((INDEX),y everywhere) and 16-bit scratch; eval.s
; passes their addresses in X (iabs, the integer \ and *).
INDEX:         .res 2
DEST:          .res 2
; RESULT: the S builds' FMULX and FDIVX product or quotient mantissa (3
; bytes; the D builds use DRES), eval.s's integer product (4 bytes) and
; remainder, array.s's subscript size.
; SHIFT_RIGHT1 shifts RESULT..RESULT+2 as 1,x..3,x with X = RESULT-1, so
; the byte before RESULT is the "exponent" slot of that call: never
; written by it (SHIFT_RIGHT touches 1,x to 3,x only).
RESULT:        .res BYTES_FP
RESULT_LAST  = RESULT + BYTES_FP-1
; Memory map pointers, 64 KB addresses (the regions: region.s), IN THIS
; ORDER (rg_mv adds to their high bytes by index). VARTAB:
; the simple variables' first page (its low byte is 0; the 32 bucket
; heads first: var.s); VAREND: the end of the simple variables; STREND:
; the end of the arrays. String space (string.s GETSPA, gc.s): sp_hint,
; the page a new string is tried in first, always a string page;
; sp_bound, a bound on the free bytes (SPFREE) of every page above it.
; FRESPC: the place GETSPA gave last, where str_copy copies to.
VARTAB:        .res 2
VAREND:        .res 2
STREND:        .res 2
.assert VAREND = VARTAB+2 && STREND = VARTAB+4, error, "rg_mv: VARTAB, VAREND, STREND out of order"
sp_hint:       .res 1
sp_bound:      .res 1
FRESPC:        .res 2
CURLIN:        .res 2
INPTR:         .res 2           ; INPUT and READ: the reply or DATA
VARNAM:        .res 2           ; a pointer to the name PTRGET read (var.s,
                                ; name_scan; dialect 4: NAMBUF, always)
FORPNT:        .res 2
CPRTYP:        .res 1
; TEMP3: a union. FNCNAM: FN's value pointer (misc2.s); TOKBASE: the
; tokenizer's keyword name (program.s); lst_ta: dialect 5's LIST, the
; class of the item before (program.s list_line). FN runs inside
; FRMEVL; the tokenizer (PARSE_INPUT_LINE) and LIST run no FN, and
; LIST's numbers go through FOUT and FIN, which touch neither. LIST never runs
; inside the tokenizer (kbuf_fits lists the line once it is crunched).
FNCNAM:
TEMP3:         .res 2
TOKBASE      = TEMP3
lst_ta       = TEMP3
DSCPTR:        .res 2
ARGEXTENSION:  .res 1
; TEMP1 to EXPSGN: rg_room (region.s) may merge the string pages (gc.s
; sp_merge), which writes none of them: its callers hold HIGHDS, HIGHTR
; and LOWTR.
; TEMP1: a union. inbuf_off: chrout_buf's INBUF write offset (tab
; completion, extra.s); LOAD's per-line counter (loadsave.s, init.s,
; typed.s), live only while getln_vec is lsav_load_chrin, where tab
; completion can't run. FOUT touches no TEMPs, so LIST's numbers inside
; tab completion can't clobber inbuf_off; line insertion between LOADed
; lines uses HIGHDS/HIGHTR, not TEMP1.
TEMP1:         .res 1
inbuf_off    = TEMP1
HIGHDS:        .res 2           ; mv_up's block move: destination top,
HIGHTR:        .res 2           ; and source top (text.s)
; TEMP2: a union. TOKBASE_TOKEN: the tokenizer's list, $00 or $FF;
; LSTATE: LIST's state, tokens, DATA, string or remark (both program.s,
; never at once).
TEMP2:         .res 1
TOKBASE_TOKEN = TEMP2
LSTATE       = TEMP2
; INDX, EXPSGN: FIN's digits after the point and its exponent's sign
; (the exponent is fin_e, below); INDX is also array.s's dimension
; counter. LOWTR, a pointer
; (FNDLIN, LIST, mv_up, array.s), is LOWTRX and EXPSGN: FIN writes
; EXPSGN, which is LOWTR's high byte, so whoever holds LOWTR across FIN
; saves it (numout.s's LIST pushes LOWTRX and LOWTRX+1).
INDX:          .res 1
LOWTR:
LOWTRX:        .res 1
EXPSGN:        .res 1
; FAC to STRNG2, IN THIS ORDER:
; - FAC: the exponent, then the mantissa, FAC+1 to FAC+3 (the D builds:
;   to FAC+7 through FACLO). FACSIGN is exactly BYTES_VAL past FAC:
;   double.s dload stores the sign at BYTES_DBL,x with X = FAC or ARG,
;   and its @zero loop clears FAC..FAC+7 and then FACSIGN.
; - ARG mirrors FAC (ARGSIGN BYTES_VAL past ARG), so FAC and ARG are one
;   layout reached through X (FADD2, SHIFT_RIGHT, dload); COPY_ARG_TO_FAC
;   copies ARG-1+X to FAC-1+X; mathfn.s copies ARG..ARGSIGN and
;   FAC..FACSIGN as blocks (pw_x, g_sv).
; - FACSIGN, SERLEN, SHIFTSIGNEXT sit between them: SERLEN is a union,
;   FIN's sign ($FF minus) and the series' term count (mathfn.s).
; - STRNG1 is a union: a string pointer (string.s) or SGNCPR (FAC's and
;   ARG's signs XORed, bit 7) in its first byte and FACEXTENSION (FAC's
;   rounding byte) in its second, during arithmetic. g_sv saves
;   FACEXTENSION with FAC, as the byte after FACSIGN's copy.
FAC:           .res BYTES_FP
FAC_LAST     = FAC + BYTES_FP-1
.if DOUBLES
FACLO:         .res BYTES_DBL-BYTES_FP  ; a double's low mantissa bytes:
                                        ; FAC+1 to FAC+7 is its mantissa
.endif
FACSIGN:       .res 1
SERLEN:        .res 1
SHIFTSIGNEXT:  .res 1
ARG:           .res BYTES_FP
ARG_LAST     = ARG + BYTES_FP-1
.if DOUBLES
ARGLO:         .res BYTES_DBL-BYTES_FP
.endif
ARGSIGN:       .res 1
STRNG1:        .res 2
SGNCPR       = STRNG1
FACEXTENSION = STRNG1+1
STRNG2:        .res 2
fp_sticky:     .res 1   ; not 0: bits fell off below FACEXTENSION in the
                        ; arithmetic now under way (float.s, ROUND_FAC)

ARGTYP:        .res 1   ; the left operand's VALTYP, with ARG (eval.s)
.if DOUBLES
DRES:          .res BYTES_DBL-1 ; a product or quotient's mantissa
                                ; (double.s, both sizes)
fp_l:          .res 1   ; the mantissa bytes of the arithmetic under way:
                        ; 3 single, 7 double (double.s; every entry sets it)
.endif

; The interpreter's busiest, moved in from plain RAM (batch G).
VARPNT:        .res 2   ; PTRGET: the variable found or made (64 KB)
lowtr_pg:      .res 1   ; LOWTR's page in the 64 KB, when LOWTR is a RAM
                        ; pointer to a variable or an array: LOWTR+1 is
                        ; then that page's frame (var.s, array.s)
LASTOP:        .res 2   ; FRMEVL: the pending operator (eval.s)
CPRMASK:       .res 1   ; the relation's mask (eval.s)
trcflg:        .res 1   ; bit 7: TRON's trace is on
; Program text in the 64 KB (text.s). TXTPG: the page TXTPTR (CHRGET's
; cursor, a RAM address) is in; TXTPTR+1 is always that page's frame.
; SCN: a RAM pointer for a scan of the text or a walk over line headers,
; (SCN),Y: its low byte is always 0 (set once, at INIT; nothing else
; writes it; the test build checks it in pg_miss), so Y is the place in
; the page; its high byte a frame; SCNPG: that frame's page.
TXTPG:         .res 1
SCN:           .res 2
SCNPG:         .res 1
.if DIALECT = 5
next_txt:      .res 2   ; NEXT's place (eval.s; flow1.s FOR's first pass)
.endif
; PRINT's: the output's width (out_width) and the terminal's
; (init.s COLD_START reads it at every start).
pr_width:      .res 1

tty_fd:        .res 1   ; fd for RP6502 tty: device
out_fd:        .res 1   ; current output fd; tty_fd by default
lsav_fd:       .res 1   ; SAVE/LOAD active fd
; getln_vec (LOWBSS) and chrout_vec are changed by BASIC itself (LOAD,
; tab completion, the LIST pager), so they stay vectors.
chrout_vec:    .res 2   ; CHROUT dispatch target: chrout_fd (default), chrout_buf
                        ; (tab completion), or chrout_pager (LIST --More-- hook).

; Error trapping (ON ERROR GOTO, RESUME, ERR, ERL), as GW-BASIC keeps it.
SAVTXT:        .res 2   ; TXTPTR at the start of the statement running now
SAVSTK:        .res 1   ; SP at the start of that statement: a trapped
                        ; error unwinds to it, so FOR and GOSUB survive
ONEFLG:        .res 1   ; bit 7 set while a trap's handler runs
fn_p:          .res 2   ; FN calls (misc2.s): the definition's text,
fn_cur:        .res 1   ; the running call's parameters: how many
; fn_sdsc: a string argument's descriptor, made its own. Must stay in
; zero page: misc2.s points FORPNT at it with lda #<fn_sdsc / stz
; FORPNT+1, a high byte of 0.
fn_sdsc:       .res 3
val_end:       .res 2   ; the byte VAL zeroed after its string, high
                        ; byte 0 = none: an error puts it back (val_byte)
rb_ptr:        .res 2   ; a random file's record buffer, for PRINT #,
                        ; WRITE #, INPUT # and LINE INPUT # on it (file.s)
.if DIALECT = 5
ovf_mode:      .res 1   ; overflow messages: 0 print every one; 1 print
                        ; one, then 2: print no more (GW-BASIC's FLGOVC)
.endif

; ----------------------------------------------------------------------------
; Busy scratch moved in from plain RAM. Each is used by one routine or
; family at a time; their comments are where they were.
; ----------------------------------------------------------------------------

; FIN's (float.s), IN THIS ORDER from fin_type to fin_e: FIN0 clears
; fin_type..o1_fin0_end-1 in one loop. ts_n to ts_t are the conversions'
; (float.s ten_scale, nb_x10, nb_fac): FIN's, and numout.s's while it
; makes a number's digits (FOUT runs no FIN, and LIST's read-back FIN
; runs after the digits are made). nb, N's digits, is num_u (float.s).
fin_type:       .res    1
fin_dbl:        .res    1       ; VT_DBL: make a double
fin_nd:         .res    1       ; N's digits, from the first that is not 0
fin_drop:       .res    1       ; digits past MAXDIG before the point
fin_e:          .res    2       ; the exponent typed, then E (fin_cvt)
nb_l:           .res    1       ; nb's bytes in use (N's; numout's NB)
o1_fin0_end:
ts_n:           .res    1       ; ten_scale: the power of ten left
ts_k:           .res    1       ; the power this step
ts_j:           .res    1       ; no_scale: nb's bytes the digits use
ts_c:           .res    1       ; a count; nb_x10's carry
ts_mb:          .res    1       ; the mantissa bytes: 3, or a double's 7
ts_lo:          .res    1       ; bit 7: the extension byte was divided
ts_x:           .res    1       ; not 0: a step cut something off
ts_h:           .res    1
ts_t:           .res    1

; numout.s's (the rest of its numbers are in num_u, float.s).
no_type:        .res    1       ; VT_DBL: the number is a double
no_mb:          .res    1       ; its mantissa bytes: 3, or a double's 7
no_n:           .res    1       ; no_r's digits, less the 0s at the end
no_rk:          .res    1       ; no_r is .ddd*10^no_rk
no_form:        .res    1       ; what num_text wrote (bit 7 E, bit 6 .)
dfo_y:          .res    1       ; FOUTBUF's last
; (no_lst, no_pd, no_want, dfo_x and dfo_k: LOWBSS)

; The paging's and the walks' busiest (from LOWBSS: ram.s's cold
; variables, gc.s's bp_dl), by use count. Set before they are read.
; PIN0..PIN2 IN THIS ORDER (pgtest.s indexes them).
PIN0:           .res 1  ; pinned frames, which the clock passes by; 0:
PIN1:           .res 1  ; none. PIN0: CHRGET's; PIN1 and PIN2: one
PIN2:           .res 1  ; primitive's two pointers (ERROR clears them)
var_end:        .res 1  ; PTRGET's name: 3 + its length (below, var_key)
mv_cnt:         .res 2  ; mv_up's and mv_down's bytes left (text.s),
mv_k:           .res 1  ; and their part's size less 1
gc_pg:          .res 1  ; dsc_walk: INDEX's page (string.s)
bp_dl:          .res 1  ; a code's low byte (gc.s, with bp_h)
rg_k:           .res 1  ; a region move: the pages it moves by (signed)
ln_h:           .res 4  ; a line's header (text.s hdr_rd, hdr_wr)
ds_pg:          .res 1  ; ent_first's walk: DEST's page, bit 7 when it is
ent_ary:        .res 1  ; among the arrays, and the simple variables' end
ds_end:         .res 2  ; (IN THIS ORDER: pgtest.s pgt_spchk)
TXTEND:         .res 2  ; the program's end: the byte after its last link
nam_at:         .res 2  ; the name's token (var.s nam_where; below, NAMBUF)

; These had the value 0 in the loaded image (they were .byte, .word or
; .res in CODE): COLD_START (init.s) clears zp_clr..zp_clr_end, so each
; still starts at 0 whenever a dialect starts.
zp_clr:
; file.s's
f_cur:          .res    1       ; the file being read or measured
f_pos:          .res    4       ; a file position, low byte first
fs_num:         .res    5       ; FILES: a number to print
.if DOUBLES
rnd_rec:        .res    4       ; the record number (REC_BYTES, file.s)
.else
rnd_rec:        .res    3
.endif
; program.s's, eval.s's and flow1.s's
.if DIALECT = 4
cr_name:        .res    1       ; bit 7: the cruncher is in a name (dialect
                                ; 5 copies a name whole: program.s)
.endif
.if DIALECT = 5
for_first:      .res    1       ; bit 7 clear while NEXT runs as FOR's
                                ; first pass (eval.s, flow1.s)
.endif
.if DOUBLES
; double.s's
dd_e:           .res    2
dd_top:         .res    1
; o1_cur: the size double.s's self-modifying arithmetic is patched for
; now (o1_len). 0 at every start (each load of the dialect),
; which is no size, so the first o1_len patches the code.
o1_cur:         .res    1
.else
; mul_top: bit 7, FMULX took FAC's exponent one less (float.s).
mul_top:        .res    1
.endif

; st_u: a union of statements' own scratch. Each group is used by one
; statement (or its own routines) while it runs and is dead when it
; ends; none of these statements runs inside another, and no function
; that an expression can call touches any of them (LOF and LOC use
; fs_num and f_pos, not this). Every group sets its bytes before it
; reads them. Offsets from st_u:
; - RENUM (typed.s): ren_cur 0-1, ren_val 2-3, ren_new 4-5.
; - PRINT USING (using.s): pu_cnt 0, pu_flags 1, pu_e 2, pu_c 3,
;   pu_end 4, pu_w 5.
; - FILES and KILL (file.s): fs_c 0, fs_dlen 1.
; - LSET, RSET and FIELD (file.s): lset_len 0.
; - INPUT # and LINE INPUT # (file.s): f_cnt 0.
; - INPUT and LINE INPUT from the console (input.s, file.s): lin_semi 1.
;   (?Redo from start, and CONT after a Break while the reply is typed,
;   run the statement again from its start, which sets it again.)
; - OPEN (file.s): f_new_mode 0, f_new_len 1-2.
; - BLOAD and BSAVE (loadsave.s): bl_len 0-1, bl_op 2.
; - match_word (file.s: OPEN's mode words, and AS in OPEN, FIELD and
;   NAME): mw_tok 3, clear on entry, dead on return. Not 0 to 2, which
;   OPEN's f_new_mode (set in the loop around match_word) and f_new_len
;   hold across its calls.
; - The record buffers' fix-up (file.s rb_free and region.s rg_step, and
;   rb_desc from string.s dsc_walk): rl_lo 0, rl_hi 1,
;   rl_d 2, rl_ep 3, rl_e 4. rb_free runs in CLOSE and wherever every
;   file closes (END, RUN, NEW, CLEAR, LOAD, a typed program line), and
;   rg_step where the program's text changes size (a line entered, CHAIN's
;   end, CLEARC), none inside the statements above.
st_u:           .res    10
ren_cur         = st_u              ; RENUM: ren_find's new number so far
ren_val         = st_u+2            ; RENUM: a line number in the text
ren_new         = st_u+4            ; RENUM: what ren_val becomes
pu_cnt          = st_u              ; characters of f$ still to scan
pu_flags        = st_u+1            ; as PUFOUT's: $40 commas, $20
                                    ; asterisks, $10 $, $08 sign + or -,
                                    ; $04 sign after, $01 E form
pu_e            = st_u+2            ; places before the point (a + included)
pu_c            = st_u+3            ; places after it, the point included
pu_end          = st_u+4            ; PRINT USING: bit 7, the list has ended
pu_w            = st_u+5            ; a string field's width (0: all)
fs_c            = st_u
fs_dlen         = st_u+1            ; FILES/KILL: the directory part
lset_len        = st_u              ; LSET/RSET: the variable's length
f_cnt           = st_u              ; bytes in the item being read
f_new_mode      = st_u              ; OPEN's mode, as given
f_new_len       = st_u+1            ; OPEN's record length, as given
lin_semi        = st_u+1            ; INPUT; and LINE INPUT; keep the cursor
mw_tok          = st_u+3            ; match_word: inside a token's name
rl_lo           = st_u              ; rb_desc: strings in the pages
rl_hi           = st_u+1            ;  rl_lo up to rl_hi (not included)
rl_d            = st_u+2            ;  move by rl_d pages; with bit 7 of
rl_ep           = st_u+3            ;  rl_e, those in page rl_ep are
rl_e            = st_u+4            ;  emptied
zp_clr_end:

; ----------------------------------------------------------------------------
; $0200-$08FF: the line buffers and the paging tables, at fixed places
; below the frames. Not in the image: COLD_START sets them up.
; ----------------------------------------------------------------------------

; LINE_MAX: the longest line, in characters: what the line editor gives
; (init.s), and what LOAD, INPUT # and LINE INPUT # read into INBUF, and
; the longest listing a program line may have (kbuf_fits, RENUM). With
; INBUF's "," before it and its 0 after it, such a line fills $0200-$02FF.
LINE_MAX        = 254

; INBUF1, INBUF: a line from the console or a file. INBUF1 ($0200) is the
; "," INPUT puts before a reply; the line is at INBUF, $0201 to $02FF:
; LINE_MAX characters and the 0 after them.
INBUF1          = $0200
INBUF           = $0201
.assert INBUF + LINE_MAX + 1 = $0300, error, "INBUF: LINE_MAX and the 0"

; INBUF holds a line only while it is read and parsed. Its users:
; - INLIN (inline.s): a line typed at the prompt, or LOAD's or MERGE's
;   line from a file (getln_vec), until the main loop has crunched it
;   into KBUF (PARSE_INPUT_LINE) or, a numbered line, put it in the
;   program; tab completion (tabcomp.s) LISTs a line into it, inside
;   INLIN. A typed line runs from KBUF, so INBUF is idle while it runs.
; - the line offer (typed.s): a line refused with Line buffer overflow,
;   or AUTO's number, waits there from the error or AUTO's
;   prompt to the next INLIN at the prompt (offer_poke). No statement
;   runs between (a trapped error drops the offer).
; - keyboard INPUT and LINE INPUT (input.s, file.s), RANDOMIZE's prompt
;   (rnd.s): the reply, while the statement reads it. INPUT parses it
;   item by item, and between items evaluates the next variable's
;   subscripts: any expression, so any function (FIN, FOUT, the maths,
;   STR$, VAL, CVI, EOF, LOC, LOF...) may run then, and none may write
;   INBUF.
; - INPUT # and LINE INPUT # (file.s scratch_setup): an item, from
;   in_item or in_line to in_assign (FIN, or a new string). Subscripts
;   are evaluated before the item is read.
; - init.s: the command line, at start-up (read into INBUF1's page).
; So a variable may live in INBUF only when it is set and read inside
; one statement that reads no line into INBUF (none of those above), and
; that no function sets: no expression can then reach it while a line
; is there, and no line is there while it is in use. The ones here
; (in_u) are such statements' own; each is set in its statement before
; it is read, so they need no start value. They do not overlap each
; other (OPEN uses fs_desc to fs_ptr and match_word's mw_want; FIELD
; mw_want and fld_used; GET and PUT f_rnd, rnd_put and rnd_eof).
; Anything that runs between statements (an error, Break)
; leaves them dead.
; ----------------------------------------------------------------------------
in_u            = INBUF
; PRINT USING (using.s)
pu_desc         = in_u              ; f$'s descriptor, 2
pu_len          = pu_desc+2         ; LEN(f$)
pu_crlf         = pu_len+1          ; bit 7: a new line when done
pu_any          = pu_crlf+1         ; a value printed in this pass
pu_plus         = pu_any+1          ; a + waits: printed unless a number
                                    ; follows
pu_ch           = pu_plus+1
; RENUM (typed.s)
ren_inc         = pu_ch+1           ; the increment, 2
ren_lnum        = ren_inc+2         ; the line it is in, as it was, 2
ren_p1          = ren_lnum+2        ; ren_next_lc: the bytes before
ren_p2          = ren_p1+1
ren_p3          = ren_p2+1
ren_tm          = ren_p3+1          ; bit 7: in ON TIMER's statement
ren_end         = ren_tm+1          ; (ren_nn and ren_mm beside AUTO's
                                    ; words: typed.s o4_words)
; PRINT (print.s)
pr_comma        = ren_end           ; the last comma column (out_width)
; OPEN, FIELD, NAME (file.s): OPEN's file number; match_word's letter
f_new_num       = pr_comma+1
mw_want         = f_new_num+1
; FIELD, LSET, RSET, GET, PUT (file.s)
f_rnd           = mw_want+1         ; the file of FIELD, GET or PUT
fld_used        = f_rnd+1           ; FIELD: bytes given out so far
lset_flag       = fld_used+1        ; bit 7: LSET, else RSET
lset_pad        = lset_flag+1       ; spaces to add
rnd_put         = lset_pad+1        ; bit 7: PUT, else GET
rnd_eof         = rnd_put+1         ; GET: bit 7 when EOF is to be true
; FOR's look for its NEXT (flow1.s, dialect 5) and WHILE's for its WEND
; (both dialects)
for_val         = rnd_eof+1         ; the start value, BYTES_FP
for_end         = for_val+BYTES_FP  ; the FOR statement's end, 2
for_lin         = for_end+2         ; the line the look is in, 2
for_depth       = for_lin+2         ; the FORs it has open
for_typ         = for_depth+1       ; bit 7: FOR's or NEXT's variable is
                                    ; an integer (flow1.s for_lim, eval.s)
; FILES, KILL, NAME, CHDIR, MKDIR, RMDIR and OPEN's name (file.s). IN
; THIS ORDER: fs_len, fs_ptr and fs_len2, fs_ptr2, 3 bytes each (fs_swap
; swaps them as fs_len,x and fs_len2,x).
fs_desc         = for_typ+1         ; a name's string descriptor, 2
fs_len          = fs_desc+2         ; a name: its length and text (2)
fs_ptr          = fs_len+1
fs_len2         = fs_ptr+2          ; NAME's new name, the same
fs_ptr2         = fs_len2+1
fs_nlen         = fs_ptr2+2         ; the entry's name length
fs_attr         = fs_nlen+1         ; the entry's attributes
fs_found        = fs_attr+1         ; entries matched
fs_spec         = fs_found+1        ; bit 7: there is a spec
fs_tmp          = fs_spec+1         ; 5
fs_unit         = fs_tmp+5          ; 0 K, 1 M, 2 G
fs_tenth        = fs_unit+1
fs_olen         = fs_tenth+1        ; the current directory's length
fs_ylen         = fs_olen+1         ; the named drive's folder's
fs_w            = fs_ylen+1
fs_ok           = fs_w+1
fs_neg          = fs_ok+1
fs_nm           = fs_neg+1          ; a name's most characters
fs_lp           = fs_nm+1
fs_cnt          = fs_lp+1
fs_star         = fs_cnt+1          ; fs_match's
fs_starn        = fs_star+1
fs_ch           = fs_starn+1
; DATE$= and TIME$= (timer.s): the text left, a number read, the values
; (clk_v-1 takes TIME$'s hundredths), and the struct tm.
clk_len         = fs_ch+1
clk_acc         = clk_len+1         ; 2
clk_hund        = clk_acc+2
clk_v           = clk_hund+1        ; 3
clk_tm          = clk_v+3           ; 18
; CHAIN (chain.s), until it starts reading the file.
chn_mode        = clk_tm+18         ; 1 CHAIN, $81 CHAIN MERGE
chn_all         = chn_mode+1        ; bit 7: ALL
chn_del         = chn_all+1         ; bit 7: DELETE
chn_ph          = chn_del+1         ; bit 7: the scan's second pass
chn_dl          = chn_ph+1          ; DELETE's LOWTR and HIGHTR, 2 each
chn_dh          = chn_dl+2
chn_ae          = chn_dh+2          ; an array's end, 2 (64 KB)
chn_t           = chn_ae+2
; ERASE (var.s) and CHAIN's COMMON: the arrays laid out again (region.s
; ary_pack): an array's place, the next one's, the one dropped (ERASE),
; the way (bit 7: COMMON's marks), an array's own bytes, the arrays'
; old end, and (dialect 5) an array's var_end.
pk_src          = chn_t+1           ; 2 each
pk_nx           = pk_src+2
pk_drop         = pk_nx+2
pk_mode         = pk_drop+2
pk_own          = pk_mode+1
pk_end          = pk_own+2
pk_ve           = pk_end+2
in_u_end        = pk_ve+1
.assert in_u_end <= INBUF + LINE_MAX + 1, error, "in_u: more than INBUF"

; KBUF: a typed line without a number, crunched, as it runs (program.s).
; The ":" where its first statement starts is at KBUF-1 ($0300); the
; crunched line is from KBUF ($0301) on: at most 250 bytes, then its 0
; (crunch_put) and the two 0s after it (PARSE_INPUT_LINE), up to KBUF+252.
KBUF            = $0301
.assert KBUF + 252 < PG2FR, error, "KBUF: past its page"

; INBUF1's and KBUF-1's pages in the 64 KB, kept in frames $02 and $03
; (paging.s): a text address in INBUF is (offset, PG_INBUF), one in KBUF
; (offset, PG_KBUF). So INBUF1 is the 64 KB address $0000, KBUF-1 $0100.
PG_INBUF        = 0
PG_KBUF         = 1
.assert <INBUF1 = 0 .and <(KBUF-1) = 0, error, "INBUF1, KBUF-1: page starts"

; The paging tables, a page each (paging.s; init.s COLD_START sets them up). A
; frame is a RAM page that holds a 64 KB page; it is named by its high
; byte, never 0.
PG2FR           = $0400             ; 64 KB page -> its frame; 0: not in RAM
FR2PG           = $0500             ; frame -> its 64 KB page; for a frame
                                    ; of the clock's, 0: empty, 1: lent
PGUSED          = $0600             ; page -> not 0: used lately
PGSLOT          = $0700             ; page -> its slot in basic.tmp (the
                                    ; file offset / 256)
PGSTATE         = $0800             ; page -> 0: its slot holds it as it
                                    ; is; else the slot is stale
PG_FRESH        = $40               ; PGSTATE of a page never written (any
                                    ; value but 0 and PG_JUNK would do)
PG_JUNK         = $FF               ; PGSTATE of a string page whose old
                                    ; bytes are not wanted (gc.s): brought
                                    ; in, it is not zeroed, and it is not
                                    ; written when it leaves (till it is
                                    ; written: MAPW makes it stale)
                                    ; (frames are below $FF)
; SPFREE: a string page -> its free bytes, F (string.s GETSPA, gc.s): they
; are at its bottom, [0, F), and its strings fill F up to its top (256,
; or $FC in page $FF). 255: empty; 0: full, or locked (gc.s). An entry
; for a page below sp_lo means nothing.
SPFREE          = $0900

; FRAMES: the pager's frames start here, a page each, and run up to
; MEMTOP, the byte below HEADER (header.s). While INIT runs they stop
; below the image; then INIT's pages are frames too (init.s
; init_done).
FRAMES          = $0A00
FR_FIRST        = >FRAMES           ; the clock's first frame

; The 64 KB (paging.s, region.s). These are 64 KB addresses, not RAM.
; TXTTAB: the program's text starts here, with the 0 before the first
; line (pages 0 and 1 are INBUF's and KBUF's).
TXTTAB          = $0200
.assert <TXTTAB = 0, error, "TXTTAB: on a page boundary (string.s STRLT2)"
; FAKE_END: the fake end of program (program.s L2351, init.s
; COLD_START), ":" and three 0s, the top 4 bytes of the 64 KB. MEMSIZ:
; the strings' top, the first byte above string space: they grow down
; from below FAKE_END.
FAKE_END        = $FFFC
MEMSIZ          = FAKE_END

; ----------------------------------------------------------------------------
; Cold variables, moved out of zero page to make room: few references
; each, and none the speed benchmark runs. Plain RAM: LOWBSS, the top
; half of FR2PG ($0580-$05FF: no frame is $80 or above, header.s), and
; BUFFERS, at the top of the image (its last segment: no file bytes).
; Like zero page they hold whatever was there until BASIC sets them,
; except buf_clr..buf_clr_end, which COLD_START clears as it clears
; zp_clr (these were 0 in zero page's zp_clr, or in the image).
; LOWBSS is kept full, each byte there one less in the image: these
; up to buf_clr, var_key to nam_at, and some of gc.s's. So is GAPBSS,
; FR2PG's entries for pages 4 to 9 (gc.s's ps_old and ps_new): those
; pages are the tables and SPFREE, never frames. GAPBSS is zeroed with
; FR2PG's bottom half at start-up (init.s), before anything there is
; used.
; ----------------------------------------------------------------------------
.import __LOWBSS_SIZE__, __GAPBSS_SIZE__
.assert __LOWBSS_SIZE__ = $80, lderror, "LOWBSS is not full: move variables into it (ram.s)"
.assert __GAPBSS_SIZE__ = 6, lderror, "GAPBSS is not full: move variables into it (ram.s)"
.assert FR_FIRST > >SPFREE, error, "GAPBSS: FR2PG's entries for the tables' pages must be no frame's"
.segment "LOWBSS"
swap_fd:        .res 1  ; the OS fd of basic.tmp, the working memory
                        ; (init.s COLD_START opens it)
; The pager's (paging.s)
swap_pos:       .res 1  ; basic.tmp's position / 256, to skip a seek; 0:
                        ; not known (slot 0 is page 0's, never read or
                        ; written)
pg_lo:          .res 1  ; the clock's frames: pg_lo up to pg_hi, not
pg_hi:          .res 1  ; pg_hi itself
pg_hand:        .res 1  ; the frame the clock looked at last
pm_p:           .res 1  ; pm_rot: the two runs of pages, pm_p up to pm_q
pm_q:           .res 1  ; and pm_q up to pm_r; pm_rev's (and pg_rel's)
pm_r:           .res 1  ; place
pm_a:           .res 1
; The regions of the 64 KB (region.s; VARTAB, VAREND and STREND are in
; zero page). Pages are named by their number (a 64 KB address's
; high byte).
; (TXTEND: zero page)
TRAPPTR:        .res 2  ; ON ERROR GOTO line's address less 1 (a TXTPTR);
                        ; high byte 0 = no trap (program text is at $0900 up)
; DSCLEN: dsc_walk's step between descriptors (3, or a variable's size).
DSCLEN:         .res 1
Z52:            .res 1  ; string.s's
; IN THIS ORDER, ARYTAB to RBTAB: rg_mv adds to the page bytes as
; ARYTAB+1, +3, +5, +7, +9 (rg_need, rg_dst and rg_from fill the gaps).
ARYTAB:         .res 2  ; the first array (ARYPG's start, or past a gap)
ARYLAST:        .res 2  ; the last array (when ARYTAB is not STREND)
rg_need:        .res 1  ; rg_room's pages
ARYPG:          .res 1  ; the arrays' first page
rg_dst:         .res 1  ; rg_step's page to go to
ARYEND:         .res 1  ; the page after the arrays' last: strings and
                        ; new pages start there or above
rg_from:        .res 1  ; the first page that moves (rg_mv)
RBTAB:          .res 1  ; the record buffers' first page
rg_what:        .res 1  ; what moves with the arrays (rg_mv)
.assert ARYLAST = ARYTAB+2 && ARYPG = ARYTAB+5 && ARYEND = ARYTAB+7 && RBTAB = ARYTAB+9, error, "rg_mv: ARYTAB to RBTAB out of order"
var_made:       .res 1  ; bit 7: PTRGET made a simple variable (SWAP)
; numout.s's colder ones (the rest are in zero page)
no_lst:         .res 1  ; bit 7: LIST's digits
no_pd:          .res 1  ; PRINT's digits: 7, or 16
no_want:        .res 1  ; the digits worked out: PRINT's or LIST's, and one more
dfo_x:          .res 1  ; nb's lowest byte the digits are made in
dfo_k:          .res 1  ; the number is .ddd*10^dfo_k
tty_width:      .res 1  ; the terminal's width (init.s)
getln_vec:      .res 2  ; GETLN indirection; CHRIN by default, swapped by LOAD
el_pg:          .res 1  ; ent_link's entry's page
ap_h:           .res 1  ; ary_place: an array's header size less 1, its
ap_m:           .res 1  ; element size less 1, and a sum
ap_t:           .res 1
ap_s:           .res 2  ; MAKE_NEW_ARRAY: the new array, and its end
ap_e:           .res 2
; Strings in the 64 KB (string.s). sb_n: the place in a string read by
; str_byte where its second page starts ($FF: it has none). sc_a, sc_b,
; sc_n, sc_k: str_cmp's two strings, the bytes left and its part's size
; less 1. ss_len: the string's length for LEFT$, RIGHT$, MID$ and CAT.
; in_p: INSTR's place in X$. sl_n: STRLT2's place where its text leaves
; its first page. cv_k: file.s mk_copy's place in cv_num. cp_n, cp_ram:
; str_copy's count, and bit 7 for a source in plain RAM.
sb_n:           .res 1
sc_a:           .res 2
sc_b:           .res 2
sc_n:           .res 1
sc_k:           .res 1
ss_len:         .res 1
in_p:           .res 1
sl_n:           .res 1
cv_k:           .res 1
cp_n:           .res 1
cp_ram:         .res 1
.if PAGER_TEST
.segment "BUFFERS"              ; (no room in LOWBSS)
; The test build's (pgtest.s): PGT's operation and arguments, its answer,
; the clock range a sandbox saved, and counts of the pager's seeks, reads
; and writes of basic.tmp (they wrap). COLD_START zeroes pgt_lo to pgt_nofit.
pgt_op:         .res 1
pgt_a:          .res 3
pgt_res:        .res 1
pgt_lo:         .res 1  ; 0: no sandbox
pgt_hi:         .res 1
pgt_seeks:      .res 1
pgt_reads:      .res 1
pgt_writes:     .res 1
pgt_mg:         .res 2  ; merges run (gc.s sp_merge), wrapping
pgt_sd:         .res 2  ; slides (gc.s sf_slide), wrapping
pgt_cross:      .res 1  ; bit 7: ln_ram copies every line that crosses
pgt_nofit:      .res 1  ; bit 7: a merge's moves find no page with room
pgt_bits:       .res 4  ; pgt_spchk's: where it found a fault
.segment "LOWBSS"
.endif
input_fin_sp:   .res 1  ; INPUT's SP while FIN parses a reply, so OVERFLOW
                        ; can unwind to ?REDO FROM START; 0 = not armed
auto_run:       .res 1  ; cold-boot auto-load + RUN state machine
                        ;   0   = idle (normal LOAD)
                        ;   1   = auto-load mode (file read in progress)
                        ;   2..5 = post-EOF emitting "RUN\r" through
                        ;          INLIN (the 'R' from the EOF path)
ERRNUM:         .res 1  ; ERR
ERRLIN:         .res 2  ; ERL; $FFFF for a direct statement
more_rows_left: .res 1  ; LIST pager: rows of headroom before next --More--
; Program text's (text.s): a line's header (hdr_rd, hdr_wr), and
; ln_ram's line: its address and its length (bnc_w and bnc_fr are
; below, in buf_clr).
bnc_at:         .res 2
bnc_len:        .res 1
lst_at:         .res 2      ; LIST's line (program.s L25A6X)
; Line pointers (defines.s PTRCON): the code linget_con read and its 64
; KB place (misc1.s; lc_wr's place for ptr_off too, program.s), and bit
; 7 of ptr_flg: a pointer may be in the program.
lc_tok:         .res 1
lc_at:          .res 2
ptr_flg:        .res 1
ren_at          = lst_at    ; RENUM's (typed.s), which runs no LIST
cst_b:          .res BYTES_VAL ; a constant's bytes, copied when they
                            ; cross a page (eval.s CONST_EL)
INPUTFLG:       .res 1  ; $00 INPUT, $98 READ (input.s)
Z8C:            .res 2  ; INPUT/READ: where the reply is (input.s)
DATPTR:         .res 2  ; READ's place in the DATA
con_fd:         .res 1  ; fd for RP6502 con: device
in_fd:          .res 1  ; current input fd; tty_fd by default
more_height:    .res 1  ; LIST pager: terminal rows
more_width:     .res 1  ; LIST pager: terminal cols
FNSTK:          .res 1  ; every FN entry on the stack, linked, newest
                        ; first, 0 = none: dsc_walk's roots
more_col:       .res 1  ; LIST pager: tracked column 0..more_width
ERRTXT:         .res 2  ; SAVTXT of the statement that failed, for RESUME
fn_c:           .res 2  ; FN calls (misc2.s): the caller's text,
fn_a:           .res 2  ; a parameter's name,
fn_n:           .res 1  ; the arguments counted,
fn_blk:         .res 1  ; and where the running call's first is (SP-1)
val_byte:       .res 1  ; the byte VAL zeroed (val_end)
OLDLIN:         .res 2  ; CONT's line and text
OLDTEXT:        .res 2
pw_sp:          .res 1  ; X^Y: the SP OVERFLOW unwinds to (pw_arm, an
                        ; overflow part-way is not the answer); 0 = not armed
.segment "BUFFERS"
buf_clr:
bnc_w:          .res 1  ; ln_ram's line: bit 7 to be written, bit 0 a copy
bnc_fr:         .res 1  ; the frame ln_ram borrowed for a copy; 0: none
fs_fr:          .res 3  ; the frames FILES, KILL and NAME borrowed (file.s);
                        ; 0: none
txt_raw:        .res 1  ; bit 7: TXTPTR is plain RAM (text.s chr_page)
f_save:         .res 4  ; file.s: a file position kept
rnd_cnt:        .res 1  ; GET/PUT: bytes moved so far (file.s)
list_cnt:       .res 2  ; list_len's count (program.s)
crunch_sp:      .res 1  ; the stack while FIN reads for crunch_num or
                        ; num_list; 0: not (program.s)
dot:            .res 2  ; the current line, "." (typed.s)
offer_len:      .res 1  ; the text at INBUF to offer (typed.s)
timer_base:     .res 16 ; TIMER(x)'s four clocks at RUN (timer.s)
; Event trapping (events.s). ev_init clears ev_state to ev_end (CLEARC):
; every event off, with no line.
ev_state:       .res EV_N ; each event's EV_ON, EV_STOP, EV_REQ
ev_lo:          .res EV_N ; its subroutine's address less 1 (a TXTPTR),
ev_hi:          .res EV_N ; high byte 0: none
tm_set:         .res 1  ; ON TIMER: not 0 once one has been given
ev_end:
tm_n:           .res 4  ; n in ms; the ms left till the event, less 1
tm_left:        .res 4  ; (negative: due); the ms clock's low 16 bits
tm_base:        .res 2  ; when last read. Low byte first (events.s)
auto_on:        .res 1  ; AUTO: 0 off, else the mark (typed.s)
def_seg:        .res 1  ; DEF SEG: bit 7 set XRAM, 0 the 6502's memory
                        ; (misc2.s, poke.s)
.if DOUBLES
dd_n:           .res 1  ; double.s's
.endif
buf_clr_end:
; The name PTRGET (var.s) has read: VARNAM (zero page) points at it,
; laid out as an entry: its bucket at (VARNAM),2, its characters from
; (VARNAM),3. var_key: its type and length, as an entry keeps them;
; var_end: 3 + its length (the value's offset in an entry); var_kind:
; what PTRGET looks for, ORed into the first letter: 0 a variable, $20
; an array, $80 an FN name. nam_at: the name's token (var.s nam_where).
.segment "LOWBSS"
var_key:        .res 1
var_kind:       .res 1
.segment "BUFFERS"
.if DIALECT = 5
; NAMBUF: dialect 5's VARNAM points 1 byte before the name's NAMPFX, in
; the text (CHRGET's frame), or at a copy here (namecross.s, for one that
; reaches its page's end; nam_copy, ARRAY's): NAMPFX at +1, the
; bucket at +2, the letters from +3, and the byte after them (at most
; +3+NAMLEN: a name too long is a Syntax error before anything is
; written past). FLAG: NAMBUF (in BUFFERS, the image's last segment) is
; on a page above every frame's, so VARNAM's high byte alone tells a
; copy from a name in the text.
NAMBUF:         .res 3+NAMLEN+1
.else
; NAMBUF: dialect 4's name, where VARNAM always points (init.s): the
; bucket (its characters' sum) at +2, its one or two characters from +3.
NAMBUF:         .res 5
.endif

; tools/link_dialect.py reads these: the image must end at SYS_LOADER
; (system.inc) and start no lower than FRAMES; it reports the pager's
; frames, from FRAMES up to the image while INIT runs and up to MEMTOP
; (header.s) after. TXTTAB is for the test cases ({{TXTTAB}}).
.export SYS_LOADER, FRAMES, TXTTAB, MEMTOP
