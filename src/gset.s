; ----------------------------------------------------------------------------
; A MODE'S DRAWING CODE, both dialects: the code that draws, for one
; graphics mode, its size and depth fixed. It is assembled once for each
; mode, 1 to 12, in each dialect (msbasic.s), each in its own scope and
; segment, with MODE set; the link writes each to a file of its own, the
; ROM's asset dialect-<label><letter> (dialect.cfg, CMakeLists.txt), and
; SCREEN reads it with the loader to run at GS_JT (gfx.s SCREEN). The
; variables come first (defines.s GV), then the jump table, so gfx.s
; finds both at the same place whatever the mode.
;
; A colour past the last slot is an Illegal function call (GW-BASIC
; draws its drawing statements' in the last); a coordinate is rounded as each dialect
; rounds (AYINT).
;
; The picture is mode 3's bitmap (vga.rst): row by row from the top, each
; row BPR bytes, the leftmost pixel of a byte in its top bits. XRAM is
; reached through portal 0: a pixel is read, changed and written with a
; step of 0, and a run of whole bytes written with a step of 1.
;
; A point is clipped to the view (gv_cx1 to gv_cy2, absolute) before it
; is drawn or read. With a window a coordinate is a single, mapped onto
; the view as relative = (wo - value) * ws for each axis (w_scale), which
; is GW-BASIC's mapping: the window's corners land on the view's
; corners, y going up without SCREEN.
; ----------------------------------------------------------------------------

; The mode (the manual's table, basic-g.rst Screen): its width, height
; and bits a pixel. Modes 1 to 9 are 320 wide, 240, 200 then 180 tall, at
; 1, 2 then 4 bits; 10 to 12 are 640 wide at 1 bit, 480, 400 then 360
; tall.
.if MODE <= 9
WID     = 320
BPP     = 1 << ((MODE - 1) .mod 3)
HGT     = 240 - ((MODE - 1) / 3) * 40 + ((MODE - 1) / 6) * 20
.else
WID     = 640
BPP     = 1
HGT     = 480 - (MODE - 10) * 80 + ((MODE - 10) / 2) * 40
.endif
.assert HGT = 240 .or HGT = 200 .or HGT = 180 .or HGT = 480 .or HGT = 400 .or HGT = 360, error, "the mode's height"
BPR     = WID * BPP / 8         ; bytes a row: 5 << RS
RS      = 3 + (BPR >= 80) + (BPR >= 160)
.assert BPR = 5 << RS, error, "a row's bytes are 5 << RS"
PSZ     = BPR * HGT             ; a page's bytes
NPG     = (::XR_PIC_END - ::XR_PIC) / PSZ ; the pages that fit
; The VGA (vga.rst, Canvas Types, Mode 0): the canvas of the mode's own
; size (console 0 and 1); the terminal's rows there, PX scanlines each.
.if WID = 320
CANVAS  = 1 + (HGT = 180) + (HGT = 200) * 4
.else
CANVAS  = 3 + (HGT = 360) + (HGT = 400) * 3
.endif
PX      = WID / 40
; Console 1: the terminal from scanline 0 to the end of its last whole
; row (C1END, 0 for the canvas's foot where the rows fill it), so its
; rows sit on the picture's rows: a terminal whose rows do not fill the
; canvas would be centred by the VGA with BEGIN and END 0 (vga.rst Mode 0;
; firmware core/vga/mode/mode0.h mode0_layout).
C1END   = (HGT / PX * PX) * (HGT .mod PX <> 0)
; Console 2 (modes not 240 or 480 tall): the 640 by 480 canvas, for text
; of 80 columns whatever the mode; the picture, its pixels doubled when
; it is 320 wide (C2DBL, mode 3's options), then C2ROWS rows of text right
; under it, C2PX scanlines each, together in the middle, the scanlines
; left over split above (C2TOP) and below. The picture from C2TOP (mode
; 3's BEGIN, and its y_pos_px so its top row shows there: vga.rst Modes)
; to C2BEG, the terminal from there to C2END.
C2CAN   = 3
C2HGT   = 480
C2PX    = 16
C2DBL   = (WID = 320) * $30
C2PIC   = HGT * (640 / WID)
CON2    = C2PIC < C2HGT
C2ROWS  = (C2HGT - C2PIC) / C2PX
C2TOP   = (C2HGT - C2PIC - C2ROWS * C2PX) / 2
C2BEG   = C2TOP + C2PIC
C2END   = C2BEG + C2ROWS * C2PX
.assert (CON2 = 0) .or (C2ROWS * 80 >= ::LINE_MAX), error, "console 2: the text holds a whole line, so the prompt can use it (gfx.s g_prompt)"
; For SCREEN's table (msbasic.s g_mtab): the pages, and bit 7 no console 2.
MFLAGS  = NPG | ((1 - CON2) << 7)

PPB     = 8 / BPP               ; pixels a byte
.if BPP = 1
SH      = 3                     ; a pixel's byte: x >> SH
.elseif BPP = 2
SH      = 2
.else
SH      = 1
.endif
LAST    = (1 << BPP) - 1        ; the last palette slot

; The mode's own variables, after GV's (defines.s GS_OWN): DRAW's
; singles (gs_draw): the angle's cosine twice, then its sine and less
; its sine, the pen's exact place, x then y, and a move, x then y.
; In the first page, as GV's are (ldfac).
; Others are operands of the code that reads them most: pat, the colour
; in every pixel of a byte (dline); a fill's row (rrow): lm and rm, its
; masks at its left and right ends, nb, its bytes past the first.
dcs     = GV_BASE + .sizeof(GV)
dsn     = dcs + 8
dfx     = dsn + 8
dd      = dfx + 8
.assert dd + 8 = GS_JT, error, "the mode's own variables: GS_OWN (defines.s)"
.assert GS_JT_END <= GS_BASE + $100, error, "the mode's variables leave its first page"
ft      = gv_nw

; What a statement works with and nothing keeps after it is in zero
; page's scratch run, on bytes dead while it is live (ram.s, THE RUN'S
; TENANTS, the graphics': the rules, and why each holds).
;
; On TEMP2, which no float, no pager and no wait writes: fo, the axis
; of the float code (0 x, 4 y: each; fadr), set and read with no
; expression between: POINT and PMAP, inside any expression, set it.
fo      = TEMP2
;
; In the arithmetic's six (L): live where no float call, no expression
; and no PTRGET runs.
; t, a word: rowof's product, a row's offset in the page (pixad, prb);
; rect's @cut's way; gphdr's words; ppx's mask. u, uh: a fill row's
; XRAM address, from pixad to rect's last row (rrow); gphdr's count.
; ld, 4: dline's steps, x then y, set after clip and pixy and dead
; before rect: over t and u. oc, oc2: clip's codes, dead before its
; floats; sum, sumh: dline's sum, set after clip: over them.
t       = fp_stk
u       = fp_t
uh      = u + 1
ld      = fp_stk
oc      = fp_eh
oc2     = fp_cn
sum     = fp_eh
sumh    = sum + 1
.assert uh = fp_xb .and ld + 4 = oc .and oc2 = oc + 1, error, "t, u, ld, oc: the arithmetic's six, in a row"
;
; In the expression's (X), from after the statement's last full
; expression, across floats. lsty, a word: the line's style, turning,
; from lsolc or LINE's style to the statement's last line (in DRAW, to
; each line's end). clip's: ccnt, the tries left; ca1, ca2, cb1, ce,
; the coordinates' offsets.
lsty    = TEMP3
ccnt    = f_pos
ca1     = f_pos + 1
ca2     = f_pos + 2
cb1     = f_pos + 3
ce      = fs_num
.assert ce = ccnt + 4, error, "clip's five: in a row"
;
; In the statement's (S), across its expressions. lbox: LINE's B (bit
; 7) and F (bit 6). (gv_arg, VIEW's and WINDOW's, is on the same byte:
; ram.s.)
lbox    = st_u + 5
;
; CIRCLE's. In S, across its later arguments: crad, the radius; cst and
; cen, the start's count and the end's, IN THIS ORDER (cst,x); cplotf,
; not 0: the points not between are drawn; clinef, bit 0 a line at the
; start, bit 7 at the end; cdone, the same bits: that line drawn; cbit,
; the whole circle's flag (plot8), in cangle the angle's bit, then its
; eighth. In X and in the conversions' +6 to +9 (M), from after the
; last argument, across its lines' floats (singles' + - * /, GIVAYF and
; fp_whole write neither): csum, the sum; cpc, a place's count; cbx and
; cby, X and Y doubled, IN THIS ORDER (cbx,x). In L: ct, cangle's
; count, with no call in its window.
crad    = rnd_rec
cst     = rnd_rec + 2
cen     = st_u
cplotf  = st_u + 2
clinef  = st_u + 3
cdone   = st_u + 4
cbit    = st_u + 5
csum    = fs_num + 1
cpc     = fs_num + 3
cbx     = fp_u + 6
cby     = fp_u + 8
ct      = fp_stk
.assert cen = cst + 2, error, "CIRCLE: cst, then cen"
;
; PAINT's. In S, across its later arguments, and under DRAW's P beside
; DRAW's own: psol, bit 7 a tile, bit 6 DRAW's P (no strings merged);
; ptlen, the tile's length; pbord, the border's colour (its pattern:
; pbpat); pbg, the background's byte. In X, from after rg_room to the
; fill's end, across the pager: the queue, qn its runs, qh and qt its
; head and tail, IN THIS ORDER (stz qn,x; qh,x), and pcap, its room. In
; M, the same while: sneed0 and sneed (scan, find).
psol    = st_u + 1
ptlen   = st_u + 2
pbord   = st_u + 3
pbg     = st_u + 4
qn      = TEMP3
qh      = f_pos
qt      = f_pos + 2
pcap    = fs_num
sneed0  = fp_u
sneed   = fp_u + 1
.assert qh = qn + 2 .and qt = qh + 2, error, "PAINT's queue: qn, qh, qt"
;
; DRAW's. In S, through every command, across mr_name's expression, the
; floats, the lines and P's fill: the macro reader's string, mc_ptr its
; place (64 KB: mread.inc reads through it) and mc_len the bytes left;
; dflg, bit 7 B, bit 6 N, for the next move; dmr, M's kind ($FF to a
; place, 0 by a move), or a direction's signs. In X, which mr_name's
; expression can't write (no function, no FN): mc_got, a command's
; letter till its number, then bit 7 set when one was given; mc_val,
; the number. mr_name's two bytes (mname.inc, dialect 5), live only
; while it copies a name, are these two: the letter is dead by then.
mc_ptr  = rnd_rec
mc_len  = rnd_rec + 2
dflg    = rnd_rec + 3
dmr     = st_u
mc_got  = fs_num + 2
mc_val  = fs_num + 3
mr_ptr  = mc_ptr                ; (mread.inc)
mr_len  = mc_len
mr_ng   = mc_got                ; (mname.inc)
mr_nb   = mc_val
;
; GET's and PUT's (the graphics form). In M, all of it, from the end of
; garr, after which nothing is evaluated and no float or conversion
; runs: only the array's reader and writer (the pager) and the pixels'
; code. gwb and ghb, the header: the width in bits and the height, IN
; THIS ORDER; alen, the array's bytes; gwm and ghm, the width and
; height less 1, IN THIS ORDER after gwb's (gphdr); gcx and gcy, the
; pixels and rows left, IN THIS ORDER (gdec); acc, the byte being
; shifted; gop, PUT's action; abits, acc's bits so far (GET) or left
; (PUT).
gwb     = fp_u
ghb     = fp_u + 2
alen    = fp_u + 4
gwm     = fp_u + 6
ghm     = fp_u + 8
gcx     = fp_u + 10
gcy     = fp_u + 12
acc     = fp_u + 14
gop     = fp_u + 15
abits   = fp_u + 16
.assert abits = fp_sg, error, "GET's and PUT's: the conversions' 17"

gs_start:
        jmp     gs_init
        jmp     gs_show
        jmp     gs_redo
        jmp     gs_norm
        .assert * = GS_COLS, lderror, "the palette's slots: GS_COLS"
        .byte   LAST + 1
        .assert * = GS_WT, lderror, "the statements' entries: GS_WT"
        .word   gs_palette      ; IN THIS ORDER: defines.s GW_PALETTE up
        .word   gs_pcopy
        .word   gs_psetst
        .word   gs_preset
        .word   gs_pointf
        .word   gs_pmapf
        .word   gs_viewst
        .word   gs_windowst
        .word   gs_line
        .word   gs_circle
        .word   gs_paint
        .word   gs_draw
        .word   gs_getput
        .word   gs_clsst
        .assert * - gs_start = GS_JT_END - GS_JT, error, "the drawing code's jump table"

; The screen's corners: the last x and y (the width and height less 1)
; the second.
scr0:   .word   0, 0
wh1:    .word   WID - 1, HGT - 1

; A pixel's bits in its byte (pmask), and those of the pixel and the
; pixels to its right (lmask) and to its left (rmask), by x mod PPB.
pmask:
.repeat PPB, i
        .byte   (LAST << (8 - BPP * (i + 1))) & $FF
.endrepeat
lmask:
.repeat PPB, i
        .byte   $FF >> (BPP * i)
.endrepeat
rmask:
.repeat PPB, i
        .byte   ($FF << (8 - BPP * (i + 1))) & $FF
.endrepeat

; The palette's defaults: the RIA's ANSI colours (core/term/color.c), as
; the terminal's text colours are. 1 bit: ANSI 0 and 7; 2 bits: 0 to 3;
; 4 bits: 0 to 15. Colour 0 has no alpha bit, as the RIA's (macros.s
; ansi).
paltab:
        ansi    0, 0, 0, 0
.if BPP = 1
        ansi    229, 229, 229, 1
.else
        ansi    205, 0, 0, 1
        ansi    0, 205, 0, 1
        ansi    205, 205, 0, 1
.endif
.if BPP = 4
        ansi    0, 0, 238, 1
        ansi    205, 0, 205, 1
        ansi    0, 205, 205, 1
        ansi    229, 229, 229, 1
        ansi    127, 127, 127, 1
        ansi    255, 0, 0, 1
        ansi    0, 255, 0, 1
        ansi    255, 255, 0, 1
        ansi    92, 92, 255, 1
        ansi    255, 0, 255, 1
        ansi    0, 255, 255, 1
        ansi    255, 255, 255, 1
.endif

; ----------------------------------------------------------------------------
; gs_init — a new mode: its size, the palette's defaults, the whole
; screen as the view with no window and the last point at its centre,
; DRAW's scale and angle, and every page cleared; then it is shown, with
; its colours (the last slot and 0) and the text cleared.
; ----------------------------------------------------------------------------
gs_init:
        lda     #LAST           ; (gv_fg and gv_bg are col_mode's, below)
        sta     gv_c
        jsr     gs_norm
        jsr     gs_pal
        lda     #<XR_PIC        ; every page cleared
        ldy     #>XR_PIC
        jsr     xr_at
        ldx     #>(XR_PIC_END - XR_PIC)
        ldy     #0
        tya
        jsr     xfill
        sec                     ; (a new mode)
        jsr     gs_show
        jsr     col_mode        ; (screen.s) its colours, and the text
        jmp     gs_ctxt         ; cleared, as GW-BASIC does
; gs_norm — RUN's too (gfx.s g_run): no window, DRAW's scale and angle,
; and the whole screen as the view, the last point at its centre.
gs_norm:
        stz     gv_won
        lda     #4              ; DRAW: S4, TA0
        sta     dscl
        scr_take SC_MRN, mc_val, 2
        stz     mc_val
        stz     mc_val+1
        jsr     dangs
        scr_drop SC_MRN, mc_val, 2
        lda     #$80            ; VIEW alone
        scr_hold SC_GVA, gv_arg, 1
        sta     gv_arg
        jmp     gs_view
; xfill — A written through portal 0, Y bytes (256 for 0), then X less 1
; pages more (CLS 0).
xfill:  sta     RIA_RW0
        dey
        bne     xfill
        dex
        bne     xfill
        rts
.assert <(XR_PIC_END - XR_PIC) = 0, error, "gs_init: the picture is whole pages"

; dline's steps, called at its lsa and lsb, which hold their low bytes:
; here, where every mode has them in one page. lxinc, lxdec — the pixel
; one right, one left: its bits lmk, ADDR0 its byte. lystep — one down.
; A changed, X and Y kept.
lxinc:
.if BPP = 1
        lsr     lmk
        bcc     lx_rts
        ror     lmk             ; ($80)
.elseif BPP = 2
        lda     lmk
        lsr     a
        lsr     a
        bne     :+
        lda     #$C0
        inc     RIA_ADDR0
        bne     :+
        inc     RIA_ADDR0+1
:       sta     lmk
        rts
.else
        lda     lmk
        eor     #$FF
        sta     lmk
        bpl     lx_rts          ; ($0F: the same byte)
.endif
.if BPP <> 2
        inc     RIA_ADDR0
        bne     lx_rts
        inc     RIA_ADDR0+1
.endif
lx_rts: rts
lxdec:
.if BPP = 1
        asl     lmk
        bcc     lx_rts
        rol     lmk             ; ($01)
.elseif BPP = 2
        asl     lmk
        asl     lmk
        bne     lx_rts
        lda     #LAST
        sta     lmk
.else
        lda     lmk
        eor     #$FF
        sta     lmk
        bmi     lx_rts          ; ($F0: the same byte)
.endif
        lda     RIA_ADDR0
        bne     :+
        dec     RIA_ADDR0+1
:       dec     RIA_ADDR0
        rts
lystep: clc
        lda     RIA_ADDR0
        adc     #BPR
        sta     RIA_ADDR0
        bcc     lx_rts
        inc     RIA_ADDR0+1
        rts
.assert >lxinc = >lystep, lderror, "dline's steps: in one page (lsa, lsb)"

; ----------------------------------------------------------------------------
; gs_show — SCREEN's (gfx.s): sc_v's mode, console and pages become
; gv_mode to gv_vpage, and are shown; C=1 for a new mode (after gs_init).
; gs_redo — CONT's (gfx.s g_cont): the mode shown again as it was, after
; the prompt showed the console in its place (g_hide).
; The drawn page's address first. Without a new mode, with the same
; console and the graphics shown, only the shown page changes: its
; address goes to the tick, which writes it into the bitmap's
; configuration between frames (tick.s), so the picture does not tear;
; SCREEN waits for that, or a Ctrl-C. Else all of it: the bitmap's
; configuration (XR_CFG) on the shown page with BASIC's palette; the
; canvas, the mode's own for console 0 and 1, 640 by 480 for console 2;
; mode 3 on plane 0; and the terminal on plane 1: none (console 0), over
; the picture (1), or under it (2), as the constants above place them.
; Then the terminal's size is read again.
; ----------------------------------------------------------------------------
gs_show:
        bcs     :+
        lda     sc_v+1          ; C=0: the same console, shown
        eor     gv_con
        ora     g_hide
        cmp     #1
:       ldx     #3
:       lda     sc_v,x
        sta     gv_mode,x
        dex
        bpl     :-
        .byte   $24             ; BIT zp: skip the sec
gs_redo:
        sec
        stz     g_hide
        php
        lda     gv_apage
        jsr     pgbase
        sta     gv_abase
        sty     gv_abaseh
        lda     gv_vpage        ; the shown page
        jsr     pgbase
        plp
        bcs     @all
        sta     g_fv
        sty     g_fvh
        dec     g_flip
:       lda     g_flip
        beq     :+
        bit     irq_flags       ; (V: a Ctrl-C, left for ISCNTC)
        bvc     :-
:       rts
@all:   stz     g_flip          ; (the tick's write is not wanted now)
        phy                     ; the shown page, for XR_CFG
        pha
        lda     #<XR_CFG        ; mode3_config_t (xtab), the shown page,
        ldy     #>XR_CFG        ; the palette
        jsr     xr_at
        ldy     #0              ; Y: the console's in xtab
.if CON2 .and C2TOP
        lda     gv_con          ; console 2: its own (XT2)
        cmp     #2
        bne     :+
        ldy     #XT2
:
.endif
        ldx     #10
:       lda     xtab,y
        sta     RIA_RW0
        iny
        dex
        bne     :-
.if CON2 .and .not C2TOP
        lda     gv_con          ; console 2: its calls (XT2; the
        cmp     #2              ; configuration the same)
        bne     :+
        ldy     #XT2
:
.endif
        pla                     ; the shown page
        sta     RIA_RW0
        pla
        sta     RIA_RW0
        lda     #<XR_PAL
        sta     RIA_RW0
        lda     #>XR_PAL
        sta     RIA_RW0
        jsr     xcall           ; the canvas and mode 3
        lda     gv_con
        beq     :+              ; console 0: no terminal
        jsr     xcall           ; mode 0
:       jmp     tty_size

; xcall — the xreg call in xtab at Y, its length first (api.rst, XREG:
; the bytes pushed as they come); Y past it after.
xcall:  ldx     xtab,y
:       iny
        lda     xtab,y
        sta     RIA_XSTACK
        dex
        bne     :-
        iny
        lda     #RIA_OP_XREG
        jmp     o6_call

; For each console: the bitmap's configuration (vga.rst, Mode 3,
; mode3_config_t) to its page: no wrap, at 0 and the picture's top, the
; mode's size. Then the xreg calls (vga.rst, Canvas Types, Mode 3, Mode
; 0), each pushed byte by byte: device 1, channel 0, the first register,
; then each value high byte first. For console 0 and 1: the picture at
; 0; the canvas, mode 3 on plane 0 from scanline 0 to the picture's
; foot; then the terminal (mode 0, plane 1) from scanline 0 to C1END.
; For console 2 (XT2): the picture at C2TOP; the 640 by 480 canvas, the picture
; from C2TOP, the terminal from C2BEG to C2END.
.if .not .definedmacro(xm3)     ; (once: each mode's scope expands them)
.macro xcfg top
        .byte   0, 0, 0, 0, <(top), >(top), <WID, >WID, <HGT, >HGT
.endmacro
.macro xm3 can, dbl, top, foot
        .byte   17, 1, 0, 0, 0, can, 0, 3, 0, 3 - SH | dbl, >XR_CFG, <XR_CFG
        .byte   0, 0, >(top), <(top), >(foot), <(foot)
.endmacro
.macro xm0 beg, end
        .byte   11, 1, 0, 1, 0, 0, 0, 1, >(beg), <(beg), >(end), <(end)
.endmacro
.endif
xtab:   xcfg    0
        xm3     CANVAS, 0, 0, HGT
        xm0     0, C1END
.if CON2
.if C2TOP
XT2     = * - xtab
        xcfg    C2TOP
.else
XT2     = * - xtab              ; (the configuration as console 0's)
.endif
        xm3     C2CAN, C2DBL, C2TOP, C2BEG
        xm0     C2BEG, C2END
.endif

; ----------------------------------------------------------------------------
; PALETTE slot, colour: the slot (0 to the last of the depth) gets the
; RIA colour (0 to 65535: vga.rst, Colors and Palettes; less than 0
; counts back from 65536, as POKE's address). PALETTE alone: the
; depth's defaults (gs_pal, also a new mode's). The picture's alone: the
; text's palette is PRINT's PALETTE( (screen.s).
; ----------------------------------------------------------------------------
gs_palette:
        jsr     CHRGOT
        beq     gs_pal
        jsr     GETBYT          ; the slot
        cpx     #LAST + 1
        jcs     pfc0
        phx
        jsr     CHKCOM
        jsr     FRMADR          ; (poke.s) LINNUM
        plx
        jsr     pal_at
        lda     LINNUM
        sta     RIA_RW0
        lda     LINNUM+1
        sta     RIA_RW0
        rts

gs_pal:
        ldx     #0
        jsr     pal_at
:       lda     paltab,x
        sta     RIA_RW0
        inx
        cpx     #2 << BPP
        bne     :-
        rts

; ----------------------------------------------------------------------------
; PCOPY src, dst: page src copied over page dst, through portal 0 (read)
; and portal 1 (written; the tick keeps portal 1 as it finds it). With
; one page, the only copy is a page over itself: nothing to do.
; ----------------------------------------------------------------------------
gs_pcopy:
        jsr     GETBYT
        phx
        jsr     COMBYTE
        ply                     ; Y src, X dst
        cpy     #NPG
        bcs     pfc0
        cpx     #NPG
        bcc     :+
pfc0:   jmp     IQERR
:
.if NPG > 1
        phx
        tya
        jsr     pgbase
        jsr     xr_at
        pla
        jsr     pgbase
        sta     RIA_ADDR1
        sty     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        ldy     #<PSZ           ; <PSZ bytes (256 for 0), then whole
        ldx     #>(PSZ + 255)   ; pages
:       lda     RIA_RW0
        sta     RIA_RW1
        dey
        bne     :-
        dex
        bne     :-
.endif
        rts

; pgbase — page A's XRAM address (A times PSZ), A low, Y high, from a
; table.
pgbase:
.if NPG > 1
        tax
        ldy     pghi,x
        lda     pglo,x
.else
        lda     #0
        tay
.endif
        rts
.if NPG > 1
pglo:
.repeat NPG, i
        .byte   <(XR_PIC + i * PSZ)
.endrepeat
pghi:
.repeat NPG, i
        .byte   >(XR_PIC + i * PSZ)
.endrepeat
.else
.assert XR_PIC = 0, error, "pgbase: one page, at 0"
.endif

.assert >XR_PAL = >(XR_PAL + 31), error, "PALETTE: the palette is in one page"
; pal_at — portal 0 at slot X's colour. X kept.
pal_at: txa
        asl     a
        adc     #<XR_PAL        ; (no carry: the palette is in one page)
        ldy     #>XR_PAL
; xr_at — portal 0 at XRAM A (low), Y (high), a step of 1. A, X kept.
xr_at:  sta     RIA_ADDR0
        sty     RIA_ADDR0+1
        ldy     #1
        sty     RIA_STEP0
        rts

; ----------------------------------------------------------------------------
; g_coord — [STEP](x, y) at TXTPTR, A the character there (g_coordg: from
; CHRGOT): the point read
; (gv_tx, gv_ty, relative, and with a window gv_tl too: gs_map), which
; then becomes the last point (gs_commit). STEP waits on the stack while
; x is read, and x while y is read, so a POINT(x, y) inside either harms
; nothing.
; g_xy — the point read only, from x in FAC, past the "(" (POINT).
; gs_map — the coordinates read (gv_step, gv_iv, gv_iy) to the point
; read: with STEP, from the last point. Without a window each is an
; integer already. With one each is a single, kept in gv_tl (from the
; last logical point with STEP), and mapped (w_map).
; gs_commit — the point read becomes the last point.
; ----------------------------------------------------------------------------
g_coordg:
        jsr     CHRGOT
g_coord:
        ldx     #0
        cmp     #TOKEN_STEP
        bne     :+
        dex
        jsr     CHRGET
:       phx                     ; (a POINT in x clears gv_step)
        jsr     CHKOPN
        jsr     FRMNUM
        pla
        sta     gv_step
        jsr     g_xy
gs_commit:
        stz     dok             ; (DRAW's exact place is lost)
        ldx     #3
:       lda     gv_tx,x
        sta     gv_gx,x
        dex
        bpl     :-
        ldx     #7
:       lda     gv_tl,x
        sta     gv_lx,x
        dex
        bpl     :-
        rts

g_xy:   jsr     g_cvt
        ldx     #4              ; gv_step and x
:       lda     gv_step,x
        pha
        dex
        bpl     :-
        jsr     CHKCOM
        jsr     FRMNUM
        jsr     g_cvt
        ldx     #3
:       lda     gv_iv,x
        sta     gv_iy,x
        dex
        bpl     :-
:       inx
        pla
        sta     gv_step,x
        cpx     #4
        bne     :-
        jsr     CHKCLS
gs_map: jsr     each
        jsr     fox                     ; (the word's offset)
        bit     gv_won
        bmi     @f
        ldy     fo              ; the integer, plus the last point's with
        lda     gv_iv,y         ; STEP
        bit     gv_step
        bpl     @abs
        clc
        adc     gv_gx,x
        sta     gv_tx,x
        lda     gv_iv+1,y
        adc     gv_gx+1,x
        sta     gv_tx+1,x
        rts
@abs:   sta     gv_tx,x
        lda     gv_iv+1,y
        sta     gv_tx+1,x
        rts
@f:     lda     #<gv_iv
        jsr     ldfac
        bit     gv_step
        bpl     :+
        lda     #<gv_lx
        jsr     ldarg
        jsr     FADDT
:       lda     #<gv_tl
        jsr     stfac
        jsr     w_map
        jsr     fox
        lda     FAC_LAST
        sta     gv_tx,x
        lda     FAC_LAST-1
        sta     gv_tx+1,x
        rts

; g_cvt — the number in FAC as a coordinate, in gv_iv: an integer as the
; dialect rounds (AYINT), or with a window a single.
g_cvt:  bit     gv_won
        bmi     g_sngiv
        jsr     AYINT
        lda     FAC_LAST
        sta     gv_iv
        lda     FAC_LAST-1
        sta     gv_iv+1
        rts
g_sngiv:
        jsr     g_sng
        ldx     #<gv_iv
        ldy     #>gv_iv
        jmp     STORE_FAC_AT_YX
; g_numsp — a number read, a single in FAC, and singles' arithmetic
; (fp_sng). g_sng — FAC a single: an integer exactly, a double the
; nearest.
g_numsp:
        jsr     FRMNUM
        jsr     g_sng
        jmp     fp_sng
g_sng:  jsr     FRCFLT
        jmp     FRCSNG

; g_color — [, colour] into gv_c: A when left out (the end, or a ","
; with nothing before the next); past the last slot, Illegal function
; call.
; g_colfg — the same, the drawing colour when left out.
g_colfg:
        lda     gv_fg
g_color:
        sta     gv_c
        jsr     CHRGOT
        beq     :+
        jsr     CHKCOM
        cmp     #','
        beq     :+
        jsr     GETBYT
        jsr     pchk
        stx     gv_c
:       rts

; ----------------------------------------------------------------------------
; PSET [STEP](x, y)[, colour]; PRESET the same, the background by
; default. The point becomes the last point as it is read, as GW-BASIC's
; SCAND has it, so the colour may read it (POINT(0)). gs_pset — the last
; point plotted in colour gv_c, if it is in the view.
; ----------------------------------------------------------------------------
gs_preset:
        lda     gv_bg
        bra     :+
gs_psetst:
        lda     gv_fg
:       pha
        jsr     g_coordg
        pla
        jsr     g_color
gs_pset:
        jsr     toabs
        lda     gv_c
        jsr     setpat
; vplot — gv_ax, gv_ay plotted in pat, if it is in the view.
vplot:  jsr     inview
        bcs     gp_rts
        jmp     plot

; ----------------------------------------------------------------------------
; POINT(x, y): the colour there, -1 off the view or the screen, an
; integer in FAC. POINT(n): the last point, n 0 and 1 its x and y on the
; screen (relative), 2 and 3 the same with a window's coordinates (else
; as 0 and 1: gs_last). The last point stays as it was.
; ----------------------------------------------------------------------------
gs_pointf:
        jsr     CHKOPN
        jsr     FRMNUM
        jsr     CHRGOT
        cmp     #','
        bne     @n
        stz     gv_step
        jsr     g_xy
        ldx     #GV::tx
        ldy     #GV::ax
        jsr     absxy
        jsr     inview
        lda     #$FF
        tay
        bcs     :+
        jsr     rdpix
        tay
        lda     #0
:       jmp     GIVINT
@n:     jsr     CHKCLS
        jsr     CONINT
        cpx     #4
        bcs     gp_fc
        txa
gs_last:
        cmp     #2
        bcc     @g
        bit     gv_won
        bmi     @l
        sbc     #2
@g:     asl     a
        tax
        ldy     gv_gx,x
        lda     gv_gx+1,x
        jmp     GIVINT
@l:     sbc     #2
        asl     a
        asl     a
        scr_take SC_GFO, fo, 1
        sta     fo
        lda     #<gv_lx
        jsr     ldfac
        scr_drop SC_GFO, fo, 1
        stz     VALTYP
        rts
gp_fc:  jmp     IQERR
gp_rts: rts

; ----------------------------------------------------------------------------
; PMAP(value, n): a window's coordinate on the screen (n 0 x, 1 y) or the
; screen's in the window (2 x, 3 y), relative to the view. With no window
; the value is a coordinate as it is, rounded.
; ----------------------------------------------------------------------------
gs_pmapf:
        jsr     CHKOPN
        jsr     FRMNUM
        jsr     g_sngiv
        ldx     #3              ; kept while n is read
:       lda     gv_iv,x
        pha
        dex
        bpl     :-
        jsr     CHKCOM
        jsr     GETBYT
        jsr     CHKCLS
        cpx     #4
        bcs     gp_fc
        phx                     ; n, over the value pushed, which is
        tsx                     ; read from the stack: $0100+S+2 up
        inx
        inx
        txa
        ldy     #>$0100
        jsr     LOAD_FAC_FROM_YA
        pla
        plx                     ; (the value dropped)
        plx
        plx
        plx
        scr_take SC_GFO, fo, 1
        scr_tail gs_pmap, SC_GFO, fo, 1

; toabs — gv_ax, gv_ay: the last point, absolute. lastp — the same into
; the words at GV_BASE+Y (x, y). absxy — the relative point at GV_BASE+X
; plus the origin into the words at GV_BASE+Y.
toabs:  ldy     #GV::ax
lastp:  ldx     #GV::gx
absxy:  clc
        lda     GV_BASE,x
        adc     gv_ox
        sta     GV_BASE,y
        lda     GV_BASE+1,x
        adc     gv_ox+1
        sta     GV_BASE+1,y
        clc
        lda     GV_BASE+2,x
        adc     gv_oy
        sta     GV_BASE+2,y
        lda     GV_BASE+3,x
        adc     gv_oy+1
        sta     GV_BASE+3,y
        rts

; inview — C=0 when gv_ax, gv_ay is in the view, else C=1. inax — the
; same for one axis, X 0 (x) or 2 (y); X kept. The view is on the screen
; (VIEW), so from 0 up: unsigned, a coordinate below 0 is past its end.
inview: ldx     #2
        jsr     inax
        bcs     ia_rts
        ldx     #0
inax:   lda     gv_ax,x
        cmp     gv_cx1,x
        lda     gv_ax+1,x
        sbc     gv_cx1+1,x
        bcc     @out
        lda     gv_cx2,x
        cmp     gv_ax,x
        lda     gv_cx2+1,x
        sbc     gv_ax+1,x
        bcc     @out
        clc
        rts
@out:   sec
ia_rts: rts

; fox — X = fo / 2: the axis's word's offset. (Here: its 5 bytes put
; rowof's loop in one page in every mode.)
fox:    lda     fo
        lsr     a
        tax
        rts

; ----------------------------------------------------------------------------
; The pixels. rowof — t = row A (low), X (high) times bpr (Y kept).
; pixad — portal 0 at the byte of gv_ax, gv_ay on the drawn page, a step
; of 0; t that byte's offset in the page, u its XRAM address; X the
; pixel's place in its byte (pixy: the point at GV_BASE+Y). plot — that pixel in pat; rdpix — A = its colour. setpat — pat:
; colour A in every pixel of a byte. xb — A = the byte of the x at
; GV_BASE+X in its row (Y changed).
; ----------------------------------------------------------------------------
rowof:  sta     t
        pha
        txa
        asl     t               ; 4 times
        rol     a
        asl     t
        rol     a
        sta     t+1
        pla                     ; plus 1
        clc
        adc     t
        sta     t
        txa
        adc     t+1
        ldx     #RS             ; RS places up
:       asl     t
        rol     a
        dex
        bne     :-
        sta     t+1
        rts

pixad:  ldy     #GV::ax
pixy:   scr_wrap SC_GT, t, 2
        scr_wrap SC_GU, u, 2 | SCR_KEEP
        lda     GV_BASE+2,y
        ldx     GV_BASE+3,y
        jsr     rowof           ; (Y kept)
        tya
        tax
        jsr     xb
        clc
        adc     t
        sta     t
        bcc     :+
        inc     t+1
:       clc
gv_abase := * + 1
        adc     #$FF            ; self-modified: gv_abase, then gv_abaseh,
        sta     u               ; the drawn page's XRAM address (gs_show)
        sta     RIA_ADDR0
        lda     t+1
gv_abaseh := * + 1
        adc     #$FF
        sta     uh
        sta     RIA_ADDR0+1
        stz     RIA_STEP0
        lda     GV_BASE,x
        and     #PPB - 1
        tax
        rts

xb:     lda     GV_BASE+1,x
        lsr     a
        lda     GV_BASE,x
        ror     a
.repeat SH - 1
        lsr     a
.endrepeat
.if WID = 640                   ; 640 wide: x's bit 9 too
        ldy     GV_BASE+1,x
        cpy     #2
        bcc     :+
        ora     #$40
:
.endif
        rts

plot:   jsr     pixad
        lda     RIA_RW0
        eor     pat
        and     pmask,x
        eor     RIA_RW0
        sta     RIA_RW0
        rts

wsort:  jsr     each
        lda     #<(gv_nw + 8)
        jsr     ldarg
        lda     #<gv_nw
        jsr     ldfac
        jsr     FSUBT           ; the second less the first
        lda     FAC
        beq     @fc
        lda     FACSIGN
        bpl     @rts
        ldy     fo              ; below the first: they change places
        ldx     #4
:       lda     gv_nw,y
        pha
        lda     gv_nw+8,y
        sta     gv_nw,y
        pla
        sta     gv_nw+8,y
        iny
        dex
        bne     :-
@rts:   rts
@fc:    jmp     IQERR

; w_scale — each axis's origin and scale (gv_wo, gv_ws) from the window
; (gv_wr) and the view (gv_mw): the scale is the view's width less 1 over
; the window's, negative but for y without SCREEN, and the origin x1, y1,
; or y2 for y without SCREEN.
w_scale:
        jsr     each
        lda     #<(gv_wr + 8)
        jsr     ldarg
        lda     #<gv_wr
        jsr     ldfac
        jsr     FSUBT           ; the window's width
        lda     #<ft
        jsr     stfac
        jsr     fox
        lda     gv_mw+1,x
        ldy     gv_mw,x
        jsr     GIVAYF
        jsr     fp_a2b          ; (fp.s) ARG = FAC, an integer exactly
        lda     #<ft
        jsr     ldfac
        jsr     FDIVT           ; the scale
        ldx     #<gv_wr         ; the origin: x1 or y1
        lda     fo
        beq     @neg
        bit     gv_won
        bvs     @neg
        ldx     #<(gv_wr + 8)   ; y going up: y2
        bra     :+
@neg:   jsr     fp_neg          ; (fp.s)
:       phx
        lda     #<gv_ws
        jsr     stfac
        pla
        jsr     ldfac
        lda     #<gv_wo
        jmp     stfac

rdpix:  jsr     pixad
        lda     RIA_RW0
        and     pmask,x
rdv:    cpx     #PPB - 1
        beq     :+
.repeat BPP
        lsr     a
.endrepeat
        inx
        bra     rdv
:       rts

setpat:
.if BPP = 1
        and     #1
        beq     :+
        lda     #$FF
:
.elseif BPP = 2
        sta     pat
        asl     a
        asl     a
        ora     pat
        sta     pat
        asl     a
        asl     a
        asl     a
        asl     a
        ora     pat
.else
        sta     pat
        asl     a
        asl     a
        asl     a
        asl     a
        ora     pat
.endif
        sta     pat
sp_rts: rts

; span and spanb are here, before rect: its rows' loop and rrow are
; then each in one page in every mode.
; span — the bytes of row gv_ay from the x at GV_BASE+X to the one at
; GV_BASE+Y (not before it): portal 0 at the first, a step of 0 (pixad),
; u its XRAM address; lm and rm the masks of
; the first and the last, lm both when they are one byte; nb the bytes
; past the first. A = nb, Z from it.
span:   phy
        ldy     #GV::ax
        jsr     cpw
        jsr     pixad
spn2:   lda     lmask,x
        sta     lm
        ldx     #GV::ax
        jsr     xb
        sta     nb
        plx
        jsr     xb
        sec
        sbc     nb
        sta     nb
        lda     GV_BASE,x
        and     #PPB - 1
        tax
        lda     rmask,x
        sta     rm
        ldy     nb
        bne     :+
        and     lm
        sta     lm
:       lda     nb
        rts

; spanb — span's, in row rb (rdb: u not set; rrow1 then).
spanb:  phy
        ldy     #GV::ax
        jsr     cpw
        jsr     rdb
        bra     spn2

; ----------------------------------------------------------------------------
; rect — the box gv_rx1, gv_ry1 to gv_rx2, gv_ry2 (absolute, in order)
; filled with pat, clipped to the view: a row at a time, the bytes at its
; ends through their masks and the whole bytes between written.
; ----------------------------------------------------------------------------
rect:   scr_wrap SC_GU, u, 2
        ldy     #GV::rx1        ; the box cut to the view: its first
        ldx     #GV::cx1        ; corner, where before the view's, the
        lda     #0              ; view's
        jsr     @cut
        ldy     #GV::rx2        ; its second, where not before the
        ldx     #GV::cx2        ; view's second, the view's
        lda     #$80
        jsr     @cut
        ldy     #GV::rx2        ; nothing left
        ldx     #GV::rx1
        jsr     cmpw
        bmi     sp_rts
        ldy     #GV::ry2
        ldx     #GV::ry1
        jsr     cmpw
        bmi     sp_rts
        ldx     #GV::ry1        ; the first row
        ldy     #GV::ay
        jsr     cpw
        ldx     #GV::rx1
        ldy     #GV::rx2
        jsr     span
@row:   jsr     rrow
@next:  lda     gv_ay
        cmp     gv_ry2
        bne     :+
        lda     gv_ay+1
        cmp     gv_ry2+1
        beq     @rts
:       inc     gv_ay
        bne     :+
        inc     gv_ay+1
:       clc
        lda     u
        adc     #BPR
        sta     u
        bcc     @row
        inc     uh
        bra     @row
.if ::SCRATCH_CHECK = 0
.assert >@row = >(* - 1), lderror, "rect's rows: the loop in one page (move code across it)"
.endif
; @cut — for x, then y: the word at GV_BASE+X into the one at Y when
; the one at Y is less (A 0), or not less (A $80).
@cut:   scr_wrap SC_GT, t, 1
        sta     t
        jsr     :+
        iny
        iny
        inx
        inx
:       jsr     cmpw
        eor     t
        bpl     @rts
        jmp     cpw
@rts:   rts

; rrow — span's bytes (from u) filled with pat, the first and the last
; through their masks; rrow1: from where portal 0 is, a step of 0.
rrow:   lda     u
        sta     RIA_ADDR0
        lda     uh
        sta     RIA_ADDR0+1
        stz     RIA_STEP0
rrow1:
        lda     RIA_RW0
        eor     pat
lm := * + 1
        and     #$FF            ; self-modified: lm
        eor     RIA_RW0
        ldy     #1
        sty     RIA_STEP0
        sta     RIA_RW0         ; (on to the next byte)
nb := * + 1
        ldy     #$FF            ; self-modified: nb
        beq     rr_rts
        dey
        beq     @end
        lda     pat
:       sta     RIA_RW0
        dey
        bne     :-
@end:   stz     RIA_STEP0
        lda     RIA_RW0
        eor     pat
rm := * + 1
        and     #$FF            ; self-modified: rm
        eor     RIA_RW0
        sta     RIA_RW0
rr_rts: rts

; ----------------------------------------------------------------------------
; VIEW [[SCREEN] (x1, y1)-(x2, y2)[, [fill][, border]]]: the view, on the
; screen; drawing is clipped to it, and without SCREEN its corner is 0, 0.
; VIEW alone: the whole screen.
; WINDOW [[SCREEN] (x1, y1)-(x2, y2)]: the window's coordinates, mapped
; onto the view; y goes up unless SCREEN. WINDOW alone: none.
; g_vw — their start: gv_arg $80 alone (C=1), else the corners read
; (C=0) with gv_arg $40 for SCREEN, each corner's x and y read by the
; routine at A (low), Y (high) from FAC, with A 0 to 3 for which.
; ----------------------------------------------------------------------------
g_vw:   sta     @rd+1
        sty     @rd+2
        ldx     #$80
        jsr     CHRGOT
        sec
        beq     @arg
        ldx     #0
        cmp     #TOKEN_SCREEN
        bne     :+
        jsr     CHRGET
        ldx     #$40
:       scr_hold SC_GVA, gv_arg, 1
        stx     gv_arg
        ldx     #0              ; (X kept by CHKOPN and the rest)
@pt:    jsr     CHKOPN          ; (x, y), then -(x, y)
        jsr     @v
        jsr     CHKCOM
        jsr     @v
        jsr     CHKCLS
        cpx     #4
        beq     :+              ; (C=1)
        lda     #TOKEN_MINUS
        jsr     SYNCHR
        bra     @pt
:       clc
        rts
@arg:   scr_hold SC_GVA, gv_arg, 1
        stx     gv_arg
        rts
@v:     phx
        jsr     FRMNUM
        pla
        pha
@rd:    jsr     $FFFF           ; (the reader, set above: A the value)
        plx
        inx
        rts

; g_vint — VIEW's corner A: an integer, into gv_x1 + 2 A.
g_vint: asl     a
        pha
        jsr     AYINT
        plx
        lda     FAC_LAST
        sta     gv_x1,x
        lda     FAC_LAST-1
        sta     gv_x1+1,x
        rts
; g_wsng — WINDOW's corner A: a single, into gv_nw + 4 A.
g_wsng: asl     a
        asl     a
        adc     #<gv_nw
        pha
        jsr     g_sng
        plx
        ldy     #>gv_nw
        jmp     STORE_FAC_AT_YX

gs_viewst:
        lda     #<g_vint
        ldy     #>g_vint
        jsr     g_vw
        bcs     gs_view
        ldy     #0              ; the fill, then the border: each may be
@col:   jsr     CHRGOT          ; left out, but not after the last ","
        beq     gs_view         ; (Missing operand, as GW-BASIC's)
        phy
        jsr     CHKCOM
        jeq     MOERR
        jsr     scr_arg         ; (screen.s)
        ply
        bcs     :+
        cpx     #LAST + 1       ; past the last slot: Illegal function call
        bcs     vfc
        txa
        sta     gv_fill,y
        lda     @bit,y
        tsb     gv_arg
:       iny
        cpy     #2
        bne     @col
        bra     gs_view
@bit:   .byte   $20, $10
.assert gv_bord = gv_fill + 1, error, "VIEW: the border's colour follows the fill's"

; ----------------------------------------------------------------------------
; gs_view — VIEW: gv_arg bit 7 the whole screen; else the box
; gv_x1 to gv_y2, put in order, on the screen and not one pixel thin, or
; Illegal function call (as is a fill or border colour past the last
; slot, as gs_viewst reads it). The border goes round the box, clipped
; to the screen; the fill fills the box. Without SCREEN the box's corner is relative 0, 0, and a
; window maps onto the box; with SCREEN coordinates stay the screen's,
; and a window maps onto the screen. The last point goes to the centre
; (gv_mw / 2, rounded up), and with a window its logical point follows.
; ----------------------------------------------------------------------------
vfc:    jmp     IQERR
gs_view:
        bit     gv_arg
        bpl     @box
        stz     vset            ; alone: the whole screen
        ldy     #GV::x1
        jsr     scrxy
        jmp     @set
@box:   jsr     sortbox
        ldx     #2              ; y, then x
@srt:   lda     gv_x1,x         ; not the same
        cmp     gv_x2,x
        bne     :+
        lda     gv_x1+1,x
        cmp     gv_x2+1,x
        beq     vfc
:       lda     gv_x1+1,x       ; from 0
        bmi     vfc
        lda     wh1,x           ; to the width less 1
        cmp     gv_x2,x
        lda     wh1+1,x
        sbc     gv_x2+1,x
        bcc     vfc
        dex
        dex
        bpl     @srt
        lda     gv_arg          ; the border
        and     #$10
        beq     @fill
        jsr     clipall         ; the border, on the screen: LINE's B
        ldx     #7              ; (dbox) one pixel round the box, which
:       lda     gv_x1,x         ; is kept
        pha
        dex
        bpl     :-
        ldx     #2
@out:   lda     gv_x1,x
        bne     :+
        dec     gv_x1+1,x
:       dec     gv_x1,x
        inc     gv_x2,x
        bne     :+
        inc     gv_x2+1,x
:       dex
        dex
        bpl     @out
        lda     gv_bord
        jsr     lsol
        scr_hold SC_GLS, lsty, 2
        jsr     dbox
        ldx     #0
:       pla
        sta     gv_x1,x
        inx
        cpx     #8
        bne     :-
@fill:  lda     #$FF            ; (a VIEW is set: CLS)
        sta     vset
@set:   ldx     #7              ; the view: the box
:       lda     gv_x1,x
        sta     gv_cx1,x
        sta     gv_rx1,x
        dex
        bpl     :-
        lda     gv_arg
        and     #$20
        beq     :+
        lda     gv_fill
        jsr     setpat
        jsr     rect
:       bit     gv_arg          ; SCREEN: the screen's coordinates, as
        bvc     :+              ; if the box were the screen
        ldy     #GV::x1
        jsr     scrxy
:       ldx     #2              ; relative from the box's corner
:       lda     gv_x1,x
        sta     gv_ox,x
        sec
        lda     gv_x2,x
        sbc     gv_x1,x
        sta     gv_mw,x
        lda     gv_x1+1,x
        sta     gv_ox+1,x
        lda     gv_x2+1,x
        sbc     gv_x1+1,x
        sta     gv_mw+1,x
        dex
        dex
        bpl     :-
; vcentre — the last point at the view's centre (VIEW, CLS).
vcentre:
        stz     dok
        ldx     #2              ; the last point: the centre
:       clc
        lda     gv_mw,x
        adc     #1
        sta     gv_gx,x
        lda     gv_mw+1,x
        adc     #0
        lsr     a
        sta     gv_gx+1,x
        ror     gv_gx,x
        dex
        dex
        bpl     :-
        bit     gv_won
        bpl     :+
wsl:    jsr     w_scale
        jmp     w_logical
:       rts

; cmpw — N=1 when the word at GV_BASE+Y is less than the one at
; GV_BASE+X, signed. cpw — the word at GV_BASE+X into GV_BASE+Y. X and
; Y kept.
cmpw:   lda     GV_BASE,y
        cmp     GV_BASE,x
        lda     GV_BASE+1,y
        sbc     GV_BASE+1,x
        bvc     :+
        eor     #$80
:       rts
cpw:    lda     GV_BASE,x
        sta     GV_BASE,y
        lda     GV_BASE+1,x
        sta     GV_BASE+1,y
        rts

; sortbox — the box gv_x1, gv_y1 to gv_x2, gv_y2 put in order: each axis's
; first the smaller.
sortbox:
        ldy     #GV::x2
        ldx     #GV::x1
        jsr     @ax
        ldy     #GV::y2
        ldx     #GV::y1
@ax:    jsr     cmpw            ; the second below the first: they change
        bpl     @rts            ; places
        jsr     @sw
        inx
        iny
@sw:    lda     GV_BASE,x
        pha
        lda     GV_BASE,y
        sta     GV_BASE,x
        pla
        sta     GV_BASE,y
@rts:   rts

; clipall — the whole screen as the view. scrxy — the whole screen into
; the box at GV_BASE+Y (x1, y1, x2, y2): 0, 0, and the last x and y.
clipall:
        ldy     #GV::cx1
scrxy:  ldx     #0
:       lda     scr0,x
        sta     GV_BASE,y
        iny
        inx
        cpx     #8
        bne     :-
        rts

; ----------------------------------------------------------------------------
; gs_window — WINDOW: C=1 none (g_vw's: alone); else the corners in
; gv_nw, each axis put in order (wsort), Illegal function call when an
; axis's two are the same. The window is mapped onto the view (w_scale),
; and the last point's logical place found from where it is (w_logical).
; ----------------------------------------------------------------------------
gs_windowst:
        lda     #<g_wsng
        ldy     #>g_wsng
        jsr     g_vw
gs_window:
        bcc     :+              ; (g_vw's C=1: alone)
        stz     gv_won
        rts
:       jsr     wsort
        ldx     #15
:       lda     gv_nw,x
        sta     gv_wr,x
        dex
        bpl     :-
        lda     gv_arg
        and     #$40
        ora     #$80
        sta     gv_won
        bra     wsl

; w_logical — the last point's logical place (gv_lx) from its place on
; the screen (gv_gx).
w_logical:
        jsr     each
        jsr     fox
        lda     gv_gx+1,x
        ldy     gv_gx,x
        jsr     GIVAYF
        jsr     w_inv
        lda     #<gv_lx
        bra     stfac

; w_map — FAC, a single, mapped onto the view on axis fo: the relative
; coordinate, as AYINT makes it (in FAC_LAST-1, FAC_LAST).
; w_inv — the other way: FAC = the window's coordinate of FAC, relative.
w_map:  lda     #<gv_wo
        jsr     ldarg
        jsr     FSUBT
        lda     #<gv_ws
        jsr     ldarg
        jsr     FMULTT
        stz     VALTYP
        jmp     AYINT

w_inv:  jsr     fp_a2b
        lda     #<gv_ws
        jsr     ldfac
        jsr     FDIVT
        lda     #<gv_wo
        jsr     ldarg
        jmp     FSUBT

; each — the code after the JSR to it runs for x (fo 0), then for y (fo
; 4), with singles (fp_sng); its RTS for y returns to its caller's
; caller. ldfac — FAC = the single at GS_BASE+A+fo; ldarg — ARG the
; same; stfac — FAC to there. A, X and Y changed.
each:   pla
        sta     @go+1
        pla
        sta     @go+2
        inc     @go+1
        bne     :+
        inc     @go+2
:       jsr     fp_sng
        scr_take SC_GFO, fo, 1
        stz     fo
        jsr     @go
        lda     #4
        sta     fo
.if ::SCRATCH_CHECK
        jsr     @go             ; (the check's: fo's window ends)
        scr_drop SC_GFO, fo, 1
        rts
.endif
@go:    jmp     $FFFF           ; (the code after the JSR, set above)

ldfac:  jsr     fadr
        jmp     LOAD_FAC_FROM_YA
ldarg:  jsr     fadr
        jmp     LOAD_ARG_FROM_YA
stfac:  jsr     fadr
        tax
        jmp     STORE_FAC_AT_YX
fadr:   clc
        adc     fo
        ldy     #>GS_BASE
        rts

; ----------------------------------------------------------------------------
; gs_pmap — PMAP(FAC, A): 0 and 1 a window's x and y on the
; screen, an integer; 2 and 3 the screen's in the window, a single. With
; no window, the value rounded, an integer.
; gs_last (with POINT's reader, above) — POINT(A): 0 and 1 the last
; point, relative; 2 and 3 its logical place with a window, else as 0
; and 1.
; ----------------------------------------------------------------------------
gs_pmap:
        stz     VALTYP
        tax
        and     #1
        asl     a
        asl     a
        sta     fo
        bit     gv_won
        bpl     @int
        jsr     fp_sng
        cpx     #2
        bcs     w_inv
        jsr     w_map
        bra     :+
@int:   jsr     AYINT
:       jmp     o3_setint


; PAINT's words: the run taken from the list (PCS, PCE, PCY; PCD its way,
; a byte) in VIEW's corners (gv_x1 up), the run to add (PNS to PND), in
; gv_nw; a run's end (PCE, PNE, PXR) is the x past its last pixel.
T0      = gv_nw
T2      = gv_nw + 8
TILE_MAX = 64
PLIM    = 255               ; PAINT: background rows painted through
PCS     = GV::x1
PCE     = GV::y1
PCY     = GV::x2
PCD     = GV::y2
PNS     = GV::nw
PNE     = GV::nw + 2
PNY     = GV::nw + 4
PND     = GV::nw + 6
PXL     = GV::rx1
PXR     = GV::rx2
CX2X    = GV::nw + 12         ; the view's right, past it
FL      = GV::nw + 8          ; find's last pixel
PXI     = GV::ry2             ; PXR less 1

; ----------------------------------------------------------------------------
; LINE, CIRCLE AND PAINT. Each reads its own arguments, with the reader's
; routines (g_coord, g_color), and draws.
; ----------------------------------------------------------------------------

; outc — A = where the point at GV_BASE+Y (x, y) is past the view: 1 left,
; 2 right, 4 above, 8 below.
outc:   iny                     ; (its bits rolled in: below, above,
        iny                     ; right, left)
        tya
        tax
        ldy     #GV::cy2
        jsr     cmpw
        asl     a
        rol     oc
        txa
        tay
        ldx     #GV::cy1
        jsr     cmpw
        asl     a
        rol     oc
        dey
        dey
        tya
        tax
        ldy     #GV::cx2
        jsr     cmpw
        asl     a
        rol     oc
        txa
        tay
        ldx     #GV::cx1
        jsr     cmpw
        asl     a
        rol     oc
        lda     oc
        and     #$0F
        rts

; arg — an argument that may be left out, after a ",": C=1 when it is (at
; the statement's end, or a "," next, which stays for the next one); else
; C=0, A its first character. larg — the same for the last argument,
; which a "," does not leave out (it is Syntax error, as GW-BASIC's, and
; nothing is drawn). A "," at the end is Missing operand.
arg:    jsr     larg
        bcs     :+
        cmp     #','
        beq     :+              ; (C=1 from the cmp)
        clc
:       rts
larg:   jsr     CHRGOT
        sec
        beq     :+
        jsr     CHKCOM
        jeq     MOERR
        clc
:       rts

; clip's fsub and fw, swap12, and incay, incax and decax are here,
; before dline: its pixels' loop is then in one page in every mode, and
; so is CIRCLE's.
; fsub — FAC = the word at GV_BASE+X less the one at GV_BASE+Y, a single.
; fw — FAC = the word at GV_BASE+X.
fsub:   phy
        jsr     fw
        jsr     fp_a2b          ; (fp.s) ARG = FAC, an integer exactly
        plx
        jsr     fw
        jmp     FSUBT
fw:     ldy     GV_BASE,x
        lda     GV_BASE+1,x
        jmp     GIVAYF

; swap12 — the line's two points change places.
swap12: ldx     #3
:       lda     gv_x1,x
        ldy     gv_x2,x
        sta     gv_x2,x
        tya
        sta     gv_x1,x
        dex
        bpl     :-
        rts

; incay — gv_ay one down. incax, decax — gv_ax one right, one left.
incay:  inc     gv_ay
        bne     :+
        inc     gv_ay+1
:       rts
incax:  inc     gv_ax
        bne     :+
        inc     gv_ax+1
:       rts
decax:  lda     gv_ax
        bne     :+
        dec     gv_ax+1
:       dec     gv_ax
        rts

; ----------------------------------------------------------------------------
; gs_line — LINE [[STEP](x1, y1)]-[STEP](x2, y2)[, [colour][, [B[F]][,
; style]]]. Without the first point it is the last point; the second
; becomes the last point (a STEP from the first). B: the box's four
; sides, bottom, top, right, left, the style going on round them; BF:
; the box filled, any style passed over. The style's bits, from bit 15
; and round again, say which of the line's pixels are drawn, from the
; end the line is drawn from (dline).
; ----------------------------------------------------------------------------
gs_line:
        jsr     CHRGOT
        cmp     #TOKEN_MINUS
        beq     :+
        jsr     g_coord
:       ldy     #GV::x1
        jsr     lastp
        lda     #TOKEN_MINUS
        jsr     SYNCHR
        jsr     g_coord
        ldy     #GV::x2
        jsr     lastp
        jsr     g_colfg
        scr_hold SC_GLS, lsty, 2
        jsr     lsolc           ; solid, unless a style is given
        scr_hold SC_GLB, lbox, 1
        stz     lbox            ; bit 7: B; bit 6: F
        jsr     arg
        bcs     @lsty
.if ::DIALECT = 5
        jsr     name_step       ; (var.s) B is a name in dialect 5
.endif
        cmp     #'B'
        jne     SYNERR
        ror     lbox            ; (C=1 from the cmp)
        jsr     CHRGET
        cmp     #'F'
        bne     @lsty
        ror     lbox
        jsr     CHRGET
@lsty:  jsr     larg
        bcs     :+
        scr_drop SC_GLS, lsty, 2 | SCR_KEEP ; (the style's expression)
        jsr     FRMADR          ; (poke.s) -32768 to 65535
        lda     LINNUM
        sta     lsty
        lda     LINNUM+1
        sta     lsty+1
:       scr_hold SC_GLS, lsty, 2
        bit     lbox
        bpl     dline
        bvs     lbf             ; BF

; dbox — the box gv_x1, gv_y1 to gv_x2, gv_y2 (absolute) as four lines
; in pat (LINE's B, VIEW's border): bottom, top, right, left, the style
; lsty going on round them. The box is kept in gv_tl while they are
; drawn (a level side is a fill, rect's gv_rx1 up); gv_x1 to gv_y2 are
; changed.
dbox:   ldx     #7
:       lda     gv_x1,x
        sta     gv_tl,x
        dex
        bpl     :-
        ldy     #3
@side:  lda     @sides,y        ; the side's x1, y1, x2, y2: the box's
        phy                     ; words, 2 bits each from bit 0
        ldx     #0
:       pha
        and     #3
        asl     a
        tay
        lda     gv_tl,y
        sta     gv_x1,x
        lda     gv_tl+1,y
        sta     gv_x1+1,x
        pla
        lsr     a
        lsr     a
        inx
        inx
        cpx     #8
        bne     :-
        jsr     dline
        ply
        dey
        bpl     @side
        rts
@sides: .byte   $C4, $E6, $64, $EC ; (from the last: bottom, top, right, left)

; x1rx — the box gv_x1 to gv_y2 into gv_rx1 to gv_ry2.
x1rx:   ldx     #7
:       lda     gv_x1,x
        sta     gv_rx1,x
        dex
        bpl     :-
        rts

; lsolc — a solid line (lsty) in gv_c (pat); lsol — the same in colour A.
lsolc:  lda     gv_c
lsol:   jsr     setpat
        lda     #$FF
        sta     lsty
        sta     lsty+1
ls_rts: rts

; lbf — the box gv_x1, gv_y1 to gv_x2, gv_y2 filled (LINE's BF, and
; dline's level lines when solid).
lbf:    scr_drop SC_GLD, ld, 4  ; (dline's, done with)
        jsr     sortbox
        jsr     x1rx
        jmp     rect

; ----------------------------------------------------------------------------
; dline — the line gv_x1, gv_y1 to gv_x2, gv_y2 (absolute; changed) in
; pat, through the style lsty, which goes on turning. GW-BASIC's way: cut
; to the view (clip), then drawn from the end with the smaller y, or for
; a level line from the second point; one step along the longer axis a
; pixel, and one along the other each time the sum of the shorter's
; steps, from half the longer, reaches the longer. The pixel is walked,
; not worked out: portal 0 stays at its byte (a step of 0) and lmk holds
; its bits, a step right or left moving them and the byte, a step down
; the byte; the two steps are called at lsa and lsb, and those, the sum's
; constants, lmk and pat are the loop's own operands. A solid level line is a fill
; (rect), and a solid line turns no style.
; ----------------------------------------------------------------------------
dline:  jsr     clip
        bcs     ls_rts
        ldy     #GV::y1
        ldx     #GV::y2
        jsr     cmpw            ; y1 below y2: from the first
        bmi     :+
        jsr     swap12
:       ldy     #GV::x1
        jsr     pixy            ; the first pixel: ADDR0 at its byte
        lda     pmask,x
        sta     lmk
        scr_take SC_GLD, ld, 4
        ldx     #2              ; the steps: y's, then x's
:       sec
        lda     gv_x2,x
        sbc     gv_x1,x
        sta     ld,x
        lda     gv_x2+1,x
        sbc     gv_x1+1,x
        sta     ld+1,x
        dex
        dex
        bpl     :-
        ldx     #<lxinc         ; X: x's step, right (as lsa's)
        bcs     :+
        ldy     ld              ; or left (A: x's steps' high byte)
        jsr     o3_neg          ; (eval.s) A (high), Y
        sta     ld+1
        sty     ld
        ldx     #<lxdec
:       lda     lsty            ; solid: a level line is a fill (rect),
        and     lsty+1          ; and no style is turned
        cmp     #$FF
        lda     #0
        bcc     @sty
        lda     ld+2
        ora     ld+3
        beq     lbf
        lda     #dl_plot - dl_lst
@sty:   sta     dl_pix+1
        lda     ld              ; the longer axis: x when its steps are
        cmp     ld+2            ; no fewer
        lda     ld+1
        sbc     ld+3
        lda     #<lystep
        bcc     @ym
        stx     lsa             ; x the longer: lsa x's step, lsb y's
        sta     lsb
        ldx     #0
        bra     @go
@ym:    sta     lsa             ; y the longer
        stx     lsb
        ldx     #2
@go:    txa
        eor     #2
        tay
        lda     ld,y            ; the shorter's steps
        sta     dl_mn0+1
        lda     ld+1,y
        sta     dl_mn1+1
        lda     ld+1,x          ; the longer's; X, Y the pixels left
        sta     dl_mj1+1        ; after this one; sum, the longer's
        scr_take SC_GSUM, sum, 2
        sta     sumh            ; steps less 1, halved: the shorter's
        tay                     ; step when the sum less the shorter's
        lda     ld,x            ; borrows
        sta     dl_mj0+1
        scr_drop SC_GLD, ld, 4
        bne     :+
        dec     sumh
:       tax
        dec     a
        lsr     sumh
        ror     a
        sta     sum
dl_pix: bra     dl_lst            ; (past the style when it is solid)
dl_lst: asl     lsty
        rol     lsty+1
        bcc     :+
        inc     lsty
dl_plot:lda     RIA_RW0
pat := * + 1
        eor     #$FF            ; self-modified: pat, lmk
lmk := * + 1
        and     #$FF
        eor     RIA_RW0
        sta     RIA_RW0
:       txa
        bne     :+
        tya
        bne     @hi
        scr_drop SC_GSUM, sum, 2
        rts
@hi:    dey
:       dex
lsa := * + 1
        jsr     lxinc           ; self-modified: lsa, the longer's step
        sec
        lda     sum
dl_mn0: sbc     #$FF            ; (the shorter's steps, set above)
        sta     sum
        lda     sumh
dl_mn1: sbc     #$FF
        sta     sumh
        bcs     dl_pix
        lda     sum             ; (C=0)
dl_mj0: adc     #$FF            ; (the longer's)
        sta     sum
        lda     sumh
dl_mj1: adc     #$FF
        sta     sumh
lsb := * + 1
        jsr     lystep          ; self-modified: lsb, the shorter's
        bra     dl_pix
.if ::SCRATCH_CHECK = 0
.assert >dl_pix = >(* - 1), lderror, "dline's pixels: the loop in one page (move code across it)"
.endif

; clip — the line gv_x1, gv_y1 to gv_x2, gv_y2 cut to the view, as GW-
; BASIC 3.23 cuts it (measured): Cohen and Sutherland's way, the first
; point moved onto the edge it is past, the points changing places
; first when the first is in; the other coordinate of the point moved
; is rounded, a half away from 0. C=1: nothing is in the view.
cl_in:  scr_drop SC_GOC, oc, 2
        clc
        rts
cl_out: scr_drop SC_GOC, oc, 2
        sec
        rts
clip:   scr_wrap SC_GCL, ccnt, 5
        scr_wrap SC_GFO, fo, 1
        jsr     fp_sng
        stz     fo
        lda     #8
        sta     ccnt
@lp:    scr_take SC_GOC, oc, 2
        ldy     #GV::x2
        jsr     outc
        sta     oc2
        ldy     #GV::x1
        jsr     outc
        tax
        ora     oc2
        beq     cl_in
        txa
        and     oc2
        bne     cl_out
        dec     ccnt
        beq     cl_out
        txa
        bne     :+
        jsr     swap12
        lda     oc2
:       scr_drop SC_GOC, oc, 2
        ldx     #0              ; the axis, x
        lsr     a
        bcs     @lo             ; left: cx1
        lsr     a
        bcs     @hi             ; right: cx2
        ldx     #2              ; y
        lsr     a
        bcs     @lo             ; above: cy1
@hi:    lda     #GV::cx2        ; below: cy2
        .byte   $2C             ; BIT abs: skip the lda
@lo:    lda     #GV::cx1
        stx     ca1
        clc
        adc     ca1
        sta     ce              ; the edge
        txa
        adc     #GV::x1         ; (C=0)
        sta     ca1             ; the axis's coordinates
        adc     #GV::x2 - GV::x1
        sta     ca2
        txa
        eor     #2
        adc     #GV::x1         ; the other's
        sta     cb1
        adc     #GV::x2 - GV::x1
        tax
        ldy     cb1
        jsr     fsub            ; (b2 - b1) * (e - a1) / (a2 - a1)
        lda     #<T0
        jsr     stfac
        ldx     ce
        ldy     ca1
        jsr     fsub
        lda     #<T0
        jsr     ldarg
        jsr     FMULTT
        lda     #<T0
        jsr     stfac
        ldx     ca2
        ldy     ca1
        jsr     fsub
        lda     #<T0
        jsr     ldarg
        jsr     FDIVT
        sec
        jsr     fp_whole
        lda     fp_w+1
        ldy     fp_w
        ldx     FACSIGN
        bpl     :+
        jsr     o3_neg          ; (eval.s) A (high), Y
:       ldx     cb1
        pha
        tya
        clc
        adc     GV_BASE,x
        sta     GV_BASE,x
        pla
        adc     GV_BASE+1,x
        sta     GV_BASE+1,x
        ldx     ce              ; a1 is the edge
        ldy     ca1
        jsr     cpw
        jmp     @lp

; ----------------------------------------------------------------------------
; gs_circle — CIRCLE [STEP](x, y), radius[, [colour][, [start][, [end][,
; aspect]]]]. GW-BASIC's way (ADVGRP.ASM CIRCLE), kept to the pixel: an
; eighth of the circle is worked out, a point at a time, and each point
; put in all eight. The radius is the x radius when the aspect is 1 or
; less, else the y radius; 1 when left out (square pixels). Start and
; end are angles (radians, to 2 pi), less than 0 for a line from the
; centre; each counts the points round from the right (cst, cen), and a
; point is drawn when it is between them. With a window the radius is
; in the window's x units. The centre becomes the last point.
; ----------------------------------------------------------------------------
gs_circle:
        jsr     g_coordg
        jsr     CHKCOM
        jsr     g_numsp         ; the radius
        bit     gv_won
        bpl     :+
        scr_take SC_GFO, fo, 1
        stz     fo              ; with a window: times x's scale, which
        lda     #<gv_ws         ; is less than 0
        jsr     ldarg
        scr_drop SC_GFO, fo, 1
        jsr     FMULTT
        jsr     fp_neg          ; (fp.s)
:       jsr     AYINT
        lda     FAC_LAST-1
        jmi     IQERR
        scr_hold SC_GCS, crad, 10
        sta     crad+1
        ldy     FAC_LAST
        sty     crad
        jsr     GIVAYF          ; the points an eighth, N: the radius
        lda     #<c_r2          ; times SQR(2)/2, rounded; 2 N kept
        ldy     #>c_r2
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULTT
        jsr     RNDINT
        lda     FAC_LAST
        asl     a
        sta     c2n
        lda     FAC_LAST-1
        rol     a
        sta     c2nh
        jsr     g_colfg
        stz     clinef
        stz     cdone
        lda     #1              ; the start: 0 when left out
        jsr     cangle
        stx     cst
        sty     cst+1
        lda     #$80            ; the end: all the way
        jsr     cangle
        stx     cen
        sty     cen+1
        stz     cplotf          ; the end before the start: the points
        lda     cen             ; not between, and the two lines' bits
        cmp     cst             ; change places
        lda     cen+1
        sbc     cst+1
        bcs     @asp
        dec     cplotf
        ldx     #1
:       lda     cst,x
        ldy     cen,x
        sta     cen,x
        tya
        sta     cst,x
        dex
        bpl     :-
        lda     clinef
        cmp     #1
        beq     :+
        cmp     #$80
        bne     @asp
:       eor     #$81
        sta     clinef
@asp:   lda     #1              ; the aspect: 256ths, the x radius scaled
        sta     casph           ; by it when more than 1 (cxo 4: plot8's
        stz     casp            ; x offsets scaled), else the y radius
        stz     cxo
        jsr     larg
        bcs     @go
        jsr     g_numsp
        jsr     fp_one
        jsr     fp_cmp
        dec     a
        bne     :+
        lda     #4
        sta     cxo
        jsr     fp_one
        jsr     FDIVT           ; 1 / aspect
:       lda     FAC
        beq     :+
        clc
        adc     #8
        jcs     o3_iovf
        sta     FAC
:       jsr     RNDINT
        lda     FAC_LAST
        sta     casp
        lda     FAC_LAST-1
        sta     casph
@go:    lda     cxo             ; plot8's y offsets: the other, and
        eor     #6              ; the other pair (cxy)
        sta     cyo
        lda     cst             ; cbit's bit 7, set when the end was
        ora     cst+1           ; left out (ca_def), kept when the start
        ora     clinef          ; is 0 too, with no line: the whole
        beq     :+              ; circle, every point drawn (plot8's
        stz     cbit            ; fast way)
:
        jsr     lsolc
        scr_hold SC_GLS, lsty, 2
        ldy     #GV::tl + 4     ; the centre, absolute (ccen)
        jsr     lastp
        scr_hold SC_GCM, cbx, 4
        scr_hold SC_GCX, csum, 4
        lda     crad            ; X = 2 r, Y = 0, the sum 0
        asl     a
        sta     cbx
        lda     crad+1
        rol     a
        sta     cbx+1
        stz     cby
        stz     cby+1
        stz     csum
        stz     csum+1
@lp:    lda     cby             ; Y even: the point ((X+1)/2, (Y+1)/2)
        lsr     a
        bcs     @odd
        ldx     #2
:       clc
        lda     cbx,x
        adc     #1
        sta     chx,x
        lda     cbx+1,x
        adc     #0
        lsr     a
        sta     chx+1,x
        ror     chx,x
        dex
        dex
        bpl     :-
        jsr     plot8
        lda     cby             ; Y up to X: done
        cmp     cbx
        lda     cby+1
        sbc     cbx+1
        bcs     c_rts
@odd:   lda     cby             ; the sum gains 2 Y + 1
        asl     a
        tax
        lda     cby+1
        rol     a
        tay
        sec
        txa
        adc     csum
        sta     csum
        tya
        adc     csum+1
        sta     csum+1
        bmi     @ny             ; not below 0: it loses 2 X - 1, and X 1
        lda     cbx
        asl     a
        tax
        lda     cbx+1
        rol     a
        tay
        sec
        lda     csum
        stx     csum
        sbc     csum
        sta     csum
        lda     csum+1
        sty     csum+1
        sbc     csum+1
        sta     csum+1
        inc     csum
        bne     :+
        inc     csum+1
:       lda     cbx
        bne     :+
        dec     cbx+1
:       dec     cbx
@ny:    inc     cby
        jne     @lp
        inc     cby+1
        jmp     @lp
c_rts:  rts

; cangle — CIRCLE's start (A = 1) or end (A = $80): its count round, X
; (low) and Y (left out: 0 for the start, $FFFF for the end: ca_def),
; with the angle's bit in clinef when it is less than 0; past 2 pi,
; Illegal function call. GW-BASIC 3.23's count
; (measured: it agrees on 128 arcs of radius 8 to 100, aspects 0.5 to 2):
; the angle in eighths of a turn, t; its eighth o (7 at most); then o N
; plus, or (o + 1) N less, the radius times the sine of the part of the
; eighth, rounded: the offset along the eighth's shorter axis, as the points
; are counted (plot8).
ca_def: lda     cbit            ; left out: 0 for the start, $FFFF for
        lsr     a               ; the end
        lda     #0
        sbc     #0
        tax
        tay
        rts
cangle: sta     cbit
        jsr     arg
        bcs     ca_def
        jsr     g_numsp
        lda     FACSIGN
        bpl     :+
        stz     FACSIGN
        lda     cbit
        tsb     clinef
:       ldx     #k_2pi          ; (fpconst.s) 2 / pi
        jsr     fp_ldk
        inc     ARG             ; 4 / pi
        jsr     FMULTT          ; t
        jsr     fp_one
        lda     ARG
        clc
        adc     #3              ; 8
        sta     ARG
        jsr     fp_cmp
        dec     a
        jeq     IQERR
        scr_take SC_GFO, fo, 1
        stz     fo
        lda     #<T0
        jsr     stfac
        jsr     INT
        jsr     RNDINT
        lda     FAC_LAST        ; o, and n = o, or o + 1 when o is odd
        cmp     #8
        bcc     :+
        lda     #7
:       sta     cbit            ; (o: bit 0)
        lsr     a
        lda     cbit
        adc     #0              ; n
        sta     ck
        tay
        lda     #0
        jsr     GIVAYF
        lda     #<T0
        jsr     ldarg
        jsr     FSUBT           ; t - n
        stz     FACSIGN
        ldx     #k_at4          ; pi / 4
        jsr     fp_ldk
        jsr     FMULTT
        jsr     SIN
        lda     #<T0
        jsr     stfac
        lda     crad+1
        ldy     crad
        jsr     GIVAYF
        lda     #<T0
        jsr     ldarg
        scr_drop SC_GFO, fo, 1
        jsr     FMULTT
        jsr     RNDINT          ; m
        scr_take SC_GCT, ct, 2
        stz     ct              ; n N: n / 2 times 2 N (n is even)
        stz     ct+1
        lda     ck
        lsr     a
        tax
        beq     @m
:       clc
        lda     ct
        adc     c2n
        sta     ct
        lda     ct+1
        adc     c2nh
        sta     ct+1
        dex
        bne     :-
@m:     lda     cbit            ; plus m, or for an odd o less m
        lsr     a
        lda     FAC_LAST-1
        ldy     FAC_LAST
        bcc     :+
        jsr     o3_neg          ; (eval.s) A (high), Y
:       pha
        tya
        clc
        adc     ct
        tax
        pla
        adc     ct+1
        scr_drop SC_GCT, ct, 2
        tay
        clc
@rts:   rts

; plot8 — the eighth's point chx, chy in all eight places round the
; centre (ccen: gv_tl up 4, as a level line's fill, rect, has gv_rx1,
; and the fast way's prb rb), as GW-BASIC's CPLOT8: the offsets are chx
; and chy, and for the axis the aspect scales, their scaled values (csx,
; csy; cxo and cyo, and 2 N, c2n, set once by gs_circle). A place is an
; x and a y, each a code (cxy): bit 1 the pair (0: x from chx, y from
; chy; 1: x from chy, y from chx), bit 0 less than the centre's. Each
; place has its count round (cpc), and is drawn when between the start
; and the end (cpt). The whole circle (cbit) is drawn the fast way, with
; no counts and in no order: each of the four x's worked out once, its
; byte in the row and its mask, or $FF off the view (cfb, cfm); then
; each of the four y's, off the view or its row's address worked out
; once (prb), and the pair's two x's drawn in that row.
plot8:  ldy     #0              ; csx, csy
        jsr     cscale
        ldy     #2
        jsr     cscale
        lda     cbit
        bmi     p8_all
        lda     chy             ; the counts: chy + 2 N k, then 2 N - chy
        sta     cpc             ; + 2 N k
        lda     chy+1
        sta     cpc+1
        ldx     #0
p8_k:   stx     ck
        cpx     #4
        bne     :+
        sec
        lda     c2n
        sbc     chy
        sta     cpc
        lda     c2nh
        sbc     chy+1
        sta     cpc+1
:       lda     p8_tab,x        ; the x's code, then (bits 2 and 3) the y's
        sta     ce8
        ldx     #0
        jsr     cxy
ce8 := * + 1
        lda     #$FF            ; self-modified: ce8
        lsr     a
        lsr     a
        ldx     #2
        jsr     cxy
        jsr     cpt
        clc
        lda     cpc
c2n := * + 1
        adc     #$FF            ; self-modified: c2n, then c2nh
        sta     cpc
        lda     cpc+1
c2nh := * + 1
        adc     #$FF
        sta     cpc+1
ck := * + 1
        ldx     #$FF            ; self-modified: ck
        inx
        cpx     #8
        bne     p8_k
        rts
p8_tab: .byte   4, 15, 1, 10, 14, 5, 11, 0
p8_all: ldx     #3              ; the x's: their bytes and masks
@col:   phx
        txa
        ldx     #0
        jsr     cxy
        jsr     inax
        plx
        lda     #$FF
        bcs     :+
        phx
        ldx     #GV::ax
        jsr     xb
        plx
        pha
        lda     gv_ax
        and     #PPB - 1
        tay
        lda     pmask,y
        sta     cfm,x
        pla
:       sta     cfb,x
        dex
        bpl     @col
        stz     RIA_STEP0
        ldx     #3              ; the y's
@row:   phx
        txa
        ldx     #2
        jsr     cxy
        jsr     inax
        bcs     @nx
        jsr     prb             ; (rb)
        pla
        pha
        and     #2
        tax
        jsr     @px
        inx
        jsr     @px
@nx:    plx
        dex
        bpl     @row
        rts
@px:    lda     cfb,x
        cmp     #$FF            ; (C=0 when not)
        beq     @r
        adc     rb
        sta     RIA_ADDR0
        lda     rbh
        adc     #0
        sta     RIA_ADDR0+1
        lda     RIA_RW0
        eor     pat
        and     cfm,x
        eor     RIA_RW0
        sta     RIA_RW0
@r:     rts

; cxy — the place's x (X 0) or y (X 2) from its code A (plot8) into
; gv_ax or gv_ay: the centre's plus, or less, the offset. X kept.
cxy:    pha
        and     #2
        eor     cxo,x           ; (cyo: the other pair, bit 1)
        tay
        pla
        lsr     a
        lda     ccen,x
        bcs     @less
        adc     chx,y
        sta     gv_ax,x
        lda     ccen+1,x
        adc     chx+1,y
        bra     @hi
@less:  sbc     chx,y
        sta     gv_ax,x
        lda     ccen+1,x
        sbc     chx+1,y
@hi:    sta     gv_ax+1,x
        rts

; cpt — the place gv_ax, gv_ay with its count cpc: at the start's or the
; end's count, a line to the centre if that angle was less than 0, and
; after it nothing more at that count (as GW-BASIC 3.23), else a point;
; between them (or, with cplotf, not between) a point; else nothing.
cpt:    ldy     #1
        ldx     #0
        jsr     @cmp            ; the start
        beq     @at
        bcc     @out            ; before it
        ldy     #$80
        ldx     #cen - cst
        jsr     @cmp            ; the end
        beq     @at
        bcs     @out            ; past it
        lda     cplotf          ; between
        beq     @pt
        rts
@out:   lda     cplotf
        bne     @pt
        rts
@at:    tya
        and     cdone
        bne     @rts            ; its line drawn: no more at this count
        tya
        and     clinef
        beq     @pt
        tsb     cdone
        ldx     #3              ; the line from the place to the centre
:       lda     gv_ax,x
        sta     gv_x1,x
        lda     ccen,x
        sta     gv_x2,x
        dex
        bpl     :-
        jmp     dline
@pt:    jmp     vplot
@rts:   rts
; @cmp — cpc against the word at cst+X: Z=1 the same; else C=1 above it.
@cmp:   lda     cpc+1
        cmp     cst+1,x
        bne     :+
        lda     cpc
        cmp     cst,x
:       rts

; cscale — the word at chx+Y, the aspect's scaling of it into csx+Y (Y
; kept), as GW-BASIC's SCALE:
; casp 256 or more with no low byte times 1, 0 times 0, else times its
; low byte / 256, rounded. INDEX and RESULT changed.
casp := * + 1
cscale: ldx     #$FF            ; self-modified: casp, then casph
        bne     cs_mul
casph := * + 1
        lda     #$FF            ; 256 or more: times 1; else times 0
        beq     cs_st           ; (A, X 0)
        lda     chx,y
        ldx     chx+1,y
        bra     cs_st
cs_mul: stx     RESULT          ; (eval.s umul_x: 8 bits, times the
        stz     RESULT+1        ; word at INDEX)
        lda     chx,y
        sta     INDEX
        lda     chx+1,y
        sta     INDEX+1
        ldx     #8
        jsr     umul_x          ; RESULT+1 up: the product
        lda     RESULT+1        ; + 128, / 256
        asl     a
        ldx     RESULT+3
        lda     RESULT+2
        adc     #0
        bcc     cs_st
        inx
cs_st:  sta     csx,y
        txa
        sta     csx+1,y
        rts

; SQR(2)/2, a single: GW-BASIC's CIRCLE's.
c_r2:   .byte   $80, $35, $04, $F3

; PAINT's push and pop are here, before it: find's loop is then in one
; page in every mode.
; push — the run at gv_nw (PNS, PNE, PNY, PND and its count: 8 bytes)
; onto the queue's tail; Out of memory when it is full. pop — the run at
; its head, into gv_x1 (PCS, PCE, PCY, PCD and the count). A place in the
; queue is a page, from ARYEND, and a byte in it (qh, qt).
push:   lda     qn
        cmp     pcap
        lda     qn+1
        sbc     pcap+1
        bcc     :+
        jsr     prel
        jmp     MEMERR
:       inc     qn
        bne     :+
        inc     qn+1
:       ldx     #qt - qh
        jsr     qpage
        jsr     pg_w            ; (paging.s) A = its frame
        sta     @st+2
        ldx     #0
:       lda     gv_nw,x
@st:    sta     $FF00,y         ; (the frame, set above)
        iny
        inx
        cpx     #8
        bne     :-
        rts

pop:    lda     qn
        bne     :+
        dec     qn+1
:       dec     qn
        ldx     #0
        jsr     qpage
        jsr     pg_r
        sta     @ld+2
        ldx     #0
@ld:    lda     $FF00,y         ; (the frame, set above)
        sta     gv_x1,x
        iny
        inx
        cpx     #8
        bne     @ld
        rts

; ----------------------------------------------------------------------------
; gs_paint — PAINT [STEP](x, y)[, [colour or tile][, [border][, background]]]:
; the area round the point, out to the border's colour, painted. A
; colour past the last slot is an Illegal function call; a tile is a string of 1 to 64
; bytes, each a byte of the picture (8, 4 or 2 pixels), row y painted
; with byte y MOD its length. The border is the colour's, or with a tile
; the drawing colour. The background, a string, is a byte (the first;
; CHR$(0) when left out or ""). From a point off the view or on the
; border nothing is painted; the point becomes the last point.
;
; The way is GW-BASIC's queue of runs (ADVGRP.ASM PAINT): a run is part
; of a row, pixels not the border's
; colour, with the way it came (up, down, or both for the first) and a
; count. A run taken from the queue is stretched to the border both ways
; and painted. If that changed nothing and its row is no tile's
; background row, it was painted already and is done. Else the row
; beyond, its whole width, and the row it came from where it stretched
; past where it came from, are looked through for runs to add: a run
; is added when a pixel of it is not yet what the painting makes it, or
; when its row is a tile's background row (the tile's byte is the
; background byte). So a tile's background rows are painted through, and
; the painting ends.
; A row is read through portal 0 a byte at a time (find): the bytes the
; same as the one before, whose pixels all go on as it did, are passed
; over, and a run is painted a whole byte at a time (rrow). The stretch
; to the left, mostly no pixel, is a pixel at a time.
; The queue is a ring in all of BASIC's free pages (from ARYEND, at least
; 1: region.s rg_room merges the strings when there is none), 8 bytes a
; run; Out of memory when it is full. The pages are given back (fresh,
; their frames free: prel) at the end and at Out of memory. Ctrl-C
; breaks in; the pages it leaves written are still free pages, written
; out only if their frames are wanted.
; ----------------------------------------------------------------------------
gs_paint:
        jsr     g_coordg
        lda     gv_fg
        sta     gv_c
        scr_hold SC_GPS, psol, 4
        stz     psol            ; bit 7: a tile; bit 6: DRAW's P
        jsr     arg
        bcs     @bord
        jsr     FRMEVL
        bit     VALTYP
        bmi     @tile
        jsr     CONINT          ; (string.s) X
        jsr     pchk
        stx     gv_c
        bra     @bord
@fc:    jmp     IQERR
@tile:  jsr     FRESTK          ; (string.s) A: its length, INDEX: its text
        tay
        beq     @fc
        cmp     #TILE_MAX + 1
        bcs     @fc
        sta     ptlen
        sec
        ror     psol
:       dey                     ; copied, as merging strings moves them
        jsr     idx_rd          ; (string.s)
        sta     tbuf,y
        tya
        bne     :-
        jsr     fr_late
@bord:  lda     gv_c
        bit     psol
        bpl     :+
        lda     gv_fg
:       sta     pbord
        jsr     arg
        bcs     @bg
        jsr     GETBYT
        jsr     pchk
        stx     pbord
@bg:    stz     pbg
        jsr     larg
        bcs     pgo
        jsr     FRMEVL
        bit     VALTYP
        bpl     @fc             ; a number: Illegal function call
        jsr     FRESTK
        tay
        beq     :+
        ldy     #0
        jsr     idx_rd
        sta     pbg
:       jsr     fr_late
        bit     psol            ; more than 2 of the tile's bytes running
        bpl     pgo             ; that are the background: Illegal
        ldy     ptlen           ; function call (GW-BASIC 3.23)
        ldx     #0
:       lda     tbuf-1,y
        cmp     pbg
        bne     :+
        inx
        cpx     #3
        bcs     @fc
        .byte   $2C             ; BIT abs: skip the ldx
:       ldx     #0
        dey
        bne     :--
pgo:    bit     psol            ; (DRAW's P comes in here)
        bmi     :+
        lda     gv_c            ; a colour: a tile of one byte
        jsr     setpat
        sta     tbuf
        lda     #1
        sta     ptlen
:       lda     pbord
        jsr     setpat
        sta     pbpat
        jsr     toabs           ; the start, absolute
        jsr     inview
        jcs     prts
        jsr     prow
        jsr     isbord
        jeq     prts
        lda     #1              ; the queue: every free page
        bit     psol
        bvs     @nm
        jsr     rg_room
        bra     @q
@nm:    sta     rg_need         ; DRAW's P: no merging, which would move
        jsr     rg_test         ; the string DRAW reads (region.s)
        jcc     MEMERR
@q:     scr_hold SC_GPQ, qn, 8, sneed0, 2
        lda     sp_lo
        sec
        sbc     ARYEND
        sta     pnpg
        ldx     #5              ; its room, 32 runs a page
        stz     pcap+1
:       asl     a
        rol     pcap+1
        dex
        bne     :-
        sta     pcap
        ldx     #5
:       stz     qn,x            ; (qn, qh, qt: empty)
        dex
        bpl     :-
        lda     gv_cx2          ; (the view's right, past it: cx2x)
        ldx     gv_cx2+1
        inc     a
        bne     :+
        inx
:       sta     GV_BASE + CX2X
        stx     GV_BASE + CX2X + 1
        ldx     #GV::ax         ; the first run: the start, both ways
        ldy     #PNS
        jsr     cpw
        jsr     incax
        ldy     #PNE
        jsr     cpw
        ldx     #GV::ay
        ldy     #PNY
        jsr     cpw
        stz     gv_nw + PND - GV::nw
        stz     gv_nw + PND - GV::nw + 1
        jsr     push
        bra     ppop
; prel — the queue's pages given back (paging.s), at the end and at Out
; of memory.
prel:   scr_drop SC_GPQ, qn, 8, sneed0, 2
        lda     ARYEND
        ldx     sp_lo
        jmp     pg_rel
ppop:   jsr     ISCNTC
        lda     qn
        ora     qn+1
        beq     prel            ; done
        jsr     pop
        ldx     #PCY            ; its row
        ldy     #GV::ay
        jsr     cpw
        jsr     prow
        ldx     #PCS            ; stretched left, a pixel at a time
        ldy     #GV::ax
        jsr     cpw
@l:     ldy     #GV::cx1
        ldx     #GV::ax
        jsr     cmpw
        bpl     @ld
        jsr     decax
        jsr     isbord
        bne     @l
        jsr     incax
@ld:    ldx     #GV::ax
        ldy     #PXL
        jsr     cpw
        ldx     #PCE            ; and right (PXR past it)
        ldy     #GV::ax
        jsr     cpw
        ldx     #CX2X
        jsr     fnonb
        ldy     #PXR
        jsr     cpw
        jsr     decax           ; (PXI: the last)
        ldy     #PXI
        jsr     cpw
        ldx     #PXL            ; does painting it change anything?
        ldy     #GV::ax
        jsr     cpw
        ldx     #PXR
        jsr     ftile
        bcc     @pnt
        bit     psol            ; no: the count goes up, and unless it is
        bpl     :+              ; a background row it was done already
        lda     tpat
        cmp     pbg
        beq     :++
:       lda     gv_x2 + PCD - PCY
        bne     @next
:       lda     gv_x2 + PCD - PCY + 1
        inc     a
        bne     @cnt
        dec     a               ; (255 at most)
        bra     @cnt
@pnt:   ldx     #PXL            ; yes: painted, PXL to PXI
        ldy     #PXI
        jsr     spanb
        jsr     rrow1
        lda     #0
@cnt:   sta     GV_BASE + PND + 1
        lda     gv_x2 + PCD - PCY
        bne     @way
        inc     a               ; the first run: down and up
        jsr     @all
        lda     #$FF
        jsr     @all
@next:  jmp     ppop
@all:   ldx     #PXL
        ldy     #PXR
        bra     srow
@way:   jsr     @all            ; on its way, the whole width; back,
        jsr     @bk             ; past each end of where it came from
        ldx     #PXL
        ldy     #PCS
        jsr     srow
        jsr     @bk
        ldx     #PCE
        ldy     #PXR
        jsr     srow
        jmp     ppop
@bk:    lda     gv_x2 + PCD - PCY
        eor     #$FF
        inc     a
        rts
prts:   rts

; pchk — X past the last slot: Illegal function call.
pchk:   cpx     #LAST + 1
        bcs     :+
        rts
:       jmp     IQERR

; srow — the row A (1 or -1) from the run's (PCY), from the x at
; GV_BASE+X to the one at GV_BASE+Y (not that one), looked through for
; runs to add, going that way (scan).
srow:   sta     GV_BASE + PND
        stx     sa
        sty     sb
        lda     GV_BASE,x       ; none: nothing
        cmp     GV_BASE,y
        bne     :+
        lda     GV_BASE+1,x
        cmp     GV_BASE+1,y
        beq     prts
:       lda     GV_BASE + PND
        ldx     #0
        tay
        bpl     :+
        dex
:       clc
        adc     gv_x2           ; (PCY)
        sta     gv_ay
        sta     GV_BASE + PNY
        txa
        adc     gv_x2+1
        sta     gv_ay+1
        sta     GV_BASE + PNY + 1
        ; on into scan

; scan — the row gv_ay, from sa to sb: each run in it not of the
; border's colour (PNS to PNE, not PNE) is added to the queue, going way
; PND with its count, when a pixel of it is not yet the tile's, or when
; the row is a tile's background row (sneed0).
scan:   ldx     #2              ; a row off the view: none
        jsr     inax
        bcs     prts
        jsr     prow
        stz     sneed0
        bit     psol
        bpl     :+
        lda     tpat
        cmp     pbg
        bne     :+
        lda     GV_BASE + PND + 1
        cmp     #PLIM
        bcs     :+
        dec     sneed0
:
sa := * + 1
        ldx     #$FF            ; self-modified: sa, and sb below
        ldy     #GV::ax
        jsr     cpw
sb := * + 1
        ldx     #$FF            ; past the border's pixels: none left,
        jsr     fbord           ; done
@run:   bcs     frts
        ldy     #PNS            ; a run from there to the border's or
                                ; the end
        jsr     cpw
        lda     sneed0
        sta     sneed
        jsr     rnonb
        php
        ldy     #PNE
        jsr     cpw
        lda     sneed           ; added when a pixel of it is not yet
        beq     :+              ; the tile's (or a background row)
        jsr     push
:       plp
        bcs     frts
        jsr     rbord           ; on past the border's pixels
        bra     @run
frts:   ldx     #GV::ax
        rts

; find — from gv_ax in row rb to the x at GV_BASE+X (not that one): C=0
; at the first pixel that does not pass, gv_ax there; C=1 when all pass,
; gv_ax at the end; X = GV::ax. fnonb: a pixel passes when it is not the border's
; colour; fbord: when it is; ftile: when it is the tile's. rnonb and
; rbord: the same, on from where the last stopped (C=0), nothing else
; having moved portal 0. The pixels passed that are not yet the tile's
; are set in sneed. A byte's pixels that pass are worked out only when
; it is not the same as the last, and the bytes the same as one whose
; pixels all pass are passed over, but the last's: @fc, the bytes left to
; the last's (@lb); @fy, the pixel stopped at; each an operand.
ftile:  ldy     tpat
        lda     #$FF
        clc
        bra     find
rbord:  lda     #$FF
        .byte   $2C             ; BIT abs: past the lda
rnonb:  lda     #0
        sec
        bra     :+
fbord:  lda     #$FF
        .byte   $2C
fnonb:  lda     #0
        clc
:       ldy     pbpat
find:   sta     @ff+1
        sty     @fk+1
        bcc     :+
@fy:    ldy     #0
        lda     @pv+1
        bra     @new
:       lda     GV_BASE,x       ; the last pixel, the end's less 1; none
        ldy     GV_BASE+1,x     ; when the end is the start (C=1)
        cmp     gv_ax
        bne     :+
        cpy     gv_ax+1
        beq     frts
:       sec
        sbc     #1
        sta     GV_BASE + FL
        bcs     :+
        dey
:       sty     GV_BASE + FL + 1
        and     #PPB - 1
        sta     @lp+1
        ldx     #FL
        jsr     xb
        sta     @lb+1
        ldx     #GV::ax         ; the bytes to the last's
        jsr     xb
        pha
        eor     #$FF
        sec
        adc     @lb+1
        sta     @fc+1
        pla                     ; the portal at the start's, a step of 1
        clc
        adc     rb
        sta     RIA_ADDR0
        lda     rbh
        adc     #0
        sta     RIA_ADDR0+1
        lda     #1
        sta     RIA_STEP0
        lda     gv_ax
        and     #PPB - 1
        tay
        lda     RIA_RW0
@new:   sta     @pv+1           ; byte A: its pixels not the tile's,
        sta     @pw+1           ; and those that pass
        tax
        eor     tpat
        sta     @pd+1
        txa
@fk:    eor     #0
.if BPP = 2
        sta     @pp+1
        lsr     a
        ora     @pp+1
        and     #$55
        sta     @pp+1
        asl     a
        ora     @pp+1
.elseif BPP = 4
        cmp     #$10            ; C: the left pixel's
        and     #$0F
        beq     :+
        lda     #$0F
:       bcc     :+
        ora     #$F0
:
.endif
@ff:    eor     #0
        sta     @pp+1
@px:    lda     pmask,y         ; pixel Y: not passing, there
@pp:    bit     #0
        beq     @fnd
@pd:    and     #0
        tsb     sneed
@fc:    lda     #0              ; the last: all passed (C=1)
        bne     :+
@lp:    cpy     #0
        beq     @end
:       iny                     ; the next pixel
        cpy     #PPB
        bcc     @px
        ldy     #0              ; the next byte
        dec     @fc+1
        lda     RIA_RW0
@pv:    cmp     #0
        bne     @new
        lda     @pp+1
        inc     a
        bne     @px
        ldx     @fc+1           ; the same, all passing: passed over
        beq     @px
        lda     @pd+1
        tsb     sneed
:       lda     RIA_RW0
        dex
        beq     :+
@pw:    cmp     #0
        beq     :-
:       stx     @fc+1
        bra     @new
@fnd:   clc
@end:   php                     ; gv_ax: byte @lb less @fc, pixel Y
        sty     @fy+1
@lb:    lda     #0
        sec
        sbc     @fc+1
        stz     gv_ax+1
.repeat SH
        asl     a
        rol     gv_ax+1
.endrepeat
        sta     gv_ax
        tya
        ora     gv_ax
        sta     gv_ax
        plp
        bcc     @rts
        jsr     incax           ; (at the end: past it)
@rts:   ldx     #GV::ax
        rts

; prow — row gv_ay: rb, its first byte's XRAM address on the drawn
; page, and tpat, the tile's byte for it.
prow:   jsr     prb
        lda     gv_ay           ; the row MOD the tile's length: the
        sta     pyl             ; row's high bit (0 or 1, less than a
        lda     #0              ; length past 1) then its low byte
        ldx     ptlen
        dex
        beq     @t
        lda     gv_ay+1
        ldx     #8
:       asl     pyl
        rol     a
        cmp     ptlen
        bcc     :+
        sbc     ptlen
:       dex
        bne     :--
@t:     tax
        lda     tbuf,x
        sta     tpat
        rts
; prb — rb only, for row gv_ay (prb2: for row A, low, and X).
prb:    lda     gv_ay
        ldx     gv_ay+1
prb2:   scr_wrap SC_GT, t, 2
        jsr     rowof
        clc
        lda     t
        adc     gv_abase
        sta     rb
        lda     t+1
        adc     gv_abaseh
        sta     rbh
        rts

; rdb — A = the byte of gv_ax in row rb, X its pixel's place in it.
; isbord — Z=1 when that pixel is the border's colour.
rdb:    ldx     #GV::ax
        jsr     xb
        clc
rb := * + 1
        adc     #$FF            ; self-modified: rb, then rbh
        sta     RIA_ADDR0
rbh := * + 1
        lda     #$FF
        adc     #0
        sta     RIA_ADDR0+1
        stz     RIA_STEP0
        lda     gv_ax
        and     #PPB - 1
        tax
        lda     RIA_RW0
        rts
isbord: jsr     rdb
pbpat := * + 1
        eor     #$FF            ; self-modified: pbpat
        and     pmask,x
        rts

; qpage — the queue's head (X = 0) or tail (X = qt - qh): A = its page, Y
; its byte; then it moves on a run, round to the first page after the
; last.
qpage:  lda     qh,x
        clc
        adc     ARYEND
        pha
        ldy     qh+1,x
        tya
        clc
        adc     #8
        sta     qh+1,x
        bne     :+
        lda     qh,x
        inc     a
pnpg := * + 1
        cmp     #$FF            ; self-modified: pnpg
        bcc     @pg
        lda     #0
@pg:    sta     qh,x
:       pla
        rts

; ----------------------------------------------------------------------------
; gs_draw — DRAW string: GW-BASIC's graphics macro language, read by the
; macro reader (mc_go). U, D, L, R, E, F, G, H n: n steps up, down,
; left, right and the four diagonals; M x,y to x, y, or with a sign
; before x (+ or -) by x, y; B before a move: no line; N: the pen comes
; back after it; A n: the angle, n quarter turns; TA n: n degrees (-360
; to 360); S n: a step is n/4 pixels (1 to 255; 4 at first); C n: the
; colour; P paint,border: PAINT from the pen. As GW-BASIC 3.23 (measured
; in its SCREEN 1): a move is scaled by S, its whole number of pixels
; toward 0, then turned by the angle (square pixels: no aspect), and the
; pen keeps its exact place across DRAWs, each point rounded, till
; another statement sets the last point; M x,y is on the
; screen, past VIEW's corner and any WINDOW; C's and P's colour is the
; colour of the statement running (gv_c), which PSET, LINE and the rest
; set, and stays it; a colour is its number's low byte, past the last
; slot the last; S, A and TA last till a new mode. The pen becomes the
; last point.
; ----------------------------------------------------------------------------
gs_draw:
        scr_hold SC_GD, mc_ptr, 5
        stz     dflg
        lda     dok
        bne     :+
        jsr     d_pen           ; the pen's exact place: the last point
        dec     dok
:       jsr     mc_go
        bit     gv_won
        bpl     :+
        jmp     w_logical
:       rts

; ----------------------------------------------------------------------------
; THE MACRO READER: DRAW's strings, read as GW-BASIC's MACLNG reads them
; (MACLNG.ASM). mc_go — the string expression at TXTPTR run a command at
; a time: its letter found in dtab (bit 7 set for one that takes a
; number; a 0 ends it), and ddisp called. Spaces are passed over, and a
; lower case letter is the capital. A command's number: digits (16
; bits), or =name; (a numeric variable or array element, as the dialect
; rounds it to an integer), after any + or - signs. ddisp gets X, the
; letter's place in dtab (0 the first), mc_val the number and bit 7 of
; mc_got set when one was given; it returns for the next command. X
; name; runs that string variable's string, then goes on (as deep as the
; stack allows: Out of memory). Anything else is Illegal function call.
; The string's temporary is freed at the end (fr_late): nothing may move
; strings while it runs (DRAW's P).
; ----------------------------------------------------------------------------
mc_go:  jsr     FRMSTK          ; (string.s) A: its length, INDEX: its text
        ldx     fr_dsch         ; the temporary, freed at the end
        phx
        ldx     fr_dsc
        phx
        ldx     #0              ; the strings' end (a page of 0)
        phx
        phx
mc_str: sta     mc_len          ; the string read: A bytes at INDEX
        lda     INDEX
        sta     mc_ptr
        lda     INDEX+1
        sta     mc_ptr+1
mc_cmd: jsr     mr_fetch
        bne     @find
        pla                     ; its end: back to the one it ran from
        sta     mc_len
        pla
        beq     @end
        sta     mc_ptr+1
        pla
        sta     mc_ptr
        bra     mc_cmd
@end:   pla
        sta     fr_dsc
        pla
        sta     fr_dsch
        jmp     fr_late         ; (string.s)
@find:  cmp     #'X'
        beq     mc_x
        scr_take SC_MRN, mc_got, 3
        sta     mc_got          ; (the letter, till its number)
        ldy     #$FF
@lk:    iny
        lda     dtab,y
        beq     mr_fc
        eor     mc_got
        asl     a               ; C: bit 7, it takes a number
        bne     @lk
        bit     mc_got          ; a byte of 128 up is no letter
        bmi     mr_fc
        phy                     ; its place
        bcc     @call
        jsr     mr_fetch        ; its number
        beq     @one
        jsr     ISLETC          ; (var.s) C=1: a letter, the next command
        bcs     @back
        jsr     mc_vsc3
        sec
        bra     @got
@back:  jsr     mr_back
@one:   lda     #1
        sta     mc_val
        stz     mc_val+1
        clc
@got:   ror     mc_got
@call:  plx
        jsr     ddisp
        scr_drop SC_MRN, mc_got, 3
        bra     mc_cmd
mc_x:   lda     #2              ; X name;
        jsr     CHKMEM          ; (memory.s) the stack's room
        jsr     mr_name
        jsr     FRESTK          ; A: its length, INDEX: its text
        tax
        lda     mc_ptr          ; the string read, kept till then
        pha
        lda     mc_ptr+1
        pha
        lda     mc_len
        pha
        txa
        jmp     mc_str

; The characters: mr_fetch, mr_fetchz, mr_back (mread.inc, the sound
; code's too).
.include "mread.inc"

; mc_vscn — a number into mc_val (VALSCN): "=", signs, digits up to the
; first other character, which goes back unless it is a ";"; past 65535
; is Illegal function call, as PLAY's past 255. mc_vsc3 — the same from
; its first character in A. X changed.
mc_vscn:
        jsr     mr_fetchz
mc_vsc3:
        cmp     #'='
        beq     mc_var
        cmp     #'+'
        beq     mc_vscn
        cmp     #'-'
        bne     @num
        jsr     mc_vscn
        lda     mc_val+1
        ldy     mc_val
        jsr     o3_neg
        sta     mc_val+1
        sty     mc_val
        rts
@num:   stz     LINNUM          ; (free while DRAW runs)
        stz     LINNUM+1
@dig:   cmp     #';'
        beq     @st
        sec
        sbc     #'0'
        cmp     #10
        bcs     @bk             ; (a "," too)
        ldx     #LINNUM         ; times 10, plus the digit; C=1: past
        jsr     o4_x10          ; 65535 (misc1.s)
        bcs     mr_fc
        jsr     mr_fetch
        bne     @dig
        bra     @st
@bk:    jsr     mr_back
@st:    lda     LINNUM
        sta     mc_val
        lda     LINNUM+1
        sta     mc_val+1
        rts

; mc_var — =name;: its value, an integer as the dialect rounds it.
mc_var: jsr     mr_name
        jsr     CHKNUM
        jsr     AYINT
        lda     FAC_LAST
        sta     mc_val
        lda     FAC_LAST-1
        sta     mc_val+1
        rts

; mr_name — name; (mname.inc, the sound code's too).
.include "mname.inc"

; The commands' letters (bit 7: it takes a number), for mc_go; each
; direction's x and y (bits 0-1, 2-3: 0 none, 1 plus, 2 minus); the
; others' handlers.
dtab:   .byte   'U' | $80, 'D' | $80, 'L' | $80, 'R' | $80
        .byte   'E' | $80, 'F' | $80, 'G' | $80, 'H' | $80
        .byte   'M', 'A' | $80, 'B', 'N', 'C' | $80, 'S' | $80, 'T', 'P', 0
ddir:   .byte   $08, $04, $02, $01, $09, $05, $06, $0A
dcmd:   .word   dM, dA, dB, dN, dC, dS, dT, dP

ddisp:  cpx     #8
        bcs     @cmd
        lda     ddir,x          ; a direction
        sta     dmr
        jsr     dscf
        jsr     d_dir
        bra     drel
@cmd:   txa
        asl     a
        tax
        jmp     (dcmd - 16,x)

; dM — M[+|-]x,y.
dM:     jsr     mr_fetchz
        ldx     #0
        cmp     #'+'
        beq     :+
        cmp     #'-'
        beq     :+
        dex
:       stx     dmr             ; $FF: to x, y
        jsr     mr_back
        ldx     #0
        jsr     @v
        jsr     mr_fetchz
        cmp     #','
        bne     mr_nfc
        ldx     #4
        jsr     @v
        bit     dmr
        bmi     d_to
        bra     drel
@v:     phx                     ; dd or gv_tl at X: the number, scaled
        jsr     mc_vscn         ; by a move
        bit     dmr
        bmi     :+
        jsr     dscf
        lda     #<dd
        bra     @st
:       jsr     mcfac
        lda     #<gv_tl
@st:    plx
        scr_take SC_GFO, fo, 1
        stx     fo
        scr_tail stfac, SC_GFO, fo, 1

; drel — the pen moved by dd, turned; d_to — then to gv_tl, rounded, the
; line drawn unless B (from the new point to the old, as GW-BASIC draws
; it: measured, where both ends are cut), and the pen there unless N.
drel:   jsr     d_rot
d_to:   jsr     d_int           ; gv_x1, gv_y1
        ldy     #GV::x2         ; (the line goes from there to the pen,
        jsr     lastp           ; as GW-BASIC's, which clips it so)
        bit     dflg
        bvs     @ln             ; N: the pen stays
        ldx     #7
:       lda     gv_tl,x
        sta     dfx,x
        dex
        bpl     :-
        ldx     #2
:       sec
        lda     gv_x1,x
        sbc     gv_ox,x
        sta     gv_gx,x
        lda     gv_x1+1,x
        sbc     gv_ox+1,x
        sta     gv_gx+1,x
        dex
        dex
        bpl     :-
@ln:    bit     dflg
        stz     dflg
        bmi     @rts            ; B: no line
        scr_take SC_GLS, lsty, 2
        jsr     lsolc
        scr_tail dline, SC_GLS, lsty, 2
@rts:   rts

; Each for x, then y (each): d_pen — dfx: the last point, on the screen;
; d_dir — dd: T2 by the direction's sign (dmr); d_rot — gv_tl: the pen's
; place plus dd turned (x cos + y sin, y cos - x sin); d_int — gv_x1,
; gv_y1: gv_tl rounded (a half up, as GW-BASIC 3.23), Illegal function
; call past -32768 to 32767.
d_pen:  ldy     #GV::x1         ; (gv_x1, gv_y1: the last point,
        jsr     lastp           ; absolute)
        jsr     each
        jsr     fox
        ldy     gv_x1,x
        lda     gv_x1+1,x
        jsr     GIVAYF
        lda     #<dfx
        jmp     stfac

d_dir:  jsr     each
        lda     #<T2            ; (T2 for both: not ldfac)
        ldy     #>T2
        jsr     LOAD_FAC_FROM_YA
        lda     dmr
        ldx     fo
        beq     :+
        lsr     a
        lsr     a
:       and     #3
        beq     @z
        lsr     a
        bcs     @st
        jsr     fp_neg          ; (fp.s)
        bra     @st
@z:     stz     FAC
@st:    lda     #<dd
        jmp     stfac
d_rot:  jsr     each
        lda     fo              ; the other axis's: dd + 4 - fo
        asl     a
        eor     #$FF
        sec
        adc     #<(dd + 4)
        jsr     ldfac
        lda     #<dsn
        jsr     ldarg
        jsr     FMULTT
        lda     #<T0
        jsr     stfac
        lda     #<dd
        jsr     ldfac
        lda     #<dcs
        jsr     ldarg
        jsr     FMULTT
        lda     #<T0
        jsr     ldarg
        jsr     FADDT
        lda     #<dfx
        jsr     ldarg
        jsr     FADDT
        lda     #<gv_tl
        jmp     stfac
d_int:  jsr     each
        lda     #<gv_tl
        jsr     ldfac
        jsr     fp_one
        dec     ARG             ; 1/2, and 1/16384 more for the
        lda     #4              ; rounding of the angle's sine and
        sta     ARG+2           ; cosine (TA120R1 is a half)
        jsr     FADDT
        jsr     INT
        jsr     FITRND          ; (array.s) C=1: too big
        bcs     dfc2
        jsr     fox
        lda     FAC_LAST
        sta     gv_x1,x
        lda     FAC_LAST-1
        sta     gv_x1+1,x
        rts

; dscf — FAC, and T2: mc_val times the scale over 4, its whole part
; (toward 0), as GW-BASIC's DSCLDE.
dscf:   scr_wrap SC_GFO, fo, 1
        jsr     mcfac
        jsr     fp_a2b          ; (fp.s) ARG = FAC
        lda     #0
        ldy     dscl
        jsr     GIVAYF
        jsr     FMULTT
        stz     fo
        lda     FAC             ; over 4
        beq     :+
        dec     FAC
        dec     FAC
:       jsr     FIX_FN          ; (float.s)
        lda     #<T2
        jmp     stfac
; mcfac — FAC = mc_val, with singles' arithmetic (fp_sng).
mcfac:  jsr     fp_sng
        lda     mc_val+1
        ldy     mc_val
        jmp     GIVAYF

; dP — P paint,border.
dP:     jsr     mc_vscn
        jsr     dlow
        phx
        jsr     mr_fetchz
        cmp     #','
        bne     dfc2
        jsr     mc_vscn
        jsr     dlow
        scr_hold SC_GPS, psol, 4
        stx     pbord
        plx
        stx     gv_c
        lda     #$40            ; (no tile; DRAW's P: gs_paint)
        sta     psol
        stz     pbg
        jmp     pgo
dfc2:   jmp     IQERR
; dgot — X: the number given (else Illegal function call), a slot (else
; Illegal function call too); dlow — the same, given or not. dgot1 — A:
; the number given, under 256, Z from it.
dgot:   bit     mc_got
        bpl     dfc2
dlow:   lda     mc_val+1
        bne     dfc2
        ldx     mc_val
        jmp     pchk
dgot1:  bit     mc_got
        bpl     dfc2
        lda     mc_val+1
        bne     dfc2
        lda     mc_val
        rts
dB:     lda     #$80            ; B, N: the next move's
        .byte   $2C             ; BIT abs: skip the lda
dN:     lda     #$40
        tsb     dflg
        rts
dC:     jsr     dgot
        stx     gv_c
        rts
dS:     jsr     dgot1           ; 1 to 255
        beq     dfc2
        sta     dscl
        rts
dA:     jsr     dgot1           ; 0 to 3: TA 0, 90, 180 or 270
        cmp     #4
        bcs     dfc2
        tax
        lda     @deg,x
        sta     mc_val
        lda     #0              ; (270's high byte, 1: C from the cpx)
        cpx     #3
        adc     #0
        sta     mc_val+1
        bra     dangs
@deg:   .byte   0, 90, 180, <270
dT:     jsr     mr_fetchz       ; TA n, -360 to 360
        cmp     #'A'
        bne     dfc2
        jsr     mc_vscn
        clc
        lda     mc_val
        adc     #<360
        tax
        lda     mc_val+1
        adc     #>360
        cpx     #<721
        sbc     #>721
        bcs     dfc2
; dangs — the angle mc_val, in degrees: dcs, dsn.
dangs:  scr_wrap SC_GFO, fo, 1
        jsr     mcfac
        lda     #<c_d2r
        ldy     #>c_d2r
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULTT
        stz     fo
        lda     #<T0
        jsr     stfac
        jsr     COS
        lda     #<dcs
        jsr     stfac
        lda     #<(dcs + 4)
        jsr     stfac
        lda     #<T0
        jsr     ldfac
        jsr     SIN
        lda     #<dsn
        jsr     stfac
        lda     FACSIGN     ; (less its sine)
        eor     #$80
        sta     FACSIGN
        lda     #<(dsn + 4)
        jmp     stfac

; pi / 180, a single.
c_d2r:  .byte   $7B, $0E, $FA, $35

; ----------------------------------------------------------------------------
; gs_getput — GET (x1, y1)-(x2, y2), array and PUT (x, y), array[,
; PSET | PRESET | AND | OR | XOR] (gfx.s g_gp; rnd_put bit 7 for PUT), in
; GW-BASIC's layout: the width in bits (pixels times BPP) and the height,
; then the rows from the top, each from the left at BPP bits a pixel from
; its bytes' top bits, a row ending on a whole byte. The array is a
; numeric one's elements from the first, read as bytes with each pair's
; two changing places, so that an integer array holds the numbers GW-
; BASIC's does (its integers are low byte first, ours high). As GW-BASIC
; 3.23 (measured): the box must lie in the view, else Illegal function
; call, as is an array that is not there, or too small (PUT's too, which
; GW-BASIC does not check), or a box no pixels wide or high; a string
; array is Type mismatch; PUT's action is XOR when left out. The last
; point: GET's second point, PUT's point.
; ----------------------------------------------------------------------------
gs_getput:
        jsr     g_coordg
        ldy     #GV::x1
        jsr     lastp
        bit     rnd_put
        bmi     @put
        stz     gppx+1          ; each pixel got (gpx)
        lda     #TOKEN_MINUS
        jsr     SYNCHR
        jsr     g_coord
        ldy     #GV::x2
        jsr     lastp
        jsr     sortbox
        jsr     garr
        ldx     #2              ; the header: the width, the height
@wh:    sec
        lda     gv_x2,x
        sbc     gv_x1,x
        sta     gwb,x
        lda     gv_x2+1,x
        sbc     gv_x1+1,x
        sta     gwb+1,x
        inc     gwb,x
        bne     :+
        inc     gwb+1,x
:       dex
        dex
        bpl     @wh
.repeat 3 - SH                  ; the width in bits
        asl     gwb
        rol     gwb+1
.endrepeat
        jsr     gphdr
        ldx     #0
:       lda     gwb,x
        jsr     awr
        inx
        cpx     #4
        bne     :-
        bra     gprows
@put:   lda     #ppx - gpx      ; each pixel put
        sta     gppx+1
        jsr     garr
        ldx     #0
:       jsr     ard
        sta     gwb,x
        inx
        cpx     #4
        bne     :-
        lda     #4              ; the action: XOR when left out
        sta     gop
        jsr     CHRGOT
        beq     @go
        jsr     CHKCOM
        ldx     #4
:       cmp     @acts,x
        beq     :+
        dex
        bpl     :-
        jmp     SYNERR
:       stx     gop
        jsr     CHRGET
@go:    ldx     gop             ; AND, OR and XOR: ppx's instruction
        lda     @ops-2,x
        sta     ppx_op
        jsr     gphdr
        bra     gprows
@acts:  .byte   TOKEN_PSET, TOKEN_PRESET, TOKEN_AND, TOKEN_OR, TOKEN_XOR
@ops:   .byte   $25, $05, $45   ; AND, ORA, EOR zero page (t)

; gprows — the box's rows, from gv_x1, gv_y1, gwm + 1 pixels by ghm + 1:
; each pixel got (gpx) or put (ppx); a row ends on a whole byte.
gprows: stz     abits
        ldx     #GV::y1
        ldy     #GV::ay
        jsr     cpw
        lda     ghm
        sta     gcy
        lda     ghm+1
        sta     gcy+1
@row:   jsr     prb
        ldx     #GV::x1
        ldy     #GV::ax
        jsr     cpw
        lda     gwm
        sta     gcx
        lda     gwm+1
        sta     gcx+1
@px:    jsr     gppx
        jsr     incax
        ldx     #0
        jsr     gdec
        bne     @px
        ldy     abits           ; GET: the last byte's rest 0s
        beq     @nr
        bit     rnd_put
        bmi     @np
:       asl     acc
        iny
        cpy     #8
        bne     :-
        lda     acc
        jsr     awr
@np:    stz     abits
@nr:    jsr     incay
        ldx     #gcy - gcx
        jsr     gdec
        bne     @row
        rts
; gdec — the count at gcx+X less 1; Z=1 when it was 0.
gdec:   lda     gcx,x
        bne     :+
        lda     gcx+1,x
        beq     :++
        dec     gcx+1,x
:       dec     gcx,x
        lda     #1
:       rts

; gppx — gprows' pixel: got or put (self-modified: the branch's offset,
; gs_getput's).
; gpx — GET's pixel gv_ax, in row rb: its BPP bits into acc, which is
; written when full (abits: its bits so far).
gppx:   bra     gpx
gpx:    jsr     rdb
        and     pmask,x
        jsr     rdv
.if BPP < 4
.repeat BPP
        asl     acc
.endrepeat
.else
        ldy     #BPP
:       asl     acc
        dey
        bne     :-
.endif
        ora     acc
        sta     acc
        lda     abits
        clc
        adc     #BPP
        cmp     #8
        bne     :+
        lda     acc
        jsr     awr
        lda     #0
:       sta     abits
        rts

; ppx — PUT's pixel: BPP bits from acc (a byte read when abits, its bits
; left, is 0), PRESET's turned over, then put by the action gop: 0 PSET,
; 1 PRESET, 2 AND, 3 OR, 4 XOR.
ppx:    lda     abits
        bne     :+
        jsr     ard
        sta     acc
        lda     #8
:       sec
        sbc     #BPP
        sta     abits
        lda     #0
.if BPP < 4
.repeat BPP
        asl     acc
        rol     a
.endrepeat
.else
        ldy     #BPP
:       asl     acc
        rol     a
        dey
        bne     :-
.endif
        ldy     gop
        cpy     #1
        bne     :+
        eor     #LAST
:       jsr     setpat
        jsr     rdb             ; (portal 0 there, a step of 0)
        ldy     gop
        cpy     #2
        bcc     ppx_set
        pha
        lda     pmask,x         ; OR, XOR: the pixel's bits of pat, 0s
        and     pat             ; else
        cpy     #2
        bne     :+
        eor     pmask,x         ; AND: those, 1s else
        eor     #$FF
:       scr_take SC_GT, t, 1
        sta     t
        pla
ppx_op: eor     t               ; (AND, ORA or EOR zp: gs_getput)
.assert * - ppx_op = 2, error, "ppx_op: a zero page instruction (@ops)"
        scr_drop SC_GT, t, 1
        sta     RIA_RW0
        rts
ppx_set:
        eor     pat             ; PSET, PRESET: the pixel's bits of pat
        and     pmask,x
        eor     RIA_RW0
        sta     RIA_RW0
        rts

; gphdr — from the header (gwb, ghb): gwm and ghm, the pixels and rows
; less 1; the box gv_x1, gv_y1 on in the view; and the array's bytes
; (alen) enough: else Illegal function call.
gphdr:  scr_wrap SC_GT, t, 2
        scr_wrap SC_GU, u, 2
        ldx     #3
:       lda     gwb,x
        sta     gwm,x
        dex
        bpl     :-
.repeat 3 - SH
        lsr     gwm+1
        ror     gwm
.endrepeat
        ldx     #2
@ax:    lda     gwm,x           ; (none: $FFFF, which the view's size
        bne     :+              ; below can't reach: Illegal function call)
        dec     gwm+1,x
:       dec     gwm,x
        lda     gv_x1,x         ; not before the view
        cmp     gv_cx1,x
        lda     gv_x1+1,x
        sbc     gv_cx1+1,x
        bvc     :+
        eor     #$80
:       bmi     gpfc
        sec                     ; nor past it: gwm up to cx2 - x1 (no
        lda     gv_cx2,x        ; overflow, x1 being on the screen)
        sbc     gv_x1,x
        sta     t
        lda     gv_cx2+1,x
        sbc     gv_x1+1,x
        sta     t+1
        bmi     gpfc
        lda     t
        cmp     gwm,x
        lda     t+1
        sbc     gwm+1,x
        bcc     gpfc
        dex
        dex
        bpl     @ax
        clc                     ; a row's bytes, t: the bits, 7 more, / 8
        lda     gwb
        adc     #7
        sta     t
        lda     gwb+1
        adc     #0
        ldy     #3
:       lsr     a
        ror     t
        dey
        bne     :-
        sta     t+1
        sec                     ; u: the array's bytes, less the header's
        lda     alen            ; 4, and each row's
        sbc     #4
        sta     u
        lda     alen+1
        sbc     #0
        sta     uh
        bcc     gpfc
        ldx     ghm
        ldy     ghm+1
@r:     sec
        lda     u
        sbc     t
        sta     u
        lda     uh
        sbc     t+1
        sta     uh
        bcc     gpfc
        txa
        bne     :+
        tya
        beq     @n
        dey
:       dex
        bra     @r
@n:     rts
gpfc:   jmp     IQERR

; ----------------------------------------------------------------------------
; gs_clsst — CLS [n] in a graphics mode (screen.s CLS): n 0 to 2, else
; Illegal function call; then gs_cls.
; gs_cls — CLS A: 0 the text and the whole page drawn on; 1 the
; view; 2 the text alone (screen.s scr_cls); left out ($FF), the view, and
; the text too when no VIEW is set. As GW-BASIC's (measured): the last
; point goes to the view's centre, and the colour of the statement
; running back to the drawing colour; but the picture is cleared to the
; background slot (GW-BASIC: attribute 0, which its COLOR's background
; colours), and CLS 1 and 2 leave the other alone (GW-BASIC's text is in
; its picture).
; ----------------------------------------------------------------------------
gs_clsst:
        ldx     #$FF
        jsr     CHRGOT
        beq     :+
        jsr     GETBYT
        cpx     #3
        bcs     gpfc
:       txa
gs_cls: cmp     #2
        beq     @txt
        pha
        lda     gv_bg
        jsr     setpat
        pla
        pha
        bne     @view
        lda     gv_abase        ; 0: the whole page drawn on, every byte
        ldy     gv_abaseh
        jsr     xr_at
        ldy     #<PSZ           ; (<PSZ bytes, 256 for 0, then whole
        ldx     #>(PSZ + 255)   ; pages)
        lda     pat
        jsr     xfill
        bra     @cen
@view:  ldx     #7              ; else the view
:       lda     gv_cx1,x
        sta     gv_rx1,x
        dex
        bpl     :-
        jsr     rect
@cen:   jsr     vcentre
        lda     gv_fg
        sta     gv_c
        pla                     ; 0: the text too; 1: not; none: not
        beq     @txt            ; with a VIEW set
        bpl     cls_r
        bit     vset
        bmi     cls_r
@txt:
gs_ctxt:
        jmp     scr_cls         ; (screen.s) in the text's background
cls_r:  rts

; garr — , array: a numeric array's elements, from ap, alen bytes. One
; not there is Illegal function call, a string array Type mismatch.
garr:   jsr     CHKCOM
        jsr     PTRNAM
        jsr     find_array      ; (array.s) C=1: LOWTR at its entry
        bcc     gpfc
        lda     var_key
        cmp     #$C0
        bcc     :+
        jmp     cat_mismatch    ; (string.s) Type mismatch
:       clc                     ; its header part, as ARRAY has it
        lda     LOWTR
        adc     var_end
        sec
        sbc     #2
        sta     LOWTR
        ldy     #4
        lda     (LOWTR),y
        sta     EOLPNTR
        jsr     GETARY          ; (array.s) HIGHDS: its elements
        lda     HIGHDS
        sta     ap
        lda     HIGHDS+1
        sta     aph
        lda     var_key         ; its bytes: an element's times each
        scr_drop SC_VAR, var_end, 1, var_key, 2
        jsr     el_size         ; dimension
        sta     STRNG2
        stz     STRNG2+1
        ldy     #4
:       iny
        iny
        jsr     MULTIPLY_SUBSCRIPT
        stx     STRNG2
        sta     STRNG2+1
        dec     EOLPNTR
        bne     :-
        scr_hold SC_GGP, fp_u, 17
        stx     alen
        sta     alen+1
        rts

; ard — A = the array's byte at ap, ap on; awr — A written there. The
; bytes of each pair change places (ap's bit 0), as above. X kept.
ard:    phx
        jsr     apg
        jsr     pg_r            ; (paging.s)
        sta     @l+2
@l:     lda     $FF00,y         ; (its frame, set above)
        bra     apinc
awr:    phx
        pha
        jsr     apg
        jsr     pg_w
        sta     @s+2
        pla
@s:     sta     $FF00,y         ; (its frame, set above)
apinc:  plx
        inc     ap
        bne     :+
        inc     aph
:       rts
ap := * + 1
apg:    lda     #$FF            ; self-modified: ap, then aph
        eor     #1
        tay
aph := * + 1
        lda     #$FF
        rts

gs_end:

; The mode's other variables: past its end (gs_end), in its frames but
; not its file (msbasic.s GS_RUN_A).
.struct GB
vset    .byte           ; bit 7: a VIEW is set (CLS)
dok     .byte           ; DRAW: not 0 while dfx is the pen's exact place
dscl    .byte           ; S: the scale, 1 to 255
; One of these at a time: CIRCLE's, or PAINT's (DRAW's P's too: the
; tile's first byte).
.union
.struct
chx     .word           ; CIRCLE: IN THIS ORDER: the eighth's point, and
chy     .word           ; its scaled values
csx     .word
csy     .word
cxo     .byte           ; IN THIS ORDER: plot8's offsets of x and of y
        .byte           ; in chx up: 0 chx, 4 csx (the aspect over 1: x
cyo     .byte           ; scaled); cyo's bit 1 set (cxy)
cfb     .res  4         ; plot8's whole circle: each x's byte in its row
cfm     .res  4         ; ($FF off the view), and its mask
.endstruct
.struct
tbuf    .res  64        ; PAINT: the tile, copied (TILE_MAX)
.endstruct
.endunion
.endstruct
.assert .sizeof(GB) = 3 + 64, error, "GB: PAINT's tile the largest"
chx                 := gs_end + GB::chx
chy                 := gs_end + GB::chy
csx                 := gs_end + GB::csx
csy                 := gs_end + GB::csy
cxo                 := gs_end + GB::cxo
cyo                 := gs_end + GB::cyo
.assert GB::cyo = GB::cxo + 2, error, "cxy: cxo and cyo"
cfb                 := gs_end + GB::cfb
cfm                 := gs_end + GB::cfm
tpat                := pat            ; (rrow paints with it)
pyl                 := gv_tl + 3
ccen                := gv_tl + 4      ; CIRCLE: the centre, absolute
tbuf                := gs_end + GB::tbuf
vset                := gs_end + GB::vset
dok                 := gs_end + GB::dok
dscl                := gs_end + GB::dscl
