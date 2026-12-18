; ----------------------------------------------------------------------------
; THE SCREEN, G builds only (GRAPHICS): what must stay resident of SCREEN,
; PALETTE, PCOPY, PSET, PRESET, VIEW, WINDOW, LINE, CIRCLE, PAINT, DRAW,
; graphics GET and PUT, the functions POINT and PMAP, and CLS's and
; COLOR's graphics part (screen.s). Everything else, the reading of their
; arguments included, is in the mode's drawing code (gset.s), one for
; each mode, 1 to 12; here are SCREEN itself, the stubs that jump into
; the mode's code, and the console's canvas for g_off, the prompt and CONT.
;
; Each mode's code is an asset in the ROM, dialect-<label><letter> (a for
; mode 1). SCREEN with a mode takes the page cache's first frames, as
; many as the mode's code runs in (g_mtab), and reads the code there
; with the loader (system.inc SYS_MODE_ASSET), to GS_JT. Every mode has
; its variables first, then the same jump table (defines.s GS_INIT up),
; so the code here calls the mode's and reads its variables at fixed
; addresses; the variables are not in the code's file. SCREEN with the
; mode that is on reads nothing. A bare SCREEN, RUN, NEW, LOAD and a
; changed line give the frames back (g_off, g_drop); STOP, Ctrl-C and an
; error keep them, for CONT; CHAIN keeps them, as it keeps the files. A
; program that never draws loses none.
;
; Every statement here but SCREEN is Illegal function call on the
; console (g_go), as GW-BASIC's are in SCREEN 0. GW-BASIC's rules are
; kept where it has one (checked against GW-BASIC 3.23 in SCREEN 1, 320
; by 200 at 2 bits, which is SCREEN 5,1 here): see gset.s.
;
; It lives in HEADER, below the interpreter, as tick.s does. SCREEN's
; table of the modes, g_mtab, is in msbasic.s, after the modes.
; ----------------------------------------------------------------------------

.segment "HEADER"

.assert GS_BASE = FRAMES, error, "the drawing code runs in the page cache's first frame"

; ----------------------------------------------------------------------------
; g_prompt — back at the prompt (program.s RESTART): with console 0, or
; console 2 in a mode whose strip holds no whole line (5 rows of 40
; columns: g_mtab bit 6), the console canvas shows in place of the
; graphics till CONT (g_cont).
; g_cont — CONT (typed.s): the graphics the prompt hid are shown again.
; ----------------------------------------------------------------------------
g_prompt:
        ldx     g_mode
        beq     g_rts
        lda     g_hide
        bne     g_rts
        lda     gv_con
        beq     :+
        cmp     #2
        bne     g_rts
        bit     g_mtab-1,x
        bvc     g_rts
:       inc     g_hide
        bra     g_con0

g_cont: lda     g_hide
        beq     g_rts
        jmp     GS_REDO

; ----------------------------------------------------------------------------
; g_drop — back to the console, but not while CHAIN reads its file
; (lsav_chain): NEW and LOAD (program.s SCRTCH) and a changed line
; (setptrs_edit), after which the program can't CONT.
; g_off — back to the console (SCREEN alone, RUN, and g_drop's): the
; mode's frames go back to the cache, and the console canvas is selected.
; g_con0 — the console canvas only (and the prompt's, g_prompt).
; tty_size — the terminal's width and height into tty_width and
; tty_height (init.s; again after every change of the screen), and
; CSRLIN's row kept on the screen.
; ----------------------------------------------------------------------------
g_drop: lda     lsav_chain
        bne     g_rts
g_off:  lda     g_mode
        beq     g_rts
        stz     g_mode
        stz     g_hide
        lda     #FR_FIRST
        sta     pg_lo
g_con0: lda     #0              ; xreg $1:0:00 (vga.rst, Canvas Types): 0
        jsr     xr_head         ; (A kept)
        tax
        jsr     xw
        lda     #RIA_OP_XREG
        jsr     o6_call
tty_size:
        TTY_SIZE
        lda     tty_height
        cmp     tty_row
        beq     :+
        bcs     g_rts
:       dec     a
        sta     tty_row
g_rts:  rts

; xr_head — an xreg call's start (api.rst, XREG): device 1, the VGA;
; channel 0; register A. xw — a value for it: A high, X low. A and X
; kept (but xr_head's X).
xr_head:
        ldx     #1
        stx     RIA_XSTACK
        stz     RIA_XSTACK
        sta     RIA_XSTACK
        rts
xw:     sta     RIA_XSTACK
        stx     RIA_XSTACK
        rts

; g_col — COLOR's (screen.s) in a graphics mode: colour X, A 0 the
; drawing colour, 1 the background, $FF both back to the defaults (the
; mode's code clamps the colour to the last slot). A and X kept.
g_col:  ldy     g_mode
        beq     g_rts
        jmp     GS_COLOR

; ----------------------------------------------------------------------------
; The statements PALETTE, PCOPY, PSET, PRESET, VIEW, WINDOW, LINE's
; graphics form (file.s LINE), CIRCLE, PAINT and DRAW, and the functions
; POINT and PMAP: Illegal function call on the console, else the mode's
; code reads their arguments and runs them (gset.s, through its table of
; entries, GS_WT). Each stub is X its entry's offset, then a BIT abs that
; skips the next stub's LDX: the most used last, as each BIT skipped is 4
; cycles (PSET's way in is 14 cycles, LINE's 18, POINT's 22: no slower
; than a JSR to a check and a JMP). g_gp — GET's and PUT's graphics form
; (file.s, rnd_put bit 7 set for PUT): a "(" or STEP next, as GW-BASIC
; tells them apart (GWSTS.ASM); then it does not come back. Else back to
; the file's form.
; ----------------------------------------------------------------------------
g_gp:   cmp     #'('
        beq     :+
        cmp     #TOKEN_STEP
        bne     g_rts
:       pla
        pla
        ldx     #GW_GETPUT
        bra     g_go
PALETTE:
        ldx     #GW_PALETTE
        .byte   $2C
PCOPY:  ldx     #GW_PCOPY
        .byte   $2C
PMAP_FN:
        ldx     #GW_PMAP
        .byte   $2C
WINDOW: ldx     #GW_WINDOW
        .byte   $2C
VIEW:   ldx     #GW_VIEW
        .byte   $2C
PAINT:  ldx     #GW_PAINT
        .byte   $2C
CIRCLE: ldx     #GW_CIRCLE
        .byte   $2C
DRAW:   ldx     #GW_DRAW
        .byte   $2C
PRESET: ldx     #GW_PRESET
        .byte   $2C
POINT_FN:
        ldx     #GW_POINT
        .byte   $2C
g_line: ldx     #GW_LINE
        .byte   $2C
PSET:   ldx     #GW_PSET
g_go:   lda     g_mode
        beq     g_fc
g_jw:   jmp     (GS_WT,x)       ; (CLS's too: screen.s)
.assert GW_CLS < $80, error, "g_go: a BIT abs over LDX # reads below $8000"

; ----------------------------------------------------------------------------
; SCREEN mode, console, apage, vpage. A mode picks a new size and depth
; (the mode's code, its palette's defaults, the view, no window, the last
; point at the centre) and clears every page; with none, the console or
; the pages of the mode there is change, without clearing. A console left
; out is 0 with a mode, else kept; an apage left out is 0 with a mode,
; else kept; a vpage left out is the apage when one is given, else 0 with
; a mode, else kept. SCREEN alone goes back to the console. Everything is
; checked before anything changes, but for the mode's code, which can't
; be read till its frames are taken. With the console as it was, only
; the shown page changes, and between frames (gset.s gs_show).
;
; A new mode's code goes in the page cache's first frames, read from the
; ROM to GS_JT (system.inc SYS_MODE_ASSET); its variables are what the
; frames held (gset.s gs_init sets each one it reads before it reads it).
; Nothing is read when the mode is on already. Its frames (g_mtab bits 3
; to 5, past GS_FR0) are emptied (a page whose slot is stale is written
; first) and taken from the clock (pg_lo); CHRGET's page, if one was
; there, is brought back into another (txt_pg). Out of memory, with
; nothing changed, when fewer than 8 frames would be left to the cache.
; When the code can't be read, the frames go back and the console is
; selected (g_off), and the error is the file system's (os_error's).
; ----------------------------------------------------------------------------
SCREEN:
        jeq     g_off           ; alone: the console
        ldy     #0
@arg:   phy
        jsr     scr_arg         ; (screen.s) X, or C=1 left out
        ply
        lda     #$FF
        bcs     :+
        txa                     ; (a 255 given is no less wrong as 254:
        inx                     ; $FF is one left out)
        bne     :+
        dec     a
:       sta     sc_v,y
        cpy     #3
        beq     @got
        phy
        jsr     scr_comma
        ply
        iny
        bra     @arg
@got:   cmp     #$FF            ; the vpage left out: the apage, when
        bne     :+              ; that is given
        lda     sc_v+2
        sta     sc_v+3
:       jsr     CHRGOT          ; a fifth: Syntax error, with nothing
        jne     SYNERR          ; changed
        lda     sc_v            ; the mode: 1 to 12, or $FF none
        dec     a
        cmp     #12
        bcc     sc_new
        cmp     #$FE
        bne     g_fc
        lda     g_mode          ; none: the mode there is, and what is
        beq     g_fc            ; left out is kept (sc_v and gv_mode up
        lda     #$FF            ; are in the same order)
        clc
        bra     sc_fill
g_fc:   jmp     IQERR
sc_new: lda     #0              ; a new mode: the console and the pages
        sec                     ; left out are 0
sc_fill:
        php                     ; C: a new mode
        sta     @and+1
        ldx     #3
:       lda     sc_v,x
        cmp     #$FF
        bne     :+
        lda     gv_mode,x       ; (with a new mode, whatever is there)
@and:   and     #$FF            ; (set above)
        sta     sc_v,x
:       dex
        bpl     :--
        ldx     sc_v
        lda     sc_v+1          ; the console: 0 to 2; 2 only below a
        cmp     #2              ; picture that leaves room
        bcc     :+
        bne     g_fc
        bit     g_mtab-1,x
        bmi     g_fc
:       lda     g_mtab-1,x      ; the pages: the last, 0 up
        and     #7
        dec     a
        cmp     sc_v+2
        bcc     g_fc
        cmp     sc_v+3
        bcc     g_fc
        plp
        bcc     @show
        cpx     g_mode          ; the mode on already: its code is there
        beq     @init
        lda     g_mtab-1,x      ; its frames
        lsr     a
        lsr     a
        lsr     a
        and     #7
        clc
        adc     #FR_FIRST + GS_FR0
        sta     @lim+1
        adc     #8
        bcs     @om
        cmp     pg_hi
        bcc     :+
        beq     :+
@om:    jmp     MEMERR
:       ldx     #FR_FIRST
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
        lda     sc_v            ; the mode on, once its code is read
        sta     g_mode          ; (else g_off)
        ora     #'a' - 1        ; ROM:dialect-<label><letter>, the
        sta     RIA_XSTACK      ; letter a for mode 1
        lda     #'0' + DIALECT
        sta     RIA_XSTACK
        lda     #SYS_MODE_ASSET
        jsr     SYS_LOAD        ; (C=1: it did not open)
        bcs     @err
@init:  jsr     GS_INIT
        sec                     ; (a new mode)
@show:  jmp     GS_SHOW
@err:   jsr     errno_os        ; (file.s) X: the error
        phx
        jsr     g_off
        plx
        jmp     ERROR
.assert ('a' - 1) & $1F = 0, error, "SCREEN: the mode's letter by ORA"

