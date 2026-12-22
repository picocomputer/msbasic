.pushseg
.segment "XMSG"

; Dialect 4 prints messages the old way, in upper case: "?SYNTAX ERROR IN
; 10", "OK", "BREAK IN 10". Dialect 5 prints them as GW-BASIC does:
; "Syntax error in 10", "Ok", "Break in 10". Each starts a new line only
; when the cursor is not in column 0 already (CRDONZ), as both do.
;
; msgs to msgs_end: the messages printed by msg_out (print.s), A = the
; message's offset from msgs (lda #name-msgs, jsr msg_out). They are in
; XRAM, from the page start XR_TAB (defines.s; the asset
; dialect-<label>y, which INIT reads), and msg_out reads them through
; portal 1, so they must all start within that page (asserted below; the
; last can end past it). Nothing else reads them: STROUT can't.
msgs:
.if DIALECT = 4
QT_ERROR:
    .byte   " ERROR", 0

QT_IN:
    .byte   " IN", 0

QT_OK:
    .byte   "OK", CR, LF, 0

QT_BREAK:
    .byte   "BREAK", 0
.else
QT_IN:
    .byte   " in", 0

QT_OK:
    .byte   "Ok", CR, LF, 0

QT_BREAK:
    .byte   "Break", 0
.endif

; RENUM's "Undefined line n in m" (typed.s's ren_undef)
.if DIALECT = 4
ren_msg:
    .byte   "UNDEFINED LINE ", 0
.else
ren_msg:
    .byte   "Undefined line ", 0
.endif

; INPUT's reply that does not fit (input.s's RESPERR)
.if DIALECT = 4
ERRREENTRY:
    .byte   "?REDO FROM START", CR, LF, 0
.else
ERRREENTRY:
    .byte   "?Redo from start", CR, LF, 0
.endif

; RANDOMIZE's prompt (rnd.s)
.if DIALECT = 4
QT_RND_SEED:
    .byte   "RANDOM NUMBER SEED (-32768 TO 32767)", 0
.else
QT_RND_SEED:
    .byte   "Random number seed (-32768 to 32767)", 0
.endif

; The pager found no frame free (paging.s pg_stuck)
.if DIALECT = 4
pg_stuck_msg:
    .byte   "?INTERNAL ERROR: NO FRAME FREE", 0
.else
pg_stuck_msg:
    .byte   "Internal error: no frame free", 0
.endif

; An error while a file is read: the last line that went in (program.s)
QT_AFTER:
.if DIALECT = 4
    .byte   " AFTER", 0
.else
    .byte   " after", 0
.endif

; Dialect 4's OVERFLOW: a number too big, as its line goes in (program.s
; crunch_line), and keyboard INPUT's reply (float.s ovf_words). Dialect 5
; prints the error's words (err_line).
.if DIALECT = 4
QT_OVERFLOW:
    .byte   "OVERFLOW", 0
.endif

; A switch that fails (dialect.s)
.if DIALECT = 4
dialect_unable:
    .byte   "UNABLE TO LOAD DIALECT ", 0
.else
dialect_unable:
    .byte   "Unable to load dialect ", 0
.endif
; This dialect's label, from its build: 4 or 5 (dialect.s
; dialect_is_running matches a label against the same, in its code).
dialect_self:
    .byte   '0' + DIALECT, 0
; The screen statements' escape sequences, after ESC [ (screen.s scr_out),
; but for those said to have their ESC (msg_out)
t_clr = * - msgs
    .byte   "2J", $1B, "[H", 0
t_rst = * - msgs
    .byte   "0m", 0
t_nrm = * - msgs                    ; the colours as they start: SGR 0, and
    .byte   "0m"                    ; on into t_104
t_104 = * - msgs                    ; the palette as it starts: OSC 104, with
                                    ; its ESC
    .byte   $1B, "]104", $07, 0
t_osc4 = * - msgs                   ; the console's PALETTE: OSC 4, with its ESC
    .byte   $1B, "]4;", 0
t_hide = * - msgs                   ; DECTCEM: the cursor hidden, and shown
    .byte   "?25l", 0
t_show = * - msgs
    .byte   "?25h", 0
t_fg = * - msgs                     ; COLOR's, then the color and m
    .byte   "38;5;", 0
t_bg = * - msgs
    .byte   "48;5;", 0
t_49 = * - msgs                     ; the default background (CLS)
    .byte   "49m", 0
t_clrw = * - msgs                   ; CLS in a text window: DECERA, CUP
    .byte   "$z", $1B, "[H", 0
t_vpa = * - msgs                    ; VIEW PRINT: DECOM, DECLRMM set
    .byte   "?6h", $1B, "[?69h", 0
; The text window goes, the cursor kept: DECSC, DECLRMM reset, DECSTBM,
; DECRC (gfx.s vp_rst); without ESC [ first.
t_vpr = * - msgs
    .byte   $1B, "7", $1B, "[?69l", $1B, "[r", $1B, "8", 0
; The dialect line SAVE writes (dialect.s): the last message
dialect_rem:
.if DIALECT = 4
    .byte   "REM PICOCOMPUTER BASIC DIALECT ", 0
.else
    .byte   "REM Picocomputer BASIC dialect ", 0
.endif
msgs_end:
    .assert dialect_rem - msgs < 256, error, "msg_out: the messages must start within 256 bytes of msgs"
.popseg
