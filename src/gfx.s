; ----------------------------------------------------------------------------
; THE SCREEN, G builds only (GRAPHICS): SCREEN, PALETTE, PCOPY, PSET,
; PRESET, VIEW, WINDOW, LINE, CIRCLE, PAINT, DRAW, graphics GET and PUT,
; and the functions POINT and PMAP; CLS's and COLOR's graphics part
; (screen.s); and the macro reader DRAW's strings are read with, which
; PLAY is to share (mc_go, at the end). Here is what reads the statements
; and what must stay; the drawing itself is in a drawing set (gset.s),
; one for each depth.
;
; INIT puts the three sets in XRAM (XR_SETS: 1, 2 and 4 bits a pixel, one
; after the other). SCREEN with a mode takes the page cache's first
; frames, as many as its depth's set fills (gs_frames), and copies the
; set to GS_BASE, the first of them, where it runs. Every set has its
; variables first, then the same jump table (defines.s GS_INIT up), so
; the code here calls the set and reads its variables at fixed
; addresses; the variables are not in the set's image. A bare SCREEN, RUN, NEW and LOAD give the frames back
; (g_off); STOP, Ctrl-C and an error keep them, for CONT; CHAIN keeps
; them, as it keeps the files. A program that never draws loses none.
;
; Every statement here but SCREEN is Illegal function call on the
; console (g_need), as GW-BASIC's are in SCREEN 0. GW-BASIC's rules are
; kept where it has one (checked against GW-BASIC 3.23 in SCREEN 1, 320
; by 200 at 2 bits, which is SCREEN 5,,2 here): a colour past the last
; slot is the last slot in PSET and PRESET, but Illegal function call in
; VIEW; VIEW and WINDOW put the last point at the view's centre; a
; coordinate is rounded as each dialect rounds (AYINT).
;
; It lives in HEADER, below the interpreter, as tick.s does.
; ----------------------------------------------------------------------------

.segment "HEADER"

.assert GS_BASE = FRAMES, error, "the drawing set runs in the page cache's first frame"

; Each mode's (1 to 6, the RIA's canvases) way: bit 7 640 wide (1 bit a
; pixel, one page); bit 6 it fills the screen, so no console 1.
g_modes:
        .byte   $40, $00, $C0, $80, $00, $80

; Each depth's set: its frames, and its XRAM address (gset.s, msbasic.s).
gs_frames:
        .byte   (GS1_RUN + 255) / 256, (GS2_RUN + 255) / 256, (GS4_RUN + 255) / 256
; Its XRAM address less its variables' bytes, which are not in its image:
; g_take copies whole pages to GS_BASE, so its code lands at GS_JT.
gs_xlo: .byte   <(XR_SET1 - GS_VARS), <(XR_SET2 - GS_VARS), <(XR_SET4 - GS_VARS)
gs_xhi: .byte   >(XR_SET1 - GS_VARS), >(XR_SET2 - GS_VARS), >(XR_SET4 - GS_VARS)

; ----------------------------------------------------------------------------
; g_off — back to the console (SCREEN alone, RUN, NEW, LOAD): the set's
; frames go back to the cache, and the console canvas is selected.
; g_con0 — the console canvas only (and the prompt's, g_prompt).
; ----------------------------------------------------------------------------
g_off:  lda     g_mode
        beq     g_rts
        stz     g_mode
        stz     g_hide
        lda     #FR_FIRST
        sta     pg_lo
g_con0: lda     #0              ; xreg $1:0:00 (vga.rst, Canvas Types): 0
        jsr     xr_head
        lda     #0
        tax
        jsr     xw
        lda     #RIA_OP_XREG
        jsr     o6_call
        bra     tty_size

; xr_head — an xreg call's start (api.rst, XREG): device 1, the VGA;
; channel 0; register A. xw — a value for it: A high, X low. A and X
; kept.
xr_head:
        ldx     #1
        stx     RIA_XSTACK
        stz     RIA_XSTACK
        sta     RIA_XSTACK
        rts
xw:     sta     RIA_XSTACK
        stx     RIA_XSTACK
        rts

; g_prompt — back at the prompt (program.s RESTART): with console 2, or
; mode 5 under console 1 (a 5-row strip holds no 254-character line),
; the console canvas shows in place of the graphics till CONT (g_cont).
g_prompt:
        lda     g_mode
        beq     g_rts
        ldx     g_hide
        bne     g_rts
        ldx     gv_con
        cpx     #2
        beq     :+
        dex
        bne     g_rts
        cmp     #5
        bne     g_rts
:       inc     g_hide
        bra     g_con0

; g_cont — CONT (typed.s): the graphics the prompt hid are shown again.
g_cont: lda     g_hide
        beq     g_rts
        jmp     GS_REDO

; tty_size — the terminal's width and height into tty_width and
; tty_height (init.s; again after every change of the screen), and
; CSRLIN's row kept on the screen.
tty_size:
        TTY_SIZE
        lda     tty_height
        cmp     tty_row
        beq     :+
        bcs     g_rts
:       dec     a
        sta     tty_row
g_rts:  rts

; ----------------------------------------------------------------------------
; PALETTE slot, colour: the slot (0 to the last of the depth) gets the
; RIA colour (0 to 65535: vga.rst, Colors and Palettes; less than 0
; counts back from 65536, as POKE's address). PALETTE alone: the
; depth's defaults (gset.s).
; ----------------------------------------------------------------------------
PALETTE:
        jsr     g_need
        jsr     CHRGOT
        jeq     GS_PAL
        jsr     GETBYT          ; the slot
        cpx     gv_max
        beq     :+
        bcs     g_fc
:       phx
        jsr     CHKCOM
        jsr     FRMADR          ; (poke.s) LINNUM
        plx
        jmp     GS_PSLOT

; ----------------------------------------------------------------------------
; LINE (its graphics form: file.s LINE), CIRCLE and PAINT: the set reads
; their arguments and draws.
; ----------------------------------------------------------------------------
g_line: jsr     g_need
        jmp     GS_LINE
CIRCLE: jsr     g_need
        jmp     GS_CIRCLE
PAINT:  jsr     g_need
        jmp     GS_PAINT
DRAW:   jsr     g_need
        jmp     GS_DRAW

; g_gp — GET's and PUT's graphics form (file.s, rnd_put bit 7 set for
; PUT): a "(" or STEP next, as GW-BASIC tells them apart (GWSTS.ASM);
; then it does not come back. Else back to the file's form.
g_gp:   cmp     #'('
        beq     :+
        cmp     #TOKEN_STEP
        bne     g_rts
:       pla
        pla
        jsr     g_need
        jmp     GS_GETPUT

; g_col — COLOR's (screen.s) in a graphics mode: colour X, A 0 the
; drawing colour, 1 the background, $FF both back to the defaults (the
; set clamps the colour to the last slot). A and X kept.
g_col:  ldy     g_mode
        beq     g_rts
        jmp     GS_COLOR


; g_need — Illegal function call on the console: no mode, no set.
g_need: lda     g_mode
        bne     g_rts
g_fc:   jmp     IQERR

; ----------------------------------------------------------------------------
; SCREEN mode, console, bits, apage, vpage. Mode and bits come together:
; both pick a new canvas and depth (the depth's set, its palette's
; defaults, the view, no window, the last point at the centre) and clear
; every page; or neither, to change the console or the pages of the mode
; there is, without clearing. A console left out is 0 with a mode, else
; kept; an apage left out is 0 with a mode, else kept; a vpage left out
; is the apage when one is given, else 0 with a mode, else kept. SCREEN
; alone goes back to the console. Everything is checked before anything
; changes. With the console as it was, only the shown page changes, and
; between frames (gset.s gs_show).
; ----------------------------------------------------------------------------
SCREEN:
        jeq     g_off           ; alone: the console
        ldy     #0
@arg:   phy
        jsr     scr_arg         ; (screen.s) X, or C=1 left out
        ply
        lda     #$FF
        bcs     :+
        txa
:       sta     sc_v,y
        phy
        jsr     scr_comma
        ply
        iny
        cpy     #5
        bne     @arg
        lda     sc_v+4          ; the vpage left out: the apage, when
        cmp     #$FF            ; that is given
        bne     :+
        lda     sc_v+3
        sta     sc_v+4
:       ldx     sc_v            ; the mode
        lda     sc_v+2          ; the bits
        cpx     #$FF
        bne     @new
        cmp     #$FF            ; bits with no mode
        bne     g_fc
        jsr     g_need          ; neither: the mode there is, and what
        ldx     #4              ; is left out is kept (sc_v and gv_mode
:       lda     sc_v,x          ; up are in the same order)
        cmp     #$FF
        bne     :+
        lda     gv_mode,x
        sta     sc_v,x
:       dex
        bpl     :--
        clc
        bra     @chk
@new:   dex                     ; mode 1 to 6
        cpx     #6
        bcs     g_fc
        cmp     #1              ; 1, 2 or 4 bits: depth 0, 1, 2
        beq     :+
        cmp     #2
        beq     :+
        cmp     #4
        bne     g_fc
:       lsr     a
        sta     sc_v+2
        beq     :+
        ldy     g_modes,x       ; 640 wide: 1 bit only
        bmi     g_fc
:       ldx     #4              ; the console and the pages left out: 0
:       lda     sc_v,x
        cmp     #$FF
        bne     :+
        stz     sc_v,x
:       dex
        bpl     :--
        sec
@chk:   php                     ; C: a new mode
        ldx     sc_v
        lda     sc_v+1          ; the console: 0 to 2; 1 only below a
        cmp     #3              ; picture that leaves room
        bcs     @to_g_fc
        lsr     a
        bcc     :+
        bit     g_modes-1,x
        bvc     @past_g_fc
@to_g_fc:
        jmp     g_fc
@past_g_fc:
:       lda     #1              ; the pages: one 640 wide, else 4 at 1
        ldy     g_modes-1,x     ; bit, 2 at 2, 1 at 4
        bmi     :++
        lda     #4
        ldy     sc_v+2
        beq     :++
:       lsr     a
        dey
        bne     :-
:       cmp     sc_v+3
        bcc     @to_g_fc
        beq     @to_g_fc
        cmp     sc_v+4
        bcc     @to_g_fc
        beq     @to_g_fc
        plp
        bcc     :+
        lda     sc_v+2
        jsr     g_take
        lda     sc_v
        sta     g_mode
        jsr     GS_INIT
        sec                     ; (a new mode)
:       jmp     GS_SHOW

; ----------------------------------------------------------------------------
; g_take — the set of depth A (0, 1, 2) in the page cache's first frames,
; its code at GS_JT: whole pages from GS_BASE, the XRAM before the set
; landing where its variables go (gset.s gs_init sets each one it reads
; before it reads it). Nothing is done when it is in already. Its
; frames are emptied (a page whose slot is stale is written first) and
; taken from the clock (pg_lo); CHRGET's page, if one was there, is
; brought back into another (txt_pg). Out of memory, with nothing
; changed, when fewer than 8 frames would be left to the cache.
; ----------------------------------------------------------------------------
g_take: ldx     g_mode
        beq     :+
        cmp     g_depth
        jeq     g_rts
:       tax
        lda     gs_frames,x
        clc
        adc     #FR_FIRST
        sta     @lim+1
        adc     #8
        bcs     :+
        cmp     pg_hi
        bcc     :++
        beq     :++
:       ldx     #ERR_MEMFULL
        jmp     ERROR
:       stx     g_depth
        ldx     #FR_FIRST
@fr:    ldy     FR2PG,x         ; the frame's page, if it has one
        cpy     #2
        bcc     @nx
        phx
        phy
        txa
        plx
        jsr     pg_drop         ; (paging.s: page X leaves frame A)
        plx
@nx:    inx
@lim:   cpx     #$FF            ; (the first frame left to the cache)
        bne     @fr
        stx     pg_lo
        stx     pg_hand
        ldy     TXTPG           ; CHRGET's page, back in a frame
        jsr     txt_pg
        ldx     g_depth         ; the set, from XRAM
        lda     gs_xlo,x
        ldy     gs_xhi,x
        jsr     xr_at
        lda     #>GS_BASE
        sta     @to+2
        lda     gs_frames,x
        tax
@pg:    ldy     #0
:       lda     RIA_RW0
@to:    sta     GS_BASE,y       ; (the page, set above)
        iny
        bne     :-
        inc     @to+2
        dex
        bne     @pg
        rts

; xr_at — portal 0 at XRAM A (low), Y (high), a step of 1. A, X kept.
xr_at:  sta     RIA_ADDR0
        sty     RIA_ADDR0+1
        ldy     #1
        sty     RIA_STEP0
        rts

; ----------------------------------------------------------------------------
; PCOPY src, dst: a page copied over another.
; ----------------------------------------------------------------------------
PCOPY:
        jsr     g_need
        jsr     GETBYT
        phx
        jsr     COMBYTE
        txa
        tay
        plx
        jmp     GS_PCOPY        ; (the set checks the pages)

; ----------------------------------------------------------------------------
; PSET [STEP](x, y)[, colour]; PRESET the same, the background by
; default. The point becomes the last point as it is read, as GW-BASIC's
; SCAND has it, so the colour may read it (POINT(0)).
; ----------------------------------------------------------------------------
PRESET:
        jsr     g_need
        lda     gv_bg
        bra     :+
PSET:
        jsr     g_need
        lda     gv_fg
:       pha
        jsr     CHRGOT
        jsr     g_coord
        jsr     GS_COMMIT
        pla
        jsr     g_color
        jmp     GS_PSET

; g_color — [, colour] into gv_c: A when left out (the end, or a ","
; with nothing before the next); past the last slot, the last slot.
g_color:
        sta     gv_c
        jsr     CHRGOT
        beq     :+
        jsr     CHKCOM
        cmp     #','
        beq     :+
        jsr     GETBYT
        cpx     gv_max
        bcc     @c
        ldx     gv_max
@c:     stx     gv_c
:       rts

; ----------------------------------------------------------------------------
; g_coord — [STEP](x, y) at TXTPTR, A the character there: the point in
; gv_tx, gv_ty, relative, and with a window in gv_tl too (GS_MAP). Every
; coordinate is read here. x waits on the stack while y is read, so a
; POINT(x, y) inside y harms nothing.
; g_xy — the same from x in FAC, past the "(" (POINT).
; ----------------------------------------------------------------------------
g_coord:
        ldx     #0
        cmp     #TOKEN_STEP
        bne     :+
        dex
        jsr     CHRGET
:       stx     gv_step
        jsr     CHKOPN
        jsr     FRMNUM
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
        jmp     GS_MAP

; g_cvt — the number in FAC as a coordinate, in gv_iv: an integer as the
; dialect rounds (AYINT), or with a window a single.
g_cvt:  bit     gv_won
        bmi     :+
        jsr     AYINT
        lda     FAC_LAST
        sta     gv_iv
        lda     FAC_LAST-1
        sta     gv_iv+1
        rts
:       jsr     g_sng
        ldx     #<gv_iv
        ldy     #>gv_iv
        jmp     STORE_FAC_AT_YX
; g_sng — FAC a single: an integer exactly, a double the nearest.
g_sng:  jsr     FRCFLT
        jmp     FRCSNG

; ----------------------------------------------------------------------------
; POINT(x, y): the colour there, -1 off the view or the screen. POINT(n):
; the last point, n 0 and 1 its x and y on the screen (relative), 2 and
; 3 the same with a window's coordinates (else as 0 and 1). The last
; point stays as it was.
; ----------------------------------------------------------------------------
POINT_FN:
        jsr     g_need
        jsr     CHKOPN
        jsr     FRMNUM
        jsr     CHRGOT
        cmp     #','
        bne     @n
        stz     gv_step
        jsr     g_xy
        jmp     GS_POINT
@n:     jsr     CHKCLS
        jsr     CONINT
        cpx     #4
        bcs     g_fc2
        txa
        jmp     GS_LAST

; ----------------------------------------------------------------------------
; PMAP(value, n): a window's coordinate on the screen (n 0 x, 1 y) or the
; screen's in the window (2 x, 3 y), relative to the view. With no window
; the value is a coordinate as it is, rounded.
; ----------------------------------------------------------------------------
PMAP_FN:
        jsr     g_need
        jsr     CHKOPN
        jsr     FRMNUM
        jsr     g_sng
        ldx     #<gv_iv
        ldy     #>gv_iv
        jsr     STORE_FAC_AT_YX
        ldx     #3              ; kept while n is read
:       lda     gv_iv,x
        pha
        dex
        bpl     :-
        jsr     CHKCOM
        jsr     GETBYT
        jsr     CHKCLS
        cpx     #4
        bcs     g_fc2
        ldy     #0
:       pla
        sta     gv_iv,y
        iny
        cpy     #4
        bne     :-
        phx
        lda     #<gv_iv
        ldy     #>gv_iv
        jsr     LOAD_FAC_FROM_YA
        pla
        jmp     GS_PMAP
g_fc2:  jmp     IQERR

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
VIEW:
        lda     #<g_vint
        ldy     #>g_vint
        jsr     g_vw
        bcs     @go
        ldy     #0              ; the fill, then the border: each may be
@col:   jsr     CHRGOT          ; left out, but not after the last ","
        beq     @go             ; (Missing operand, as GW-BASIC's)
        phy
        jsr     CHKCOM
        jeq     MOERR
        jsr     scr_arg
        ply
        bcs     :+
        txa
        sta     gv_fill,y
        lda     @bit,y
        tsb     gv_arg
:       iny
        cpy     #2
        bne     @col
@go:    jmp     GS_VIEW
@bit:   .byte   $20, $10
.assert gv_bord = gv_fill + 1, error, "VIEW: the border's colour follows the fill's"

WINDOW:
        lda     #<g_wsng
        ldy     #>g_wsng
        jsr     g_vw
        jmp     GS_WINDOW

g_vw:   sta     @rd+1
        sty     @rd+2
        jsr     g_need
        ldx     #$80
        jsr     CHRGOT
        sec
        beq     @arg
        ldx     #0
        cmp     #TOKEN_SCREEN
        bne     :+
        jsr     CHRGET
        ldx     #$40
:       stx     gv_arg
        ldx     #0
        jsr     CHKOPN
        jsr     @v
        jsr     CHKCOM
        jsr     @v
        jsr     CHKCLS
        lda     #TOKEN_MINUS
        jsr     SYNCHR
        jsr     CHKOPN
        jsr     @v
        jsr     CHKCOM
        jsr     @v
        jsr     CHKCLS
        clc
        rts
@arg:   stx     gv_arg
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

; ----------------------------------------------------------------------------
; THE MACRO READER: DRAW's strings (and PLAY's, which is to share it),
; read as GW-BASIC's MACLNG reads them (MACLNG.ASM). mc_go — the string
; expression at TXTPTR run a command at a time by the table at A (low),
; Y (high): a JMP to its handler, then its letters (bit 7 set for one
; that takes a number), then a 0. Spaces are passed over, and a lower
; case letter is the capital. A command's number: digits (16 bits, round
; past 65535), or =name; (a numeric variable or array element, as the
; dialect rounds it to an integer), after any + or - signs; left out
; (the string's end, or a letter next) it is 1. The handler gets X, the
; letter's place in the table (0 the first), mc_val the number and bit 7
; of mc_got set when one was given; it returns for the next command.
; X name; runs that string variable's string, then goes on (as deep as
; the stack allows: Out of memory). Anything else is Illegal function
; call. The string's temporary is freed at the end (fr_late): nothing
; may move strings while it runs (gset.s DRAW's P).
; ----------------------------------------------------------------------------
mc_go:  sta     mc_tbl+1
        sty     mc_tbl+2
        jsr     FRMSTK          ; (string.s) A: its length, INDEX: its text
        ldx     fr_dsc+1        ; the temporary, freed at the end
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
mc_cmd: jsr     mc_fetch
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
        sta     fr_dsc+1
        jmp     fr_late         ; (string.s)
@find:  cmp     #'X'
        beq     mc_x
        sta     mc_got          ; (the letter, till its number)
        ldy     #2
mc_lk:  iny
mc_tbl: lda     $FFFF,y         ; (the table, set above)
        beq     mc_fc
        eor     mc_got
        asl     a               ; C: bit 7, it takes a number
        bne     mc_lk
        dey
        dey
        dey
        phy                     ; its place
        bcc     @call
        jsr     mc_fetch        ; its number
        beq     @one
        jsr     ISLETC          ; (var.s) C=1: a letter, the next command
        bcs     @back
        jsr     mc_vsc3
        sec
        bra     @got
@back:  jsr     mc_back
@one:   lda     #1
        sta     mc_val
        stz     mc_val+1
        clc
@got:   ror     mc_got
@call:  plx
        jsr     @go
        bra     mc_cmd
@go:    jmp     (mc_tbl+1)
mc_x:   lda     #2              ; X name;
        jsr     CHKMEM          ; (memory.s) the stack's room
        jsr     mc_name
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

; mc_fetch — A = the next character, Z=1 (A = 0) at the string's end.
; mc_fetchz — the same, Illegal function call at the end. mc_back — the
; character read goes back. Y and INDEX changed.
mc_fetch:
        lda     mc_len
        beq     g_rts2
        dec     mc_len
        lda     mc_ptr
        sta     INDEX
        lda     mc_ptr+1
        sta     INDEX+1
        inc     mc_ptr
        bne     :+
        inc     mc_ptr+1
:       ldy     #0
        jsr     idx_rd          ; (string.s)
        cmp     #' '
        beq     mc_fetch
        cmp     #96             ; (Z=0)
        bcc     g_rts2
        sbc     #32
g_rts2: rts
mc_fetchz:
        jsr     mc_fetch
        bne     g_rts2
mc_fc:  jmp     IQERR
mc_back:
        inc     mc_len
        lda     mc_ptr
        bne     :+
        dec     mc_ptr+1
:       dec     mc_ptr
        rts

; mc_vscn — a number into mc_val (VALSCN): "=", signs, digits up to the
; first other character, which goes back unless it is a ";". mc_vsc3 —
; the same from its first character in A.
mc_vscn:
        jsr     mc_fetchz
mc_vsc3:
        cmp     #'='
        beq     mc_var
        cmp     #'+'
        beq     mc_vscn
        cmp     #'-'
        bne     @num
        jsr     mc_vscn
        sec
        lda     #0
        sbc     mc_val
        sta     mc_val
        lda     #0
        sbc     mc_val+1
        sta     mc_val+1
        rts
@num:   stz     mc_val
        stz     mc_val+1
@dig:   cmp     #';'
        beq     g_rts2
        cmp     #'9'+1
        bcs     mc_back
        cmp     #'0'
        bcc     mc_back         ; (a "," too)
        and     #$0F
        pha
        lda     mc_val+1        ; times 10, in INDEX: 4 times, plus
        sta     INDEX+1         ; once, twice
        lda     mc_val
        asl     a
        rol     INDEX+1
        asl     a
        rol     INDEX+1
        clc
        adc     mc_val
        sta     INDEX
        lda     INDEX+1
        adc     mc_val+1
        asl     INDEX
        rol     a
        sta     mc_val+1
        pla                     ; and the digit
        clc
        adc     INDEX
        sta     mc_val
        bcc     :+
        inc     mc_val+1
:       jsr     mc_fetch
        bne     @dig
        rts

; mc_var — =name;: its value, an integer as the dialect rounds it.
mc_var: jsr     mc_name
        jsr     CHKNUM
        jsr     AYINT
        lda     FAC_LAST
        sta     mc_val
        lda     FAC_LAST-1
        sta     mc_val+1
        rts

; mc_name — name; in the string: a letter, then anything to the ";" (40
; characters at most, as GW-BASIC's SCNVAR has it), put in INBUF (idle
; while a statement runs) and read there as an expression (FRMEVL):
; its value in FAC, TXTPTR as it was. Dialect 5 puts each name in as its
; cruncher does (program.s: NAMPFX, its bucket, its letters), so an
; array's subscripts may be names too.
mc_name:
        jsr     mc_fetchz
        jsr     ISLETC
        bcc     @to_mc_fc
        ldx     #0
.if DIALECT = 5
        stz     mc_got          ; bit 7: in a name
.endif
@cp:    cmp     #';'
        beq     @end
.if DIALECT = 5
        jsr     is_namech       ; (var.s)
        bcs     :+
        stz     mc_got
        bra     @put
:       bit     mc_got
        bmi     @in
        jsr     ISLETC
        bcc     @put            ; a digit outside a name
        dec     mc_got
        pha
        lda     #NAMPFX
        sta     INBUF,x
        inx
        stx     mc_val          ; (its bucket's place)
        stz     INBUF,x
        inx
        pla
@in:    sta     INBUF,x
        inx
        ldy     mc_val          ; the bucket: the letters' sum's low 5
        clc                     ; bits
        adc     INBUF,y
        and     #$1F
        sta     INBUF,y
        bra     @nx
.endif
@put:   sta     INBUF,x
        inx
@nx:    cpx     #80
        bcc     @past_mc_fc
@to_mc_fc:
        jmp     mc_fc
@past_mc_fc:
        phx
        jsr     mc_fetchz
        plx
        bra     @cp
@end:   stz     INBUF,x
        lda     TXTPTR
        pha
        lda     TXTPG
        pha
        ldx     #0
        jsr     inbuf_set       ; (program.s)
        jsr     FRMEVL
        jsr     CHRGOT
        jne     SYNERR
        ply
        pla
        jmp     txt_set         ; (text.s)
