.segment CODE

; ----------------------------------------------------------------------------
; CLS, COLOR AND LOCATE: GW-BASIC's screen statements, and PRINT's COLOR(
; and PALETTE(, as escape sequences to the terminal (term.rst), which
; keeps the text's colors and the cursor itself. The text's colors and
; the picture's are apart: the statements COLOR and PALETTE are the
; picture's alone, and PRINT's items the text's alone.
; Each argument is sent as it is read (LOCATE's row and column once
; both are read); one left out sends nothing.
;
; CLS: the screen cleared in the background color (ED 2), the cursor at
; the top left (CUP); PRINT's column 0, CSRLIN's row 1. In a text window
; (VIEW PRINT, gfx.asm), the window alone (DECERA in origin mode), and its
; top left.
; In a graphics mode it is the mode's (gset.asm gs_clsst), then this one.
; COLOR [fg][,bg]: the drawing color and the picture's background, both
; slots of the mode's palette; COLOR alone, the last slot and 0, as a
; new mode has them. The drawing color is DRAW's too, at once (GW-BASIC's
; DRAW keeps the color of the last statement that drew: COLOR 3 alone
; does not reach it). With no graphics mode, an Illegal function call,
; as PSET is. GW-BASIC's third, the border, is a Syntax error.
; PALETTE: a mode's (gset.asm gs_palette), the picture's alone.
; PRINT COLOR([fg][,bg]): the text's color and its background, of the
; terminal's 256 (SGR 38;5;n, 48;5;n); COLOR(), the colors as they
; start: SGR 0, then color 7 on color 0 (SGR 37 and 40), so the
; palette's entries 7 and 0 are the normal text's. PRINT PALETTE(entry, colour): the terminal's
; entry, 0 to 255, gets the RIA colour (OSC 4), see-through when its
; alpha bit is clear; PALETTE(), all of them as they start (OSC 104).
; Both are items of PRINT that print nothing and take no room on the
; line; the "(" follows the word with no space, as TAB('s does.
; LOCATE [row][,[col][,[cursor][,shape]]]: row (VPA) and column (CHA)
; from 1, as GW-BASIC's; cursor 0 hides it, 1 shows it (DECTCEM); shape
; is the terminal's DECSCUSR style, 0 to 6. GW-BASIC's fourth and fifth,
; the cursor's scan lines, do not port: a fifth is a Syntax error. The
; column becomes PRINT's (POSX), so TAB and the commas go on from it, and
; the row CSRLIN's (tty_row). The row and the column are both read before
; either is sent, so one that is wrong moves nothing (GW-BASIC 3.23 does
; the same). In a text window (VIEW PRINT, gfx.asm) they count, as
; GW-BASIC's, from the top left of the text area, not the window's, and
; one outside the window is an Illegal function call; the terminal is in
; origin mode, so they are sent less the window's corner (scr_pos). POSX
; and tty_row count from the window's corner, so POS, TAB and the commas
; count from its left column, and CSRLIN adds its top line (misc2.asm).
; ----------------------------------------------------------------------------
CLS:
        ldx     #GW_CLS         ; CLS [0 to 2] in a graphics mode: the
        lda     g_mode          ; mode's (gset.asm gs_clsst); on the console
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

; col_norm — the text's colors and the terminal's palette as they start
; (t_rst, then OSC 104): gfx.asm g_scr's, for BASIC's start, NEW, LOAD,
; RUN "file", SCREEN alone or 0 and a dialect switch. A, Y changed; X kept.
col_norm:
        ldy     #t_rst
        jsr     scr_out
        lda     #t_104
        jmp     msg_out
; scr_out — ESC [, then message.asm's text Y (t_clr and the others: their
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
; scr_arg — the next argument: C=1 when it is left out (a ",", the end,
; or the ")" of PRINT's COLOR( ), else X = it, 0 to 255 (Illegal function
; call past that), C=0.
scr_carg:
        jsr     CHRGOT
        beq     scr_arg
        cmp     #')'
        beq     scr_arg
        jsr     CHKCOM
scr_arg:
        jsr     CHRGOT
        beq     @none
        cmp     #','
        beq     @none
        cmp     #')'
        beq     @none
        jsr     GETBYT
        clc
        rts
@none:  sec
        rts

COLOR:                          ; (CHRGET's A and flags, from the dispatch)
        php
        lda     g_mode          ; the picture's: with none, an Illegal
        beq     col_fc          ; function call (the stack is ERROR's)
        plp
        bne     col_args
; col_mode — a mode's colors as it starts with them: the last slot on 0
; (a new mode's: gset.asm gs_init).
col_mode:
        ldx     GS_COLS
        dex
        stz     gv_bg
col_fg: stx     gv_fg
        stx     gv_c            ; DRAW's too
        rts
col_args:
        jsr     scr_arg
        bcs     :+
        jsr     col_chk
        jsr     col_fg
:       jsr     scr_carg
        bcs     col_r
        jsr     col_chk
        stx     gv_bg
col_r:  rts
; col_chk — X is a slot of the mode, else an Illegal function call.
col_chk:
        cpx     GS_COLS
        bcc     col_r
col_fc: jmp     IQERR

; pr_color — PRINT's COLOR([fg][,bg]) (print.asm print_dispatch; TXTPTR at
; the word).
pr_color:
        jsr     pr_open
        bne     :+
        ldy     #t_rst          ; COLOR(): the colors as they start
        jsr     scr_out
        bra     pr_close
:       jsr     scr_arg
        bcs     :+
        ldy     #t_fg
        jsr     scr_color
:       jsr     scr_carg
        bcs     pr_close
        ldy     #t_bg
        jsr     scr_color
; pr_close — the ")", then on with the PRINT, as after any item.
pr_close:
        jsr     CHKCLS
        jmp     print_go
; pr_open — the "(" right after the word, as TAB('s; then what follows
; it: Z=1 a ")".
pr_open:
        ldy     #1
        jsr     txt_pk          ; (text.asm: it may be on the next page)
        cmp     #'('
        jne     SYNERR
        jsr     CHRGET
        jsr     CHRGET
        cmp     #')'
        rts
; scr_color — the text's color (Y t_fg) or its background (Y t_bg): X.
; A, X, Y lost.
scr_color:
        jsr     scr_out
        lda     #'m'
        jmp     scr_numc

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
; as LOCATE last set it (scr_cv, scr_cs; CLEARC clears them: events.asm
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

; The escape sequences' texts (t_clr and the others) are message.asm's.
scr_hl: .byte   t_hide, t_show  ; LOCATE's cursor 0 and 1

; pr_pal — PRINT's PALETTE(entry, colour) (print.asm print_dispatch; TXTPTR
; at the word): any of the terminal's 256 colours, sent at once as PRINT
; sends (ESC ]4;n;rgba:rr/gg/bb/a BEL). The colour is the RIA's (vga.rst,
; Colors and Palettes): red in bits 0 to 4, green 6 to 10, blue 11 to 15,
; each sent as its five bits and three zeros below them; bit 5, the
; alpha, as 8 (solid) or 0 (see-through). PALETTE(): all of them as they
; start (OSC 104).
pr_pal: jsr     pr_open
        bne     :+
        lda     #t_104
        jsr     msg_out
        jmp     pr_close
:       jsr     GETBYT          ; the entry
        phx
        jsr     CHKCOM
        jsr     FRMADR          ; (poke.asm) LINNUM
        lda     #t_osc4
        jsr     msg_out
        plx
        lda     #';'
        jsr     scr_numc        ; (LINNUM kept)
        lda     #t_rgba
        jsr     msg_out
        lda     LINNUM          ; red, bits 0 to 4
        asl     a
        asl     a
        asl     a
        jsr     @hex
        lda     LINNUM+1        ; green, bits 6 to 10: LINNUM right by 3,
        ldx     #3              ; so the alpha is its bit 2
:       lsr     a
        ror     LINNUM
        dex
        bne     :-
        jsr     @byte
        lda     LINNUM+1        ; blue, bits 11 up
        jsr     @hex8
        lda     LINNUM          ; the alpha: 8 or 0
        and     #$04
        asl     a
        ora     #'0'
        jsr     OUTDO
        lda     #$07
        jsr     OUTDO
        jmp     pr_close
@byte:  lda     LINNUM
@hex8:  and     #$F8
@hex:   pha                     ; two hex digits, then a "/"
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     @dig
        pla
        and     #$0F
        jsr     @dig
        lda     #'/'
        jmp     OUTDO
@dig:   cmp     #10
        bcc     :+
        adc     #6
:       adc     #'0'
        jmp     OUTDO
.segment CODE
