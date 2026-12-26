; ----------------------------------------------------------------------------
; BASIC's RAM, in address order: zero page; the 6502 stack; INBUF, KBUF
; and the four paging tables and SPFREE at $0200-$08FF (the fifth
; table, PGSLOT, is in XRAM); the pager's frames from FRAMES ($0900) up
; to the image; and the cold
; variables at the top of
; the image (BUFFERS). A few RAM variables sit in the code beside their
; routines (file.s's tables, float.s's num_u and the like), and many are
; the operands of the instructions that read them (string.s's, gc.s's).
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; ZERO PAGE
;
; $00 up to $E6 is ours (the ZP memory area in dialect.cfg); CHRGET runs at
; $E7-$FF (chrget.s). The loader and the OS use no zero page. Nothing
; outside BASIC reads or patches any of it: there are no vectors here for
; machine code to change (this BASIC is not mixed with machine
; code), so what lives here is only what pays for itself.
;
; A variable here costs 1 byte less per reference than one in plain RAM,
; and a cycle less per plain access (lda, sta, inc, bit and the like;
; an indexed load costs the same either way). So zero page holds what
; the speed benchmark (/home/rumble/scratch/opt/speed) runs most, then
; what the most instructions name; the rest is in BUFFERS (the end of
; this file). In order of what it buys: the maths' work areas (FAC, ARG,
; fp_r and the arithmetic's scratch); the interpreter's main
; loop (TXTPTR in CHRGET, CURLIN, SAVTXT, SAVSTK), variable lookup
; (VARNAM, VAREND, lowtr_pg), FOR/NEXT and GOSUB (FORPNT),
; the expression evaluator (CPRTYP,
; CPRMASK, ARGTYP); PRINT's and numout.s's busiest; then use count.
; The tick (the interrupt: tick.s, and the sound engine it calls,
; snd.s) has its own: en_u, sn_bd, irq_flags, vs_left and snd_on.
; A variable with one busy reader is that instruction's operand
; instead, self-modified (SUBFLG and fn_cur in var.s, LASTOP, next_txt,
; for_first and for_typ in eval.s, trcflg in flow1.s, and colder ones).
;
; One layout for both dialects; one that only a dialect's own code has
; (dialect 5's ovf_mode) is only in that one.
; It is full in dialect 4, and 1 byte is free in dialect 5 (the byte
; before the scratch run). The last to come in were the tick's own,
; and plain
; RAM's and the operands' busiest by use count (the regions' ARYPG and
; ARYEND, string space's sp_lo, sp_len and sf_f, PRINT's col_esc and
; tty_wrap, the terminal's size and row, FN's, in_len, g_mode,
; lsav_chain); before them the paging's and the walks' busiest (the
; pins, PTRGET's var_end, the block moves' counts, dsc_walk's page,
; bp_dl, rg_k).
;
; What must stay in zero page, whatever its use count:
; - anything used as a pointer, (zp),y or (zp): LINNUM, INDEX, DEST,
;   FRESPC, INPTR, FORPNT, FNCNAM/TOKBASE, DSCPTR, HIGHDS, HIGHTR, LOWTR,
;   FAC_LAST-1, ARG_LAST-1, STRNG1, STRNG2, fn_p, val_end, TXTPTR.
; - anything whose address is passed in X as a one-byte pointer (0,x):
;   LINNUM (misc1.s, tabcomp.s), INDEX, DEST, RESULT (eval.s umul),
;   TEMPST (string.s).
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
CURDVC:        .res 1           ; $FF: no PRINT # under way (file.s)
POSX:          .res 1
; The string temporaries, IN THIS ORDER only in that TEMPPT and LASTPT
; hold addresses inside TEMPST: TEMPPT the next free descriptor (TEMPST
; to TEMPST+3*NUMTMP, PUTNEW), LASTPT the last one made, its low byte
; (the high byte is 0: a zero-page address). Descriptors are reached as
; 0,x.
TEMPPT:        .res 1
LASTPT:        .res 1
TEMPST:        .res 3*NUMTMP
; fp_r, 16 bytes: a product's or a quotient's mantissa as it is worked out
; (fparith.s). A single's uses the first 4 and a double's product all of
; them, so its last 8 are INDEX, DEST, HIGHDS and HIGHTR, IN THIS ORDER:
; none of them is live across a multiply, a divide or a maths function. INDEX is kept
; by adding, comparing, rounding and the conversions.
; RESULT is its first 4: umul's product and the integer \'s divisor
; (eval.s), array.s's subscript size.
fp_r:
RESULT:        .res 8
; INDEX, DEST: pointers ((INDEX),y everywhere) and 16-bit scratch
; (eval.s: the integer \ and *).
INDEX:         .res 2
DEST:          .res 2
HIGHDS:        .res 2           ; mv_up's block move: destination top,
HIGHTR:        .res 2           ; and source top (text.s)
; Memory map pointers, 64 KB addresses (the regions: region.s), IN THIS
; ORDER: rg_mv adds to their page bytes by index, STREND+1, +3, +5 and,
; when the simple variables move too, +7 and +9 (sp_hint, sp_bound and
; sp_lo fill the gaps). STREND: the end of the arrays; ARYPG: the
; arrays' first page; ARYEND: the page after the arrays' last: strings
; and new pages start there or above; VAREND: the simple variables'
; end; VARPG: their first page. String space (string.s GETSPA, gc.s):
; sp_hint, the page a new string is tried in first, always a string
; page; sp_bound, a bound on the free bytes (SPFREE) of every page
; above it; sp_lo, the lowest string page (they are sp_lo up to $FF;
; sp_reset sets it at every start).
; FRESPC: the place GETSPA gave last, where str_copy copies to.
STREND:        .res 2
sp_hint:       .res 1
ARYPG:         .res 1
sp_bound:      .res 1
ARYEND:        .res 1
VAREND:        .res 2
sp_lo:         .res 1
VARPG:         .res 1
.assert ARYPG = STREND+3 && ARYEND = STREND+5 && VAREND = STREND+6 && VARPG = STREND+9, error, "rg_mv: STREND, ARYPG, ARYEND, VAREND, VARPG out of order"
FRESPC:        .res 2
CURLIN:        .res 2
INPTR:         .res 2           ; INPUT and READ: the reply or DATA
VARNAM:        .res 2           ; a pointer to the name PTRGET read (var.s,
                                ; name_scan; dialect 4: NAMBUF, always)
FORPNT:        .res 2
CPRTYP:        .res 1
DSCPTR:        .res 2
; inbuf_off to EXPSGN: rg_room (region.s) may merge the string pages (gc.s
; sp_merge), which writes none of them: its callers hold HIGHDS, HIGHTR
; and LOWTR.
; inbuf_off: where chrout_buf (tabcomp.s) puts the next character in
; INBUF: a listed line, or PRINT USING's number.
inbuf_off:     .res 1
; EXPSGN: the sign of FIN's exponent (the exponent is fin_e, below).
; FIN0 clears LOWTR to FAC's last byte in one loop, so nobody holds
; LOWTR, a pointer (FNDLIN, LIST, mv_up, array.s: LOWTRX and EXPSGN),
; or FAC across FIN. (FIN's power of ten, INDX, and its sign, SERLEN,
; are operands in float.s fin_cvt.)
LOWTR:
LOWTRX:        .res 1
EXPSGN:        .res 1
; FACSIGN to ARG, IN THIS ORDER. FAC and ARG are the floating point
; accumulator and the left operand, unpacked: the sign (bit 7), the exponent,
; then the mantissa from its top byte, its top bit set: 3 bytes of a single's
; and a guard byte, or 7 and a guard byte (fp.s). fp.s copies them whole from
; the sign, and finds the one from the other by ARGSIGN-FACSIGN.
; FAC also holds an integer (VT_INT), in FAC_LAST-1 (high) and FAC_LAST, and a
; string's descriptor. FIN makes its number in all 8 bytes of the mantissa,
; and clears LOWTR to FAC's last byte in one loop.
FACSIGN:       .res 1
FAC:           .res 1+BYTES_DBL
FAC_LAST     = FAC + BYTES_FP-1
FACM         = FAC+1
ARGSIGN:       .res 1
ARG:           .res 1+BYTES_DBL
ARG_LAST     = ARG + BYTES_FP-1
ARGM         = ARG+1
STRNG1:        .res 2           ; string pointers (string.s)
STRNG2:        .res 2
ARGTYP:        .res 1   ; the left operand's VALTYP, with ARG (eval.s)

; The arithmetic's size (fp.s, fparith.s), which every caller sets
; (fp_sng, fp_dbl, fp_val), and which is live between calls. (Its
; scratch, fp_stk to fp_cn, is the end of the scratch run, below.)
fp_mode:       .res 1   ; bit 7: doubles
fp_len:        .res 1   ; the mantissa's bytes and the guard byte, 4 or 8

; The interpreter's busiest, moved in from plain RAM (batch G).
lowtr_pg:      .res 1   ; LOWTR's page in the 64 KB, when LOWTR is a RAM
                        ; pointer to a variable or an array: LOWTR+1 is
                        ; then that page's frame (var.s, array.s)
CPRMASK:       .res 1   ; the relation's mask (eval.s)
; Program text in the 64 KB (text.s). TXTPG: the page TXTPTR (CHRGET's
; cursor, a RAM address) is in; TXTPTR+1 is always that page's frame.
; SCN: a RAM pointer for a scan of the text or a walk over line headers,
; (SCN),Y: its low byte is always 0 (set once, at INIT; nothing else
; writes it; the test build checks it in pg_miss), so Y is the place in
; the page; its high byte a frame; SCNPG: that frame's page.
TXTPG:         .res 1
SCN:           .res 2
SCNPG:         .res 1
; PRINT's: the output's width (out_width) and the terminal's
; (init.s COLD_START reads it at every start).
pr_width:      .res 1

out_fd:        .res 1   ; current output fd; tty_fd (macros.s) by default
lsav_fd:       .res 1   ; SAVE/LOAD active fd
wr_len:        .res 1   ; strprt_m's string: its length (print.s)
wr_n:          .res 1   ; wr_to's: the bytes written,
in_at:         .res 1   ; INLIN's line, its place in INBUF (inline.s),
in_nx:         .res 1   ; and the place after it
; in_len: how many bytes INLIN has in INBUF. A dialect switch hands
; INBUF on with its count (dialect.s, init.s): zero page is not loaded
; again, so in_len is at the same place in both dialects (the layout
; is the same up to here), and it is not in zp_clr.
in_len:        .res 1

; Error trapping (ON ERROR GOTO, RESUME, ERR, ERL), as GW-BASIC keeps it.
SAVTXT:        .res 2   ; TXTPTR at the start of the statement running now
SAVSTK:        .res 1   ; SP at the start of that statement: a trapped
                        ; error unwinds to it, so FOR and GOSUB survive
ONEFLG:        .res 1   ; bit 7 set while a trap's handler runs
fn_p:          .res 2   ; FN calls (misc2.s): the definition's text,
; fn_sdsc: a string argument's descriptor, made its own. Must stay in
; zero page: misc2.s points FORPNT at it with lda #<fn_sdsc / stz
; FORPNT+1, a high byte of 0.
fn_sdsc:       .res 3
val_end:       .res 2   ; the byte VAL zeroed after its string, high
                        ; byte 0 = none: an error puts it back (val_byte)
.if DIALECT = 5
ovf_mode:      .res 1   ; overflow messages: 0 print every one; 1 print
                        ; one, then 2: print no more (GW-BASIC's FLGOVC)
.endif
.if DIALECT = 4
; Dialect 4's own: one of LOWBSS's busiest by use count (below, where
; dialect 5 has it).
auto_run:      .res 1   ; the cold-boot auto-load and RUN
.endif
input_fin_sp:  .res 1   ; INPUT's SP while FIN parses a reply, so OVERFLOW
                        ; can unwind to ?REDO FROM START; 0 = not armed
                        ; (CLEARC clears it)

; Plain RAM's busiest by use count, moved in (from LOWBSS, and operands
; of print.s, string.s and gc.s). Each is set before it is read.
sp_len:        .res 1   ; GETSPA's string: its size with its header, 255
                        ; at most (string.s, gc.s)
sf_f:          .res 1   ; sp_free's page: its F (gc.s)
FNSTK:         .res 1   ; every FN entry on the stack, linked, newest
                        ; first, 0 = none: dsc_walk's roots
fn_n:          .res 1   ; FN calls (misc2.s): the arguments counted
tty_width:     .res 1   ; the terminal's width and height (init.s),
tty_height:    .res 1   ; in this order
tty_row:       .res 1   ; the terminal's cursor row, from 0, for CSRLIN
                        ; (print.s row_dn): the loader's Y at start-up
                        ; (init.s), before zp_clr is cleared

; The tick's own (the interrupt's: tick.s, and the sound code it calls,
; snd.s). Nothing on the main line names en_u but with interrupts off,
; or before the tick calls the sound; sn_bd it writes with interrupts
; off (sn_bdw) and reads at any time: the tick only reads it.
; en_u: the sound engine's work, a union, 4 bytes. en_d: the music left
; (sn_left), 4, from sn_left to the compare after it. en_f: a note's
; length's fraction, 3, in en_kop alone. en_t: en_past's X, en_ins's
; number and en_tlw's TL to add; dead before en_kop. en_p: the chip
; channel, 0-8; 9 the drums: set for each channel played (SND_TICK,
; sn_sfx), and last read in en_pit, before en_kop: nothing reads it
; after en_kop, which writes en_f over it. en_h: en_tp's, en_ins's and
; en_cut's byte, dr_strike's drum; never with en_d, and above en_f.
; en_d must stay in zero page: sn_left's index wraps (sta z:en_d+4,x).
en_u:          .res 4
en_d         = en_u
en_f         = en_u
en_t         = en_u
en_p         = en_u+1
en_h         = en_u+3
sn_bd:         .res 1   ; $BD as the "OPL" settings have it, with no drum
                        ; keyed (snd.s)

; The paging's and the walks' busiest (from LOWBSS: ram.s's cold
; variables, gc.s's bp_dl), by use count. Set before they are read.
; PIN0..PIN2 IN THIS ORDER (pgtest.s indexes them).
PIN0:           .res 1  ; pinned frames, which the clock passes by; 0:
PIN1:           .res 1  ; none. PIN0: CHRGET's; PIN1 and PIN2: one
PIN2:           .res 1  ; primitive's two pointers (ERROR clears them)
var_end:        .res 1  ; PTRGET's name: 3 + its length; its key; its
var_key:        .res 1  ; kind (below, NAMBUF)
var_kind:       .res 1
mv_cnt:         .res 2  ; mv_up's and mv_down's bytes left (text.s),
mv_k:           .res 1  ; and their part's size less 1
gc_pg:          .res 1  ; dsc_walk: INDEX's page (string.s)
bp_dl:          .res 1  ; a code's low byte (gc.s, with bp_h)
rg_k:           .res 1  ; a region move: the pages it moves by (signed)
ln_h:           .res 4  ; a line's header (text.s hdr_rd, hdr_wr)
ds_pg:          .res 1  ; ent_first's walk: DEST's page, and bit 7 when it
ent_ary:        .res 1  ; is among the arrays (IN THIS ORDER: pgtest.s
                        ; pgt_spchk; the simple variables' end, ds_end,
                        ; is ent_at's operands, region.s)
TXTEND:         .res 2  ; the program's end: the byte after its last link
nam_at:         .res 2  ; the name's token (var.s nam_where; below, NAMBUF)

; These had the value 0 in the loaded image (they were .byte, .word or
; .res in CODE): COLD_START (init.s) clears zp_clr..zp_clr_end, so each
; still starts at 0 whenever a dialect starts.
zp_clr:
; The tick's (tick.s). irq_flags: what it saw for BASIC (IRQ_SIGINT and
; an event's IRQ_ bit, defines.s); it only sets bits, and BASIC clears
; one only once it has seen it set, one instruction each. vs_left: the
; frames left till ON VSYNC's event, 0 while idle: the tick counts it
; down. Low byte first (ev_init clears it too). snd_on (sound.s): 1
; while the sound's code and instruments are read, and the tick calls
; it; else 0.
irq_flags:      .res    1
vs_left:        .res    2
snd_on:         .res    1
; print.s's. col_esc: the column counter's place in an escape sequence
; (col_adv). tty_wrap: $FF when a row filled to the width has the next
; character go on the next row (out_col).
col_esc:        .res    1
tty_wrap:       .res    1
; The screen's (gfx.s). g_mode: 0 on the console, else the mode, 1 to
; 12, whose drawing code is in its frames from GS_BASE; the rest is in
; its variables (defines.s).
g_mode:         .res    1
; lsav_chain (chain.s): not 0 while a CHAIN reads its file; bit 7:
; CHAIN MERGE.
lsav_chain:     .res    1
; file.s's
f_cur:          .res    1       ; the file being read or measured
.if DIALECT = 4
; program.s's
cr_name:        .res    1       ; bit 7: the cruncher is in a name (dialect
                                ; 5 copies a name whole: program.s)
.else
                .res    1       ; (free: dialect 5's one free byte)
.endif

; ----------------------------------------------------------------------------
; THE SCRATCH RUN: the last 45 bytes of zero page, up to CHRGET. Work
; areas laid end to end, each with its owners, so that a variable which
; is dead whenever its bytes' owners run can live there too (a tenant),
; and one that needs more than an area has can run on into the next.
; Nothing in the run keeps a value from one statement to the next,
; across a return to the prompt, or across a dialect's start: an owner
; or a tenant sets every byte before it reads it. A statement is never
; continued in its middle: ERROR unwinds it; RESUME, ?Redo from start
; and CONT after a Break in a wait run it again from its start; a Break
; at ISCNTC abandons it; and an event's GOSUB is made only at NEWSTT,
; so a handler runs between statements. The tick (tick.s, and the sound
; engine it calls) names no byte of the run. The terminal's output
; (OUTDO, wr_to, col_adv, the --More-- pager) names no byte of M or L:
; dialect 5 prints Overflow and Division by zero from inside the
; arithmetic and goes on.
;
; The areas, in order of how often they are written, the least first,
; and who may hold a byte of each, and across what:
;
; X, the expression's (TEMP3, f_pos, fs_num; 11 bytes). Written by
; what an expression can call: FN (TEMP3), LOC and LOF (f_pos, fs_num),
; TIMER and PLAY(n) (fs_num); and by the tokenizer and LIST's list_line
; (TEMP3), GET and PUT, OPEN, FILES, KILL and NAME (f_pos; fs_pat is
; its first two bytes), GET and PUT, FILES and ON TIMER (fs_num). Held
; by: a function's body that calls no FRMEVL; a statement after its
; last full
; FRMEVL, to its end, across floats, the pager, string space's merges,
; waits and mr_name's FRMEVL (mname.inc: a name, its subscripts and
; numbers; it refuses every byte of 128 up, so no function and no FN
; runs in it); the main loop's cruncher and LIST's code, which evaluate
; nothing. Never across a full FRMEVL, nor one of the writers above.
;
; S, the statement's (rnd_rec, st_u; 10 bytes). Held by one statement,
; from any point to its end, across any expression it evaluates: no
; function, FN, garbage collection, pager, region move for a new
; variable or array, or output writes S. No S statement runs inside
; another. The holder must not be an owner of the bytes it takes: GET
; and PUT's file form owns rnd_rec; st_u's are listed at st_u. A
; holder of st_u+0 to +4 must not close a file or change the program's
; size (rl_*, at st_u). Code that an expression can call never uses S.
; The main loop may use S between statements, but only st_u+5 across
; INLIN (CHAIN's end writes rl_* there).
;
; TEMP2, on its own (1 byte). Its owners are the tokenizer and
; list_line. Held as S is, but never across a full FRMEVL: only across
; mr_name's, floats, the pager and waits. (It is kept for a cell that
; functions write.)
;
; M, the conversions' and the maths functions' union (fp_u; 17 bytes).
; Held by a window that crosses no FRMEVL of any kind and calls none of
; its bytes' writers. The writers, by offset: +0 to +8 FIN (the pager
; may run while it reads its digits); +5 to +14 FOUT and num_list;
; +6 to +8 and +14 LINPRT and INPRT (dialect 5's Overflow message runs
; INPRT inside any arithmetic call, and puts +6 to +14 back); +0 to +5
; a single's series (SIN, COS, TAN, ATN, LOG, EXP, ^), +0 to +9 a
; double's; +10 and +11 fp_whole (every conversion of a float to 16
; bits: FITRND, AYINT, GETADR and the like) and fp_split; +12 and +13
; fp_split (SIN, COS, TAN, ATN, EXP, ^); +14 LOG, ^ and a float's MOD;
; +15 and +16 ATN, EXP, ^ and pu_number, which also has +0 to +4.
; Four results are read after the routine has returned, by its caller
; at once: fin_type (the cruncher's FIN), fp_w (fp_whole's callers),
; no_form (list_line's num_list) and dfo_y (PRINT's FOUT, print.s).
;
; L, the arithmetic's (fp_stk to fp_cn; 6 bytes). Held by a window
; with no float call of any kind (GIVAYF, AYINT, fp_whole, INT, FIN
; and FOUT are float calls; fp_sng, fp_dbl and fp_val are not) and no
; FRMEVL. Nothing is live in them between the calls made from outside
; the arithmetic, with one exception: fp_stk is carried from one
; arithmetic call to the next inside ten_scale and no_digits (float.s,
; numout.s; and ten_num, round ten_scale), so FIN's, FOUT's, num_list's
; and pu_number's numbers depend on it: those three hold all six for
; as long as they run.
;
; Two tenants may share a byte only when the one never runs inside the
; other. The test build with BASIC_SCRATCH_CHECK (scheck.s) keeps who
; holds each byte, stops when two meet, and fills the bytes with junk
; wherever a rule above says they are dead: scr_take and scr_drop
; (macros.s) mark each window. They assemble to nothing otherwise.
;
; IN THIS ORDER: f_pos, fs_num, rnd_rec (file.s reaches fs_num and
; rnd_rec by index from f_pos; fsdir.inc's z:fs_num+4,x and file.s's
; z:rnd_rec+4,x wrap in zero page); fp_u to fp_sg and fp_stk to fp_cn,
; each in a row (tests/float/ftest.cc fills them by name).
; ----------------------------------------------------------------------------
scr_run:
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
; file.s's
f_pos:          .res    4       ; a file position, low byte first
fs_num:         .res    5       ; FILES: a number to print
rnd_rec:        .res    4       ; the record number (REC_BYTES, file.s)
; st_u: a union of statements' own scratch. Each group is used by one
; statement (or its own routines) while it runs and is dead when it
; ends; none of these statements runs inside another, and no function
; that an expression can call touches any of them (LOF and LOC use
; fs_num and f_pos, not this). Every group sets its bytes before it
; reads them. Offsets from st_u:
; - RENUM (typed.s): ren_cur 0-1, ren_val 2-3, ren_new 4-5.
; - PRINT USING (using.s): pu_cnt 0, pu_flags 1, pu_e 2, pu_c 3,
;   pu_end 4, pu_w 5.
; - FILES and KILL (file.s): fs_c 0, fs_dlen 1. FILES's entries then
;   print through pu_number: pu_flags, pu_e and pu_c, over fs_dlen,
;   which FILES no longer reads.
; - LSET, RSET and FIELD (file.s): lset_len 0.
; - INPUT # and LINE INPUT # (file.s): f_cnt 0.
; - INPUT, LINE INPUT and RANDOMIZE's question (file.s inlin_nl):
;   lin_semi 1.
;   (?Redo from start, and CONT after a Break while the reply is typed,
;   run the statement again from its start, which sets it again.)
; - OPEN (file.s): f_new_mode 0, f_new_len 1-2.
; - BLOAD and BSAVE (loadsave.s): bl_len 0-1, bl_op 2,
;   bl_n 3-4.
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
st_u:           .res    6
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
; TEMP2: a union. TOKBASE_TOKEN: the tokenizer's list, $00 or $FF;
; LSTATE: LIST's state, tokens, DATA, string or remark (both program.s,
; never at once).
TEMP2:         .res 1
TOKBASE_TOKEN = TEMP2
LSTATE       = TEMP2
; (TEMP3 to TEMP2 were in zp_clr, or are cleared with it to no end:
; none needs its 0.)
zp_clr_end:
; A union, 17 bytes: the maths functions' own (fp.s), which no conversion of a
; number to or from text uses, and those conversions' (FIN, FOUT), which run no
; maths function. PRINT USING's pu_number (using.s) also keeps its busiest
; bytes over fin_type to fin_l and fp_fl/fp_sg: it runs FOUT and no_digits,
; which use neither, and no FIN or maths function.
fp_u:                           ; a series' X: the sign, exponent, mantissa
; FIN's (float.s)
fin_type:       .res    1
fin_dbl:        .res    1       ; VT_DBL: make a double
fin_nd:         .res    1       ; the digits, from the first that is not 0
fin_e:          .res    1       ; the exponent typed
fin_l:          .res    1       ; N's bytes in use come after FAC+fin_l
; The conversions' (float.s FIN and ten_scale; numout.s)
ts_n:           .res    1       ; the power of ten left; a count
ts_c:           .res    1       ; a carry; a count
ts_h:           .res    1
ts_t:           .res    1

; numout.s's (the digits are in num_u, float.s)
no_pd:          .res    1       ; PRINT's digits: 7, or a double's 16
no_w:           .res    1       ; the digits made: 9, or a double's 18
no_n:           .res    1       ; dfo_d's digits, less the 0s at the end
dfo_k:          .res    1       ; the number is .ddd*10^dfo_k
no_form:        .res    1       ; what num_text wrote (bit 7 E, bit 6 .)
dfo_y:          .res    1       ; FOUTBUF's last
                .res    2
fp_w            = fp_u+10       ; 2: whole numbers shifted out
fp_ik           = fp_w+2        ; 2: the whole numbers taken off (fp_split)
fp_ex           = fp_ik+2       ; LOG2's exponent; X^Y's bits left
fp_fl           = fp_ex+1       ; ATN's, X^Y's
fp_sg           = fp_fl+1       ; the result's sign
.assert fp_sg = dfo_y+2, error, "fp_u: the union's length"
; The arithmetic's scratch (fp.s, fparith.s; its size, fp_mode and
; fp_len, is not scratch: above).
fp_stk:        .res 1   ; not 0: something was cut off below the guard byte
fp_mb:         .res 1   ; the multiplier's bits left; a count
fp_t:          .res 1
fp_xb:         .res 1   ; a product's byte below the guard byte
fp_eh:         .res 1   ; the exponent's high byte while it is worked out
fp_cn:         .res 1   ; the series' terms left; a count
scr_end:
SCR_LEN         = scr_end-scr_run
.assert SCR_LEN = 45 && scr_end = $E7, error, "the scratch run: the last 45 bytes below CHRGET"
.assert f_pos = TEMP3+2 && fs_num = f_pos+4 && rnd_rec = fs_num+5 && st_u = rnd_rec+4 && TEMP2 = st_u+6 && fp_u = TEMP2+1 && fp_stk = fp_sg+1 && fp_cn = fp_stk+5, error, "the scratch run: out of order"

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
;   lines from a file, as many as fit (lsav_mode: all of INBUF is theirs
;   till the file ends), until the main loop has crunched it
;   into KBUF (PARSE_INPUT_LINE) or, a numbered line, put it in the
;   program; tab completion (tabcomp.s) lists a line into it, inside
;   INLIN. A typed line runs from KBUF, so INBUF is idle while it runs.
; - LIST and SAVE (program.s list_buf): each line, listed, then printed.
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
; - INPUT # and LINE INPUT # (file.s put): an item, from
;   in_item or in_line to in_assign (FIN, or a new string). Subscripts
;   are evaluated before the item is read.
; - init.s: the command line, at start-up (read into INBUF1's page).
; So a variable may live in INBUF only when it is set and read inside
; one statement that reads no line into INBUF (none of those above), and
; that no function sets: no expression can then reach it while a line
; is there, and no line is there while it is in use. The ones here
; (in_u) are such statements' own; each is set in its statement before
; it is read, so they need no start value. They do not overlap each
; other (OPEN uses fs_desc and fs_len and match_word's mw_want; FIELD
; mw_want and fld_used; GET and PUT f_rnd and rnd_put).
; Anything that runs between statements (an error, Break)
; leaves them dead.
; ----------------------------------------------------------------------------
in_u            = INBUF
; PRINT USING (using.s; its others are operands there)
pu_plus         = in_u              ; a + waits: printed unless a number
                                    ; follows
; RENUM (typed.s)
ren_lnum        = pu_plus+1         ; the line it is in, as it was, 2
ren_p1          = ren_lnum+2        ; ren_next_lc: the bytes before
ren_p2          = ren_p1+1
ren_p3          = ren_p2+1
ren_tm          = ren_p3+1          ; bit 7: in ON TIMER's statement
ren_end         = ren_tm+1          ; (ren_nn, ren_mm and ren_inc beside
                                    ; AUTO's words: typed.s o4_words)
; OPEN, FIELD, NAME (file.s): OPEN's file number; match_word's letter
f_new_num       = ren_end+1
mw_want         = f_new_num+1
; FIELD, LSET, RSET, GET, PUT (file.s)
f_rnd           = mw_want+1         ; the file of FIELD, GET or PUT
fld_used        = f_rnd+1           ; FIELD: bytes given out so far
lset_flag       = fld_used+1        ; bit 7: LSET, else RSET
lset_pad        = lset_flag+1       ; spaces to add
rnd_put         = lset_pad+1        ; bit 7: PUT, else GET
; FOR's look for its NEXT (flow1.s, dialect 5) and WHILE's for its WEND
; (both dialects)
for_val         = rnd_put+1         ; the start value, BYTES_FP
for_end         = for_val+BYTES_FP  ; the FOR statement's end, 2
for_lin         = for_end+2         ; the line the look is in, 2
for_depth       = for_lin+2         ; the FORs it has open
                                    ; (for_typ, bit 7: FOR's or NEXT's
                                    ; variable is an integer: NEXT's
                                    ; operand, eval.s)
; FILES, KILL, NAME, CHDIR, MKDIR, RMDIR and OPEN's name (file.s); SAVE's,
; LIST's, LOAD's, MERGE's, CHAIN's, BLOAD's and BSAVE's till the file is
; open (file.s f_open), before any line is read into INBUF.
fs_desc         = for_depth+1       ; a name's string descriptor, 2
fs_len          = fs_desc+2         ; a name: its length
fs_len2         = fs_len+1          ; NAME's new name's length
fs_nlen         = fs_len2+1         ; the entry's name length
fs_attr         = fs_nlen+1         ; the entry's attributes
fs_found        = fs_attr+1         ; not 0: an entry matched
fs_spec         = fs_found+1        ; bit 7: there is a spec
fs_tmp          = fs_spec+1         ; 2
fs_olen         = fs_tmp+2          ; the current directory's length
fs_ylen         = fs_olen+1         ; the named drive's folder's
fs_w            = fs_ylen+1
fs_ok           = fs_w+1
fs_nm           = fs_ok+1          ; a name's most characters
fs_star         = fs_nm+1           ; fs_match's
fs_starn        = fs_star+1
fs_ch           = fs_starn+1
; CHAIN (chain.s), until it starts reading the file.
chn_mode        = fs_ch+1           ; 1 CHAIN, $81 CHAIN MERGE
chn_all         = chn_mode+1        ; bit 7: ALL
chn_ph          = chn_all+1         ; bit 7: the scan's second pass
chn_dl          = chn_ph+1          ; DELETE's text place (TXTPTR, TXTPG);
                                    ; page 0: no DELETE
chn_ae          = chn_dl+2          ; an array's end, 2 (64 KB)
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
; PRINT USING's number is laid out from in_u_end on (using.s).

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
; byte, never 0. The fifth, PGSLOT, is in XRAM (defines.s XR_SLOT): it is
; read only on a miss, beside an OS call (paging.s pg_sl).
PG2FR           = $0400             ; 64 KB page -> its frame; 0: not in RAM
FR2PG           = $0500             ; frame -> its 64 KB page; for a frame
                                    ; of the clock's, 0: empty, 1: lent
PGUSED          = $0600             ; page -> not 0: used lately
PGSTATE         = $0700             ; page -> 0: its slot holds it as it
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
SPFREE          = $0800

; FRAMES: the pager's frames start here, a page each, and run up to
; MEMTOP, the byte below HEADER (header.s). While INIT runs they stop
; below the image; then INIT's pages are frames too (init.s
; init_done).
FRAMES          = $0900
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
; up to buf_clr, and from the code file.s's LFTAB and f_reclen_t,
; var.s's DEFTBL and opt_seen and gc.s's ps_old and ps_new: each is
; set before it is read (so is dialect 5's sc_v, which fills it). So
; is GAPBSS, FR2PG's entries for pages 4 to 8 (ss_len and tm_n): those
; pages are the tables and SPFREE, never frames. GAPBSS is zeroed with FR2PG's bottom half at start-up
; (init.s), before anything there is used.
; ----------------------------------------------------------------------------
.import __LOWBSS_SIZE__, __GAPBSS_SIZE__
.assert __LOWBSS_SIZE__ = $80, lderror, "LOWBSS is not full: move variables into it (ram.s)"
.assert __GAPBSS_SIZE__ = 5, lderror, "GAPBSS is not full: move variables into it (ram.s)"
.assert FR_FIRST > >SPFREE, error, "GAPBSS: FR2PG's entries for the tables' pages must be no frame's"
.segment "LOWBSS"
; (The pager's swap_fd, swap_pos, pg_lo, pg_hi, pg_hand and pm_p to pm_a
; are operands in paging.s.)
; The regions of the 64 KB (region.s; VARPG, VAREND and STREND are in
; zero page). Pages are named by their number (a 64 KB address's
; high byte).
; (TXTEND: zero page)
TRAPPTR:        .res 2  ; ON ERROR GOTO line's address less 1 (a TXTPTR);
                        ; high byte 0 = no trap (program text is at $0900 up)
; IN THIS ORDER, ARYTAB to RBTAB: rg_mv adds to the page bytes as
; ARYTAB+1, +3, +5 (rg_what fills the gap; ARYPG and ARYEND are in
; zero page's block; rg_room's pages, rg_step's page to go to and
; rg_mv's first page are operands, region.s).
ARYTAB:         .res 2  ; the first array (ARYPG's start, or past a gap)
ARYLAST:        .res 2  ; the last array (when ARYTAB is not STREND)
rg_what:        .res 1  ; what moves with the arrays (rg_mv)
RBTAB:          .res 1  ; the record buffers' first page
.assert ARYLAST = ARYTAB+2 && RBTAB = ARYTAB+5, error, "rg_mv: ARYTAB to RBTAB out of order"
; (tty_width, tty_height, FNSTK and fn_n: zero page)
list_cnt:       .res 2  ; list_len's count (program.s)
ap_s:           .res 2  ; MAKE_NEW_ARRAY: the new array, and its end
ap_e:           .res 2
; Strings in the 64 KB (string.s; the rest of its variables are
; operands there). ss_len: the string's length for LEFT$, RIGHT$, MID$
; and CAT.
.segment "GAPBSS"
ss_len:         .res 1
tm_n:           .res 4  ; ON TIMER's n in ms, low byte first (events.s):
                        ; read only once tm_set is not 0
.segment "LOWBSS"
; cv_num: MKS$, CVS, MKD$, CVD: a packed number (file.s).
cv_num:         .res BYTES_VAL
; FOUTBUF: a number's text, PRINT's, STR$'s and LIST's (numout.s; and
; HEX$'s and OCT$'s, string.s; and DATE$'s and TIME$'s text, clock.s).
; The longest: a byte before it, 1.23456789012345678D+29, and the 0.
FOUTBUF:        .res 25
FOUTBUF_END:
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
.if DIALECT = 5
auto_run:       .res 1  ; cold-boot auto-load + RUN state machine
                        ;   0   = idle (normal LOAD)
                        ;   not 0 = a RUN follows at the file's end
                        ;          (INLIN): 1, or ,R's 'R' (with RUN, | 1)
                        ; (dialect 4's: zero page)
; SCREEN's arguments as read: mode, console, apage, vpage; $FF for one
; left out. (Dialect 4's: BUFFERS.)
sc_v:           .res 4
.endif
ERRNUM:         .res 1  ; ERR
ERRLIN:         .res 2  ; ERL; $FFFF for a direct statement
; Program text's (text.s): a line's header (hdr_rd, hdr_wr), and
; ln_ram's line (its address, bnc_at and bnc_ath, its length, bnc_len,
; and bnc_fr are operands in text.s; bnc_w is below, in buf_clr).
.if DIALECT = 4
; NAMBUF: dialect 4's name, where VARNAM always points (init.s): the
; bucket (its characters' sum) at +2, its one or two characters from +3.
NAMBUF:         .res 5
.endif
lst_at:         .res 2      ; LIST's line (program.s L25A6L)
ren_at          = lst_at    ; RENUM's (typed.s), which runs no LIST
cst_b:          .res BYTES_VAL ; a constant's bytes, copied when they
                            ; cross a page (eval.s CONST_EL)
.segment "BUFFERS"
; The variables' bucket heads (var.s): each chain's first entry, a 64 KB
; address; vh_hi 0: an empty chain. var_clear empties them. In one page
; (the assert at buf_end).
vh_lo:          .res VAR_HEADS
vh_hi:          .res VAR_HEADS
vh_end:
buf_clr:
bnc_w:          .res 1  ; ln_ram's line: bit 7 to be written, bit 0 a copy
fs_fr:          .res 3  ; the frames FILES, KILL and NAME borrowed (file.s);
                        ; 0: none
dot:            .res 2  ; the current line, "." (typed.s)
timer_base:     .res 16 ; TIMER(x)'s four clocks at RUN (timer.s)
; Event trapping (events.s). ev_init clears ev_state to ev_end (CLEARC):
; every event off, with no line.
ev_state:       .res EV_N ; each event's EV_ON, EV_STOP, EV_REQ
ev_lo:          .res EV_N ; its subroutine's address less 1 (a TXTPTR),
ev_hi:          .res EV_N ; high byte 0: none
tm_set:         .res 1  ; ON TIMER: not 0 once one has been given
pl_arm:         .res 1  ; ON PLAY armed: not 0 from an MB PLAY that queued
                        ; music till its trap comes due, PLAY 0, or MF
                        ; (the sound code, snd.s en_trap and sn_arm)
pl_n:           .res 2  ; ON PLAY's n, 0 before one is given; just under
                        ; vs_n (tick.s ON_PLAY). Low byte first
vs_n:           .res 2  ; ON VSYNC's n, 0 before one is given (the
                        ; frames left, vs_left: zero page). Low byte first
ev_end:
tm_left:        .res 4  ; the ms left till the event, less 1 (negative:
                        ; due). Low byte first (events.s; tm_base, the
                        ; ms clock when last read, is tm_tick's operands)
def_seg:        .res 1  ; DEF SEG: bit 7 set XRAM, 0 the 6502's memory
                        ; (misc2.s, poke.s)
                        ; (in_semi_nl, 1 while INPUT; or LINE INPUT;
                        ; reads its reply, so Enter leaves the cursor
                        ; on the line, is con_read's operand; tty_wrap:
                        ; zero page)
; The tick's (tick.s; irq_flags: zero page). dv_prime: a device's IRQ_
; bit while the next tick only copies it (its ON, tick.s ev_start).
; (dv_up, the buttons that went down in the device the tick reads, is
; an operand: tick.s dv_end.)
dv_prime:       .res 1
; The tablet's (tick.s): tb_v, the program's cursor and status
; (TABLET(-1) and TABLET(-2)), then the wheel's and the pan's counters
; when TABLET(-3) and TABLET(-4) last read them, in the tablet's order;
; tb_rec, the contact TABLET(c,0) last read, as the tablet has it.
tb_v:           .res 4
; The program's cursor, as LOCATE set it (screen.s): scr_cv 1 hidden,
; scr_cs its shape (0 the terminal's own). CLEARC clears them. scr_tv
; and scr_ts: the same, as last sent to the terminal (CLEARC keeps them).
scr_cv:         .res 1
scr_cs:         .res 1
scr_tv:         .res 1
scr_ts:         .res 1
tb_rec:         .res 4
; The screen's (gfx.s; g_mode: zero page).
; g_hide: not 0 while the prompt shows the console in place of the
; graphics (CONT shows them again). g_flip: not 0 while a page to show
; waits for the tick, which writes g_fv, its XRAM address, into the
; bitmap's configuration between frames (SCREEN, gset.s gs_show); both
; are the tick's operands (tick.s).
g_hide:         .res 1
; The text window (VIEW PRINT, gfx.s), from 1: its left column, top
; line, right column and bottom line, in this order. vp_on: 0 none;
; else the terminal has it, and BASIC counts in it (tty_width and
; tty_height are its size): 1, or $FF when the prompt gives it up
; (g_prompt). vp_sus: not 0 while the window waits for CONT; never while
; one is set (vp_set's callers clear it first, vp_drop clears vp_on). vp_ix:
; VIEW PRINT's next argument in sc_v. scr_w and scr_h: the whole text
; area's width and height, in this order (tty_size).
vp_l:           .res 1
vp_t:           .res 1
vp_r:           .res 1
vp_b:           .res 1
vp_on:          .res 1
vp_sus:         .res 1
vp_ix:          .res 1
scr_w:          .res 1
scr_h:          .res 1
; String space's locks (gc.s): each one's page (0: free) and F. IN THIS
; ORDER (pgtest.s pgt_sp reads through both).
lk_pg:          .res SP_LOCKS
lk_f:           .res SP_LOCKS
.assert lk_f = lk_pg + SP_LOCKS, error, "pgt_sp: lk_pg, then lk_f"
buf_clr_end:
.if DIALECT = 4
; SCREEN's arguments as read: mode, console, apage, vpage; $FF for one
; left out. (Dialect 5's: LOWBSS.)
sc_v:           .res 4
.endif
; The tick's own: each device as it last read it (tick.s, dv_copy's
; DV_ offsets): the key map (byte 0's four low bits, which are no keys,
; set), the gamepads' button bytes, the tablet's wheel and pan and its
; contacts' buttons. (vs_last, the RIA's frame counter at the last
; tick, and irq_t are its operands.)
dv_copy:        .res DV_END
; The name PTRGET (var.s) has read: VARNAM (zero page) points at it,
; laid out as an entry: its bucket at (VARNAM),2, its characters from
; (VARNAM),3. var_key: its type and length, as an entry keeps them;
; var_end: 3 + its length (the value's offset in an entry); var_kind:
; what PTRGET looks for, ORed into the first letter: 0 a variable, $20
; an array, $80 an FN name. nam_at: the name's token (var.s nam_where).
.if DIALECT = 5
; NAMBUF: dialect 5's VARNAM points 1 byte before the name's NAMPFX, in
; the text (CHRGET's frame), or at a copy here (namecross.s, for one that
; reaches its page's end; nam_copy, ARRAY's): NAMPFX at +1, the
; bucket at +2, the letters from +3, and the byte after them (at most
; +3+NAMLEN: a name too long is a Syntax error before anything is
; written past). FLAG: NAMBUF (in BUFFERS, the image's last segment) is
; on a page above every frame's, so VARNAM's high byte alone tells a
; copy from a name in the text.
NAMBUF:         .res 3+NAMLEN+1 ; (dialect 4's is in LOWBSS)
.endif
buf_end:
; vh_lo and vh_hi (above, before buf_clr) lie buf_end - vh_end bytes
; below the image's end, SYS_LOADER, so both are in one page, and
; var_find's reads by index cost no extra cycle. They were last, in the
; page that ends at SYS_LOADER, until the loader grew below $FE40.
.import __BUFFERS_LOAD__, __BUFFERS_SIZE__
.assert __BUFFERS_LOAD__ + __BUFFERS_SIZE__ = buf_end, lderror, "buf_end is not the end of BUFFERS"
.assert >(SYS_LOADER - (buf_end - vh_end) - 1) = >(SYS_LOADER - (buf_end - vh_end) - 2 * VAR_HEADS), error, "vh_lo and vh_hi cross a page: move them in BUFFERS (ram.s)"

; tools/link_dialect.py reads these: the image must end at SYS_LOADER
; (system.inc) and start no lower than FRAMES; it reports the pager's
; frames, from FRAMES up to the image while INIT runs and up to MEMTOP
; (header.s) after. TXTTAB is for the test cases ({{TXTTAB}}).
.export SYS_LOADER, FRAMES, TXTTAB, MEMTOP
