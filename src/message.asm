.in XMSG

; Dialect 4 prints messages the old way, in upper case: "?SYNTAX ERROR IN
; 10", "OK", "BREAK IN 10". Dialect 5 prints them as GW-BASIC does:
; "Syntax error in 10", "Ok", "Break in 10". Each starts a new line only
; when the cursor is not in column 0 already (CRDONZ).

; words(): the text as this dialect prints it.
def words(text):
    return text.upper() if DIALECT == 4 else text

; msgs: the messages printed by msg_out (program.asm), A = the
; message's offset from msgs (lda #name-msgs, jsr msg_out). They are in
; XRAM, from the page start XR_TAB (defines.asm; the asset
; dialect-<label>y, which INIT reads), and msg_out reads them through
; portal 1, so they must all start within that page (asserted below; the
; last can end past it). Nothing else reads them: STROUT can't.
msgs:
.if DIALECT == 4
QT_ERROR:
    .byte   " ERROR", 0
.end
QT_IN:
    .byte   words(" in"), 0
QT_OK:
    .byte   words("Ok"), CR, LF, 0
QT_BREAK:
    .byte   words("Break"), 0

; RENUM's "Undefined line n in m" (typed.asm's ren_undef)
ren_msg:
    .byte   words("Undefined line "), 0

; INPUT's reply that does not fit (input.asm's RESPERR)
ERRREENTRY:
    .byte   words("?Redo from start"), CR, LF, 0

; RANDOMIZE's prompt (rnd.asm)
QT_RND_SEED:
    .byte   words("Random number seed (-32768 to 32767)"), 0

; The pager found no frame free (paging.asm pg_stuck)
pg_stuck_msg:
.if DIALECT == 4
    .byte   "?INTERNAL ERROR: NO FRAME FREE", 0
.else
    .byte   "Internal error: no frame free", 0
.end

; An error while a file is read: the last line that went in (program.asm)
QT_AFTER:
    .byte   words(" after"), 0

; Dialect 4's OVERFLOW: a number too big, as its line goes in (program.asm
; crunch_line), and keyboard INPUT's reply (float.asm ovf_words). Dialect 5
; prints the error's words (err_line).
.if DIALECT == 4
QT_OVERFLOW:
    .byte   "OVERFLOW", 0
.end

; A switch that fails (dialect.asm)
dialect_unable:
    .byte   words("Unable to load dialect "), 0
; This dialect's label, from its build: 4 or 5 (dialect.asm
; dialect_is_running matches a label against the same, in its code).
dialect_self:
    .byte   '0' + DIALECT, 0
; The screen statements' escape sequences, after ESC [ (screen.asm scr_out),
; but for those said to have their ESC (msg_out)
t_clr = * - msgs
    .byte   "2J", $1B, "[H", 0
t_rst = * - msgs                    ; the text's colors as they start: SGR 0,
    .byte   "0;37;40m", 0           ; then color 7 on color 0 (SGR 37, 40)
t_104 = * - msgs                    ; the text's palette as it starts: OSC
                                    ; 104, with its ESC
    .byte   $1B, "]104", $07, 0
t_osc4 = * - msgs                   ; PALETTE(: OSC 4, with its ESC
    .byte   $1B, "]4;", 0
t_rgba = * - msgs
    .byte   "rgba:", 0
t_hide = * - msgs                   ; DECTCEM: the cursor hidden, and shown
    .byte   "?25l", 0
t_show = * - msgs
    .byte   "?25h", 0
t_fg = * - msgs                     ; COLOR('s, then the color and m
    .byte   "38;5;", 0
t_bg = * - msgs
    .byte   "48;5;", 0
t_clrw = * - msgs                   ; CLS in a text window: DECERA, CUP
    .byte   "$z", $1B, "[H", 0
t_vpa = * - msgs                    ; VIEW PRINT: DECOM, DECLRMM set
    .byte   "?6h", $1B, "[?69h", 0
; The text window goes, the cursor kept: DECSC, DECLRMM reset, DECSTBM,
; DECRC (gfx.asm vp_rst); without ESC [ first.
t_vpr = * - msgs
    .byte   $1B, "7", $1B, "[?69l", $1B, "[r", $1B, "8", 0
; The dialect line SAVE writes (dialect.asm): the last message
dialect_rem:
    .byte   words("REM Picocomputer BASIC dialect "), 0
    .assert dialect_rem - msgs < 256, "msg_out: the messages must start within 256 bytes of msgs"
.end
