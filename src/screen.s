.segment "CODE"

; ----------------------------------------------------------------------------
; CLS, TCOLOR AND LOCATE: GW-BASIC's screen statements, as escape sequences
; to the terminal (term.rst), which keeps the colors and the cursor itself.
; COLOR is the picture's (gset.s gs_color) and the text's TCOLOR, so a line
; means one thing whatever the mode.
; Each argument is sent as it is read (LOCATE's row and column once
; both are read); one left out sends nothing.
;
; CLS: the screen cleared in the background color (ED 2), the cursor at
; the top left (CUP); PRINT's column 0, CSRLIN's row 1. In a text window
; (VIEW PRINT, gfx.s), the window alone (DECERA in origin mode), and its
; top left.
; TCOLOR [fg][,bg]: the terminal's 256 colors (SGR 38;5;n, 48;5;n);
; TCOLOR alone, SGR 0. A third argument is a Syntax error.
; COLOR [fg][,bg]: the drawing colour and the background of a graphics
; mode, slots of its palette; COLOR alone, the last slot and 0. With no
; mode, Illegal function call. GW-BASIC's third, the border, is a Syntax
; error.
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
COLOR:                          ; (CHRGET's A and flags, from the dispatch)
        bne     :+
        lda     #$FF            ; COLOR alone: the defaults
        jmp     g_col
:       jsr     scr_arg
        bcs     :+
        lda     #0              ; the drawing colour
        jsr     g_col
:       jsr     scr_carg
        bcs     scr_rts
        lda     #1              ; the background
        jmp     g_col

TCOLOR:                         ; (CHRGET's A and flags, from the dispatch)
        bne     :+
        ldx     #t_rst          ; TCOLOR alone: SGR 0
        bra     scr_out
:       jsr     scr_arg
        bcs     :+
        ldy     #'3'
        jsr     scr_color
:       jsr     scr_carg
        bcs     scr_rts
        ldy     #'4'
; scr_color — ESC [, Y (3 or 4), 8;5;, the color X, m.
scr_color:
        jsr     scr_csi
        tya
        jsr     OUTDO
        phx
        lda     #t_85
        jsr     msg_out
        plx
        lda     #'m'
        bra     scr_numc

CLS:
        ldx     #GW_CLS         ; CLS [0 to 2] in a graphics mode: the
        lda     g_mode          ; mode's (gset.s gs_clsst); on the console
        jne     g_jw            ; as ever
scr_cls:
        ldx     #t_clr
        lda     vp_on           ; in a text window (VIEW PRINT): the
        beq     :+              ; window only, as GW-BASIC's
        ldx     #t_clrw
:       jsr     scr_out
scr_hm: stz     POSX
        stz     tty_row
        stz     tty_wrap
scr_rts:
        rts

; scr_out — ESC [, then message.s's text X (t_clr and the others: their
; offsets from msgs, for msg_out). A, X and Y lost.
scr_out:
        jsr     scr_csi
        txa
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
        lda     scr_hl,x
        pha
        ldx     #t_cur
        jsr     scr_out
        pla
        jmp     OUTDO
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

; The escape sequences' texts (t_clr, t_rst, t_cur, t_85) are
; message.s's.
scr_hl: .byte   "lh"            ; LOCATE's cursor 0 and 1, after t_cur
