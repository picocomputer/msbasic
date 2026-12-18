; ----------------------------------------------------------------------------
; A DRAWING SET, G builds only: the code that draws, for one depth. It is
; assembled three times (msbasic.s), each in its own scope and segment,
; with BPP 1, 2 or 4 (bits a pixel), and runs at GS_BASE once SCREEN has
; copied it there (gfx.s g_take). Only what differs by depth is written
; with .if; the rest is the same in every set. The jump table comes
; first, then the variables (defines.s GV), so gfx.s finds both at the
; same place whatever the depth.
;
; The picture is mode 3's bitmap (vga.rst): row by row from the top, each
; row bpr bytes, the leftmost pixel of a byte in its top bits. XRAM is
; reached through portal 0: a pixel is read, changed and written with a
; step of 0, and a run of whole bytes written with a step of 1. Fills
; write whole bytes.
;
; A point is clipped to the view (gv_cx1 to gv_cy2, absolute) before it
; is drawn or read. With a window a coordinate is a single, mapped onto
; the view as relative = (wo - value) * ws for each axis (w_scale), which
; is GW-BASIC's mapping: the window's corners land on the view's
; corners, y going up without SCREEN.
; ----------------------------------------------------------------------------

PPB     = 8 / BPP               ; pixels a byte
.if BPP = 1
SH      = 3                     ; a pixel's byte: x >> SH
RS0     = 3                     ; y * bpr = y * 5 << rs (rs RS0, one more
.elseif BPP = 2                 ; 640 wide)
SH      = 2
RS0     = 4
.else
SH      = 1
RS0     = 5
.endif
LAST    = (1 << BPP) - 1        ; the last palette slot

; The set's own variables, after GV's (defines.s GS_OWN): t and u, words;
; pat, the colour in every pixel of a byte; lm and rm, a fill's masks at
; its left and right ends, and nb its bytes past the first; rs, the row's
; shift; fo, the axis of the float code (0 x, 4 y: each); DRAW's singles
; (gs_draw): the angle's cosine twice, then its sine and less its sine,
; the pen's exact place, x then y, and a move, x then y. ft and fd, floats
; kept, one for each axis, in WINDOW's corners as read (gv_nw), which
; nothing wants once they are sorted into gv_wr, and VIEW's border
; (dbox, whose lines are cut with them: clip) has drawn before they are
; used. In the first page, as GV's
; are (ldfac).
t       = GV_BASE + .sizeof(GV)
u       = t + 2
pat     = u + 2
lm      = pat + 1
rm      = lm + 1
nb      = rm + 1
rs      = nb + 1
fo      = rs + 1
dcs     = fo + 1
dsn     = dcs + 8
dfx     = dsn + 8
dd      = dfx + 8
.assert dd + 8 = GS_JT, error, "the set's own variables: GS_OWN (defines.s)"
.assert GS_JT_END <= GS_BASE + $100, error, "the set's variables leave its first page"
ft      = gv_nw
fd      = gv_nw + 8

gs_start:
        jmp     gs_init
        jmp     gs_show
        jmp     gs_pal
        jmp     gs_pcopy
        jmp     gs_map
        jmp     gs_commit
        jmp     gs_pset
        jmp     gs_point
        jmp     gs_view
        jmp     gs_window
        jmp     gs_pmap
        jmp     gs_last
        jmp     gs_color
        jmp     gs_redo
        jmp     gs_pslot
        jmp     gs_line
        jmp     gs_circle
        jmp     gs_paint
        jmp     gs_draw
        jmp     gs_getput
        jmp     gs_cls
        .assert * - gs_start = GS_JT_END - GS_JT, error, "the drawing set's jump table"

; Each mode's height.
hgts:   .word   240, 180, 480, 360, 200, 400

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
; gs_init — a new mode, sc_v's (ram.s): its size, its pages, the
; palette's defaults, the colours (the last slot and 0), the whole screen
; as the view with no window and the last point at its centre, DRAW's
; scale and angle, and every page cleared. The variables are not in the
; set's image (g_take leaves what was in XRAM before the set there): each
; one read before a statement writes it is set here.
; ----------------------------------------------------------------------------
gs_init:
        ldx     sc_v
        stx     gv_mode
        lda     #<320
        sta     gv_wid
        lda     #>320
        sta     gv_wid+1
        lda     #40 * BPP       ; bytes a row
        ldy     #RS0
        bit     g_modes-1,x     ; (gfx.s) N: 640 wide
        bpl     :+
        asl     gv_wid
        rol     gv_wid+1
        lda     #80
        iny
:       sta     gv_bpr
        sty     rs
        txa
        asl     a
        tay
        lda     hgts-2,y
        sta     gv_hgt
        ldx     hgts-1,y
        stx     gv_hgt+1
        jsr     rowof           ; a page: its rows' bytes
        lda     t
        sta     gv_psz
        lda     t+1
        sta     gv_psz+1
        ldx     gv_mode         ; the pages: 640 wide 1, else 4 bits a
        lda     #4 / BPP        ; page's worth
        bit     g_modes-1,x
        bpl     :+
        lda     #1
:       sta     gv_npg
        lda     #LAST
        sta     gv_max
        sta     gv_fg
        sta     gv_c
        stz     gv_bg
        stz     gv_won
        lda     #4              ; DRAW: S4, TA0
        sta     dscl
        stz     mc_val
        stz     mc_val+1
        jsr     dangs
        lda     #$80            ; VIEW alone
        sta     gv_arg
        jsr     gs_view
        jsr     gs_pal
        lda     #<XR_PIC        ; every page cleared
        ldy     #>XR_PIC
        jsr     xr_at
        ldx     #>(XR_PIC_END - XR_PIC)
        ldy     #0
:       stz     RIA_RW0
        iny
        bne     :-
        dex
        bne     :-
        rts
.assert <(XR_PIC_END - XR_PIC) = 0, error, "gs_init: the picture is whole pages"

; ----------------------------------------------------------------------------
; gs_show — SCREEN's (gfx.s): sc_v's mode, console and pages become
; gv_mode to gv_vpage, and are shown; C=1 for a new mode (after gs_init).
; gs_redo — CONT's (gfx.s g_cont): the mode shown again as it was, after
; the prompt showed the console in its place (g_hide).
; The drawn page's address first. Without a new mode, with the same
; console and the graphics shown, only the shown page changes: its
; address goes to the tick, which writes it into the bitmap's
; configuration between frames (tick.s), so the picture does not tear;
; SCREEN waits for that, or a Ctrl-C. Else all of it: the bitmap's configuration (XR_CFG) on the shown page with
; BASIC's palette; the canvas, the mode's or, for console 1, the 4:3
; canvas of its width; mode 3 on plane 0; and the terminal on plane 1
; over the picture (console 0), on the rows below it (1), or not at all
; (2), on whole rows of the font that start on a row of pixels (cbeg,
; cend: the firmware would centre a terminal whose rows do not fill the
; canvas). Then the terminal's size is read again.
; ----------------------------------------------------------------------------
gs_show:
        bcs     :+
        lda     sc_v+1          ; C=0: the same console, shown
        eor     gv_con
        ora     g_hide
        cmp     #1
:       ldx     #4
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
        lda     t
        sta     gv_abase
        lda     t+1
        sta     gv_abase+1
        lda     gv_vpage        ; the shown page
        jsr     pgbase
        plp
        bcs     @all
        lda     t
        sta     g_fv
        lda     t+1
        sta     g_fv+1
        dec     g_flip
:       lda     g_flip
        beq     :+
        bit     irq_flags       ; (V: a Ctrl-C, left for ISCNTC)
        bvc     :-
:       rts
@all:   stz     g_flip          ; (the tick's write is not wanted now)
        lda     #<XR_CFG        ; mode3_config_t: no wrap, at 0, 0
        ldy     #>XR_CFG
        jsr     xr_at
        ldx     #6
:       stz     RIA_RW0
        dex
        bne     :-
        ldx     #0              ; the width and height
:       lda     gv_wid,x
        sta     RIA_RW0
        inx
        cpx     #4
        bne     :-
        lda     t               ; the shown page
        sta     RIA_RW0
        lda     t+1
        sta     RIA_RW0
        lda     #<XR_PAL
        sta     RIA_RW0
        lda     #>XR_PAL
        sta     RIA_RW0
        lda     #0              ; xreg $1:0:00: the canvas, then mode 3
        jsr     xr_head         ; (gfx.s)
        ldx     gv_mode
        lda     gv_con
        cmp     #1
        bne     :+
        ldx     #1              ; console 1: 320x240 or 640x480
        lda     gv_wid+1
        lsr     a
        beq     :+
        ldx     #3
:       lda     #0
        jsr     xw
        ldx     #3              ; mode 3
        jsr     xw
        ldx     #3 - SH         ; its colour depth
        jsr     xw
        ldx     #<XR_CFG
        lda     #>XR_CFG
        jsr     xw
        lda     #0              ; plane 0, from scanline 0
        tax
        jsr     xw
        jsr     xw
        ldx     gv_hgt          ; to the picture's foot
        lda     gv_hgt+1
        jsr     xw
        lda     #RIA_OP_XREG
        jsr     o6_call
        lda     gv_con
        cmp     #2
        beq     @tty
        lsr     a
        php                     ; C: console 1
        lda     #1              ; xreg $1:0:01: mode 0
        jsr     xr_head
        lda     #0
        tax
        jsr     xw
        inx                     ; plane 1
        jsr     xw
        lda     gv_mode
        asl     a
        tay
        plp
        lda     #0              ; console 0: from scanline 0 (to cend);
        tax                     ; console 1: from cbeg (to the canvas's
        bcc     :+              ; foot, END 0)
        ldx     cbeg-2,y
        lda     cbeg-1,y
:       jsr     xw
        lda     #0
        tax
        bcs     :+
        ldx     cend-2,y
        lda     cend-1,y
:       jsr     xw
        lda     #RIA_OP_XREG
        jsr     o6_call
@tty:   jmp     tty_size
.assert >640 = 2 .and >320 = 1, error, "gs_show: the width's high byte"
; Each mode's scanlines for the terminal. Its rows are 8 scanlines 320
; wide and 16 640 wide. cbeg, console 1: the first row of the font after
; the picture's foot, so the spare scanlines of 180 and 360 (4 and 8) lie
; between the picture and the text: 7 rows each (vga.rst: the scanlines
; must be a whole number of rows); 0 for modes 1 and 3, which have no
; console 1. cend, console 0: the end of the last whole row, from 0, so
; text rows sit on the picture's rows; 0 (the canvas's foot) where the
; rows fill it.
cbeg:   .word   0, 184, 0, 368, 200, 400
cend:   .word   0, 176, 0, 352, 0, 0

; ----------------------------------------------------------------------------
; gs_pal — the palette's defaults (PALETTE alone, and a new mode).
; gs_pslot — PALETTE X, LINNUM (gfx.s): slot X, checked, gets the colour.
; ----------------------------------------------------------------------------
gs_pslot:
        txa
        asl     a
        adc     #<XR_PAL        ; (no carry: the palette is in one page)
        ldy     #>XR_PAL
        jsr     xr_at
        lda     LINNUM
        sta     RIA_RW0
        lda     LINNUM+1
        sta     RIA_RW0
        rts
.assert >XR_PAL = >(XR_PAL + 31), error, "PALETTE: the palette is in one page"

gs_pal:
        lda     #<XR_PAL
        ldy     #>XR_PAL
        jsr     xr_at
        ldx     #0
:       lda     paltab,x
        sta     RIA_RW0
        inx
        cpx     #2 << BPP
        bne     :-
        rts

; ----------------------------------------------------------------------------
; gs_pcopy — page X copied over page Y (PCOPY), through portal 0 (read)
; and portal 1 (written; the tick keeps portal 1 as it finds it).
; ----------------------------------------------------------------------------
gs_pcopy:
        cpx     gv_npg
        bcs     @fc
        cpy     gv_npg
        bcc     :+
@fc:    jmp     IQERR
:       phy
        txa
        jsr     pgbase
        lda     t
        ldy     t+1
        jsr     xr_at
        pla
        jsr     pgbase
        lda     t
        sta     RIA_ADDR1
        lda     t+1
        sta     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        ldy     gv_psz
        ldx     gv_psz+1
@b:     cpy     #0
        bne     :+
        cpx     #0
        beq     @rts
        dex
:       dey
        lda     RIA_RW0
        sta     RIA_RW1
        bra     @b
@rts:   rts

; pgbase — t = page A's XRAM address (A times gv_psz).
pgbase: stz     t
        stz     t+1
        tax
        inx
@a:     dex
        beq     @rts
        clc
        lda     t
        adc     gv_psz
        sta     t
        lda     t+1
        adc     gv_psz+1
        sta     t+1
        bra     @a
@rts:   rts

; ----------------------------------------------------------------------------
; gs_map — the coordinates read (gfx.s g_coord) to the point read:
; gv_tx, gv_ty, relative; with STEP, from the last point. Without a
; window each is an integer already. With one each is a single, kept in
; gv_tl (from the last logical point with STEP), and mapped (w_map).
; gs_commit — the point read becomes the last point.
; ----------------------------------------------------------------------------
gs_map: jsr     each
        jsr     fox                     ; (the word's offset)
        bit     gv_won
        bmi     @f
        ldy     fo
        lda     gv_iv,y
        sta     gv_tx,x
        lda     gv_iv+1,y
        sta     gv_tx+1,x
        bit     gv_step
        bpl     @rts
        clc
        lda     gv_tx,x
        adc     gv_gx,x
        sta     gv_tx,x
        lda     gv_tx+1,x
        adc     gv_gx+1,x
        sta     gv_tx+1,x
@rts:   rts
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

; ----------------------------------------------------------------------------
; gs_pset — the last point plotted in colour gv_c, if it is in the view.
; gs_point — POINT(x, y) (gfx.s): the colour at the point read, or -1
; off the view, an integer in FAC.
; ----------------------------------------------------------------------------
gs_pset:
        ldy     #0
        jsr     toabs
        jsr     inview
        bcs     gp_rts
        lda     gv_c
        jsr     setpat
        jmp     plot

gs_point:
        ldy     #gv_tx - gv_gx
        jsr     toabs
        jsr     inview
        lda     #$FF
        tay
        bcs     :+
        jsr     rdpix
        tay
        lda     #0
:       jmp     GIVINT
gp_fc:  jmp     IQERR
gp_rts: rts

; toabs — gv_ax, gv_ay: the relative point at gv_gx+Y plus the origin.
toabs:  ldx     #0
:       clc
        lda     gv_gx,y
        adc     gv_ox,x
        sta     gv_ax,x
        lda     gv_gx+1,y
        adc     gv_ox+1,x
        sta     gv_ax+1,x
        iny
        iny
        inx
        inx
        cpx     #4
        bne     :-
        rts

; inview — C=0 when gv_ax, gv_ay is in the view, else C=1.
inview: ldx     #2
@ax:    lda     gv_ax,x
        cmp     gv_cx1,x
        lda     gv_ax+1,x
        sbc     gv_cx1+1,x
        bvc     :+
        eor     #$80
:       bmi     @out
        lda     gv_cx2,x
        cmp     gv_ax,x
        lda     gv_cx2+1,x
        sbc     gv_ax+1,x
        bvc     :+
        eor     #$80
:       bmi     @out
        dex
        dex
        bpl     @ax
        clc
        rts
@out:   sec
        rts

; ----------------------------------------------------------------------------
; The pixels. rowof — t = row A (low), X (high) times bpr. pixad — portal
; 0 at the byte of gv_ax, gv_ay on the drawn page, a step of 0; t that
; byte's offset in the page; X the pixel's place in its byte. plot — that
; pixel in pat; rdpix — A = its colour. setpat — pat: colour A in every
; pixel of a byte. xb — A = the byte of the x at GV_BASE+X in its row
; (Y changed).
; ----------------------------------------------------------------------------
rowof:  sta     t
        stx     t+1
        asl     t
        rol     t+1
        asl     t
        rol     t+1
        clc
        adc     t
        sta     t
        txa
        adc     t+1
        sta     t+1
        ldx     rs
:       asl     t
        rol     t+1
        dex
        bne     :-
        rts

pixad:  lda     gv_ay
        ldx     gv_ay+1
        jsr     rowof
        ldx     #GV::ax
        jsr     xb
        clc
        adc     t
        sta     t
        bcc     :+
        inc     t+1
:       clc
        adc     gv_abase
        sta     RIA_ADDR0
        lda     t+1
        adc     gv_abase+1
        sta     RIA_ADDR0+1
        stz     RIA_STEP0
        lda     gv_ax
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
.if BPP = 1                     ; 640 wide: x's bit 9 too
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
        rts

; ----------------------------------------------------------------------------
; rect — the box gv_rx1, gv_ry1 to gv_rx2, gv_ry2 (absolute, in order)
; filled with pat, clipped to the view: a row at a time, the bytes at its
; ends through their masks and the whole bytes between written.
; ----------------------------------------------------------------------------
rect:   ldy     #GV::rx1        ; the box cut to the view
        ldx     #GV::cx1
        jsr     cmpw
        bpl     :+
        jsr     cpw
:       ldy     #GV::ry1
        ldx     #GV::cy1
        jsr     cmpw
        bpl     :+
        jsr     cpw
:       ldy     #GV::cx2
        ldx     #GV::rx2
        jsr     cmpw
        bpl     :+
        jsr     cpwr
:       ldy     #GV::cy2
        ldx     #GV::ry2
        jsr     cmpw
        bpl     :+
        jsr     cpwr
:       ldy     #GV::rx2        ; nothing left
        ldx     #GV::rx1
        jsr     cmpw
        jmi     @rts
        ldy     #GV::ry2
        ldx     #GV::ry1
        jsr     cmpw
        jmi     @rts
        ldx     #3              ; the first row's first byte
:       lda     gv_rx1,x
        sta     gv_ax,x
        dex
        bpl     :-
        jsr     pixad
        lda     lmask,x
        sta     lm
        clc
        lda     t
        adc     gv_abase
        sta     u
        lda     t+1
        adc     gv_abase+1
        sta     u+1
        ldx     #GV::rx1        ; the bytes past the first
        jsr     xb
        sta     nb
        ldx     #GV::rx2
        jsr     xb
        sec
        sbc     nb
        sta     nb
        lda     gv_rx2
        and     #PPB - 1
        tax
        lda     rmask,x
        sta     rm
        lda     nb
        bne     @row
        lda     rm              ; one byte: both ends' masks
        and     lm
        sta     lm
@row:   lda     u
        sta     RIA_ADDR0
        lda     u+1
        sta     RIA_ADDR0+1
        stz     RIA_STEP0
        lda     RIA_RW0
        eor     pat
        and     lm
        eor     RIA_RW0
        ldy     #1
        sty     RIA_STEP0
        sta     RIA_RW0         ; (on to the next byte)
        ldy     nb
        beq     @next
        dey
        beq     @end
        lda     pat
:       sta     RIA_RW0
        dey
        bne     :-
@end:   stz     RIA_STEP0
        lda     RIA_RW0
        eor     pat
        and     rm
        eor     RIA_RW0
        sta     RIA_RW0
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
        adc     gv_bpr
        sta     u
        bcc     @row
        inc     u+1
        bra     @row
@rts:   rts

; cmpw — N=1 when the word at GV_BASE+Y is less than the one at
; GV_BASE+X, signed. cpw — the word at GV_BASE+X into GV_BASE+Y; cpwr —
; the one at Y into X. X and Y kept by cmpw.
cmpw:   lda     GV_BASE,y
        cmp     GV_BASE,x
        lda     GV_BASE+1,y
        sbc     GV_BASE+1,x
        bvc     :+
        eor     #$80
:       rts
cpwr:   phx
        phy
        plx
        ply
cpw:    lda     GV_BASE,x
        sta     GV_BASE,y
        lda     GV_BASE+1,x
        sta     GV_BASE+1,y
        rts

; ----------------------------------------------------------------------------
; gs_view — VIEW (gfx.s): gv_arg bit 7 the whole screen; else the box
; gv_x1 to gv_y2, put in order, on the screen and not one pixel thin, or
; Illegal function call, as are a fill or border colour past the last
; slot. The border goes round the box, clipped to the screen; the fill
; fills the box. Without SCREEN the box's corner is relative 0, 0, and a
; window maps onto the box; with SCREEN coordinates stay the screen's,
; and a window maps onto the screen. The last point goes to the centre
; (gv_mw / 2, rounded up), and with a window its logical point follows.
; ----------------------------------------------------------------------------
gs_view:
        bit     gv_arg
        bpl     @box
        stz     vset
        jsr     clipall         ; alone: the whole screen
        jmp     @scr
@box:   jsr     sortbox
        ldx     #2              ; y, then x
@srt:   lda     gv_x1,x         ; not the same
        cmp     gv_x2,x
        bne     :+
        lda     gv_x1+1,x
        cmp     gv_x2+1,x
        jeq     @fc
:       lda     gv_x1+1,x       ; from 0
        jmi     @fc
        lda     gv_x2,x         ; to the width less 1
        cmp     gv_wid,x
        lda     gv_x2+1,x
        sbc     gv_wid+1,x
        jcs     @fc
        dex
        dex
        bpl     @srt
        lda     gv_arg          ; the colours
        and     #$20
        beq     :+
        lda     gv_fill
        cmp     #LAST + 1
        jcs     @fc
:       lda     gv_arg
        and     #$10
        beq     @fill
        lda     gv_bord
        cmp     #LAST + 1
        jcs     @fc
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
        jsr     dbox
        ldx     #0
:       pla
        sta     gv_x1,x
        inx
        cpx     #8
        bne     :-
@fill:  lda     #$FF            ; (a VIEW is set: CLS)
        sta     vset
        ldx     #7              ; the view: the box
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
:       bit     gv_arg
        bvs     @scr
        ldx     #2              ; relative from its corner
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
        bra     vcentre
@fc:    jmp     IQERR
@scr:   ldx     #3              ; the screen's coordinates
:       stz     gv_ox,x
        dex
        bpl     :-
        ldy     #GV::mw
        jsr     full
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
        jsr     w_scale
        jmp     w_logical
:       rts

; sortbox — the box gv_x1, gv_y1 to gv_x2, gv_y2 put in order: each axis's
; first the smaller.
sortbox:
        ldx     #2              ; y, then x
@ax:    lda     gv_x2,x         ; the second below the first: they change
        cmp     gv_x1,x         ; places
        lda     gv_x2+1,x
        sbc     gv_x1+1,x
        bvc     :+
        eor     #$80
:       bpl     @nx
        ldy     #2
:       lda     gv_x1,x
        pha
        lda     gv_x2,x
        sta     gv_x1,x
        pla
        sta     gv_x2,x
        inx
        dey
        bne     :-
        dex
        dex
@nx:    dex
        dex
        bpl     @ax
        rts

; clipall — the whole screen as the view. full — the screen's last x and
; y (its width and height less 1) into the words at GV_BASE+Y.
clipall:
        ldx     #3
:       stz     gv_cx1,x
        dex
        bpl     :-
        ldy     #GV::cx2
full:   ldx     #0
:       sec
        lda     gv_wid,x
        sbc     #1
        sta     GV_BASE,y
        lda     gv_wid+1,x
        sbc     #0
        sta     GV_BASE+1,y
        iny
        iny
        inx
        inx
        cpx     #4
        bne     :-
        rts

; ----------------------------------------------------------------------------
; gs_window — WINDOW (gfx.s): gv_arg bit 7 none; else the corners in
; gv_nw, each axis put in order (wsort), Illegal function call when an
; axis's two are the same. The window is mapped onto the view (w_scale),
; and the last point's logical place found from where it is (w_logical).
; ----------------------------------------------------------------------------
gs_window:
        bit     gv_arg
        bpl     :+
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
        jsr     w_scale
        jmp     w_logical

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
        lda     #<fd
        jsr     stfac
        lda     #<fd
        jsr     ldarg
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
@neg:   lda     FACSIGN
        eor     #$80
        sta     FACSIGN
:       phx
        lda     #<gv_ws
        jsr     stfac
        pla
        jsr     ldfac
        lda     #<gv_wo
        jmp     stfac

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
        jmp     stfac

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

w_inv:  lda     #<ft
        jsr     stfac
        lda     #<ft
        jsr     ldarg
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
        stz     fo
        jsr     @go
        lda     #4
        sta     fo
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
; fox — X = fo / 2: the axis's word's offset.
fox:    lda     fo
        lsr     a
        tax
        rts

; ----------------------------------------------------------------------------
; gs_pmap — PMAP(FAC, A) (gfx.s): 0 and 1 a window's x and y on the
; screen, an integer; 2 and 3 the screen's in the window, a single. With
; no window, the value rounded, an integer.
; gs_last — POINT(A): 0 and 1 the last point, relative; 2 and 3 its
; logical place with a window, else as 0 and 1.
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

; gs_color — COLOR's (screen.s, gfx.s g_col): colour X, past the last
; slot the last, becomes the drawing colour (A = 0: PSET's and the rest's
; when left out) or the background (A = 1: PRESET's, and CLS's fill); A =
; $FF, COLOR alone: the last slot and 0, as a new mode has them. The
; colour of the statement running (gv_c) stays, as GW-BASIC's ATRBYT
; does. X kept.
gs_color:
        tay
        bpl     :+
        lda     #LAST
        sta     gv_fg
        stz     gv_bg
        rts
:       txa
        cmp     gv_max
        bcc     :+
        lda     gv_max
:       sta     gv_fg,y
        rts
.assert gv_bg = gv_fg + 1, error, "gs_color: the background follows the drawing colour"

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
        sta     fo
        lda     #<gv_lx
        jsr     ldfac
        stz     VALTYP
        rts


; LINE's and CIRCLE's floats while a line is cut (clip), in WINDOW's
; corners as read (gv_nw), which nothing wants then. PAINT's words, there
; too: the run taken from the list (PCS, PCE, PCY; PCD its way, a byte) in
; VIEW's corners (gv_x1 up), the run to add (PNS to PND), the row's
; stretched ends (PXL, PXR) and the part of a row looked through (PSA,
; PSB), in gv_nw. All are offsets from GV_BASE, for cmpw and cpw.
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
PXL     = GV::nw + 8
PXR     = GV::nw + 10
PSA     = GV::nw + 12
PSB     = GV::nw + 14

; ----------------------------------------------------------------------------
; LINE, CIRCLE AND PAINT. Each reads its own arguments, with the reader's
; routines (gfx.s g_coord, g_color), and draws: in the set, as only a
; program that draws pays for it. Where the manual leaves a rule out,
; the rule is GW-BASIC 3.23's, measured in its SCREEN 1 (SCREEN 5,,2
; here) by comparing what POINT reads after the same statements.
; ----------------------------------------------------------------------------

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
        jsr     gs_commit
:       ldy     #GV::x1
        jsr     lastp
        lda     #TOKEN_MINUS
        jsr     SYNCHR
        jsr     g_coord
        jsr     gs_commit
        ldy     #GV::x2
        jsr     lastp
        lda     gv_fg
        jsr     g_color
        jsr     lsolc           ; solid, unless a style is given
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
@lsty:   jsr     larg
        bcs     :+
        jsr     FRMADR          ; (poke.s) -32768 to 65535
        lda     LINNUM
        sta     lsty
        lda     LINNUM+1
        sta     lsty+1
:       bit     lbox
        bmi     :+
        jmp     dline
:       bvc     dbox
        jsr     sortbox         ; BF
        jsr     x1rx
        jmp     rect

; dbox — the box gv_x1, gv_y1 to gv_x2, gv_y2 (absolute) as four lines
; in pat (LINE's B, VIEW's border): bottom, top, right, left, the style
; lsty going on round them. The box is kept in gv_rx1 to gv_ry2 while
; they are drawn (x1rx); gv_x1 to gv_y2 are changed.
dbox:   jsr     x1rx
        ldy     #0
@side:  ldx     #0
:       phy
        lda     @sides,y
        tay
        lda     gv_rx1,y
        sta     gv_x1,x
        lda     gv_rx1+1,y
        sta     gv_x1+1,x
        ply
        iny
        inx
        inx
        cpx     #8
        bne     :-
        phy
        jsr     dline
        ply
        cpy     #16
        bne     @side
        rts
@sides: .byte   0, 6, 4, 6,  0, 2, 4, 2,  4, 2, 4, 6,  0, 2, 0, 6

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
        rts

; lastp — the last point, absolute, into the words at GV_BASE+Y (x, y).
lastp:  ldx     #0
:       clc
        lda     gv_gx,x
        adc     gv_ox,x
        sta     GV_BASE,y
        lda     gv_gx+1,x
        adc     gv_ox+1,x
        sta     GV_BASE+1,y
        iny
        iny
        inx
        inx
        cpx     #4
        bne     :-
        rts

; ----------------------------------------------------------------------------
; dline — the line gv_x1, gv_y1 to gv_x2, gv_y2 (absolute; changed) in
; pat, through the style lsty, which goes on turning. GW-BASIC's way: cut
; to the view (clip), then drawn from the end with the smaller y, or for
; a level line from the second point; one step along the longer axis a
; pixel, and one along the other each time the sum of the shorter's
; steps, from half the longer, reaches the longer.
; ----------------------------------------------------------------------------
dline:  jsr     clip
        jcs     @rts
        ldy     #GV::y1
        ldx     #GV::y2
        jsr     cmpw            ; y1 below y2: from the first
        bmi     :+
        jsr     swap12
:       ldx     #3
:       lda     gv_x1,x
        sta     gv_ax,x
        dex
        bpl     :-
        sec                     ; the steps: y's, then x's and its way
        lda     gv_y2
        sbc     gv_y1
        sta     ld+2
        lda     gv_y2+1
        sbc     gv_y1+1
        sta     ld+3
        sec
        lda     gv_x2
        sbc     gv_x1
        sta     ld
        lda     gv_x2+1
        sbc     gv_x1+1
        sta     ld+1
        ldx     #1
        bcs     :+
        ldx     #$FF
        lda     #0
        sec
        sbc     ld
        sta     ld
        lda     #0
        sbc     ld+1
        sta     ld+1
:       stx     lxs
        lda     ld              ; the longer axis: x when its steps are
        cmp     ld+2            ; no fewer
        lda     ld+1
        sbc     ld+3
        lda     #0
        bcs     :+
        lda     #2
:       sta     lmaj
        tax
        eor     #2
        tay
        lda     ld,x
        sta     maj
        sta     cnt
        lda     ld+1,x
        sta     maj+1
        sta     cnt+1
        lsr     a
        sta     sum+1
        lda     maj
        ror     a
        sta     sum
        lda     ld,y
        sta     mn
        lda     ld+1,y
        sta     mn+1
@pix:   asl     lsty
        rol     lsty+1
        bcc     :+
        inc     lsty
        jsr     plot
:       lda     cnt
        bne     :+
        lda     cnt+1
        beq     @rts
        dec     cnt+1
:       dec     cnt
        ldx     lmaj
        jsr     @step
        clc
        lda     sum
        adc     mn
        sta     sum
        lda     sum+1
        adc     mn+1
        sta     sum+1
        bcs     :+
        lda     sum
        cmp     maj
        lda     sum+1
        sbc     maj+1
        bcc     @pix
:       lda     sum
        sbc     maj             ; (C=1)
        sta     sum
        lda     sum+1
        sbc     maj+1
        sta     sum+1
        lda     lmaj
        eor     #2
        tax
        jsr     @step
        bra     @pix
@step:  txa                     ; X 0: x a step its way; 2: y one down
        bne     incay
        lda     lxs
        clc
        adc     gv_ax
        sta     gv_ax
        lda     lxs
        bmi     :+
        lda     #0
:       adc     gv_ax+1
        sta     gv_ax+1
@rts:   rts
incay:  inc     gv_ay
        bne     :+
        inc     gv_ay+1
:       rts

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

; clip — the line gv_x1, gv_y1 to gv_x2, gv_y2 cut to the view, as GW-
; BASIC 3.23 cuts it (measured): Cohen and Sutherland's way, the first
; point moved onto the edge it is past, the points changing places
; first when the first is in; the other coordinate of the point moved
; is rounded, a half away from 0. C=1: nothing is in the view.
clip:   jsr     fp_sng
        stz     fo
        lda     #8              ; (enough for any line)
        sta     ccnt
@lp:    ldy     #GV::x2
        jsr     outc
        sta     oc2
        ldy     #GV::x1
        jsr     outc
        tax
        ora     oc2
        jeq     @in
        txa
        and     oc2
        jne     @out
        dec     ccnt
        jeq     @out
        txa
        bne     :+
        jsr     swap12
        lda     oc2
:       ldx     #0              ; the axis, x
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
        sec                     ; rounded, a half away from 0: its size
        jsr     fp_whole        ; (fp.s) in fp_w, below 65536 (C=0), as
        lda     fp_w+1          ; b2 - b1 is
        ldy     fp_w
        ldx     FACSIGN
        bpl     :+
        jsr     o3_neg          ; (eval.s) A (high), Y
:       ldx     cb1             ; b1 gains it, as 16 bits: the sum is
        pha                     ; between b1 and b2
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
@in:    clc
        rts
@out:   sec
        rts

; outc — A = where the point at GV_BASE+Y (x, y) is past the view: 1 left,
; 2 right, 4 above, 8 below.
outc:   stz     oc
        ldx     #GV::cx1
        jsr     cmpw
        bpl     :+
        lda     #1
        tsb     oc
:       iny
        iny
        ldx     #GV::cy1
        jsr     cmpw
        bpl     :+
        lda     #4
        tsb     oc
:       tya
        tax
        ldy     #GV::cy2
        jsr     cmpw
        bpl     :+
        lda     #8
        tsb     oc
:       dex
        dex
        ldy     #GV::cx2
        jsr     cmpw
        bpl     :+
        lda     #2
        tsb     oc
:       lda     oc
        rts

; fsub — FAC = the word at GV_BASE+X less the one at GV_BASE+Y, a single.
; fw — FAC = the word at GV_BASE+X.
fsub:   phy
        jsr     fw
        lda     #<T2
        jsr     stfac
        plx
        jsr     fw
        lda     #<T2
        jsr     ldarg
        jmp     FSUBT
fw:     ldy     GV_BASE,x
        lda     GV_BASE+1,x
        jmp     GIVAYF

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
        jsr     CHRGOT
        jsr     g_coord
        jsr     gs_commit
        jsr     CHKCOM
        jsr     FRMNUM          ; the radius
        jsr     g_sng
        jsr     fp_sng
        bit     gv_won
        bpl     :+
        stz     fo              ; with a window: times x's scale, which
        lda     #<gv_ws         ; is less than 0
        jsr     ldarg
        jsr     FMULTT
        lda     FACSIGN
        eor     #$80
        sta     FACSIGN
:       jsr     AYINT
        lda     FAC_LAST-1
        jmi     IQERR
        sta     crad+1
        ldy     FAC_LAST
        sty     crad
        jsr     GIVAYF          ; the points an eighth: the radius times
        lda     #<c_r2          ; SQR(2)/2, rounded
        ldy     #>c_r2
        jsr     LOAD_ARG_FROM_YA
        jsr     FMULTT
        jsr     RNDINT
        lda     FAC_LAST
        sta     cn
        lda     FAC_LAST-1
        sta     cn+1
        lda     gv_fg
        jsr     g_color
        stz     clinef
        stz     cdone
        lda     #1              ; the start: 0 when left out
        jsr     cangle
        stx     cst
        sty     cst+1
        bcc     :+
        stz     cst
        stz     cst+1
:       lda     #$80            ; the end: all the way
        jsr     cangle
        stx     cen
        sty     cen+1
        bcc     :+
        lda     #$FF
        sta     cen
        sta     cen+1
:       stz     cplotf          ; the end before the start: the points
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
        sta     casp+1          ; by it when more than 1 (cxy), else the
        stz     casp            ; y radius
        stz     cxy
        jsr     larg
        bcs     @go
        jsr     FRMNUM
        jsr     g_sng
        jsr     fp_sng
        jsr     fp_one
        jsr     fp_cmp
        dec     a
        bne     :+
        dec     cxy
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
        sta     casp+1
@go:    jsr     lsolc
        ldy     #GV::rx1        ; the centre, absolute
        jsr     lastp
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
        bcs     @rts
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
@rts:   rts

; cangle — CIRCLE's start (A = 1) or end (A = $80): C=1 left out; else
; its count round, X (low) and Y, with the angle's bit in clinef when it
; is less than 0; past 2 pi, Illegal function call. GW-BASIC 3.23's count
; (measured: it agrees on 128 arcs of radius 8 to 100, aspects 0.5 to 2):
; the angle in eighths of a turn, t; its eighth o (7 at most); then o N
; plus, or (o + 1) N less, the radius times the sine of the part of the
; eighth from the nearer of o and o + 1 that the count is kept by,
; rounded: the offset along the eighth's shorter axis, as the points
; are counted (plot8).
cangle: sta     cbit
        jsr     arg
        jcs     @rts
        jsr     FRMNUM
        jsr     g_sng
        jsr     fp_sng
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
        jsr     FMULTT
        jsr     RNDINT          ; m
        stz     ct              ; n N
        stz     ct+1
        ldx     ck
        beq     @m
:       clc
        lda     ct
        adc     cn
        sta     ct
        lda     ct+1
        adc     cn+1
        sta     ct+1
        dex
        bne     :-
@m:     lda     cbit            ; plus m, or for an odd o less m
        lsr     a
        lda     FAC_LAST
        ldy     FAC_LAST-1
        bcc     :+
        eor     #$FF            ; (C=1)
        adc     #0
        tax
        tya
        eor     #$FF
        adc     #0
        tay
        txa
:       clc
        adc     ct
        tax
        tya
        adc     ct+1
        tay
        clc
@rts:   rts

; plot8 — the eighth's point chx, chy in all eight places round the
; centre (gv_rx1, gv_ry1), as GW-BASIC's CPLOT8: the offsets are chx and
; chy, and for the axis the aspect scales, their scaled values (csx,
; csy); each place has its count round (cpc), and is drawn when between
; the start and the end (cpt).
plot8:  lda     chx
        ldx     chx+1
        jsr     cscale
        sta     csx
        stx     csx+1
        lda     chy
        ldx     chy+1
        jsr     cscale
        sta     csy
        stx     csy+1
        lda     #0              ; x's offsets: chx, chy, or scaled
        bit     cxy
        bpl     :+
        lda     #4
:       sta     cxo
        eor     #4
        sta     cyo
        lda     chy             ; the counts: chy + 2 N k, then 2 N - chy
        sta     cpc             ; + 2 N k
        lda     chy+1
        sta     cpc+1
        lda     cn
        asl     a
        sta     c2n
        lda     cn+1
        rol     a
        sta     c2n+1
        ldx     #0
@k:     stx     ck
        cpx     #4
        bne     :+
        sec
        lda     c2n
        sbc     chy
        sta     cpc
        lda     c2n+1
        sbc     chy+1
        sta     cpc+1
:       lda     @tab,x          ; bit 0: x from chy (else chx), y from
        sta     ce8             ; chx (else chy); bit 1: x less than
        and     #1              ; 0; bit 2: y
        asl     a
        tax
        clc
        adc     cxo
        tay
        txa
        eor     #2
        adc     cyo
        tax
        lda     ce8
        lsr     a
        lsr     a               ; C: x less than 0
        phx
        ldx     #0
        jsr     @off            ; x: the centre's and its offset
        sta     gv_ax
        sty     gv_ax+1
        ply
        lda     ce8
        cmp     #4              ; C: y less than 0
        ldx     #2
        jsr     @off
        sta     gv_ay
        sty     gv_ay+1
        jsr     cpt
        clc
        lda     cpc
        adc     c2n
        sta     cpc
        lda     cpc+1
        adc     c2n+1
        sta     cpc+1
        ldx     ck
        inx
        cpx     #8
        bne     @k
        rts
; @off — A (low), Y = the centre's word at gv_rx1+X plus (C=0) or less
; (C=1) the word at chx+Y.
@off:   lda     chx,y
        sta     ct
        lda     chx+1,y
        bcc     :+
        eor     #$FF            ; less: add its complement, plus 1
        tay
        lda     ct
        eor     #$FF
        sec
        bra     :++
:       tay
        lda     ct
        clc
:       adc     gv_rx1,x
        pha
        tya
        adc     gv_rx1+1,x
        tay
        pla
        rts
@tab:   .byte   4, 7, 2, 1, 5, 6, 3, 0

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
        lda     gv_rx1,x
        sta     gv_x2,x
        dex
        bpl     :-
        jmp     dline
@pt:    jsr     inview
        bcs     @rts
        jmp     plot
@rts:   rts
; @cmp — cpc against the word at cst+X: Z=1 the same; else C=1 above it.
@cmp:   lda     cpc+1
        cmp     cst+1,x
        bne     :+
        lda     cpc
        cmp     cst,x
:       rts

; cscale — A (low), X: the aspect's scaling of it, as GW-BASIC's SCALE:
; casp 256 or more with no low byte times 1, 0 times 0, else times its
; low byte / 256, rounded.
cscale: ldy     casp
        bne     @mul
        ldy     casp+1
        bne     @rts
        lda     #0
        tax
@rts:   rts
@mul:   sta     cm
        stx     cm+1
        sty     cmb
        stz     cr
        stz     cr+1
        stz     cr+2
        ldy     #8
@b:     asl     cr
        rol     cr+1
        rol     cr+2
        asl     cmb
        bcc     @nx
        clc
        lda     cr
        adc     cm
        sta     cr
        lda     cr+1
        adc     cm+1
        sta     cr+1
        bcc     @nx
        inc     cr+2
@nx:    dey
        bne     @b
        lda     cr              ; + 128, / 256
        cmp     #$80
        lda     cr+1
        adc     #0
        tay
        lda     cr+2
        adc     #0
        tax
        tya
        rts

; SQR(2)/2, a single: GW-BASIC's CIRCLE's.
c_r2:   .byte   $80, $35, $04, $F3

; ----------------------------------------------------------------------------
; gs_paint — PAINT [STEP](x, y)[, [colour or tile][, [border][, background]]]:
; the area round the point, out to the border's colour, painted. A
; colour past the last slot is the last; a tile is a string of 1 to 64
; bytes, each a byte of the picture (8, 4 or 2 pixels), row y painted
; with byte y MOD its length. The border is the colour's, or with a tile
; the drawing colour. The background, a string, is a byte (the first;
; CHR$(0) when left out or ""). From a point off the view or on the
; border nothing is painted; the point becomes the last point.
;
; The way is GW-BASIC's queue of runs (ADVGRP.ASM PAINT), with the rules
; GW-BASIC 3.23 shows (measured: these agree with it pixel for pixel on
; every scene compared): a run is part of a row, pixels not the border's
; colour, with the way it came (up, down, or both for the first) and a
; count. A run taken from the queue is stretched to the border both ways
; and painted. If that changed nothing and its row is no tile's
; background row, it was painted already and is done. Else the row
; beyond, its whole width, and the row it came from where it stretched
; past where it came from, are looked through for runs to add: a run
; is added when a pixel of it is not yet what the painting makes it, or
; when its row is a tile's background row (the tile's byte is the
; background byte) and fewer than 2 rows on the way to it changed nothing
; (the count: 0 after a row that changed). So a tile's background rows
; are painted through, and the painting ends.
; The queue is a ring in all of BASIC's free pages (from ARYEND, at least
; 1: region.s rg_room merges the strings when there is none), 8 bytes a
; run; Out of memory when it is full. The pages are given back (fresh,
; their frames free: prel) at the end and at Out of memory. Ctrl-C
; breaks in; the pages it leaves written are still free pages, written
; out only if their frames are wanted.
; ----------------------------------------------------------------------------
gs_paint:
        jsr     CHRGOT
        jsr     g_coord
        jsr     gs_commit
        lda     gv_fg
        sta     gv_c
        stz     psol            ; bit 7: a tile; bit 6: DRAW's P
        jsr     arg
        bcs     @bord
        jsr     FRMEVL
        bit     VALTYP
        bmi     @tile
        jsr     CONINT          ; (string.s) X
        jsr     pclamp
        stx     gv_c
        bra     @bord
@tile:  jsr     FRESTK          ; (string.s) A: its length, INDEX: its text
        tay
        jeq     pfc
        cmp     #TILE_MAX + 1
        jcs     pfc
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
        jsr     pclamp
        stx     pbord
@bg:    stz     pbg
        jsr     larg
        bcs     pgo
        jsr     FRMEVL
        bit     VALTYP
        jpl     pfc             ; a number: Illegal function call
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
        jcs     pfc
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
        ldy     #0
        jsr     toabs           ; the start, absolute
        jsr     inview
        jcs     prts
        lda     gv_ay
        ldx     gv_ay+1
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
@q:     lda     sp_lo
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
        ldx     #GV::ax         ; the first run: the start, both ways
        ldy     #PNS
        jsr     cpw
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
; of memory: from ARYEND to sp_lo, which nothing moves while it paints.
prel:   lda     ARYEND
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
        lda     gv_ay
        ldx     gv_ay+1
        jsr     prow
        ldx     #PCS            ; stretched left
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
        ldx     #PCE            ; and right
        ldy     #GV::ax
        jsr     cpw
@r:     ldy     #GV::ax
        ldx     #GV::cx2
        jsr     cmpw
        bpl     @rd
        jsr     incax
        jsr     isbord
        bne     @r
        jsr     decax
@rd:    ldx     #GV::ax
        ldy     #PXR
        jsr     cpw
        ldx     #PXL            ; does painting it change anything?
        ldy     #PSA
        jsr     cpw
        ldx     #PXR
        ldy     #PSB
        jsr     cpw
        stz     sneed
        jsr     @chg
        lda     sneed
        bne     @pnt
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
@pnt:   ldx     #PXL            ; yes: painted, the count 0
        ldy     #GV::rx1
        jsr     cpw
        ldx     #PXR
        ldy     #GV::rx2
        jsr     cpw
        ldx     #PCY
        ldy     #GV::ry1
        jsr     cpw
        ldy     #GV::ry2
        jsr     cpw
        lda     tpat
        sta     pat
        jsr     rect
        lda     #0
@cnt:   sta     scnt
        lda     gv_x2 + PCD - PCY
        bne     @way
        lda     #1              ; the first run: down and up
        jsr     srow
        lda     #$FF
        jsr     srow
@next:  jmp     ppop
@way:   jsr     srow            ; on its way, the whole width
        ldx     #PCS            ; back, past each end of where it came
        ldy     #PSB            ; from
        jsr     cpw
        lda     gv_nw + PSB - GV::nw
        bne     :+
        dec     gv_nw + PSB - GV::nw + 1
:       dec     gv_nw + PSB - GV::nw
        jsr     @back
        ldx     #PCE
        ldy     #PSA
        jsr     cpw
        inc     gv_nw + PSA - GV::nw
        bne     :+
        inc     gv_nw + PSA - GV::nw + 1
:       ldx     #PXR
        ldy     #PSB
        jsr     cpw
        jsr     @back
        jmp     ppop
@back:  lda     gv_x2 + PCD - PCY
        eor     #$FF
        inc     a
        jmp     srow
; @chg — sneed not 0 when a pixel from PSA to PSB in the row is not yet
; the tile's (gv_ax changed).
@chg:   ldx     #PSA
        ldy     #GV::ax
        jsr     cpw
:       jsr     rdb
        eor     tpat
        and     pmask,x
        tsb     sneed
        jsr     incax
        ldy     #PSB
        ldx     #GV::ax
        jsr     cmpw
        bpl     :-
        rts
pfc:    jmp     IQERR
prts:   rts

; pclamp — X past the last slot is the last.
pclamp: cpx     gv_max
        bcc     :+
        ldx     gv_max
:       rts

; srow — the row A (1 or -1) from the run's (PCY), from PSA to PSB,
; looked through for runs to add, going that way (scan).
srow:   sta     sd
        ldx     #0
        tay
        bpl     :+
        dex
:       clc
        adc     gv_x2           ; (PCY)
        sta     gv_ay
        txa
        adc     gv_x2+1
        sta     gv_ay+1
        ; on into scan

; scan — the row gv_ay, from PSA to PSB: each run in it not of the
; border's colour is added to the queue, going way sd with the count
; scnt, when a pixel of it is not yet the tile's, or when the row is a
; tile's background row and the count is below 2.
scan:   ldy     #GV::ay
        ldx     #GV::cy1
        jsr     cmpw
        jmi     @rts
        ldy     #GV::cy2
        ldx     #GV::ay
        jsr     cmpw
        jmi     @rts
        ldy     #PSB
        ldx     #PSA
        jsr     cmpw
        jmi     @rts
        lda     gv_ay
        ldx     gv_ay+1
        jsr     prow
        stz     sneed0
        bit     psol
        bpl     :+
        lda     tpat
        cmp     pbg
        bne     :+
        lda     scnt
        cmp     #PLIM
        bcs     :+
        dec     sneed0
:       ldx     #PSA
        ldy     #GV::ax
        jsr     cpw
@x:     ldy     #PSB            ; past the end: done
        ldx     #GV::ax
        jsr     cmpw
        bmi     @rts
        jsr     isbord
        bne     @run
        jsr     incax
        bra     @x
@run:   ldx     #GV::ax
        ldy     #PNS
        jsr     cpw
        lda     sneed0
        sta     sneed
@px:    jsr     rdb             ; not yet the tile's?
        eor     tpat
        and     pmask,x
        tsb     sneed
        jsr     incax
        ldy     #PSB
        ldx     #GV::ax
        jsr     cmpw
        bmi     :+
        jsr     isbord
        bne     @px
:       jsr     decax           ; the run's end
        ldx     #GV::ax
        ldy     #PNE
        jsr     cpw
        jsr     incax
        lda     sneed
        beq     @x
        ldx     #GV::ay
        ldy     #PNY
        jsr     cpw
        lda     sd
        sta     gv_nw + PND - GV::nw
        lda     scnt
        sta     gv_nw + PND - GV::nw + 1
        jsr     push
        bra     @x
@rts:   rts

; prow — row A (low), X: rb, its first byte's XRAM address on the drawn
; page, and tpat, the tile's byte for it.
prow:   sta     pyl
        stx     pyl+1
        jsr     prb
        lda     #0              ; the row MOD the tile's length
        ldx     #16
:       asl     pyl
        rol     pyl+1
        rol     a
        cmp     ptlen
        bcc     :+
        sbc     ptlen
:       dex
        bne     :--
        tax
        lda     tbuf,x
        sta     tpat
        rts
; prb — rb only, for row A (low), X.
prb:    jsr     rowof
        clc
        lda     t
        adc     gv_abase
        sta     rb
        lda     t+1
        adc     gv_abase+1
        sta     rb+1
        rts

; rdb — A = the byte of gv_ax in row rb, X its pixel's place in it.
; isbord — Z=1 when that pixel is the border's colour.
rdb:    ldx     #GV::ax
        jsr     xb
        clc
        adc     rb
        sta     RIA_ADDR0
        lda     rb+1
        adc     #0
        sta     RIA_ADDR0+1
        stz     RIA_STEP0
        lda     gv_ax
        and     #PPB - 1
        tax
        lda     RIA_RW0
        rts
isbord: jsr     rdb
        eor     pbpat
        and     pmask,x
        rts

incax:  inc     gv_ax
        bne     :+
        inc     gv_ax+1
:       rts
decax:  lda     gv_ax
        bne     :+
        dec     gv_ax+1
:       dec     gv_ax
        rts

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
        cmp     pnpg
        bcc     @pg
        lda     #0
@pg:    sta     qh,x
:       pla
        rts

; ----------------------------------------------------------------------------
; gs_draw — DRAW string: GW-BASIC's graphics macro language, read by the
; macro reader (gfx.s mc_go). U, D, L, R, E, F, G, H n: n steps up, down,
; left, right and the four diagonals; M x,y to x, y, or with a sign
; before x (+ or -) by x, y; B before a move: no line; N: the pen comes
; back after it; A n: the angle, n quarter turns; TA n: n degrees (-360
; to 360); S n: a step is n/4 pixels (1 to 255; 4 at first); C n: the
; colour; P paint,border: PAINT from the pen. As GW-BASIC 3.23 (measured
; in its SCREEN 1): a move is scaled by S, its whole number of pixels
; toward 0, then turned by the angle (square pixels: no aspect), and the
; pen keeps its exact place across DRAWs, each point rounded (x + 1/2,
; down), till another statement sets the last point; M x,y is on the
; screen, past VIEW's corner and any WINDOW; C's and P's colour is the
; colour of the statement running (gv_c), which PSET, LINE and the rest
; set, and stays it; a colour is its number's low byte, past the last
; slot the last; S, A and TA last till a new mode. The pen becomes the
; last point.
; ----------------------------------------------------------------------------
gs_draw:
        stz     dflg
        lda     dok
        bne     :+
        jsr     d_pen           ; the pen's exact place: the last point
        dec     dok
:       lda     #<dtab
        ldy     #>dtab
        jsr     mc_go
        bit     gv_won
        bpl     :+
        jmp     w_logical
:       rts

; The commands: a JMP to the handler, then the letters (bit 7: it takes
; a number); each direction's x and y (bits 0-1, 2-3: 0 none, 1 plus, 2
; minus); the others' handlers.
dtab:   jmp     ddisp
        .byte   'U' | $80, 'D' | $80, 'L' | $80, 'R' | $80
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
dM:     jsr     mc_fetchz
        ldx     #0
        cmp     #'+'
        beq     :+
        cmp     #'-'
        beq     :+
        dex
:       stx     dmr             ; $FF: to x, y
        jsr     mc_back
        ldx     #0
        jsr     @v
        jsr     mc_fetchz
        cmp     #','
        bne     dfc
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
:       jsr     fp_sng
        lda     mc_val+1
        ldy     mc_val
        jsr     GIVAYF
        lda     #<gv_tl
@st:    plx
        stx     fo
        jmp     stfac
dfc:    jmp     IQERR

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
        jsr     lsolc
        jmp     dline
@rts:   rts

; Each for x, then y (each): d_pen — dfx: the last point, on the screen;
; d_dir — dd: T2 by the direction's sign (dmr); d_rot — gv_tl: the pen's
; place plus dd turned (x cos + y sin, y cos - x sin); d_int — gv_x1,
; gv_y1: gv_tl rounded (a half up, as GW-BASIC 3.23), Illegal function
; call past -32768 to 32767.
d_pen:  jsr     each
        jsr     fox
        clc
        lda     gv_gx,x
        adc     gv_ox,x
        tay
        lda     gv_gx+1,x
        adc     gv_ox+1,x
        jsr     GIVAYF
        lda     #<dfx
        jmp     stfac
d_dir:  jsr     each
        lda     #<T2
        sec
        sbc     fo
        jsr     ldfac
        lda     dmr
        ldx     fo
        beq     :+
        lsr     a
        lsr     a
:       and     #3
        beq     @z
        lsr     a
        bcs     @st
        lda     FACSIGN
        eor     #$80
        sta     FACSIGN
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
        jcs     dfc
        jsr     fox
        lda     FAC_LAST
        sta     gv_x1,x
        lda     FAC_LAST-1
        sta     gv_x1+1,x
        rts

; dscf — FAC, and T2: mc_val times the scale over 4, its whole part
; (toward 0), as GW-BASIC's DSCLDE.
dscf:   jsr     fp_sng
        lda     mc_val+1
        ldy     mc_val
        jsr     GIVAYF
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

dfc3:   jmp     IQERR
dB:     lda     #$80            ; B, N: the next move's
        .byte   $2C             ; BIT abs: skip the lda
dN:     lda     #$40
        tsb     dflg
        rts
dC:     jsr     dgot
        stx     gv_c
        rts
dS:     jsr     dgot1           ; 1 to 255
        beq     dfc3
        sta     dscl
        rts
dA:     jsr     dgot1           ; 0 to 3: TA 0, 90, 180 or 270
        cmp     #4
        bcs     dfc3
        asl     a
        tax
        lda     @deg,x
        sta     mc_val
        lda     @deg+1,x
        sta     mc_val+1
        bra     dangs
@deg:   .word   0, 90, 180, 270
dT:     jsr     mc_fetchz       ; TA n, -360 to 360
        cmp     #'A'
        bne     dfc3
        jsr     mc_vscn
        clc
        lda     mc_val
        adc     #<360
        tax
        lda     mc_val+1
        adc     #>360
        cpx     #<721
        sbc     #>721
        bcs     dfc3
; dangs — the angle mc_val, in degrees: dcs, dsn.
dangs:  jsr     fp_sng
        lda     mc_val+1
        ldy     mc_val
        jsr     GIVAYF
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
        lda     FACSIGN
        eor     #$80
        sta     FACSIGN
        lda     #<(dsn + 4)
        jmp     stfac
; dP — P paint,border: both needed.
dP:     jsr     mc_vscn
        jsr     dlow
        phx
        jsr     mc_fetchz
        cmp     #','
        bne     dfc2
        jsr     mc_vscn
        jsr     dlow
        stx     pbord
        plx
        stx     gv_c
        lda     #$40            ; (no tile; DRAW's P: gs_paint)
        sta     psol
        stz     pbg
        jmp     pgo
; dgot — X: the number given (else Illegal function call), its low byte,
; past the last slot the last; dlow — the same, given or not. dgot1 — A:
; the number given, under 256, Z from it.
dgot:   bit     mc_got
        bpl     dfc2
dlow:   ldx     mc_val
        jmp     pclamp
dgot1:  bit     mc_got
        bpl     dfc2
        lda     mc_val+1
        bne     dfc2
        lda     mc_val
        rts
dfc2:   jmp     IQERR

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
        jsr     CHRGOT
        jsr     g_coord
        jsr     gs_commit
        ldy     #GV::x1
        jsr     lastp
        stz     abits
        bit     rnd_put
        bmi     @put
        lda     #TOKEN_MINUS
        jsr     SYNCHR
        jsr     g_coord
        jsr     gs_commit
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
@put:   jsr     garr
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
@go:    jsr     gphdr
        bra     gprows
@acts:  .byte   TOKEN_PSET, TOKEN_PRESET, TOKEN_AND, TOKEN_OR, TOKEN_XOR

; gprows — the box's rows, from gv_x1, gv_y1, gwm + 1 pixels by ghm + 1:
; each pixel got (gpx) or put (ppx); a row ends on a whole byte.
gprows: lda     gv_y1
        sta     gv_ay
        lda     gv_y1+1
        sta     gv_ay+1
        lda     ghm
        sta     gcy
        lda     ghm+1
        sta     gcy+1
@row:   lda     gv_ay
        ldx     gv_ay+1
        jsr     prb
        lda     gv_x1
        sta     gv_ax
        lda     gv_x1+1
        sta     gv_ax+1
        lda     gwm
        sta     gcx
        lda     gwm+1
        sta     gcx+1
@px:    bit     rnd_put
        bmi     :+
        jsr     gpx
        bra     :++
:       jsr     ppx
:       jsr     incax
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

; gpx — GET's pixel gv_ax, in row rb: its BPP bits into acc, which is
; written when full (abits: its bits so far).
gpx:    jsr     rdb
        and     pmask,x
        jsr     rdv
        ldy     #BPP
:       asl     acc
        dey
        bne     :-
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
        ldy     #BPP
:       asl     acc
        rol     a
        dey
        bne     :-
        ldy     gop
        cpy     #1
        bne     :+
        eor     #LAST
:       jsr     setpat
        jsr     rdb             ; (portal 0 there, a step of 0)
        ldy     gop
        cpy     #2
        bcc     @set
        pha
        lda     pat
        and     pmask,x
        sta     t
        pla
        cpy     #3
        bcc     @and
        beq     @or
        eor     t
        bra     @st
@or:    ora     t
        bra     @st
@and:   pha
        lda     pmask,x
        eor     #$FF
        ora     t
        sta     t
        pla
        and     t
        bra     @st
@set:   eor     pat
        and     pmask,x
        eor     RIA_RW0
@st:    sta     RIA_RW0
        rts

; gphdr — from the header (gwb, ghb): gwm and ghm, the pixels and rows
; less 1; the box gv_x1, gv_y1 on in the view; and the array's bytes
; (alen) enough: else Illegal function call.
gphdr:  ldx     #3
:       lda     gwb,x
        sta     gwm,x
        dex
        bpl     :-
.repeat 3 - SH
        lsr     gwm+1
        ror     gwm
.endrepeat
        ldx     #2
@ax:    lda     gwm,x           ; none: Illegal function call
        ora     gwm+1,x
        jeq     gpfc
        lda     gwm,x
        bne     :+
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
        sta     u+1
        bcc     gpfc
        ldx     ghm
        ldy     ghm+1
@r:     sec
        lda     u
        sbc     t
        sta     u
        lda     u+1
        sbc     t+1
        sta     u+1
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

; garr — , array: a numeric array's elements, from ap, alen bytes. One
; not there is Illegal function call, a string array Type mismatch.
garr:   jsr     CHKCOM
        jsr     PTRNAM          ; (var.s) the name only
        jsr     find_array      ; (array.s) C=1: LOWTR at its entry
        bcc     gpfc
        lda     var_key
        cmp     #$C0
        bcc     :+
        ldx     #ERR_BADTYPE
        jmp     ERROR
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
        sta     ap+1
        lda     var_key         ; its bytes: an element's times each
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
        inc     ap+1
:       rts
apg:    lda     ap
        eor     #1
        tay
        lda     ap+1
        rts

; ----------------------------------------------------------------------------
; gs_cls — CLS A (screen.s): 0 the text and the whole page drawn on; 1 the
; view; 2 the text alone (screen.s scr_cls); left out ($FF), the view, and
; the text too when no VIEW is set. As GW-BASIC's (measured): the last
; point goes to the view's centre, and the colour of the statement
; running back to the drawing colour; but the picture is cleared to the
; background slot (GW-BASIC: attribute 0, which its COLOR's background
; colours), and CLS 1 and 2 leave the other alone (GW-BASIC's text is in
; its picture).
; ----------------------------------------------------------------------------
gs_cls: cmp     #2
        beq     @txt
        pha
        lda     gv_bg
        jsr     setpat
        pla
        pha
        bne     @view
        ldx     #7              ; 0: the whole page, the view kept
:       lda     gv_cx1,x
        pha
        dex
        bpl     :-
        jsr     clipall
        jsr     @fill
        ldx     #0
:       pla
        sta     gv_cx1,x
        inx
        cpx     #8
        bne     :-
        bra     :+
@view:  jsr     @fill
:       jsr     vcentre
        lda     gv_fg
        sta     gv_c
        pla                     ; 0: the text too; 1: not; none: not
        beq     @txt            ; with a VIEW set
        bpl     @rts
        bit     vset
        bmi     @rts
@txt:   jmp     scr_cls
@fill:  ldx     #7
:       lda     gv_cx1,x
        sta     gv_rx1,x
        dex
        bpl     :-
        jmp     rect
@rts:   rts

gs_end:

; The set's other variables: past its end (gs_end), in its frames but not
; its image (msbasic.s GS1_RUN).
.struct GB
vset    .byte           ; bit 7: a VIEW is set (CLS)
dok     .byte           ; DRAW: not 0 while dfx is the pen's exact place
dflg    .byte           ; bit 7 B, bit 6 N, for the next move
dscl    .byte           ; S: the scale, 1 to 255
dmr     .byte           ; M: $FF to a place, 0 by a move; a direction's
psol    .byte           ; PAINT: bit 7 a tile; bit 6 DRAW's P (no strings merged)
ptlen   .byte           ; the tile's length, its border's pattern, its background
pbord   .byte
pbg     .byte
pbpat   .byte
tpat    .byte           ; the row's tile byte, and its first byte's address
rb      .word
pyl     .word
pnpg    .byte           ; the queue: its pages (from ARYEND), and its room in runs
pcap    .word
qn      .word           ; IN THIS ORDER: the runs in it, its head, its tail
qh      .res  2
qt      .res  2
scnt    .byte           ; the run's count
sd      .byte           ; scan: the way; going on; a run to add
sneed0  .byte
sneed   .byte
; One of these at a time: LINE's and CIRCLE's (CIRCLE draws lines),
; PAINT's tile (PAINT draws no line; DRAW keeps nothing here), or GET's
; and PUT's.
.union
.struct
lsty    .word           ; LINE: the style, turning
lbox    .byte           ; bit 7 B, bit 6 F
ld      .res  4         ; dline: x's steps, then y's
lxs     .byte           ; x's step, 1 or -1
lmaj    .byte           ; the longer axis: 0 x, 2 y
maj     .word           ; its steps, the shorter's, the sum, the pixels left
mn      .word
sum     .word
cnt     .word
ccnt    .byte           ; clip: the tries left; the codes; the coordinates' offsets
oc      .byte
oc2     .byte
ca1     .byte
ca2     .byte
cb1     .byte
ce      .byte
crad    .word           ; CIRCLE: the radius; N, the points an eighth; 2 N
cn      .word
c2n     .word
cst     .word           ; IN THIS ORDER: the start's count and the end's
cen     .word
cplotf  .byte           ; not 0: the points not between are drawn
clinef  .byte           ; bit 0: a line at the start; bit 7: at the end
cdone   .byte           ; the same bits: that line drawn
cbit    .byte
cxy     .byte           ; $FF: the aspect is over 1, x is scaled
casp    .word           ; the aspect, 256ths
cbx     .word           ; X and Y (doubled), the sum
cby     .word
csum    .word
chx     .word           ; IN THIS ORDER: the point, and its scaled values
chy     .word
csx     .word
csy     .word
cpc     .word           ; the place's count
ck      .byte
ce8     .byte
cxo     .byte
cyo     .byte
ct      .word
cm      .word           ; cscale's
cmb     .byte
cr      .res  3
.endstruct
tbuf    .res  64        ; the tile, copied (TILE_MAX)
.struct
gop     .byte           ; GET and PUT: PUT's action; the bits in acc
abits   .byte
acc     .byte
ap      .res  2         ; the array's place (64 KB) and its bytes
alen    .res  2
gwb     .res  2         ; IN THIS ORDER: the header, the width in bits
ghb     .res  2         ; and the height
gwm     .res  2         ; IN THIS ORDER: the width and height less 1;
ghm     .res  2         ; the pixels and rows left
gcx     .res  2
gcy     .res  2
.endstruct
.endunion
.endstruct
lsty                := gs_end + GB::lsty
lbox                := gs_end + GB::lbox
ld                  := gs_end + GB::ld
lxs                 := gs_end + GB::lxs
lmaj                := gs_end + GB::lmaj
maj                 := gs_end + GB::maj
mn                  := gs_end + GB::mn
sum                 := gs_end + GB::sum
cnt                 := gs_end + GB::cnt
ccnt                := gs_end + GB::ccnt
oc                  := gs_end + GB::oc
oc2                 := gs_end + GB::oc2
ca1                 := gs_end + GB::ca1
ca2                 := gs_end + GB::ca2
cb1                 := gs_end + GB::cb1
ce                  := gs_end + GB::ce
crad                := gs_end + GB::crad
cn                  := gs_end + GB::cn
c2n                 := gs_end + GB::c2n
cst                 := gs_end + GB::cst
cen                 := gs_end + GB::cen
cplotf              := gs_end + GB::cplotf
clinef              := gs_end + GB::clinef
cdone               := gs_end + GB::cdone
cbit                := gs_end + GB::cbit
cxy                 := gs_end + GB::cxy
casp                := gs_end + GB::casp
cbx                 := gs_end + GB::cbx
cby                 := gs_end + GB::cby
csum                := gs_end + GB::csum
chx                 := gs_end + GB::chx
chy                 := gs_end + GB::chy
csx                 := gs_end + GB::csx
csy                 := gs_end + GB::csy
cpc                 := gs_end + GB::cpc
ck                  := gs_end + GB::ck
ce8                 := gs_end + GB::ce8
cxo                 := gs_end + GB::cxo
cyo                 := gs_end + GB::cyo
ct                  := gs_end + GB::ct
cm                  := gs_end + GB::cm
cmb                 := gs_end + GB::cmb
cr                  := gs_end + GB::cr
psol                := gs_end + GB::psol
ptlen               := gs_end + GB::ptlen
pbord               := gs_end + GB::pbord
pbg                 := gs_end + GB::pbg
pbpat               := gs_end + GB::pbpat
tpat                := gs_end + GB::tpat
rb                  := gs_end + GB::rb
pyl                 := gs_end + GB::pyl
pnpg                := gs_end + GB::pnpg
pcap                := gs_end + GB::pcap
qn                  := gs_end + GB::qn
qh                  := gs_end + GB::qh
qt                  := gs_end + GB::qt
scnt                := gs_end + GB::scnt
sd                  := gs_end + GB::sd
sneed0              := gs_end + GB::sneed0
sneed               := gs_end + GB::sneed
tbuf                := gs_end + GB::tbuf
vset                := gs_end + GB::vset
dok                 := gs_end + GB::dok
dflg                := gs_end + GB::dflg
dscl                := gs_end + GB::dscl
dmr                 := gs_end + GB::dmr
gop                 := gs_end + GB::gop
abits               := gs_end + GB::abits
acc                 := gs_end + GB::acc
ap                  := gs_end + GB::ap
alen                := gs_end + GB::alen
gwb                 := gs_end + GB::gwb
ghb                 := gs_end + GB::ghb
gwm                 := gs_end + GB::gwm
ghm                 := gs_end + GB::ghm
gcx                 := gs_end + GB::gcx
gcy                 := gs_end + GB::gcy
