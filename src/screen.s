.segment "CODE"

; ----------------------------------------------------------------------------
; CLS, COLOR AND LOCATE: GW-BASIC's screen statements, as escape sequences
; to the terminal (term.rst), which keeps the colors and the cursor itself.
; Each argument is sent as it is read; one left out sends nothing.
;
; CLS: the screen cleared in the background color (ED 2), the cursor at
; the top left (CUP); PRINT's column 0, CSRLIN's row 1.
; COLOR [fg][,bg]: the terminal's 256 colors (SGR 38;5;n, 48;5;n); COLOR
; alone, SGR 0. GW-BASIC's third argument, the border, is a Syntax error.
; LOCATE [row][,[col][,[cursor][,shape]]]: row (VPA) and column (CHA)
; from 1, as GW-BASIC's; cursor 0 hides it, 1 shows it (DECTCEM); shape
; is the terminal's DECSCUSR style, 0 to 6. GW-BASIC's fourth and fifth,
; the cursor's scan lines, do not port: a fifth is a Syntax error. The
; column becomes PRINT's (POSX), so TAB and the commas go on from it, and
; the row CSRLIN's (tty_row).
; ----------------------------------------------------------------------------
COLOR:
        jsr     CHRGOT
        bne     :+
.if GRAPHICS
        lda     #$FF            ; (gfx.s: the drawing colours' defaults)
        jsr     g_col
.endif
        ldx     #t_rst          ; COLOR alone: SGR 0
        bra     scr_out
:       jsr     scr_arg
        bcs     :+
.if GRAPHICS
        lda     #0              ; (the drawing colour too)
        jsr     g_col
.endif
        ldy     #'3'
        jsr     scr_color
:       jsr     scr_comma
        jsr     scr_arg
        bcs     scr_rts
.if GRAPHICS
        lda     #1              ; in a graphics mode the drawing
        ldy     g_mode          ; background, and not the terminal's
        jne     GS_COLOR        ; (its cells would hide the picture)
.endif
        ldy     #'4'
; scr_color — ESC [, Y (3 or 4), 8;5;, the color X, m.
scr_color:
        jsr     scr_csi
        tya
        jsr     OUTDO
        phx
        ldx     #t_85
        jsr     scr_txt_x
        plx
        jsr     scr_dec
        lda     #'m'
        jmp     OUTDO

CLS:
.if GRAPHICS
        lda     g_mode          ; CLS [0 to 2] in a graphics mode: the
        beq     scr_cls         ; set's (gset.s gs_cls); on the console
        ldx     #$FF            ; as ever
        jsr     CHRGOT
        beq     :+
        jsr     GETBYT
        cpx     #3
        jcs     scr_fc
:       txa
        jmp     GS_CLS
scr_cls:
.endif
        ldx     #t_clr
        jsr     scr_out
        stz     POSX
        stz     tty_row
        stz     tty_wrap
scr_rts:
        rts

; scr_out — ESC [, then the text at scr_txt+X up to its 0; scr_txt_x, the
; text alone. Y kept.
scr_out:
        jsr     scr_csi
scr_txt_x:
        lda     scr_txt,x
        beq     scr_rts
        jsr     OUTDO
        inx
        bra     scr_txt_x
; scr_csi — ESC [. A changed; X and Y kept.
scr_csi:
        lda     #$1B
        jsr     OUTDO
        lda     #'['
        jmp     OUTDO
; scr_dec — the number X in decimal. A, X and Y lost.
scr_dec:
        lda     #0
        jmp     LINPRTNS

; scr_arg — the next argument: C=1 when it is left out (a "," or the end),
; else X = it, 0 to 255 (Illegal function call past that), C=0.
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
; scr_comma — past the "," before the next argument, if there is one.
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
:       jsr     scr_comma
        jsr     scr_arg         ; column: CHA, ESC [ col G
        bcs     :+
        lda     #'G'
        ldy     #0              ; PRINT's column (POSX)
        jsr     scr_rc
        sta     POSX
:       jsr     scr_comma
        jsr     scr_arg         ; cursor: 0 hides it, 1 shows it
        bcs     :+
        cpx     #2
        bcs     scr_fc
        txa
        ldx     #t_hide
        lsr     a
        bcc     @cur
        ldx     #t_show
@cur:   jsr     scr_out
:       jsr     scr_comma
        jsr     scr_arg         ; shape: 0 to 6, DECSCUSR (ESC [ n SP q)
        bcs     scr_rts
        cpx     #7
        bcs     scr_fc
        jsr     scr_csi
        jsr     scr_dec
        lda     #' '
        jsr     OUTDO
        lda     #'q'
        jmp     OUTDO
; scr_rc — ESC [, the row or column X (1 up), then A; then A = X less
; 1, at most the last of tty_width (Y 0) or tty_height (Y 1): the cursor
; placed, no wrap is pending.
scr_rc: cpx     #0
        beq     scr_fc
        phx
        phy
        pha
        jsr     scr_csi
        jsr     scr_dec
        pla
        jsr     OUTDO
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

scr_txt:
t_clr = * - scr_txt
        .byte   "2J", $1B, "[H", 0
t_rst = * - scr_txt
        .byte   "0m", 0
t_show = * - scr_txt
        .byte   "?25h", 0
t_hide = * - scr_txt
        .byte   "?25l", 0
t_85 = * - scr_txt
        .byte   "8;5;", 0
