.segment "CODE"

; ----------------------------------------------------------------------------
; CLS, COLOR AND LOCATE: GW-BASIC's screen statements, as escape sequences
; to the terminal (term.rst), which keeps the colors and the cursor itself.
; Each argument is sent as it is read; one left out sends nothing.
;
; CLS: the screen cleared in the background color (ED 2), the cursor at
; the top left (CUP); PRINT's column 0, CSRLIN's row 1. In a text window
; (VIEW PRINT, gfx.s), the window alone (DECERA in origin mode), and its
; top left.
; COLOR [fg][,bg]: the terminal's 256 colors (SGR 38;5;n, 48;5;n); COLOR
; alone, SGR 0. GW-BASIC's third argument, the border, is a Syntax error.
; LOCATE [row][,[col][,[cursor][,shape]]]: row (VPA) and column (CHA)
; from 1, as GW-BASIC's; cursor 0 hides it, 1 shows it (DECTCEM); shape
; is the terminal's DECSCUSR style, 0 to 6. GW-BASIC's fourth and fifth,
; the cursor's scan lines, do not port: a fifth is a Syntax error. The
; column becomes PRINT's (POSX), so TAB and the commas go on from it, and
; the row CSRLIN's (tty_row). In a text window (VIEW PRINT, gfx.s) the
; terminal is in origin mode, so the row and the column count from the
; window's corner and stop at its edges, as CSRLIN and POS count: a
; LOCATE past the window's edge stops there. PROVISIONAL: GW-BASIC 3.23
; counts LOCATE's and CSRLIN's line on the whole screen, and a LOCATE
; outside the window is an Illegal function call there; the owner
; decides.
; ----------------------------------------------------------------------------
COLOR:                          ; (CHRGET's A and flags, from the dispatch)
        bne     :+
        lda     #$FF            ; (gfx.s: the drawing colours' defaults)
        jsr     g_col
        ldx     #t_rst          ; COLOR alone: SGR 0
        bra     scr_out
:       jsr     scr_arg
        bcs     :+
        lda     #0              ; (the drawing colour too)
        jsr     g_col
        ldy     #'3'
        jsr     scr_color
:       jsr     scr_carg
        bcs     scr_rts
        lda     #1              ; in a graphics mode the drawing
        ldy     g_mode          ; background, and not the terminal's
        jne     GS_COLOR        ; (its cells would hide the picture)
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
; scr_comma — past the "," before the next argument, if there is one
; (gfx.s SCREEN).
scr_comma:
        jsr     CHRGOT
        beq     scr_rts
        jmp     CHKCOM

LOCATE:
        jsr     scr_arg         ; row: VPA, ESC [ row d
        bcs     :+
        lda     #'d'
        ldy     #1              ; CSRLIN's row (tty_row)
        jsr     scr_rc
        sta     tty_row
:       jsr     scr_carg         ; column: CHA, ESC [ col G
        bcs     :+
        lda     #'G'
        ldy     #0              ; PRINT's column (POSX)
        jsr     scr_rc
        sta     POSX
:       jsr     scr_carg         ; cursor: 0 hides it, 1 shows it
        bcs     :+
        cpx     #2
        bcs     scr_fc
        lda     scr_hl,x        ; DECTCEM: ESC [ ?25 l, or h
        pha
        ldx     #t_cur
        jsr     scr_out
        pla
        jsr     OUTDO
:       jsr     scr_carg         ; shape: 0 to 6, DECSCUSR (ESC [ n SP q)
        bcs     scr_rts
        cpx     #7
        bcs     scr_fc
        lda     #' '
        jsr     scr_cnum
        lda     #'q'
        jmp     OUTDO
; scr_rc — ESC [, the row or column X (1 up), then A; then A = X less
; 1, at most the last of tty_width (Y 0) or tty_height (Y 1): the cursor
; placed, no wrap is pending.
scr_rc: cpx     #0
        beq     scr_fc
        phx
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
