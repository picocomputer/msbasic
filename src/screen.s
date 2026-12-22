.segment "CODE"

; ----------------------------------------------------------------------------
; CLS, COLOR, PALETTE AND LOCATE: GW-BASIC's screen statements, as escape
; sequences to the terminal (term.rst), which keeps the colors and the cursor
; itself. COLOR and PALETTE are the picture's and the text's in one.
; Each argument is sent as it is read (LOCATE's row and column once
; both are read); one left out sends nothing.
;
; CLS: the screen cleared in the background color (ED 2), the cursor at
; the top left (CUP); PRINT's column 0, CSRLIN's row 1. In a text window
; (VIEW PRINT, gfx.s), the window alone (DECERA in origin mode), and its
; top left.
; In a graphics mode it is the mode's (gset.s gs_clsst), then this one.
; COLOR [fg][,bg]: the text's color and its background, of the terminal's
; 256 (SGR 38;5;n, 48;5;n); COLOR alone, SGR 0. In a graphics mode, the
; drawing color and the picture's background too, both slots of the mode's
; palette; COLOR alone, the last slot and 0. GW-BASIC's third, the border,
; is a Syntax error. Which colors are solid and which show the picture
; behind the text is the palette's: its alpha bits.
; PALETTE: a mode's is gset.s's (gs_palette), which changes the picture at
; once and the terminal a little later, with no wait; the console's is
; ov_palst, below.
; LOCATE [row][,[col][,[cursor][,shape]]]: row (VPA) and column (CHA)
; from 1, as GW-BASIC's; cursor 0 hides it, 1 shows it (DECTCEM); shape
; is the terminal's DECSCUSR style, 0 to 6. GW-BASIC's fourth and fifth,
; the cursor's scan lines, do not port: a fifth is a Syntax error. The
; column becomes PRINT's (POSX), so TAB and the commas go on from it, and
; the row CSRLIN's (tty_row). The row and the column are both read before
; either is sent, so one that is wrong moves nothing (GW-BASIC 3.23 does
; the same). In a text window (VIEW PRINT, gfx.s) they count, as
; GW-BASIC's, from the top left of the text area, not the window's, and
; one outside the window is an Illegal function call; the terminal is in
; origin mode, so they are sent less the window's corner (scr_pos). POSX
; and tty_row count from the window's corner, so POS, TAB and the commas
; count from its left column, and CSRLIN adds its top line (misc2.s).
; ----------------------------------------------------------------------------
CLS:
        ldx     #GW_CLS         ; CLS [0 to 2] in a graphics mode: the
        lda     g_mode          ; mode's (gset.s gs_clsst); on the console
        jne     g_jw            ; as ever
scr_cls:
        ldy     #t_clr
        lda     vp_on           ; in a text window (VIEW PRINT): the
        beq     :+              ; window only, as GW-BASIC's
        ldy     #t_clrw
:       jsr     scr_out
scr_hm: stz     POSX
        stz     tty_row
        stz     tty_wrap
scr_rts:
        rts

; col_norm — the terminal's colors as it starts with them: SGR 0, and
; its palette (OSC 104). SCREEN's, and every way back to the console
; (gfx.s g_off). What a mode's PALETTE had still to send is dropped, and
; its worker's code can go: ISCNTC calls it no more. As scr_out.
col_norm:
        lda     #IRQ_PAL
        trb     irq_flags
        ldy     #t_nrm
; scr_out — ESC [, then message.s's text Y (t_clr and the others: their
; offsets from msgs, for msg_out). A changed; X and Y kept.
scr_out:
        jsr     scr_csi
        tya
        jmp     msg_out
; scr_csi — ESC [. A changed; X and Y kept.
scr_csi:
        lda     #$1B
        jsr     OUTDO
        lda     #'['
        jmp     OUTDO
; scr_cnum — ESC [, the number X in decimal, then A; scr_numc, the
; same without the ESC [. A, X and Y lost.
scr_cnum:
        pha
        jsr     scr_csi
        pla
scr_numc:
        pha
        lda     #0
        jsr     LINPRTNS
        pla
        jmp     OUTDO

; scr_carg — past the "," before the next argument, if there is one,
; then scr_arg.
; scr_arg — the next argument: C=1 when it is left out (a "," or the end),
; else X = it, 0 to 255 (Illegal function call past that), C=0.
scr_carg:
        jsr     CHRGOT
        beq     scr_arg
        jsr     CHKCOM
scr_arg:
        jsr     CHRGOT
        beq     @none
        cmp     #','
        beq     @none
        jsr     GETBYT
        clc
        rts
@none:  sec
        rts

COLOR:                          ; (CHRGET's A and flags, from the dispatch)
        bne     col_args
        ldy     #t_rst          ; COLOR alone: SGR 0
        jsr     scr_out
        lda     g_mode
        beq     scr_rts
; col_mode — a mode's colors as it starts with them: the last slot on 0
; (a new mode's: gset.s gs_init).
col_mode:
        ldx     GS_COLS
        dex
        ldy     #t_fg
        jsr     col_set
        ldx     #0
        bra     col_b
col_args:
        jsr     scr_arg
        bcs     :+
        ldy     #t_fg
        jsr     col_set
:       jsr     scr_carg
        bcs     scr_rts
col_b:  ldy     #t_bg
; col_set — the color X, the drawing color and the text's (Y t_fg) or the
; background (Y t_bg), on into scr_color. In a mode, one past the last
; slot is an Illegal function call.
col_set:
        lda     g_mode
        beq     scr_color
        cpx     GS_COLS
        bcs     scr_fc2
        txa
        sta     gv_fg-t_fg,y
; scr_color — the text's color (Y t_fg) or its background (Y t_bg): X.
scr_color:
        jsr     scr_out
        lda     #'m'
        bra     scr_numc

LOCATE:
        jsr     scr_arg         ; row
        ldy     #1
        jsr     scr_pos
        php
        phx
        jsr     scr_carg        ; column
        ldy     #0
        jsr     scr_pos
        bcs     :+
        lda     #'G'            ; CHA, ESC [ col G
        jsr     scr_rc
        sta     POSX            ; PRINT's column
:       plx
        plp
        bcs     :+
        lda     #'d'            ; VPA, ESC [ row d
        ldy     #1
        jsr     scr_rc
        sta     tty_row         ; CSRLIN's row
:       jsr     scr_carg         ; cursor: 0 hides it, 1 shows it
        bcs     :+
        cpx     #2
        bcs     scr_fc2
        txa                     ; the program's cursor: 1 hidden
        eor     #1
        sta     scr_cv
        sta     scr_tv          ; and the terminal's
        jsr     scr_vis
:       jsr     scr_carg         ; shape: 0 to 6, DECSCUSR (ESC [ n SP q)
        bcs     scr_prt
        cpx     #7
        bcs     scr_fc2
        stx     scr_cs          ; the program's shape
        stx     scr_ts          ; and the terminal's
scr_shp:
        lda     #' '
        jsr     scr_cnum
        lda     #'q'
        jmp     OUTDO
scr_fc2:
        jmp     IQERR
; scr_vis — DECTCEM, ESC [ ?25 l (X 0, hidden) or h (X 1). A, X, Y lost.
scr_vis:
        ldy     scr_hl,x
        jmp     scr_out
; scr_edit — the prompt's line editor: the cursor shown, in the
; terminal's own shape (0), sent when the terminal has another (scr_tv,
; scr_ts: what was last sent, which CLEARC leaves alone, so a CHAIN or a
; CLEAR after LOCATE ,,0 still gets it back). scr_prog — the program's,
; as LOCATE last set it (scr_cv, scr_cs; CLEARC clears them: events.s
; ev_init), before a line typed at the prompt runs, sent when the
; terminal's differs. A, X, Y lost.
scr_edit:
        lda     scr_tv
        ora     scr_ts
        beq     scr_prt
        stz     scr_tv
        stz     scr_ts
        ldx     #1
        jsr     scr_vis
        ldx     #0
        bra     scr_shp
scr_prog:
        lda     scr_cv
        cmp     scr_tv
        bne     :+
        lda     scr_cs
        cmp     scr_ts
        beq     scr_prt
:       lda     scr_cv
        sta     scr_tv
        eor     #1
        tax
        jsr     scr_vis
        ldx     scr_cs
        stx     scr_ts
        bra     scr_shp
; scr_pos — LOCATE's row (Y 1) or column (Y 0) as scr_arg gave it, C=1
; left out, else X: 0 is an Illegal function call. In a text window
; (vp_on), so is one outside it, and X becomes the terminal's, from the
; window's corner (origin mode). C kept.
scr_pos:
        bcs     scr_prt
        lda     vp_on
        beq     @all
        txa
        sec
        sbc     vp_l,y          ; vp_t with Y 1
        cmp     tty_width,y     ; the window's width or height (one
        bcs     scr_fc          ; before vp_l wraps past it: vp_r<256)
        tax
        inx
@all:   txa
        beq     scr_fc          ; (C=0 still)
scr_prt: rts
; scr_rc — ESC [, the row or column X (1 up), then A; then A = X less
; 1, at most the last of tty_width (Y 0) or tty_height (Y 1): the cursor
; placed, no wrap is pending.
scr_rc: phx
        phy
        jsr     scr_cnum
        ply
        plx
        dex
        txa
        cmp     tty_width,y
        bcc     :+
        lda     tty_width,y
        dec     a
:       stz     tty_wrap
        rts
scr_fc: jmp     IQERR

; The escape sequences' texts (t_clr and the others) are message.s's.
scr_hl: .byte   t_hide, t_show  ; LOCATE's cursor 0 and 1

; PALETTE entry, colour with no graphics mode (gfx.s g_con; an overlay,
; overlay.s): any of the terminal's 256 colours, sent at once as PRINT
; sends, with a wait for the terminal when it is full (ESC ]4;n;#rrggbb
; BEL). Nothing of it is kept. The console is the lowest plane, where a
; colour shows with or without its alpha bit, so none is sent. PALETTE
; alone: all of them as they start (OSC 104).
.segment "OVB"
ov_palst:
        bne     :+
        lda     #t_104
        jmp     msg_out
:       jsr     GETBYT          ; the entry
        phx
        jsr     CHKCOM
        jsr     FRMADR          ; (poke.s) LINNUM
        lda     #t_osc4
        jsr     msg_out
        plx
        lda     #';'
        jsr     scr_numc        ; (LINNUM kept)
        lda     #'#'
        jsr     OUTDO
        lda     LINNUM          ; red, bits 0 to 4
        asl     a
        asl     a
        asl     a
        jsr     @hex
        lda     LINNUM+1        ; green, bits 6 to 10
        ldx     #3
:       lsr     a
        ror     LINNUM
        dex
        bne     :-
        lda     LINNUM
        and     #$F8
        jsr     @hex
        lda     LINNUM+1        ; blue, bits 11 up
        and     #$F8
        jsr     @hex
        lda     #$07
        jmp     OUTDO
@hex:   pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     :+
        pla
        and     #$0F
:       cmp     #10
        bcc     :+
        adc     #6
:       adc     #'0'
        jmp     OUTDO
.segment "CODE"
