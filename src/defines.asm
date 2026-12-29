; --- dialect build switches (tools/build_basic.py passes them) ---
.weak
; DIALECT 4: Altair Disk BASIC 4.x behaviour. DIALECT 5: BASIC-80 5.0
; behaviour with GW-BASIC features. Both have singles and doubles.
DIALECT = 4
; CACHE_FRAMES: the most RAM frames the pager may use (paging.s); 0 is
; all the free RAM. A small number is for testing the paging under
; pressure (preset cc65/TestLowCache). At least 4: three may be pinned,
; and one must be free.
CACHE_FRAMES = 0
; PAGER_TEST 1 adds the statement PGT, which drives the pager for the
; cases in tests/pager (src/pgtest.s). A test build only (preset
; cc65/TestPager).
PAGER_TEST = 0
; SCRATCH_CHECK 1 adds the scratch run's check (ram.s; src/scheck.s):
; who holds each of its bytes, a stop when two meet, and junk wherever
; the bytes are dead. SCRATCH_JUNK seeds the junk. A test build only
; (preset cc65/TestZeroPage).
SCRATCH_CHECK = 0
SCRATCH_JUNK = $A5
.end
.assert DIALECT == 4 or DIALECT == 5, "DIALECT must be 4 or 5"
.assert CACHE_FRAMES == 0 or CACHE_FRAMES >= 4, "CACHE_FRAMES: 0, or at least 4"

; --- 6502 STACK ---
; The stack start can not be changed
STACK                = $0100
; The top can be reserved
STACK_TOP            = $FF
; Headroom CHKMEM keeps above each operation's 2*N reservation so
; the deepest non-re-gated sub-tree fits before the next gate fires.
; The maths goes 12 bytes deep at most, in X^Y (measured over fp.s's
; routines); this leaves room for FRMEVL's own above it, and a handful for
; when we forget to check this with a future change.
SPACE_FOR_GOSUB      = $20

; A FOR frame on the stack (flow1.s), as STACK+FR_x,X with X the stack
; pointer below it; the FOR token is at STACK+1,X. Dialect 5 keeps where
; the NEXT that matches the FOR is (GW-BASIC's FOR entry: the text
; pointer of the NEXT, NEXT86.ASM 16-30), so only that NEXT runs it.
FR_VAR               = 2                ; the variable's address, low first
FR_STEP              = 4                ; STEP, unpacked
FR_SIGN              = 4 + BYTES_FP     ; its sign: 1, $FF, or 0 (dialect
                                        ; 5: 2, so STEP 0 never ends)
FR_LIMIT             = 5 + BYTES_FP     ; TO, packed
FR_LINE              = 5 + 2*BYTES_FP   ; the FOR's line, low first
FR_TEXT              = 7 + 2*BYTES_FP   ; the FOR statement's end, high first
.if DIALECT == 5
FR_NEXT              = 9 + 2*BYTES_FP   ; the NEXT's place, low first
BYTES_PER_FRAME      = 10 + 2*BYTES_FP
.else
BYTES_PER_FRAME      = 8 + 2*BYTES_FP
.end
; A WHILE frame (flow1.s), both dialects: GW-BASIC's (FIVEO.ASM 47-55), the
; condition's place on top (WHILE pushes it as it puts TXTPTR back), as
; STACK+WH_x,X with the WHILE token at STACK+1,X. A place is TXTPTR as
; the CHRGET after the token leaves it. Every stack walker passes WHILE
; frames and stops at a GOSUB one, as GW-BASIC's FNDFOR (GTFORPNT,
; memory.s; FOR's own-frame search and wh_find, flow1.s).
WH_COND              = 2                ; the condition's place, low first
WH_WEND              = 4                ; the WEND's place, low first
WH_LINE              = 6                ; the WHILE's line, low first
WH_FRAME             = 7

; Event trapping (events.s): an event's state bits, GW-BASIC's (T_ON,
; T_STOP, T_REQ, BIMISC.ASM 344-350); the events, each an index into
; the table (EV_N of them); and the token of a GOSUB frame an event's
; trap made, EV_FRAME plus the index. It is no FOR, WHILE or GOSUB token
; (each $80 up), so every stack walker stops at it as at a GOSUB frame.
; A walk past the stack's top reads the byte at $0200 (INBUF1, ram.s),
; which may be anything: INPUT's ",", or argv's first offset. So no
; walker reads
; a frame there, whatever it holds: each knows the top by its place
; (memory.s GTFORPNT, region.s rg_for). The events are PLAY (the sound), TIMER,
; VSYNC, KEYBOARD, GAMEPAD and TABLET (tick.s): ev_hook makes the highest
; index's GOSUB first, so PLAY's is made last and its subroutine runs
; first. VSYNC to TABLET are in their tokens' order (token.s), so the
; event is the token less TOKEN_VSYNC, plus EV_VSYNC.
EV_ON                = $01
EV_STOP              = $02
EV_REQ               = $04
EV_PLAY              = 0
EV_TIMER             = 1
EV_VSYNC             = 2
EV_KEYBOARD          = 3
EV_GAMEPAD           = 4
EV_TABLET            = 5
EV_N                 = 6
EV_FRAME             = $01
.assert EV_FRAME + EV_N - 1 < $80, "an event's frame token is under the statements' tokens"

; The XRAM. The picture at the bottom (XR_PIC), the OPL2 at the top
; (XR_OPL, $FF00), and everything else BASIC keeps there packed under
; the OPL2, from the top down: the sound's queues, its two copies of the
; instruments (PLAY's saved settings in the standard copy's last page),
; the pager's slot table, the devices' page (with the palette and the
; bitmap's configuration) and, lowest, the tables and overlays asset
; (XR_TAB). Between the picture's end and XR_TAB, nothing of BASIC's:
; programs' own (XR_FREE to XR_TAB - 1). The asset grows down: if it
; outgrows its pages, XR_TAB goes down a page.
; The RIA's input devices, mapped once at start-up and never moved
; (init.s, tick.s dv_map), all in the page of the bitmap's configuration,
; which the tick's portal 1 already points at (tick.s):
; XR_GAMEPAD: the four gamepads, 10 bytes each (ria.rst, Gamepads).
; XR_KEYBOARD: the 32-byte key map; KEYBOARD(n) ORs n/8 into its low
; byte, so it starts on a multiple of 32.
; XR_TABLET: the tablet, 4 bytes (cursor, status, wheel, pan), then 8
; contacts of 4 (flags, y_lo, x_lo, yx_hi) (ria.rst, Tablet).
XR_GAMEPAD           = $DB00
XR_KEYBOARD          = XR_GAMEPAD + $40
XR_TABLET            = XR_GAMEPAD + $60
.assert XR_KEYBOARD & $1F == 0, "KEYBOARD(n): the key map starts on a multiple of 32"
.assert <XR_GAMEPAD == 0, "GAMEPAD(p,o): the gamepads start a page"
.assert XR_GAMEPAD + 40 <= XR_KEYBOARD and XR_KEYBOARD + 32 <= XR_TABLET, "the devices overlap"
; The tick's latches (irq_flags, tick.s): bit 6 SIGINT, as RIA_IRQ has
; it; an event's bit, 1 shifted left by its index, says the tick saw it
; happen (VSYNC's count ran out, a key, a button or a contact went down,
; the wheel moved; the sound's ON PLAY came due). TIMER's bit is never
; set (tm_tick counts it).
IRQ_SIGINT           = $40
IRQ_PLAY             = 1 << EV_PLAY
IRQ_VSYNC            = 1 << EV_VSYNC
IRQ_KEYBOARD         = 1 << EV_KEYBOARD
IRQ_GAMEPAD          = 1 << EV_GAMEPAD
IRQ_TABLET           = 1 << EV_TABLET
.assert IRQ_TABLET < IRQ_SIGINT, "irq_flags: the events' bits under SIGINT's"
; The tick's copy of each device (ram.s dv_copy): the key map's 32
; bytes, the gamepads' 4 button bytes each (dpad, sticks, BTN0, BTN1,
; masked: tick.s gp_mask), the tablet's wheel and pan, then its 8
; contacts' buttons.
DV_GP                = 32
DV_TB                = DV_GP + 16
DV_END               = DV_TB + 10

; The picture, BASIC's palette and the bitmap's configuration (vga.rst,
; Mode 3). XR_PAL holds 16 colours, two bytes each, low byte first. The
; picture is 38,400 bytes, whatever the mode: as many pages as fit
; (gset.s NPG). XR_PAL and XR_CFG share the devices' page.
XR_PIC               = $0000
XR_PIC_END           = $9600
XR_PAL               = XR_GAMEPAD + $AC
XR_CFG               = XR_GAMEPAD + $CC
.assert XR_TABLET + 36 <= XR_PAL and XR_PAL + 32 <= XR_CFG and XR_CFG + 14 <= XR_GAMEPAD + $100, "the devices' page: the devices, the palette, then the configuration"
.assert >XR_GAMEPAD == >XR_CFG and >XR_TABLET == >(XR_CFG + 11), "the tick: the devices and the shown page's address in one page"
; The sound's: the OPL2 and the instruments (sound.inc, shared with gm.s).
.include "inc/sound.inc"
; BASIC's tables, under the sound's.
; XR_SLOT: the pager's PGSLOT, page -> its slot in basic.tmp, a page
; (paging.s pg_sl; init.s sets it up), under the standard instruments.
; Under it the devices' page (above). XR_TAB, lowest, under that: where
; the asset dialect-<label>y goes, which INIT reads with the loader's
; XRAM mode (msbasic.s TABLES): the messages (message.s, msg_out, from
; the page start), the error words (error.s, err_words) and the maths'
; series and constants (fpconst.s, fparith.s ldb); then the overlays'
; code (overlay.s). XR_FREE: the picture's end, the first byte that is
; the programs'; theirs up to XR_TAB - 1.
XR_SLOT              = $DC00
XR_TAB               = $C400
XR_FREE              = XR_PIC_END
; The prompt's history (tabcomp.s): HIST_N lines, a page each, the first
; character at the page's end and the rest down from it, to a 0.
XR_HIST              = $A000
HIST_N              = 32
.assert XR_HIST & ((HIST_N << 8) - 1) == 0 and XR_HIST >= XR_FREE and XR_HIST + (HIST_N << 8) <= XR_TAB, "XR_HIST: whole, between the picture and the tables"
.assert <XR_SLOT == 0 and XR_SLOT + $100 <= XR_GM, "XR_SLOT: a page of its own, under the sound's"
.assert XR_GAMEPAD + $100 <= XR_SLOT, "the devices' page: under XR_SLOT"
.assert <XR_TAB == 0 and XR_PIC_END <= XR_TAB and XR_TAB < XR_GAMEPAD, "XR_TAB: a page start, past the picture, under the devices"

; A mode's drawing code (gset.s) runs at GS_BASE, the first of the page
; cache's frames (ram.s FRAMES): its variables first (GV, then the mode's
; own, GS_OWN bytes: gset.s), at the same place in every mode, then its
; code, from GS_JT, with a jump table first: the same entry points for
; every mode. The variables are not in the code's file (msbasic.s GVARS):
; only good while a mode is on (g_mode not 0), and SCREEN with a mode
; starts them again (gset.s gs_init).
; The variables. Coordinates are 16 bits, signed, low byte first;
; floats are packed singles. A point "relative" is in the view's own
; coordinates (VIEW without SCREEN starts them at its corner); absolute
; is the screen's.
.struct GV
mode:   .res 1          ; IN THIS ORDER, as SCREEN's arguments (ram.s
con:    .res 1          ; sc_v): the mode, 1 to 12; the console, 0 to
apage:  .res 1          ; 2; the page drawn on, and the page shown
vpage:  .res 1
fg:     .res 1          ; the drawing colour
c:      .res 1          ; the colour of the statement running
fill:   .res 1          ; VIEW's fill colour, and its border's
bord:   .res 1
bg:     .res 1          ; the background
cx1:    .res 2          ; the view, absolute: the clip
cy1:    .res 2
cx2:    .res 2
cy2:    .res 2
ox:     .res 2          ; where relative 0,0 is, absolute
oy:     .res 2
mw:     .res 2          ; the view's width and height less 1 (the full
mh:     .res 2          ; screen's for VIEW SCREEN): WINDOW maps onto it
gx:     .res 2          ; the last point, relative
gy:     .res 2
tx:     .res 2          ; the point read, relative (gset.s gs_map)
ty:     .res 2
ax:     .res 2          ; a point, absolute, to plot or read
ay:     .res 2
step:   .res 1          ; bit 7: STEP; then x as read, then y
iv:     .res 4          ; (an integer, or a float with a window)
iy:     .res 4
won:    .res 1          ; bit 7: a window; bit 6: WINDOW SCREEN
wo:     .res 8          ; the window's origin and scale for x, then y:
ws:     .res 8          ; relative = (wo - value) * ws
wr:     .res 16         ; the window as given: x1, y1, x2, y2, sorted
lx:     .res 8          ; the last point, logical (with a window): x, y
tl:     .res 8          ; the point read, logical
x1:     .res 2          ; VIEW's corners, absolute; and a box to fill
y1:     .res 2
x2:     .res 2
y2:     .res 2
rx1:    .res 2          ; a box to fill, absolute (clipped to the view)
ry1:    .res 2
rx2:    .res 2
ry2:    .res 2
nw:     .res 16         ; WINDOW's corners as read
.end
GS_BASE              = $0900
GS_OWN               = 32
GS_VARS              = GV.size + GS_OWN
GS_JT                = GS_BASE + GS_VARS
; The jump table: four JMPs for the resident code's calls, the number of
; slots in the palette, a byte, then the statements' entries, a word each,
; which the resident stubs jump through with X their offset from GS_WT
; (gfx.s g_go: JMP (GS_WT,X)). Each statement reads its own arguments,
; from the dispatch's TXTPTR.
GS_INIT              = GS_JT+0        ; a new mode, sc_v's (ram.s), shown
GS_SHOW              = GS_JT+3        ; sc_v's mode, console and pages
                                        ; shown (C=1: a new mode)
GS_REDO              = GS_JT+6        ; the mode shown again (CONT)
GS_NORM              = GS_JT+9        ; VIEW, WINDOW and DRAW as they start
GS_COLS              = GS_JT+12       ; how many slots the palette has (a byte)
GS_WT                = GS_JT+13
GW_PALETTE           = 0
GW_PCOPY             = 2
GW_PSET              = 4
GW_PRESET            = 6
GW_POINT             = 8              ; POINT( and PMAP(: FAC
GW_PMAP              = 10
GW_VIEW              = 12
GW_WINDOW            = 14
GW_LINE              = 16             ; LINE's graphics form
GW_CIRCLE            = 18
GW_PAINT             = 20
GW_DRAW              = 22
GW_GETPUT            = 24             ; graphics GET and PUT (rnd_put
                                        ; bit 7 PUT)
GW_CLS               = 26             ; CLS's arguments, in a mode
GS_JT_END            = GS_WT+28
.in GVARS
GV_BASE:        .bss    GV
                .bss    GS_OWN
.end
gv_mode              = GV_BASE.mode
gv_con               = GV_BASE.con
gv_apage             = GV_BASE.apage
gv_vpage             = GV_BASE.vpage
gv_fg                = GV_BASE.fg
gv_bg                = GV_BASE.bg
gv_c                 = GV_BASE.c
gv_cx1               = GV_BASE.cx1
gv_cy1               = GV_BASE.cy1
gv_cx2               = GV_BASE.cx2
gv_cy2               = GV_BASE.cy2
gv_ox                = GV_BASE.ox
gv_oy                = GV_BASE.oy
gv_mw                = GV_BASE.mw
gv_mh                = GV_BASE.mh
gv_gx                = GV_BASE.gx
gv_gy                = GV_BASE.gy
gv_tx                = GV_BASE.tx
gv_ty                = GV_BASE.ty
gv_ax                = GV_BASE.ax
gv_ay                = GV_BASE.ay
gv_step              = GV_BASE.step
gv_iv                = GV_BASE.iv
gv_iy                = GV_BASE.iy
gv_won               = GV_BASE.won
gv_wo                = GV_BASE.wo
gv_ws                = GV_BASE.ws
gv_wr                = GV_BASE.wr
gv_lx                = GV_BASE.lx
gv_tl                = GV_BASE.tl
gv_x1                = GV_BASE.x1
gv_y1                = GV_BASE.y1
gv_x2                = GV_BASE.x2
gv_y2                = GV_BASE.y2
gv_rx1               = GV_BASE.rx1
gv_ry1               = GV_BASE.ry1
gv_rx2               = GV_BASE.rx2
gv_ry2               = GV_BASE.ry2
gv_fill              = GV_BASE.fill
gv_bord              = GV_BASE.bord
gv_nw                = GV_BASE.nw
.assert GV_BASE + GV.size <= GS_BASE + $100, "the mode's variables leave its first page"

; out_fd while PRINT # or WRITE # writes into a random file's record
; buffer (file.s), not an OS file descriptor.
RB_FD                = $FF

; FIN's modes (X on entry, kept in fin_mode, float.s): where the number
; is read decides the few things that differ.
FM_VAL               = $80  ; VAL: a tab or line feed before the number
                            ; is a blank too, and a number ended by byte
                            ; 28, 29 or 31 is 0
FM_INT               = $40  ; for an integer variable: a single
FM_DBL               = $10  ; a number with no "!" is a double (VAL, and
                            ; a double variable's READ and INPUT), as
                            ; GW-BASIC's FIN reads them
FM_SNG               = $08  ; for a single variable: a single, but a
                            ; whole double stays one (LET2 checks it)

; CR/LF are universal ASCII
CR                   = 13
LF                   = 10

; Numbers in a program line are kept in binary, as GW-BASIC keeps them
; (GW-BASIC's KRUNCH and its codes, GWMAIN.ASM 1243-1350, 1728-1746): a
; code byte, then the number's bytes, low byte first. A line number
; where one follows GOTO, GOSUB, THEN and the like is LINCON and 2 bytes
; (0 to 65534); a constant is an integer (0 to 9 a code alone, 10 to 255
; INT1CON and a byte, 256 to 32767 INTCON and 2 bytes), a single (SNGCON
; and its 4 bytes, packed as a variable holds it), or &H or &O (HEXCON
; or OCTCON and 2 bytes). The bytes after a code can be anything, 0, ":"
; and '"' too, so whatever walks the text steps over them (cn_skip,
; program.s). The cruncher turns every other byte below 32 into a space,
; as GW-BASIC's does (NOTRS5), so a code byte
; is found nowhere else in a program, outside strings and remarks.
; A LINCON that a jump has used becomes PTRCON and 2 bytes in place
; (GW-BASIC's PTRCON, GWMAIN.ASM 1732; misc1.s lc_put): the 64 KB
; address of the byte before its line, so the next jump needs no search.
; Before the text moves or its numbers change, every PTRCON goes back to
; LINCON (program.s ptr_off). LIST shows the line's number.
OCTCON               = $0B
HEXCON               = $0C
PTRCON               = $0D
LINCON               = $0E
INT1CON              = $0F
DIGCON               = $11      ; $11 to $1A: 0 to 9
INTCON               = $1C
SNGCON               = $1D
DBLCON               = $1F      ; a double, its 8 bytes
.if DIALECT == 5
; Dialect 5: every name in a line (a variable, an array, an FN name) is
; NAMPFX, then its bucket byte, then its characters as typed, upper case:
; `10 A=1` holds $10, 1, "A", the = token, $12.
; The bucket byte's bits 0-4 are the name's bucket in the variable table
; (var.s): the sum of its characters, suffix left out, AND $1F; bits 5-7
; are spare, written 0, and every reader masks them off. Only the
; cruncher (program.s) works a bucket out; nothing does while a program
; runs. The byte may be anything from 0 to $1F, so whatever walks the
; text steps over it: NAMPFX lies between OCTCON and CON_LAST, and its
; cn_size is 1 (program.s cn_skip). NAMPFX is above LINCON (flow2.s's
; IF clause counts on it) and is no line end, colon or quote.
NAMPFX               = $10
NAMLEN               = 40       ; a name's most characters (GW-BASIC's)
.end
CON_LAST             = DBLCON   ; the last code

; Floating point and var size in bytes. A number is 4 bytes: an
; exponent byte and a 24-bit mantissa whose top bit holds the sign
; when stored (Microsoft's 6-digit format, upstream CONFIG_SMALL).
; A double is 8 bytes: the same exponent byte and a 56-bit
; mantissa (GW-BASIC's double, 16 digits), laid out the same way, so a
; double's first 4 bytes are the single it starts with. Unpacked in FAC
; and ARG they are a sign, the exponent, the mantissa and a guard byte
; (ram.s, fp.s).
BYTES_FP             = 4
BYTES_DBL            = 8
BYTES_VAL            = BYTES_DBL    ; the most a value takes
FN_ENTRY             = BYTES_VAL + 4 ; an FN parameter on the stack (misc2.s):
                                    ; a link, the name's token, its key
VAR_HEADS            = 32           ; the variables' buckets (var.s)

; The types. VALTYP holds an expression's: $FF a string, 0 a single,
; VT_DBL a double, VT_INT an integer:
; its 16 bits in FAC_LAST-1 (high) and
; FAC_LAST, as AYINT leaves them. Only the formula evaluator's inside,
; FRMTYP and the places that take an integer see VT_INT: FRMEVL makes it
; a single (FRCFLT) before it returns (eval.s). PTRGET leaves a
; variable's type in VALTYP ($FF a string) and VALTYP+1: $80 an integer,
; VN_DBL a double, 0 a single. An entry's key holds it (var.s).
VT_DBL               = $40
VT_INT               = $20
VN_DBL               = $20

; String temporaries: the descriptors a formula holds while it runs.
; A function that ignores its string argument, such as POS("A"), never
; frees its temporary, in the 6502 source (POS, misc2.s) and in GW-BASIC
; (POS, GIOSCN.ASM 276-280; only STKINI and END reset TEMPPT, BIMISC.ASM
; 292 and 585), so a loop of them ends in String formula too complex
; once they are all used. 10, as GW-BASIC (NUMTMP=10, OEM.H 307); the
; Microsoft 6502 source has 3 (TEMPST .res 9).
NUMTMP               = 10

; SP_LOCKS: how many string pages temporaries may lock at once (gc.s). A
; locked page takes no new string after its temporary, so the temporary
; dies with no slide; one made when every lock is taken is not locked,
; and its death may slide. Any number from 1 will do.
.weak
SP_LOCKS            = 4
.end
