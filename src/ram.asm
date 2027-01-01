; ----------------------------------------------------------------------------
; BASIC's RAM, in address order: zero page; the 6502 stack; INBUF, KBUF
; and the four paging tables and SPFREE at $0200-$08FF (the fifth
; table, PGSLOT, is in XRAM); the pager's frames from FRAMES ($0900) up
; to the image; and the cold variables at the top of the image (BUFFERS).
; A few RAM variables sit in the code beside their routines (file.asm's
; tables, float.asm's num_u and the like), and many are the operands of
; the instructions that read them (string.asm's, gc.asm's).
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; ZERO PAGE
;
; $00 up to $E6 is ours (ZEROPAGE); CHRGET runs at
; $E7-$FF (chrget.asm). The loader and the OS use no zero page. Nothing
; outside BASIC reads or patches any of it: there are no vectors here for
; machine code to change (this BASIC is not mixed with machine
; code), so what lives here is only what pays for itself.
;
; A variable here costs 1 byte less per reference than one in plain RAM,
; and a cycle less per plain access (lda, sta, inc, bit and the like;
; an indexed load costs the same either way). So zero page holds what
; runs most, then what the most instructions name; the rest is in BUFFERS
; (the end of this file). In order of what it buys: the maths' work areas (FAC, ARG,
; fp_r and the arithmetic's scratch); the interpreter's main
; loop (TXTPTR in CHRGET, CURLIN, SAVTXT, SAVSTK), variable lookup
; (VARNAM, VAREND, lowtr_pg), FOR/NEXT and GOSUB (FORPNT),
; the expression evaluator (CPRTYP,
; CPRMASK, ARGTYP); PRINT's and numout.asm's busiest; then use count.
; The tick (the interrupt: tick.asm, and the sound engine it calls,
; snd.asm) has its own: en_u, sn_bd, irq_flags, vs_left and snd_on.
; A variable with one busy reader is that instruction's operand
; instead, self-modified (SUBFLG and fn_cur in var.asm, LASTOP, next_txt
; and for_first in eval.asm, trcflg in flow1.asm, and colder ones).
;
; One layout for both dialects; one that only a dialect's own code has
; (dialect 5's ovf_mode) is only in that one.
; The last 45 bytes are the scratch run, whose areas lend their bytes to
; whatever is dead while their owners run (below, THE SCRATCH RUN and its
; tenants).
;
; What must stay in zero page, whatever its use count:
; - anything used as a pointer, (zp),y or (zp): LINNUM, INDEX, DEST,
;   FRESPC, FORPNT, FNCNAM/TOKBASE, DSCPTR, HIGHDS, HIGHTR, LOWTR,
;   FAC_LAST-1, ARG_LAST-1, STRNG1, STRNG2, fn_p, val_end, TXTPTR.
; - anything whose address is passed in X as a one-byte pointer (0,x):
;   LINNUM (misc1.asm, tabcomp.asm), INDEX, DEST, RESULT (eval.asm umul),
;   TEMPST (string.asm).
; - the string temporaries TEMPST and FN's fn_sdsc: a descriptor's address
;   is kept as one byte with a high byte of 0 (TEMPPT, LASTPT, FAC_LAST-1
;   with FAC_LAST = 0, FORPNT+1 = 0 in misc2.asm FN).
; A variable moved out must have no instruction in a mode only zero page
; has ((zp),y, (zp), stx zp,y, sty zp,x): the assembler stops on one.
;
; The order matters in the blocks marked "IN THIS ORDER"; each says why.
; Elsewhere a variable may move freely. Several bytes have two or more
; users at different times (unions); each union says who and when.
; ----------------------------------------------------------------------------

.segment ZEROPAGE, at=$0000, max=zpcode.start

; RNDSEED: RND's state, GW-BASIC's 24-bit X (rnd.asm), 3 bytes. Kept at
; $00: PEEK(0) and POKE 0 reach it.
RNDSEED:       .res uint24
; LINNUM: a line number or a 16-bit argument (GETADR, LINGET), and a
; pointer ((LINNUM): WAIT, PEEK and POKE). Its address
; goes in X to the line-number readers (misc1.asm, tabcomp.asm: ldx #LINNUM).
LINNUM:        .res uint16
; CHARAC, ENDCHR: the two characters that end a string being scanned
; (STRLIT, DATA and REM skipping, file.asm INPUT #).
CHARAC:        .res uint8
ENDCHR:        .res uint8
; EOLPNTR: a union. The cruncher's place in the line; DIM and a
; subscript's count of dimensions (array.asm); eval.asm's integer operators
; (the P of AND/OR/XOR, eval.asm 952-961). Never live across each other.
EOLPNTR:       .res uint8
DIMFLG:        .res uint8
; VALTYP: the expression's type ($FF string, 0 single, VT_INT, VT_DBL);
; VALTYP+1: PTRGET's variable type ($80 integer, VN_DBL, 0 single).
VALTYP:        .res uint8 * 2
CURDVC:        .res uint8       ; $FF: no PRINT # under way (file.asm)
POSX:          .res uint8
; The string temporaries, IN THIS ORDER only in that TEMPPT and LASTPT
; hold addresses inside TEMPST: TEMPPT the next free descriptor (TEMPST
; to TEMPST+3*NUMTMP, PUTNEW), LASTPT the last one made, its low byte
; (the high byte is 0: a zero-page address). Descriptors are reached as
; 0,x.
TEMPPT:        .res uint8
LASTPT:        .res uint8
TEMPST:        .res 3*NUMTMP
; fp_r, 16 bytes: a product's or a quotient's mantissa as it is worked out
; (fparith.inc). A single's uses the first 4 and a double's product all of
; them, so its last 8 are INDEX, DEST, HIGHDS and HIGHTR, IN THIS ORDER:
; none of them is live across a multiply, a divide or a maths function. INDEX is kept
; by adding, comparing, rounding and the conversions.
; RESULT is its first 4: umul's product and the integer \'s divisor
; (eval.asm), array.asm's subscript size.
fp_r:
RESULT:        .res 8
; INDEX, DEST: pointers ((INDEX),y everywhere) and 16-bit scratch
; (eval.asm: the integer \ and *).
INDEX:         .res uint16
DEST:          .res uint16
HIGHDS:        .res uint16      ; mv_up's block move: destination top,
HIGHTR:        .res uint16      ; and source top (text.asm)
; Memory map pointers, 64 KB addresses (the regions: region.asm), IN THIS
; ORDER: rg_mv adds to their page bytes by index, STREND+1, +3, +5 and,
; when the simple variables move too, +7 and +9 (sp_hint, sp_bound and
; sp_lo fill the gaps). STREND: the end of the arrays; ARYPG: the
; arrays' first page; ARYEND: the page after the arrays' last: strings
; and new pages start there or above; VAREND: the simple variables'
; end; VARPG: their first page. String space (string.asm GETSPA, gc.asm):
; sp_hint, the page a new string is tried in first, always a string
; page; sp_bound, a bound on the free bytes (SPFREE) of every page
; above it; sp_lo, the lowest string page (they are sp_lo up to $FF;
; sp_reset sets it at every start).
; FRESPC: the place GETSPA gave last, where str_copy copies to.
STREND:        .res uint16
sp_hint:       .res uint8
ARYPG:         .res uint8
sp_bound:      .res uint8
ARYEND:        .res uint8
VAREND:        .res uint16
sp_lo:         .res uint8
VARPG:         .res uint8
.assert ARYPG == STREND+3 and ARYEND == STREND+5 and VAREND == STREND+6 and VARPG == STREND+9, "rg_mv: STREND, ARYPG, ARYEND, VAREND, VARPG out of order"
FRESPC:        .res uint16
CURLIN:        .res uint16
VARNAM:        .res uint16      ; a pointer to the name PTRGET read (var.asm,
                                ; name_scan; dialect 4: NAMBUF, always)
FORPNT:        .res uint16
CPRTYP:        .res uint8
DSCPTR:        .res uint16
; inbuf_off to EXPSGN: rg_room (region.asm) may merge the string pages (gc.asm
; sp_merge), which writes none of them: its callers hold HIGHDS, HIGHTR
; and LOWTR.
; inbuf_off: where chrout_buf (tabcomp.asm) puts the next character in
; INBUF: a listed line, or PRINT USING's number.
inbuf_off:     .res uint8
; EXPSGN: the sign of FIN's exponent (the exponent is fin_e, below).
; FIN0 clears LOWTR to FAC's last byte in one loop, so nobody holds
; LOWTR, a pointer (FNDLIN, LIST, mv_up, array.asm: LOWTRX and EXPSGN),
; or FAC across FIN. (FIN's sign, SERLEN, is an operand in float.asm
; fin_cvt; its power of ten, INDX: the scratch run.)
LOWTR:
LOWTRX:        .res uint8
EXPSGN:        .res uint8
; FACSIGN to ARG, IN THIS ORDER. FAC and ARG are the floating point
; accumulator and the left operand, unpacked: the sign (bit 7), the exponent,
; then the mantissa from its top byte, its top bit set: 3 bytes of a single's
; and a guard byte, or 7 and a guard byte (fp.asm). fp.asm copies them whole
; from the sign, and finds the one from the other by ARGSIGN-FACSIGN.
; FAC also holds an integer (VT_INT), in FAC_LAST-1 (high) and FAC_LAST, and a
; string's descriptor. FIN makes its number in all 8 bytes of the mantissa,
; and clears LOWTR to FAC's last byte in one loop.
FACSIGN:       .res uint8
FAC:           .res 1+BYTES_DBL
FAC_LAST     = FAC + BYTES_FP-1
FACM         = FAC+1
ARGSIGN:       .res uint8
ARG:           .res 1+BYTES_DBL
ARG_LAST     = ARG + BYTES_FP-1
ARGM         = ARG+1
STRNG1:        .res uint16      ; string pointers (string.asm)
STRNG2:        .res uint16
ARGTYP:        .res uint8   ; the left operand's VALTYP, with ARG (eval.asm)

; The arithmetic's size (fp.asm, fparith.inc), which every caller sets
; (fp_sng, fp_dbl, fp_val), and which is live between calls. (Its
; scratch, fp_stk to fp_cn, is the end of the scratch run, below.)
fp_mode:       .res uint8   ; bit 7: doubles
fp_len:        .res uint8   ; the mantissa's bytes and the guard byte, 4 or 8

; The interpreter's busiest.
lowtr_pg:      .res uint8   ; LOWTR's page in the 64 KB, when LOWTR is a RAM
                            ; pointer to a variable or an array: LOWTR+1 is
                            ; then that page's frame (var.asm, array.asm)
CPRMASK:       .res uint8   ; the relation's mask (eval.asm)
; Program text in the 64 KB (text.asm). TXTPG: the page TXTPTR (CHRGET's
; cursor, a RAM address) is in; TXTPTR+1 is always that page's frame.
; SCN: a RAM pointer for a scan of the text or a walk over line headers,
; (SCN),Y: its low byte is always 0 (set once, at INIT; nothing else
; writes it; the test build checks it in pg_miss), so Y is the place in
; the page; its high byte a frame; SCNPG: that frame's page.
TXTPG:         .res uint8
SCN:           .res uint16
SCNPG:         .res uint8
; PRINT's: the output's width (out_width) and the terminal's
; (init.asm COLD_START reads it at every start).
pr_width:      .res uint8

out_fd:        .res uint8   ; current output fd; tty_fd (macros.asm) by default
lsav_fd:       .res uint8   ; SAVE/LOAD active fd
wr_len:        .res uint8   ; strprt_m's string: its length (print.asm)
wr_n:          .res uint8   ; wr_to's: the bytes written,
in_nx:         .res uint8   ; INLIN's line: the place after it in INBUF
                            ; (inline.asm; its place, in_at: the scratch run)
; in_len: how many bytes INLIN has in INBUF. A dialect switch hands
; INBUF on with its count (dialect.asm, init.asm): zero page is not loaded
; again, so in_len is at the same place in both dialects (the layout
; is the same up to here), and it is not in zp_clr.
in_len:        .res uint8

; Error trapping (ON ERROR GOTO, RESUME, ERR, ERL), as GW-BASIC keeps it.
SAVTXT:        .res uint16  ; TXTPTR at the start of the statement running now
SAVSTK:        .res uint8   ; SP at the start of that statement: a trapped
                            ; error unwinds to it, so FOR and GOSUB survive
ONEFLG:        .res uint8   ; bit 7 set while a trap's handler runs
fn_p:          .res uint16  ; FN calls (misc2.asm): the definition's text,
; fn_sdsc: a string argument's descriptor, made its own. Must stay in
; zero page: misc2.asm points FORPNT at it with lda #<fn_sdsc / stz
; FORPNT+1, a high byte of 0.
fn_sdsc:       .res 3
val_end:       .res uint16  ; the byte VAL zeroed after its string, high
                            ; byte 0 = none: an error puts it back (val_byte)
.if DIALECT == 5
ovf_mode:      .res uint8   ; overflow messages: 0 print every one; 1 print
                            ; one, then 2: print no more (GW-BASIC's FLGOVC)
.end
auto_run:      .res uint8   ; 0: LOAD only loads; else a RUN follows at the
                            ; file's end (INLIN): 1, or ,R's 'R' (with RUN, | 1)
chn_f        = auto_run ; CHAIN's flags till it reads its file, when it makes
                        ; this 0 (so does any error, lsav_panic): not 0; bit 7
                        ; CHAIN MERGE, 6 ALL, 5 the scan's second pass
input_fin_sp:  .res uint8   ; INPUT's SP while FIN parses a reply, so OVERFLOW
                            ; can unwind to ?REDO FROM START; 0 = not armed
                            ; (CLEARC clears it)

; Named by many instructions. Each is set before it is read.
sp_len:        .res uint8   ; GETSPA's string: its size with its header, 255
                            ; at most (string.asm, gc.asm)
sp_l:          .res uint8   ; its length, 254 at most
sp_seen:       .res uint8   ; the most free bytes of the pages sp_scan passed,
                            ; and fre_sum's high byte (gc.asm)
sf_f:          .res uint8   ; sp_free's page: its F (gc.asm)
FNSTK:         .res uint8   ; every FN entry on the stack, linked, newest
                            ; first, 0 = none: dsc_walk's roots
fn_n:          .res uint8   ; FN calls (misc2.asm): the arguments counted
tty_width:     .res uint8   ; the terminal's width and height (init.asm),
tty_height:    .res uint8   ; in this order
tty_row:       .res uint8   ; the terminal's cursor row, from 0, for CSRLIN
                            ; (print.asm row_dn): the loader's Y at start-up
                            ; (init.asm), before zp_clr is cleared

; The tick's own (the interrupt's: tick.asm, and the sound code it calls,
; snd.asm). Nothing on the main line names en_u but with interrupts off,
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
sn_bd:         .res uint8   ; $BD as the "OPL" settings have it, with no drum
                            ; keyed (snd.asm)

; The paging's and the walks' busiest. Set before they are read.
; PIN0..PIN2 IN THIS ORDER (pgtest.asm indexes them).
PIN0:           .res uint8  ; pinned frames, which the clock passes by; 0:
PIN1:           .res uint8  ; none. PIN0: CHRGET's; PIN1 and PIN2: one
PIN2:           .res uint8  ; primitive's two pointers (ERROR clears them)
gc_pg:          .res uint8  ; dsc_walk: INDEX's page (string.asm)
bp_dl:          .res uint8  ; a code's low byte (gc.asm, with bp_h)
rg_k:           .res int8   ; a region move: the pages it moves by (signed)
ln_h:           .res 4      ; a line's header (text.asm hdr_rd, hdr_wr)
; ds_pg, ent_ary: a union. The entry walk's (region.asm ent_first, and
; chain.asm, string.asm dsc_walk, pgtest.asm). nam_at, the token of the name
; PTRGET read (var.asm nam_where; below, NAMBUF), 2 bytes: from
; nam_where, or namecross.asm's copy, to ARRAY's or an FN call's read of
; it, straight after, with only find_array's walk of a chain between;
; and from ARRAY's store after its subscripts to nam_copy. No walk of
; the entries starts in either, and no walk reads a name.
ds_pg:          .res uint8  ; ent_first's walk: DEST's page, and bit 7 when it
ent_ary:        .res uint8  ; is among the arrays (IN THIS ORDER: pgtest.asm
                            ; pgt_spchk; the simple variables' end, ds_end,
                            ; is ent_at's operands, region.asm)
nam_at          = ds_pg
TXTEND:         .res uint16 ; the program's end: the byte after its last link

.if DIALECT == 4
                .res 1      ; free: dialect 5 has ovf_mode
.end

; COLD_START (init.asm) clears zp_clr..zp_clr_end, so each of these starts
; at 0 whenever a dialect starts.
zp_clr:
; The tick's (tick.asm). irq_flags: what it saw for BASIC (IRQ_SIGINT and
; an event's IRQ_ bit, defines.asm); it only sets bits, and BASIC clears
; one only once it has seen it set, one instruction each. vs_left: the
; frames left till ON VSYNC's event, 0 while idle: the tick counts it
; down. Low byte first (ev_init clears it too). snd_on (sound.asm): 1
; while the sound's code and instruments are read, and the tick calls
; it; else 0.
irq_flags:      .res    uint8
vs_left:        .res    uint16
snd_on:         .res    uint8
; print.asm's. col_esc: the column counter's place in an escape sequence
; (col_adv). tty_wrap: $FF when a row filled to the width has the next
; character go on the next row (out_col).
col_esc:        .res    uint8
tty_wrap:       .res    uint8
; The screen's (gfx.asm). g_mode: 0 on the console, else the mode, 1 to
; 12, whose drawing code is in its frames from GS_BASE; the rest is in
; its variables (defines.asm).
g_mode:         .res    uint8
; lsav_chain (chain.asm): not 0 while a CHAIN reads its file; bit 7:
; CHAIN MERGE.
lsav_chain:     .res    uint8
; lsav_mode (dialect.asm): not 0 while INLIN reads lines from a file.
lsav_mode:      .res    uint8
; auto_on (typed.asm): not 0 while AUTO is on.
auto_on:        .res    uint8
; crunch_sp (program.asm): the stack while FIN reads for crunch_num; 0: not.
crunch_sp:      .res    uint8
; sp_avoid: a page GETSPA passes by (string.asm); 0: none.
sp_avoid:       .res    uint8
ERRNUM:         .res    uint8   ; ERR
ERRLIN:         .res    uint16  ; ERL; $FFFF for a direct statement
; g_hide (gfx.asm): not 0 while the prompt shows the console in place of
; the graphics (CONT shows them again).
g_hide:         .res    uint8
; vp_on: 0 no text window (VIEW PRINT, gfx.asm); else the terminal has it,
; and BASIC counts in it (tty_width and tty_height are its size): 1, or
; $FF when the prompt gives it up (g_prompt). vp_ix: VIEW PRINT's next
; argument's place in vp_l.
vp_on:          .res    uint8
vp_ix:          .res    uint8
; file.asm's
f_cur:          .res    uint8   ; the file being read or measured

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
; so a handler runs between statements. The tick (tick.asm, and the sound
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
; TIMER (fs_num) and PLAY(n) (fs_num, and f_pos's first two); and by
; the tokenizer and LIST's list_line
; (TEMP3), GET and PUT, OPEN, FILES, KILL and NAME (f_pos; fs_pat is
; its first two bytes), GET and PUT, FILES and ON TIMER (fs_num). Held
; by: a function's body that calls no FRMEVL; a statement after its
; last full
; FRMEVL, to its end, across floats, the pager, string space's merges,
; waits and mr_name's FRMEVL (macroname.inc: a name, its subscripts and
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
; mr_name's, floats, the pager and waits. A graphics mode's fo is
; there, which POINT and PMAP write inside any expression. PLAY's
; entry runs through it so, from st_u into fp_u (pt_e, below).
;
; M, the conversions' and the maths functions' union (fp_u; 17 bytes).
; Held by a window that crosses no FRMEVL of any kind and calls none of
; its bytes' writers. The writers, by offset: +0 to +8, +15 and +16 FIN
; (the pager may run while it reads its digits); +0 to +3 a new array
; (PTRGET may make one: MAKE_NEW_ARRAY); +0 to +7 MKI$, MKS$, MKD$,
; CVI, CVS and CVD; +5 to +14 FOUT and num_list;
; +6 to +8 and +14 LINPRT and INPRT (dialect 5's Overflow message runs
; INPRT inside any arithmetic call, and puts +6 to +14 back); +0 to +5
; a single's series (SIN, COS, TAN, ATN, LOG, EXP, ^), +0 to +9 a
; double's; +10 and +11 fp_whole (every conversion of a float to 16
; bits: FITRND, AYINT, GETADR and the like) and fp_split; +12 and +13
; fp_split (SIN, COS, TAN, ATN, EXP, ^); +14 LOG, ^ and a float's MOD;
; +15 and +16 ATN, EXP, ^ and pu_number, which also has +0 to +4.
; Four results are read after the routine has returned, by its caller
; at once: fin_type (the cruncher's FIN), fp_w (fp_whole's callers),
; no_form (list_line's num_list) and dfo_y (PRINT's FOUT, print.asm).
;
; L, the arithmetic's (fp_stk to fp_cn; 6 bytes). Held by a window
; with no float call of any kind (GIVAYF, AYINT, fp_whole, INT, FIN
; and FOUT are float calls; fp_sng, fp_dbl and fp_val are not) and no
; FRMEVL. Nothing of the arithmetic's is live in them between the calls
; made from outside it, with one exception: fp_stk is carried from one
; arithmetic call to the next inside ten_scale and no_digits (float.asm,
; numout.asm; and ten_num, round ten_scale), so FIN's, FOUT's, num_list's
; and pu_number's numbers depend on it: those three hold all six for
; as long as they run. PTRGET's name (var_end, var_key and var_kind, on
; +0, +4 and +5) is live across the pager, the regions' moves and the
; block moves, so those may use only +1 to +3; anything else that
; takes +0, +4 or +5 must not run between PTRGET's name scan and its
; last reader.
;
; The tenants are listed after the run, family by family. Two tenants
; may share a byte only when the one never runs inside the
; other. The zeropage test (scheck.asm) keeps who
; holds each byte, stops when two meet, and fills the bytes with junk
; wherever a rule above says they are dead: scr_take and scr_drop
; (macros.asm) mark each window. They assemble to nothing otherwise.
;
; IN THIS ORDER: f_pos, fs_num, rnd_rec (file.asm reaches fs_num and
; rnd_rec by index from f_pos; fsdir.inc's z:fs_num+4,x and file.asm's
; z:rnd_rec+4,x wrap in zero page); fp_u to fp_sg and fp_stk to fp_cn,
; each in a row (tests/float.py fills them by name).
; ----------------------------------------------------------------------------
scr_run:
; TEMP3: a union. FNCNAM: FN's value pointer (misc2.asm); TOKBASE: the
; tokenizer's keyword name (program.asm); lst_ta: dialect 5's LIST, the
; class of the item before (program.asm list_line). FN runs inside
; FRMEVL; the tokenizer (PARSE_INPUT_LINE) and LIST run no FN, and
; LIST's numbers go through FOUT and FIN, which touch neither. LIST never runs
; inside the tokenizer (kbuf_fits lists the line once it is crunched).
FNCNAM:
TEMP3:         .res 2
TOKBASE      = TEMP3
lst_ta       = TEMP3
; file.asm's
f_pos:          .res    uint32  ; a file position, low byte first
fs_num:         .res    uint40  ; FILES: a number to print
rnd_rec:        .res    uint32  ; the record number (REC_BYTES, file.asm)
; st_u: a union of statements' own scratch. Each group is used by one
; statement (or its own routines) while it runs and is dead when it
; ends; none of these statements runs inside another, and no function
; that an expression can call touches any of them (LOF and LOC use
; fs_num and f_pos, not this). Every group sets its bytes before it
; reads them. Offsets from st_u:
; - RENUM (typed.asm): ren_cur 0-1, ren_val 2-3, ren_new 4-5.
; - PRINT USING (using.asm): pu_cnt 0, pu_flags 1, pu_e 2, pu_c 3,
;   pu_end 4, pu_w 5.
; - FILES and KILL (file.asm): fs_c and fs_nlen 0, fs_dlen 1, fs_w and
;   fs_ch 2, fs_ylen 3, fs_olen and fs_attr 4. FILES's entries then
;   print through pu_number: pu_flags, pu_e and pu_c, over fs_dlen,
;   which FILES no longer reads, and fs_ch.
; - A file's name (file.asm fs_eval): fs_len 3, NAME's fs_len2 4,
;   fs_desch 5.
; - LSET, RSET and FIELD (file.asm): lset_len 0; FIELD's f_rnd 2.
; - GET and PUT (file.asm): rnd_put 0, rnd_cnt 1, f_rnd 2.
; - INPUT # and LINE INPUT # (file.asm): f_cnt 0.
; - INPUT, LINE INPUT and RANDOMIZE's question (file.asm inlin_nl):
;   lin_semi 1.
;   (?Redo from start, and CONT after a Break while the reply is typed,
;   run the statement again from its start, which sets it again.)
; - INPUT and READ (input.asm): INPTR 2-3, their place in the reply or
;   the DATA, set once the reply is in (lin_semi is dead by then) and
;   held across the variables' subscripts, FIN and the assignments.
; - INLIN (inline.asm): in_at 5, its line's place in INBUF, till the
;   main loop has read it (program.asm main_loop). Byte 5 is RENUM's,
;   PRINT USING's and PLAY's and SFX's entry's (pt_e+3), none of which
;   reads a line, and no rl_ byte (CHAIN's end, inside INLIN,
;   writes those); INPUT has read lin_semi before it calls INLIN, and
;   sets INPTR after. The line editor's tab completion, inside INLIN,
;   lists a line: LIST's code, which uses none of st_u. (Byte 5 is
;   also the graphics' lbox, gv_arg and cbit, below: RUN sets gv_arg,
;   in gs_norm, after the main loop has read in_at.)
; - PLAY, SFX and INSTRUMENT (snd.asm): ps_n 0, sn_m 1, and PLAY's and
;   SFX's pt_e from 2 on, through TEMP2 into fp_u (below, the sound's).
; - The graphics' (gset.inc; below, the graphics'): CIRCLE's cen 0-1,
;   cplotf 2, clinef 3, cdone 4, cbit 5; PAINT's psol 1, ptlen 2, pbord
;   3, pbg 4; DRAW's dmr 0; LINE's lbox 5; VIEW's and WINDOW's gv_arg 5.
; - OPEN (file.asm): f_new_mode 0, f_new_len 1-2.
; - BLOAD and BSAVE (loadsave.asm): bl_len 0-1, bl_op 2,
;   bl_n 3-4.
; - match_word (file.asm: OPEN's mode words, and AS in OPEN, FIELD and
;   NAME): mw_tok 3, clear on entry, dead on return. Not 0 to 2, which
;   OPEN's f_new_mode (set in the loop around match_word) and f_new_len
;   hold across its calls.
; - The record buffers' fix-up (file.asm rb_free and region.asm rg_step, and
;   rb_desc from string.asm dsc_walk): rl_lo 0, rl_hi 1,
;   rl_d 2, rl_ep 3, rl_e 4. rb_free runs in CLOSE and wherever every
;   file closes (END, RUN, NEW, CLEAR, LOAD, a typed program line), and
;   rg_step where the program's text changes size (a line entered, CHAIN's
;   end, CLEARC), none inside the statements above.
st_u:           .res    6
ren_cur         = st_u              ; RENUM: ren_find's new number so far
ren_val         = st_u+2            ; RENUM: a line number in the text
ren_new         = st_u+4            ; RENUM: what ren_val becomes
pu_cnt          = st_u              ; characters of f$ still to scan
pu_flags        = st_u+1            ; as PUFOUT's: bit 6 commas, 5
                                    ; asterisks, 4 $, 3 sign + or -,
                                    ; 2 sign after, 0 E form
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
INPTR           = st_u+2            ; INPUT and READ: the reply or DATA
in_at           = st_u+5            ; INLIN's line, its place in INBUF
mw_tok          = st_u+3            ; match_word: inside a token's name
rl_lo           = st_u              ; rb_desc: strings in the pages
rl_hi           = st_u+1            ;  rl_lo up to rl_hi (not included)
rl_d            = st_u+2            ;  move by rl_d pages; with bit 7 of
rl_ep           = st_u+3            ;  rl_e, those in page rl_ep are
rl_e            = st_u+4            ;  emptied
; TEMP2: a union. TOKBASE_TOKEN: the tokenizer's list, $00 or $FF;
; LSTATE: LIST's state, tokens, DATA, string or remark (both program.asm,
; never at once). PLAY's and SFX's pt_e+4 (snd.asm) is here as well.
TEMP2:         .res uint8
TOKBASE_TOKEN = TEMP2
LSTATE       = TEMP2
; (TEMP3 to TEMP2 are cleared with the rest, but none needs its 0.)
zp_clr_end:
; A union, 17 bytes: the maths functions' own (fp.asm), which no conversion of a
; number to or from text uses, and those conversions' (FIN, FOUT), which run no
; maths function. PRINT USING's pu_number (using.asm) also keeps its busiest
; bytes over fin_type to fin_l and fp_fl/fp_sg: it runs FOUT and no_digits,
; which use neither, and no FIN or maths function.
fp_u:                           ; a series' X: the sign, exponent, mantissa
; FIN's (float.asm)
fin_type:       .res    uint8
fin_dbl:        .res    uint8   ; VT_DBL: make a double
fin_nd:         .res    uint8   ; the digits, from the first that is not 0
fin_e:          .res    uint8   ; the exponent typed
fin_l:          .res    uint8   ; N's bytes in use come after FAC+fin_l
; The conversions' (float.asm FIN and ten_scale; numout.asm)
ts_n:           .res    uint8   ; the power of ten left; a count
ts_c:           .res    1       ; a carry; a count; a power of ten, signed
ts_h:           .res    uint8
ts_t:           .res    uint8

; numout.asm's (the digits are in num_u, float.asm)
no_pd:          .res    uint8   ; PRINT's digits: 7, or a double's 16
no_w:           .res    uint8   ; the digits made: 9, or a double's 18
no_n:           .res    uint8   ; dfo_d's digits, less the 0s at the end
dfo_k:          .res    int8    ; the number is .ddd*10^dfo_k
no_form:        .res    uint8   ; what num_text wrote (bit 7 E, bit 6 .)
dfo_y:          .res    uint8   ; FOUTBUF's last
                .res    2
fp_w            = fp_u+10       ; 2: whole numbers shifted out
fp_ik           = fp_w+2        ; 2: the whole numbers taken off (fp_split)
fp_ex           = fp_ik+2       ; LOG2's exponent; X^Y's bits left
fp_fl           = fp_ex+1       ; ATN's, X^Y's
fp_sg           = fp_fl+1       ; the result's sign
.assert fp_sg == dfo_y+2, "fp_u: the union's length"
; The arithmetic's scratch (fp.asm, fparith.inc; its size, fp_mode and
; fp_len, is not scratch: above).
fp_stk:        .res uint8   ; not 0: something was cut off below the guard byte
fp_mb:         .res uint8   ; the multiplier's bits left; a count
fp_t:          .res uint8
fp_xb:         .res uint8   ; a product's byte below the guard byte
fp_eh:         .res int8    ; the exponent's high byte while it is worked out
fp_cn:         .res uint8   ; the series' terms left; a count
scr_end:
SCR_LEN         = scr_end-scr_run
.assert SCR_LEN == 45 and scr_end == $E7, "the scratch run: the last 45 bytes below CHRGET"
.assert f_pos == TEMP3+2 and fs_num == f_pos+4 and rnd_rec == fs_num+5 and st_u == rnd_rec+4 and TEMP2 == st_u+6 and fp_u == TEMP2+1 and fp_stk == fp_sg+1 and fp_cn == fp_stk+5, "the scratch run: out of order"

; ----------------------------------------------------------------------------
; THE RUN'S TENANTS, family by family. A family is code that never runs
; inside another family's window, so each maps the same bytes its own
; way; inside a family every cell that is live with another has its own
; byte. Each says why its hosts' owners (the rules above) are not
; running. A new tenant goes into its family's map here.
; ----------------------------------------------------------------------------

; The cruncher (program.asm PARSE_INPUT_LINE), which only the main loop
; calls (crunch_line: a typed line, and each line LOAD, MERGE or CHAIN
; reads): no statement is running, it evaluates nothing, and its FIN,
; FITRND and dstore name no byte of X or S. All are set in the line
; before they are read, and dead when it is crunched: before kbuf_fits
; lists it (LIST's, below) and before the program changes size (rl_*).
; (cn_val, a number's bytes, is in num_u: program.asm.)
DATAFLG         = f_pos         ; bit 6: in DATA's items; bit 7: a number
                                ; is a line number
.if DIALECT == 4
cr_name         = f_pos+1       ; bit 7: the cruncher is in a name (dialect
                                ; 5 copies a name whole: program.asm)
.end
cn_end          = f_pos+2       ; past the number, in INBUF
.if DIALECT == 5
cr_cut          = f_pos+3       ; cl_word's: a clause word's end, or 0
.end
cn_code         = fs_num        ; a number's code; a name's bucket's place
cn_tmp          = fs_num+1      ; cn_room's sum; a name's sum; the first
                                ; character of the word being looked up
.if DIALECT == 5
; (cr_item, cl_word), live through the whole line: in S, with X's six.
cr_prev         = rnd_rec       ; the last item's first byte
cr_pend         = rnd_rec+1     ; a space waits
cr_ctx          = rnd_rec+2     ; the clause words' statement
cr_last         = rnd_rec+3     ; the last item but spaces
.end

; FOR, WHILE, WEND and NEXT (flow1.asm, eval.asm). None is GET or PUT,
; rnd_rec's owner, and S survives their expressions: the limits, the
; condition, and the subscripts of a NEXT's names that blk_scan passes.
; for_typ and for_depth share a byte: FOR has read for_typ for the last
; time (for_lim, at the step) before its look for the NEXT sets
; for_depth, and NEXT sets for_typ again from its frame.
; for_end is live only from FOR's DATAN to its pushes, and in WHILE up
; to its condition: across DATAN, CHKMEM, blk_scan and wh_find, with
; no expression, so st_u's owners and rl_* are not running.
for_lin         = rnd_rec       ; 2: the line blk_scan's look is in;
                                ; WEND's own line
for_depth       = rnd_rec+2     ; the FORs or WHILEs the look has open
for_typ         = rnd_rec+2     ; bit 7: FOR's or NEXT's variable is an
                                ; integer
for_end         = st_u          ; 2: the FOR statement's end (dialect 5);
                                ; WHILE's condition (64 KB)

; LIST's code (program.asm list_line, list_len, kbuf_fits; numout.asm
; num_list), under LIST, SAVE, RENUM, the line offer, tab completion
; and a numbered line's entry: none evaluates an expression or runs a
; file statement, so X's writers are not running, and RENUM holds only
; st_u. The cruncher's cells are dead before kbuf_fits. (LSTATE and
; lst_ta are TEMP2's and TEMP3's own.)
list_cnt        = fs_num+2      ; 2: list_len's count
num_nx          = fs_num+4      ; list_num's: the number's code, then bit
                                ; 7: the next thing would read on; bit 6:
                                ; it is a number

; PRINT USING (using.asm). pu_plus is held across the list's expressions:
; st_u is all its own there, and rnd_rec is written only by GET and
; PUT, which no expression runs. The five of pu_number, which PRINT
; USING and FILES call for one value, are live only inside it: it
; evaluates nothing, PRINT USING holds nothing in fs_num, and FILES has
; read an entry's size from fs_num (fs_entry) before it calls
; pu_number, and reads it no more (fs_pat, f_pos's first two, it
; keeps). (pu_k to pu_x are over fp_u, using.asm; pu_buf is in num_u.)
pu_plus         = rnd_rec       ; a + waits: printed unless a number
                                ; follows
pu_sign         = fs_num        ; its sign: "-", "+" or " "
pu_al           = fs_num+1      ; its scale: the number is FAC*10^pu_al
pu_lz           = fs_num+2      ; zeros before them
pu_np           = fs_num+3      ; E form: the field's places for them
pu_neg          = fs_num+4      ; bit 7: the number is negative

; The dialect's label (dialect.asm): a pointer to it in the line, from
; the match (dl_matched) to the loader's call, or the return to the
; prompt. The way there runs NEW, STROUT, g_scr, the closing of every
; file (rl_*: so not st_u) and in_shift: no expression, so no FN, and
; neither the tokenizer nor list_line.
dialect_label   = TEMP3         ; 2

; OPEN, FIELD, LSET, RSET, GET and PUT (file.asm), beside their bytes of
; st_u (at st_u, above). The ones in rnd_rec are OPEN's, FIELD's, LSET's
; and RSET's, held across their expressions and line_var, which may
; make a variable (rg_grow: no rl_*): only GET and PUT write rnd_rec,
; and no expression runs them. match_word runs inside OPEN and FIELD
; (and NAME, CHAIN and OPTION BASE), so mw_want has a byte the others
; leave alone. GET's and PUT's own are in st_u (listed there): they
; run none of its other owners and close nothing. f_rnd is FIELD's and
; GET's and PUT's (rnd_file), so it is in st_u too, on a byte free in
; both: not rnd_rec, which GET and PUT fill while it is live.
f_new_num       = rnd_rec       ; OPEN's file number
lset_flag       = rnd_rec       ; bit 7: LSET, else RSET
fld_used        = rnd_rec+1     ; FIELD: bytes given out so far
lset_pad        = rnd_rec+1     ; LSET, RSET: spaces to add
mw_want         = rnd_rec+2     ; match_word's letter
rnd_put         = st_u          ; bit 7: PUT, else GET (the graphics
                                ; form reads it too: gset.inc)
rnd_cnt         = st_u+1        ; GET, PUT: rec_offset's bits; a device's
                                ; bytes moved so far
f_rnd           = st_u+2        ; the file of FIELD, GET or PUT

; A file's or a directory's name: FILES, KILL, NAME, CHDIR, MKDIR and
; RMDIR; and OPEN, SAVE, LIST, LOAD, MERGE, CHAIN, BLOAD and BSAVE till
; the file is open (file.asm f_open). Its descriptor is held across the
; expressions after it, on two bytes that the others in S leave alone;
; fs_len is set and read with nothing evaluated between (match_word's
; mw_tok and BLOAD's bl_n, on the same byte, are dead then).
fs_desc         = rnd_rec+3     ; its string's descriptor: the low byte,
fs_desch        = st_u+5        ; and the high
fs_len          = st_u+3        ; its length
fs_len2         = st_u+4        ; NAME's new name's length

; FILES and KILL (file.asm, fsdir.inc), beside fs_pat and fs_dlen. They
; evaluate nothing after the spec, and what runs inside them (the pager,
; the output, waits, pu_number) names only the bytes at st_u and fs_num
; said there. FILES's header is done before its first entry is read, so
; the two share bytes: fs_c, fs_w, fs_ylen, fs_olen and fs_tmp are the
; header's, fs_nlen, fs_ch, fs_attr, fs_star and fs_starn an entry's.
fs_nlen         = st_u          ; the entry's name length
fs_w            = st_u+2        ; the lines' width
fs_ch           = st_u+2        ; fs_match's
fs_ylen         = st_u+3        ; the named drive's folder's length
fs_olen         = st_u+4        ; the current directory's
fs_attr         = st_u+4        ; the entry's attributes
fs_nm           = rnd_rec       ; a name's most characters
fs_found        = rnd_rec+1     ; not 0: an entry matched
fs_spec         = rnd_rec+2     ; bit 7: there is a spec
fs_tmp          = f_pos+2       ; 2
fs_star         = f_pos+2       ; fs_match's
fs_starn        = f_pos+3
.assert fs_found == fs_nm+1 and fs_spec == fs_nm+2, "fs_nm: 3 bytes in a row"

; ERASE (var.asm) and CHAIN's COMMON: the arrays laid out again (region.asm
; ary_pack), 12 bytes in a row over f_pos, fs_num and the start of
; rnd_rec. From ERASE's pk_drop, or CHAIN's pk_mode, to ary_pack's end
; nothing is evaluated and no file statement or function runs: only
; chn_drop1, the pager, el_size, umul, ary_place, the block moves
; (mv_cnt, mv_k: L), ary_put and pg_rel.
pk_src          = f_pos         ; 2: an array's place
pk_nx           = f_pos+2       ; 2: the next one's
pk_drop         = fs_num        ; 2: the one dropped (ERASE)
pk_mode         = fs_num+2      ; the way (bit 7: COMMON's marks)
pk_own          = fs_num+3      ; 2: an array's own bytes
pk_end          = rnd_rec       ; 2: the arrays' old end
pk_ve           = rnd_rec+2     ; an array's var_end
.assert pk_end == pk_own+2, "pk_: 12 bytes in a row"

; A new array's place and its end (array.asm MAKE_NEW_ARRAY, after its
; subscripts are evaluated; region.asm ary_pack), across rg_room and its
; merge of string pages, the block moves, ent_name, GETARY, umul and
; ary_put: no FIN, FOUT, LINPRT or series, and no expression. An
; expression may make an array, so nothing holds M+0 to +3 across one
; (nothing holds any of M across one).
ap_s            = fp_u          ; 2: the array, a 64 KB address
ap_e            = fp_u+2        ; 2: its end

; MKI$, MKS$, MKD$, CVI, CVS and CVD (file.asm, fp.asm): a packed number,
; inside the one function, after its argument: across dstore and
; dload_fac (INDEX only), STRSPA (string space names no byte of M),
; wr64, idx_rd and fr_late. No FIN, FOUT, LINPRT or series.
cv_num          = fp_u          ; BYTES_VAL

; FIN's (float.asm): its mode, X as it was called, and the power of ten
; its digits give. Both are set as it starts and last read in fin_cvt,
; before ten_num. M+15 and +16 are otherwise ATN's, EXP's, ^'s and
; pu_number's: none runs inside FIN, and FIN inside none of them.
fin_mode        = fp_fl
INDX            = fp_sg

; The tenants of L all run where no float call can: after an
; expression is worked out, or where none is. What runs inside each
; names no byte of L but as said here.

; A string's assignment (misc1.asm PUTSTR) and FIELD (file.asm): the
; variable's old descriptor and its new one, after the expression,
; across bp_code and sp_whd (the pager) only; the registers carry the
; old one into sp_free.
ps_old          = fp_stk        ; 3
ps_new          = fp_stk+3      ; 3

; A string compare and INSTR (eval.asm STRCMP, string.asm): the first
; string's descriptor, till both are freed, across dsc_get, str_cmp
; (the pager) and fr_late (a free may slide a page's strings: gc.asm
; moves them with no mv_cnt). SWAP (var.asm): the second variable's 64 KB
; address, from its PTRGET to bp_set, across the pager; it reads
; var_key meanwhile, which is another byte of L.
in_x            = fp_mb
in_xh           = fp_t
sw_b            = in_x
sw_bh           = in_xh

; A line number's reader (misc1.asm LINGET, linget_con) keeps the code it
; read and its 64 KB place for the jump that follows (lc_line, lc_put,
; GOTO_LINNUM: GOTO, GOSUB, ON, RESUME, RESTORE, ON ERROR, an event's
; GOSUB), across CHRGET, FNDLIN, scn_atw and hdr_wb: no expression (ON's
; is worked out before), no PTRGET and no block move. ptr_off
; (program.asm) uses the place for each pointer it turns back.
lc_tok          = fp_xb         ; the code: LINCON or PTRCON; 0: no number
lc_at           = fp_eh         ; its place: the low byte,
lc_ath          = fp_cn         ; and the page

; Strings (string.asm; the rest of its variables are operands there):
; the string's length for LEFT$, RIGHT$, MID$ and a join, across one
; dsc_get, to the compare; dead before STRSPA. (Over lc_tok: a jump
; reads no string between its number and its line.)
ss_len          = fp_xb

; pg_shift's rotation (paging.asm pm_rot): the three pages it turns
; between. Reached only from rg_mv (a new simple variable, OPEN's and
; CLOSE's record buffers, a line entered), with only gc_swap inside:
; no float, and no block move is under way. PTRGET's var_end, var_key
; and var_kind are live across it (below), so these are the other
; three bytes, the block moves'.
pm_p            = fp_mb
pm_q            = fp_t
pm_r            = fp_xb

; The block moves (text.asm mv_up, mv_down, mv_fill): the bytes left and
; a part's size less 1. Every caller sets mv_cnt straight before its
; move, and the move runs only the pager and str_unpin. (LSET and RSET
; count on mv_cnt+1 staying 0 from one move to the next: file.asm.)
mv_cnt          = fp_mb         ; 2
mv_k            = fp_xb

; The name PTRGET has read (var.asm; below, NAMBUF): var_end, 3 + its
; length; var_key, its type and length; var_kind, what is looked for.
; Live from name_scan to PTRGET's last reader, and for SWAP, an FN
; call's parameter, CHAIN's COMMON and the graphics' GET and PUT just
; after it returns. No float runs between: ARRAY keeps var_key and
; var_end on the stack over each subscript, and find_array sets
; var_kind again. They are live across the pager, rg_room and its
; merge of string pages, rg_grow, rg_mv, pg_shift and gc_swap,
; var_relink and mv_fill (a new variable, a new array), which is why
; those use only the three bytes between (mv_cnt, mv_k and pm_ above):
; a tenant of these three must not run between name_scan and PTRGET's
; last reader. (The check's lease starts in name_scan; PTRGET's ends
; end it, and for the name alone its caller does, after its last read:
; ERASE, COMMON, an FN call's parameter, the graphics' GET and PUT, and
; INPUT's first pass, which reads none.)
var_end         = fp_stk
var_key         = fp_eh
var_kind        = fp_cn

; The sound's statements (snd.asm: PLAY, SFX and INSTRUMENT; not its
; engine, which the tick calls and which names no byte of the run).
; None runs inside another statement, so S is theirs but for its
; owners, which they are not: GET and PUT, st_u's list, the tokenizer
; and list_line; they close no file and change no program (rl_*).
;
; PLAY and SFX. ps_n is held across the strings' expressions: S. The
; rest is set once every string is evaluated (ps_strs), and from there
; to the statement's end the only expression is mr_name's (=name; and
; X name;), which runs no function, no FN and no file statement: so X
; is free for the part's place and pt_bad, and rnd_rec for the note's
; and the drums' cells, across it, the pager, a new array (rg_room: no
; rl_*) and the wait for room in a queue (sn_qput's sn_brk: tm_wait
; and sig_get, which name no byte of the run). A part's place is
; swapped with its copy when another part is read (pt_swap): what the
; run holds between statements goes into the copies, which ps_strs sets
; again for every part it reads.
; The entry being made, pt_e, 16 bytes, runs from st_u+2 through TEMP2
; into fp_u+0 to +10. Its first five (the pitch, the length) are live
; across mr_name's FRMEVL (the cents' number): S and TEMP2 survive it.
; The other eleven are written only after the command's last number
; (sn_tail's @ent, dr_ent, sn_T, sn_pad) and are dead once sn_qput has
; copied them: across sn_pitch and the wait only, where no FIN, FOUT or
; maths runs and nothing is evaluated. (A drums' entry is copied with
; its last eight as they are, set or not: snd.asm sn_qput says why that
; is harmless.) sn_m is live across one number
; (mr_name): S. sn_t, pt_cn and sn_v are live where nothing is called
; but the string's reader (the pager) and x10_word: the cents are stored
; again after their number.
pt_ptr          = TEMP3         ; 2: the string read, a 64 KB address,
pt_len          = f_pos         ; and its bytes left (mr_fetch, macrostr.inc)
pt_xd           = f_pos+1       ; the X commands it is inside, 2 at most
pt_xpl          = f_pos+2       ; 2: the strings they are in, the low
pt_xph          = fs_num        ; 2: bytes, the high bytes,
pt_xln          = fs_num+2      ; 2: and their bytes left
pt_bad          = fs_num+4      ; $80: C-, B#, E# or F- (sn_lt); $40 R, P
.assert pt_len == pt_ptr+2 and pt_xln == pt_ptr+8 and pt_bad == pt_ptr+10, "pt_swap: the part's place, 10 bytes in a row"
dr_accp         = rnd_rec       ; the drum part's step: the drums accented
pt_nt           = rnd_rec+1     ; a note's number (N's), 0 a rest
pt_acc          = rnd_rec+2     ; sharp 1, flat $FF
dr_pend         = rnd_rec+3     ; the step's drums written ($BD's bits)
ps_n            = st_u          ; PLAY's and SFX's strings, counted
sn_m            = st_u+1        ; a number's limit (sn_nmax); INSTRUMENT:
                                ; a setting's largest, then its mask
pt_e            = st_u+2        ; 16: the entry being made
.assert pt_e+4 == TEMP2 and pt_e+5 == fp_u, "pt_e: st_u+2, through TEMP2, into fp_u"
sn_t            = fp_u+11       ; sn_tail's divisor, sn_pitch's step;
                                ; INSTRUMENT: a setting's byte, its bits
pt_cn           = fp_u+12       ; cents sharp, 0 to 99
sn_v            = fp_u+13       ; a number's value (sn_dnum)

; INSTRUMENT. Its target is held across the settings' expression: S,
; over PLAY's cells there. The settings' string is read as PLAY's are
; (pt_ptr, pt_len, set after that expression), a setting at a time
; (sn_one), which calls only the string's reader, ISLETC and x10_word:
; its name is in M, with sn_t and sn_v, and sn_m is PLAY's.
sn_tg           = rnd_rec+1     ; the target's kind (SN_TWO, SN_ONE, SN_OPL)
sn_off          = rnd_rec+2     ; 2: its place in a copy
sn_h            = fp_u+14       ; 2: a setting's name, packed

; PLAY(n) (snd.asm SND_PLAYN): its divide's remainder, with nothing
; called while it is live, beside its fs_num. It is a function, as LOC
; and LOF, f_pos's owners; nobody holds X where a function can run.
en_r            = f_pos         ; 2

; The graphics' statements (gfx.asm SCREEN; gset.inc, a mode's drawing
; code, which names its cells itself, at its start: a mode's overlay
; has them, and they are listed here by their bytes). None runs inside
; another statement, none is GET's or PUT's file form or an owner of
; st_u, and none closes a file or changes the program (rl_*): so S is
; theirs across their arguments. What a mode keeps from one statement
; to the next (its colours, the view, the window, the last point,
; DRAW's scale, angle and pen: defines.asm GV, gset.inc) is in its own
; frames, not here. The tick calls none of the drawing code.
;
; S. SCREEN: sc_v, rnd_rec's 4, from its arguments to gs_show, across
; their expressions, the frames' emptying, the loader and a new mode's
; start (gs_norm, which writes gv_arg, mc_val and fo, not these). VIEW
; and WINDOW: gv_arg, st_u+5, across the corners' and the colours'
; expressions. LINE: lbox, st_u+5, across its style's. CIRCLE: crad,
; cst, cen, cplotf, clinef, cdone and cbit, rnd_rec and st_u, 10 in a
; row, across its colour, angles and aspect. PAINT: psol, ptlen, pbord
; and pbg, st_u+1 to +4, across its border and background. DRAW:
; mc_ptr, mc_len and dflg in rnd_rec and dmr in st_u+0, across its
; string's expression and every command: mr_name's expression, the
; floats, the lines, and P's fill, whose own four are beside them.
;
; TEMP2: fo, the float code's axis, set and read with no expression
; between, across + - * /, the conversions, SIN and COS. POINT and PMAP
; set it inside any expression: so no statement holds it across one.
;
; X, from after a statement's last full expression. lsty, TEMP3, the
; style as it turns, from lsolc to the statement's last line; in LINE
; its default is set before the style's expression, which then gives
; another. clip's ccnt, ca1, ca2, cb1 and ce, f_pos and fs_num+0,
; across its floats. CIRCLE's csum and cpc, fs_num+1 to +4, through its
; loop, beside clip's and lsty when an arc's line is drawn. PAINT's
; queue, qn, qh, qt and pcap, TEMP3 to fs_num+1, from after rg_room
; (and its merge) to the fill's end, across the pager and ISCNTC: it
; draws no line, and under DRAW's P the line before it is done. DRAW's
; mc_got and mc_val, fs_num+2 to +4, a command's letter and number,
; across mr_name's expression (no function, no FN: nothing there
; writes X) and the command's floats; mr_name's own two bytes (dialect
; 5) are these, the letter being dead while a name is copied.
;
; M, with no expression, FIN, FOUT, LINPRT or series in the window.
; CIRCLE's cbx and cby, +6 to +9, through its loop: its lines' floats
; are singles' + - * /, GIVAYF and fp_whole (+10, +11), and the
; start's and the end's SIN is done before; dialect 5's Overflow
; message puts +6 to +14 back. PAINT's sneed0 and sneed, +0 and +1,
; with its queue: the fill runs the pager and ISCNTC only. GET's and
; PUT's, all 17 (gwb, alen, gwm, ghm, gcx, gcy, acc, gop, abits),
; from the end of garr: after it nothing is evaluated, and only the
; pager and the pixels' code run.
;
; L, with no float call, no expression and no PTRGET in the window:
; straight code in gset.inc, with cmpw, cpw, xb, int_neg and dline's
; steps inside at most. t (+0, +1): a row's offset, from rowof to
; pixad's or prb's read; rect's cut's way; gphdr's words; ppx's mask.
; u (+2, +3): a fill row's address, from pixad to rect's last row;
; gphdr's count. ld (+0 to +3): dline's steps, after clip and pixy,
; dead before rect. oc and oc2 (+4, +5): clip's codes, dead before its
; floats. sum (+4, +5): dline's sum, through its pixels. ct (+0, +1):
; cangle's count. PTRGET's name is on +0, +4 and +5: garr reads it
; before any of these is set, and an expression's subscripts keep it
; on the stack.
sc_v            = rnd_rec       ; 4: SCREEN's arguments as read: mode,
                                ; console, apage, vpage; $FF for one left
                                ; out
gv_arg          = st_u+5        ; VIEW and WINDOW: bit 7 none (alone), bit
                                ; 6 SCREEN; VIEW: bit 5 a fill, bit 4 a
                                ; border

; (mr_name's mr_ng and mr_nb, in the sound's statements: snd.asm gives
; them fp_eh and fp_cn, for the copy of a name, before its FRMEVL. The
; names are each includer's own, so they are not here; DRAW's are its
; mc_got and mc_val, above.)

; ----------------------------------------------------------------------------
; $0200-$08FF: the line buffers and the paging tables, at fixed places
; below the frames. Not in the image: COLD_START sets them up.
; ----------------------------------------------------------------------------

; LINE_MAX: the longest line, in characters: what the line editor gives
; (init.asm), and what LOAD, INPUT # and LINE INPUT # read into INBUF, and
; the longest listing a program line may have (kbuf_fits, RENUM). With
; INBUF's "," before it and its 0 after it, such a line fills $0200-$02FF.
LINE_MAX        = 254

; INBUF1, INBUF: a line from the console or a file. INBUF1 ($0200) is the
; "," INPUT puts before a reply; the line is at INBUF, $0201 to $02FF:
; LINE_MAX characters and the 0 after them.
.segment LINEBUFS, at=$0200, size=$0200
INBUF1:         .res uint8
INBUF:          .res LINE_MAX + 1
.assert INBUF + LINE_MAX + 1 == $0300, "INBUF: LINE_MAX and the 0"

; INBUF holds a line only while it is read and parsed. Its users:
; - INLIN (inline.asm): a line typed at the prompt, or LOAD's or MERGE's
;   lines from a file, as many as fit (lsav_mode: all of INBUF is theirs
;   till the file ends), until the main loop has crunched it
;   into KBUF (PARSE_INPUT_LINE) or, a numbered line, put it in the
;   program; tab completion (tabcomp.asm) lists a line into it, inside
;   INLIN. A typed line runs from KBUF, so INBUF is idle while it runs.
; - LIST and SAVE (program.asm list_buf): each line, listed, then printed.
; - the line offer (typed.asm): a line refused with Line buffer overflow,
;   or AUTO's number, waits there from the error or AUTO's
;   prompt to the next INLIN at the prompt (offer_poke). No statement
;   runs between (a trapped error drops the offer).
; - keyboard INPUT and LINE INPUT (input.asm, file.asm), RANDOMIZE's prompt
;   (rnd.asm): the reply, while the statement reads it. INPUT parses it
;   item by item, and between items evaluates the next variable's
;   subscripts: any expression, so any function (FIN, FOUT, the maths,
;   STR$, VAL, CVI, EOF, LOC, LOF...) may run then, and none may write
;   INBUF.
; - INPUT # and LINE INPUT # (file.asm put): an item, from
;   in_item or in_line to in_assign (FIN, or a new string). Subscripts
;   are evaluated before the item is read.
; - init.asm: the command line, at start-up (read into INBUF1's page).
; So a variable may live in INBUF only when it is set and read inside
; one statement that reads no line into INBUF (none of those above), and
; that no function sets: no expression can then reach it while a line
; is there, and no line is there while it is in use. The ones here
; (in_u) are such statements' own; each is set in its statement before
; it is read, so they need no start value. They do not overlap each
; other.
; Anything that runs between statements (an error, Break)
; leaves them dead.
; ----------------------------------------------------------------------------
in_u            = INBUF
; RENUM (typed.asm)
ren_lnum        = in_u              ; the line it is in, as it was, 2
ren_p1          = ren_lnum+2        ; ren_next_lc: the bytes before
ren_p2          = ren_p1+1
ren_p3          = ren_p2+1
ren_tm          = ren_p3+1          ; bit 7: in ON TIMER's statement
ren_end         = ren_tm+1          ; (ren_nn, ren_mm and ren_inc beside
                                    ; AUTO's words: typed.asm ln_words)
; FOR's start value (flow1.asm, dialect 5)
for_val         = ren_end+1         ; the start value, BYTES_FP
                                    ; (for_end, for_lin, for_depth and
                                    ; for_typ: zero page's scratch run)
; CHAIN (chain.asm), until it starts reading the file.
chn_dl          = for_val+BYTES_FP  ; DELETE's text place (TXTPTR, TXTPG);
                                    ; page 0: no DELETE
chn_ae          = chn_dl+2          ; an array's end, 2 (64 KB)
chn_t           = chn_ae+2
; (ERASE's and CHAIN's ary_pack's pk_ bytes: zero page's scratch run.)
in_u_end        = chn_t+1
.assert in_u_end <= INBUF + LINE_MAX + 1, "in_u: more than INBUF"
; PRINT USING's number is laid out from in_u_end on (using.asm).

; KBUF: a typed line without a number, crunched, as it runs (program.asm).
; The ":" where its first statement starts is at KBUF-1 ($0300); the
; crunched line is from KBUF ($0301) on: at most 250 bytes, then its 0
; (crunch_put) and the two 0s after it (PARSE_INPUT_LINE), up to KBUF+252.
                .res 1              ; its ":"
KBUF:           .res 253
.assert KBUF + 252 < PG2FR, "KBUF: past its page"
; snd_in: not 0 while the sound's code is in its frames, from before its
; asset is read till snd_back (sound.asm). Only a debugger reads it
; (msbasic.asm, loaded=).
snd_in:         .res uint8

; INBUF1's and KBUF-1's pages in the 64 KB, kept in frames $02 and $03
; (paging.asm): a text address in INBUF is (offset, PG_INBUF), one in KBUF
; (offset, PG_KBUF). So INBUF1 is the 64 KB address $0000, KBUF-1 $0100.
PG_INBUF        = 0
PG_KBUF         = 1
.assert <INBUF1 == 0 and <(KBUF-1) == 0, "INBUF1, KBUF-1: page starts"

; The paging tables, a page each (paging.asm; init.asm COLD_START sets them up). A
; frame is a RAM page that holds a 64 KB page; it is named by its high
; byte, never 0. The fifth, PGSLOT, is in XRAM (xram.asm XR_SLOT): it is
; read only on a miss, beside a RIA operation (paging.asm pg_sl).
.segment PAGEMAP, at=$0400, size=$0100
PG2FR:          .res uint8 * 256    ; 64 KB page -> its frame; 0: not in RAM
.segment FRAMEMAP, at=$0500, size=$0080
FR2PG:          .res uint8 * 4      ; frame -> its 64 KB page; for a frame
                                    ; of the clock's, 0: empty, 1: lent
                                    ; (entries 2 and 3: INBUF1's and KBUF's
                                    ; pages)
; Entries 4 to 8: those pages are these tables and SPFREE, never frames.
; Start-up zeroes them with FR2PG's bottom half (init.asm), before
; anything there is used.
def_seg:        .res uint8  ; DEF SEG: bit 7 set XRAM, 0 the 6502's memory
                            ; (misc2.asm, poke.asm)
tm_n:           .res uint32 ; ON TIMER's n in ms, low byte first (events.asm):
                            ; read only once tm_set is not 0
.assert FR_FIRST > >SPFREE and def_seg == FR2PG + (>PG2FR) and tm_n + 4 == FR2PG + FR_FIRST, "def_seg, tm_n: FR2PG's entries for the tables' pages must be no frame's"
                .res $77            ; (the frames from FR_FIRST up to $7F;
                                    ; the top half is VARIABLES, below)
.segment PAGEINFO, at=$0600, size=$0300
PGUSED:         .res uint8 * 256    ; page -> not 0: used lately
PGSTATE:        .res uint8 * 256    ; page -> 0: its slot holds it as it
                                    ; is; else the slot is stale
PG_FRESH        = $40               ; PGSTATE of a page never written (any
                                    ; value but 0 and PG_JUNK would do)
PG_JUNK         = $FF               ; PGSTATE of a string page whose old
                                    ; bytes are not wanted (gc.asm): brought
                                    ; in, it is not zeroed, and it is not
                                    ; written when it leaves (till it is
                                    ; written: MAPW makes it stale)
                                    ; (frames are below $FF)
; SPFREE: a string page -> its free bytes, F (string.asm GETSPA, gc.asm): they
; are at its bottom, [0, F), and its strings fill F up to its top (256,
; or $FC in page $FF). 255: empty; 0: full, or locked (gc.asm). An entry
; for a page below sp_lo means nothing.
SPFREE:         .res uint8 * 256

; FRAMES: the pager's frames start here, a page each, and run up to
; MEMTOP, the byte below HEADER (header.asm). While INIT runs they stop
; below the image; then INIT's pages are frames too (init.asm
; init_done).
FRAMES          = frames.start
FR_FIRST        = >FRAMES           ; the clock's first frame

; The 64 KB (paging.asm, region.asm). These are 64 KB addresses, not RAM.
; TXTTAB: the program's text starts here, with the 0 before the first
; line (pages 0 and 1 are INBUF's and KBUF's).
TXTTAB          = $0200
.assert <TXTTAB == 0, "TXTTAB: on a page boundary (string.asm STRLT2)"
; FAKE_END: the fake end of program (program.asm main_loop, init.asm
; COLD_START), ":" and three 0s, the top 4 bytes of the 64 KB. MEMSIZ:
; the strings' top, the first byte above string space: they grow down
; from below FAKE_END.
FAKE_END        = $FFFC
MEMSIZ          = FAKE_END

; ----------------------------------------------------------------------------
; Cold variables: few references each. Plain RAM: VARIABLES, the top half
; of FR2PG ($0580-$05FF: no frame is $80 or above, header.asm), and
; BUFFERS, at the top of the image (its last segment: no file bytes). Like
; zero page they hold whatever was there until BASIC sets them, except
; buf_clr..buf_clr_end, which COLD_START clears as it clears zp_clr.
; VARIABLES is kept full, each byte there one less in the image: these
; up to buf_clr, and from the code file.asm's f_fd, f_reclen and
; f_bufhi, var.asm's DEFTBL and opt_seen and chain.asm's chn_line: each
; is set before it is read (so are dialect 5's vp_l to vp_sus, which fill
; it).
; ----------------------------------------------------------------------------
.segment BUFFERS, type=res
.segment VARIABLES, at=$0580, size=$0080, type=res
.assert VARIABLES.start == FR2PG + $80, "VARIABLES: not FR2PG's top half"
.assert VARIABLES.size == $80, "VARIABLES is not full: move variables into it (ram.asm)"
; (The pager's swap_fd, swap_pos, pg_lo, pg_hi, pg_hand and pm_a are
; operands in paging.asm; pm_p, pm_q and pm_r: the scratch run.)
; The regions of the 64 KB (region.asm; VARPG, VAREND and STREND are in
; zero page). Pages are named by their number (a 64 KB address's
; high byte).
; (TXTEND: zero page)
TRAPPTR:        .res uint16 ; ON ERROR GOTO line's address less 1 (a TXTPTR);
                            ; high byte 0 = no trap (program text is at $0900 up)
; IN THIS ORDER, ARYTAB to RBTAB: rg_mv adds to the page bytes as
; ARYTAB+1, +3, +5 (rg_what fills the gap; ARYPG and ARYEND are in
; zero page's block; rg_room's pages, rg_step's page to go to and
; rg_mv's first page are operands, region.asm).
ARYTAB:         .res uint16 ; the first array (ARYPG's start, or past a gap)
ARYLAST:        .res uint16 ; the last array (when ARYTAB is not STREND)
rg_what:        .res uint8  ; what moves with the arrays (rg_mv)
RBTAB:          .res uint8  ; the record buffers' first page
.assert ARYLAST == ARYTAB+2 and RBTAB == ARYTAB+5, "rg_mv: ARYTAB to RBTAB out of order"
tm_left:        .res int32  ; the ms left till ON TIMER's event, less 1
                            ; (negative: due). Low byte first (events.asm:
                            ; tm_start sets it, and tm_tick reads it only
                            ; once tm_set is not 0; tm_base, the ms clock
                            ; when last read, is tm_tick's operands)
; FOUTBUF: a number's text, PRINT's, STR$'s and LIST's (numout.asm; and
; HEX$'s and OCT$'s, string.asm; and DATE$'s and TIME$'s text, clock.asm).
; The longest: a byte before it, 1.23456789012345678D+29, and the 0.
FOUTBUF:        .res 25
FOUTBUF_END:
.if PAGER_TEST
.segment BUFFERS                ; (no room in VARIABLES)
; The test build's (pgtest.asm): PGT's operation and arguments, its answer,
; the clock range a sandbox saved, and counts of the pager's seeks, reads
; and writes of basic.tmp (they wrap). COLD_START zeroes pgt_lo to pgt_nofit.
pgt_op:         .res uint8
pgt_a:          .res uint8 * 3
pgt_res:        .res uint8
pgt_lo:         .res uint8  ; 0: no sandbox
pgt_hi:         .res uint8
pgt_seeks:      .res uint8
pgt_reads:      .res uint8
pgt_writes:     .res uint8
pgt_mg:         .res uint16 ; merges run (gc.asm sp_merge), wrapping
pgt_sd:         .res uint16 ; slides (gc.asm sf_slide), wrapping
pgt_cross:      .res uint8  ; bit 7: ln_ram copies every line that crosses
pgt_nofit:      .res uint8  ; bit 7: a merge's moves find no page with room
pgt_bits:       .res uint8 * 4 ; pgt_spchk's: where it found a fault
.segment VARIABLES
.end
; The whole text area's width and height, in this order (gfx.asm tty_size).
scr_w:          .res uint8
scr_h:          .res uint8
; The text window (VIEW PRINT, gfx.asm), from 1: its left column, top
; line, right column and bottom line, in this order; read only once
; VIEW PRINT has set them (vp_on: zero page). vp_sus: not 0 while the
; window waits for CONT; never while one is set (vp_set's callers clear
; it first, vp_drop clears vp_on). Dialect 4's are in BUFFERS: its
; NAMBUF fills VARIABLES.
.if DIALECT == 4
.segment BUFFERS
.end
vp_l:           .res uint8
vp_t:           .res uint8
vp_r:           .res uint8
vp_b:           .res uint8
vp_sus:         .res uint8
.segment VARIABLES
; Program text's (text.asm): a line's header (hdr_rd, hdr_wr), and
; ln_ram's line (its address, bnc_at and bnc_ath, its length, bnc_len,
; and bnc_fr are operands in text.asm; bnc_w is below, in buf_clr).
.if DIALECT == 4
; NAMBUF: dialect 4's name, where VARNAM always points (init.asm): the
; bucket (its characters' sum) at +2, its one or two characters from +3.
NAMBUF:         .res 5
.end
lst_at:         .res uint16 ; LIST's line (program.asm list_lines)
ren_at          = lst_at    ; RENUM's (typed.asm), which runs no LIST
cst_b:          .res BYTES_VAL ; a constant's bytes, copied when they
                            ; cross a page (eval.asm CONST_EL)
.segment BUFFERS
; The variables' bucket heads (var.asm): each chain's first entry, a 64 KB
; address; vh_hi 0: an empty chain. var_clear empties them. In one page
; (the assert at buf_end).
vh_lo:          .res uint8 * VAR_HEADS
vh_hi:          .res uint8 * VAR_HEADS
vh_end:
buf_clr:
bnc_w:          .res uint8  ; ln_ram's line: bit 7 to be written, bit 0 a copy
fs_fr:          .res uint8 * 3 ; the frames FILES, KILL and NAME borrowed (file.asm);
                            ; 0: none
dot:            .res uint16 ; the current line, "." (typed.asm)
timer_base:     .res uint8 * 16 ; TIMER(x)'s four clocks at RUN (timer.asm)
; Event trapping (events.asm). ev_init clears ev_state to ev_end (CLEARC):
; every event off, with no line.
ev_state:       .res uint8 * EV_N ; each event's EV_ON, EV_STOP, EV_REQ
ev_lo:          .res uint8 * EV_N ; its subroutine's address less 1 (a TXTPTR),
ev_hi:          .res uint8 * EV_N ; high byte 0: none
tm_set:         .res uint8  ; ON TIMER: not 0 once one has been given
pl_arm:         .res uint8  ; ON PLAY armed: not 0 from an MB PLAY that queued
                            ; music till its trap comes due, PLAY 0, or MF
                            ; (the sound code, snd.asm en_trap and sn_arm)
pl_n:           .res uint16 ; ON PLAY's n, 0 before one is given; just under
                            ; vs_n (tick.asm ON_PLAY). Low byte first
vs_n:           .res uint16 ; ON VSYNC's n, 0 before one is given (the
                            ; frames left, vs_left: zero page). Low byte first
ev_end:                 ; (tm_left, the ms left till ON TIMER's event:
                        ; VARIABLES)
; The tick's (tick.asm; irq_flags: zero page). dv_prime: a device's IRQ_
; bit while the next tick only copies it (its ON, tick.asm ev_start).
; (dv_up, the buttons that went down in the device the tick reads, is
; an operand: tick.asm dv_end.)
dv_prime:       .res uint8
; The tablet's (tick.asm): tb_v, the program's cursor and status
; (TABLET(-1) and TABLET(-2)), then the wheel's and the pan's counters
; when TABLET(-3) and TABLET(-4) last read them, in the tablet's order;
; tb_rec, the contact TABLET(c,0) last read, as the tablet has it.
tb_v:           .res uint8 * 4
; The program's cursor, as LOCATE set it (screen.asm): scr_cv 1 hidden,
; scr_cs its shape (0 the terminal's own). CLEARC clears them. scr_tv
; and scr_ts: the same, as last sent to the terminal (CLEARC keeps them).
scr_cv:         .res uint8
scr_cs:         .res uint8
scr_tv:         .res uint8
scr_ts:         .res uint8
tb_rec:         .res 4
; (g_flip is not 0 while a page to show waits for the tick, which writes
; g_fv, its XRAM address, into the bitmap's configuration between frames
; (SCREEN, gset.inc gs_show). Both are the tick's operands, tick.asm.)
; String space's locks (gc.asm): each one's page (0: free) and F. IN THIS
; ORDER (pgtest.asm pgt_sp reads through both).
lk_pg:          .res uint8 * SP_LOCKS
lk_f:           .res uint8 * SP_LOCKS
.assert lk_f == lk_pg + SP_LOCKS, "pgt_sp: lk_pg, then lk_f"
buf_clr_end:
; The tick's own: each device as it last read it (tick.asm, dv_copy's
; DV_ offsets): the key map (byte 0's four low bits, which are no keys,
; set), the gamepads' button bytes, the tablet's wheel and pan and its
; contacts' buttons. (vs_last, the RIA's frame counter at the last
; tick, and irq_t are its operands.)
dv_copy:        .res uint8 * DV_END
; The name PTRGET (var.asm) has read: VARNAM (zero page) points at it,
; laid out as an entry: its bucket at (VARNAM),2, its characters from
; (VARNAM),3. var_key: its type and length, as an entry keeps them;
; var_end: 3 + its length (the value's offset in an entry); var_kind:
; what PTRGET looks for, ORed into the first letter: 0 a variable, $20
; an array, $80 an FN name. nam_at: the name's token (var.asm nam_where).
.if DIALECT == 5
; NAMBUF: dialect 5's VARNAM points 1 byte before the name's NAMPFX, in
; the text (CHRGET's frame), or at a copy here (namecross.asm, for one that
; reaches its page's end; nam_copy, ARRAY's): NAMPFX at +1, the
; bucket at +2, the letters from +3, and the byte after them (at most
; +3+NAMLEN: a name too long is a Syntax error before anything is
; written past). FLAG: NAMBUF (in BUFFERS, the image's last segment) is
; on a page above every frame's, so VARNAM's high byte alone tells a
; copy from a name in the text.
NAMBUF:         .res 3+NAMLEN+1 ; (dialect 4's is in VARIABLES)
.end
buf_end:
; vh_lo and vh_hi (above, before buf_clr) lie buf_end - vh_end bytes
; below the interpreter's end, where the loader starts, so both are in
; one page, and var_find's reads by index cost no extra cycle.
.assert main.end == buf_end, "buf_end is not the end of BUFFERS"
.assert >(LOADER.start - (buf_end - vh_end) - 1) == >(LOADER.start - (buf_end - vh_end) - 2 * VAR_HEADS), "vh_lo and vh_hi cross a page: move them in BUFFERS (ram.asm)"
