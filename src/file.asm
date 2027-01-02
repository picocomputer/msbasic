; Picocomputer BASIC files, as GW-BASIC 3.23 has them, the same in both
; dialects (file I/O is one implementation; dialect 4 lacks only WRITE
; to the screen).
;
;   OPEN name$ [FOR INPUT|OUTPUT|APPEND|RANDOM] AS [#]n [LEN=reclen]
;                                      both dialects; no FOR is RANDOM
;   CLOSE [[#]n[,[#]n...]], RESET
;   PRINT #n,...  WRITE #n,...  INPUT #n,...  LINE INPUT #n,v$
;   LINE INPUT [;]["prompt";]v$
;   EOF(n), LOC(n), LOF(n)
;   FIELD [#]n,width AS v$[,...]  LSET v$=x$  RSET v$=x$
;   GET [#]n[,record]  PUT [#]n[,record]
;   MKI$(n), MKS$(n), CVI(s$), CVS(s$)
;   FILES [spec$]  KILL spec$  NAME old$ AS new$
;   CHDIR path$  MKDIR path$  RMDIR path$
;
; File numbers are 1 to 15. Names go to the OS unchanged, so devices
; such as TTY: and CON: open like files. A file that can't seek is a
; device: its reads wait for data (Ctrl-C breaks the wait), and EOF is
; true when nothing is waiting. Writes don't tell files from devices:
; -1 is a RIA error, and a write that takes nothing is tried again
; (Ctrl-C breaks the wait).
;
; Files are read a byte at a time with one byte of look-ahead kept per
; file (INPUT$ takes what it needs in blocks: inputs.asm): EOF fills it to
; see whether more is coming, and a CR keeps the byte after it there
; unless it is the LF of a CR LF.

.segment CODE

; ------------------------------------------------------------
; The file table: one array per field, a byte for each file number, 1
; to F_MAX. Each name is the byte before its array (there is no file 0),
; so a file number in X indexes it directly: name,x. Every index is a
; file number checked to be 1 to F_MAX (fnum_check, fnum_nz and GET's
; test, file_close's own, EOF(0)'s), or a loop from F_MAX down to 1.
; ------------------------------------------------------------
F_MAX           = 15

FM_INPUT        = 1                     ; f_mode, as GW-BASIC's MD.SQI..
FM_OUTPUT       = 2
FM_RANDOM       = 3
FM_APPEND       = 2 * FM_OUTPUT         ; OPEN only: halved, FM_OUTPUT
FM_DEVICE       = $80                   ; bit 7: a device, not a file

REC_BYTES       = 4                     ; a record number's bytes

.segment VARIABLES                      ; (OPEN sets these three before
f_fd            = * - 1                 ; they are read) the OS's file
                .res uint8 * F_MAX      ; descriptor
f_reclen        = * - 1                 ; record length, 1-255
                .res uint8 * F_MAX
f_bufhi         = * - 1                 ; random: the record buffer's page
                .res uint8 * F_MAX      ; in the 64 KB (rb_take; it starts
                                        ; at the page's start). Read only
                                        ; for a file open as random
.segment CODE
f_mode          = * - 1                 ; 0 closed, else FM_* | FM_DEVICE
                uint8  [0] * F_MAX
; OPEN zeroes the arrays from f_rec to f_la in one loop: keep them
; together, in any order.
f_rec           = * - 1                 ; random: the record last read or
                uint8  [0] * F_MAX * REC_BYTES ; written (LOC): an array for each
                                        ; byte, the low one first
; f_bpos and f_lab: one array, a union by the file's mode.
; - f_bpos: a random file's place in its record buffer, where PRINT #
;   and INPUT # are (rb_next, write_end, unget); OPEN zeroes it, and GET
;   and PUT on a file (not a device). Read only where f_mode is exactly
;   FM_RANDOM: fget, unget and in_peek test that first, rb_put is
;   reached only with out_fd RB_FD (file_out_open: exactly FM_RANDOM),
;   and write_end tests out_fd.
; - f_lab: the look-ahead byte (f_la 1) of any other file, a random
;   device too (FM_RANDOM|FM_DEVICE reads as a stream: fget, unget and
;   in_peek take it by its whole f_mode, not FM_RANDOM). So GET and PUT
;   zero f_bpos only for a file, never a device, whose f_lab may hold a
;   byte. OPEN's zero is moot for f_lab: f_la is 0 then.
f_bpos          = * - 1
f_lab           = f_bpos
                uint8  [0] * F_MAX
f_col           = * - 1                 ; PRINT # column; while PRINT #
                uint8  [0] * F_MAX      ; runs, the terminal's (col_swap)
f_esc           = * - 1                 ; its escape sequence (print.asm
                uint8  [0] * F_MAX      ; col_esc), as f_col its column
f_la            = * - 1                 ; look-ahead: 0 none, 1 f_lab holds
                uint8  [0] * F_MAX      ; a byte, $FF end of file seen.
                                        ; A random file: $FF when the
                                        ; last GET's record did not lie
                                        ; wholly inside the file (EOF)
fzero_n      = (f_la - f_rec) // F_MAX + 1

; f_cur, f_pos, f_cnt, f_new_mode, f_new_len, lin_semi, mw_tok,
; rl_lo, rl_hi, rl_d, rl_ep, rl_e, rnd_rec, lset_len,
; fs_num, fs_c and fs_dlen are in ram.asm, in zero page. f_cnt,
; f_new_mode, f_new_len, lin_semi, mw_tok, the rl_,
; lset_len, fs_c and fs_dlen share st_u, the statements' union.
; Operands, each of the instruction that reads it:
; f_in — the file INPUT # reads (INPUT_FILE): a subscript may call EOF,
; which moves f_cur.
; f_err — a close failed, not yet raised: its BASIC error (close_raise).
; clr_keep — CLEARC keeps a close error (edit; program.asm).
; f_rnd, f_new_num, mw_want, rnd_put, rnd_cnt, fld_used, lset_flag and
; lset_pad are statements' own, in zero page's scratch run (ram.asm).
; (cv_num, MKS$'s, CVS's, MKD$'s and CVD's packed number: ram.asm, the
; scratch run)

; ============================================================
; OPEN
; ============================================================
; OPEN name$ [FOR mode] AS [#]n [LEN=reclen]. FOR and INPUT are
; keywords; OUTPUT, APPEND, RANDOM and AS are matched as letters. The
; name is a string, kept as a temporary (fs_desc) until open_go. Nothing
; between can change fs_desc: the arguments after it are expressions,
; and no function touches it.
OPEN:
        jsr     fs_eval
        scr_hold SC_OPEN, f_new_mode, 3, f_new_num, 1
        lda     #128                    ; the default record length
        sta     f_new_len
        stz     f_new_len+1
        lda     #FM_RANDOM              ; no FOR: random, as GW-BASIC
        sta     f_new_mode
        lda     (TXTPTR)
        cmp     #TOKEN_FOR
        bne     @as
        jsr     CHRGET
        cmp     #TOKEN_INPUT
        bne     @words
        lda     #FM_INPUT
        sta     f_new_mode
        jsr     CHRGET
        bra     @as
@words: ldy     #size(mw_modes) - 1
:       lda     mw_modes,y           ; RANDOM, APPEND, OUTPUT: no word
        sta     f_new_mode              ; is the start of another, so the
        ldx     mw_offs,y            ; order does not matter
        phy
        jsr     match_word
        ply                             ; (C kept)
        bcc     @as
        dey
        bpl     :-
        jmp     SYNERR
@as:    jsr     o5x_as
        jsr     fnum_nz              ; 0 is "Bad file number" at once, as
        stx     f_new_num               ; GW-BASIC 3.23 has it; one above 15
                                        ; is found later (open_go)
        lda     f_new_mode              ; LEN is a random file's only: after
        cmp     #FM_RANDOM              ; any other mode it is open_go's
        bne     open_go                 ; Syntax error (CHKEND)
        lda     (TXTPTR)
        cmp     #$FF                    ; LEN is a function: $FF, its token
        bne     open_go
        ldy     #1
        jsr     txt_pk                  ; (the next page's, if it crosses)
        cmp     #TOKEN_LEN
        bne     open_go
        jsr     CHRGET
        jsr     CHRGET
        jsr     CHKEQ
        jsr     FRMNUM                  ; an integer, else "Overflow";
        jsr     RNDINT                  ; open_go checks it is 1 to 255
        lda     FAC_LAST
        sta     f_new_len
        lda     FAC_LAST-1
        sta     f_new_len+1

; Every argument is read; open the file. The checks come in GW-BASIC
; 3.23's order: the file number 0 (after AS); a record length below 1;
; a file number above 15; a record length above 255; the file open
; already. The name, even an empty one, is the OS's to judge.
open_go:
        jsr     CHKEND                  ; as GW-BASIC: checked before opening
        lda     f_new_len+1
        bmi     @iqerr
        ora     f_new_len
        beq     @iqerr
        ldx     f_new_num
        jsr     fnum_check
        lda     f_new_len+1
        beq     :+
@iqerr: jmp     IQERR
:
        lda     f_mode,x
        bne     fnum_isop
        lda     f_new_mode              ; a random file needs room for its
        cmp     #FM_RANDOM              ; record: found before the open,
        bne     :+                      ; taken after it
        jsr     rb_room
:       ldx     f_new_mode
        lda     open_flags-1,x
        jsr     f_open
        ldx     f_new_num
        stx     f_cur
        sta     f_fd,x
        lda     f_new_len
        sta     f_reclen,x
        ldy     #fzero_n             ; f_rec to f_la, all 0
        clc
:       stz     f_rec,x
        txa
        adc     #F_MAX                  ; (C stays 0: under 256)
        tax
        dey
        bne     :-
        bbr2    f_new_mode,:+
        lsr     f_new_mode              ; FM_APPEND writes as FM_OUTPUT
:       jsr     f_tell                  ; a file can tell where it is;
        ldx     f_cur                   ; a device can't: C=1
        lda     f_new_mode
        bcc     :+
        ora     #FM_DEVICE
:       sta     f_mode,x
        lda     f_new_mode              ; (f_new_mode's last use)
        cmp     #FM_RANDOM
        bne     fnum_rts
        jmp     rb_take

open_flags:
        .byte   O_RDONLY                        ; FM_INPUT
        .byte   O_WRONLY | O_CREAT | O_TRUNC    ; FM_OUTPUT
        .byte   O_RDWR | O_CREAT                ; FM_RANDOM
        .byte   O_WRONLY | O_CREAT | O_APPEND   ; FM_APPEND

; ------------------------------------------------------------
; fnum_parse — [#]n at TXTPTR: X = n, 1 to 15, else "Bad file number"
; (over 255, "Illegal function call").
; fnum_open — the same, and the file must be open.
; ------------------------------------------------------------
fnum_parse:
        jsr     fnum_get
fnum_check:
        dex                             ; 0 to F_MAX-1 (and 0 is $FF)
        cpx     #F_MAX
        inx                             ; (INX keeps C)
        bcs     fnum_bad
fnum_rts:
        rts
fnum_open:
        jsr     fnum_parse
fnum_isopen:
        lda     f_mode,x
        beq     fnum_bad
        rts
fnum_isop:
        ldx     #ERR_FILEOPEN
        .byte   $2C                     ; BIT abs: skips the LDX
fnum_bad:
        ldx     #ERR_BADFILENUM
        .byte   $2C                     ; BIT abs: skips the LDX
fm_bad: ldx     #ERR_BADMODE
        jmp     ERROR

; fnum_nz — fnum_get, and 0 is "Bad file number" (OPEN, GET, PUT).
fnum_nz:
        jsr     fnum_get
        txa
        beq     fnum_bad
        rts

; fnum_get — [#]n at TXTPTR: X = n, 0 to 255, else "Illegal function
; call".
fnum_get:
        lda     (TXTPTR)
        cmp     #'#'
        bne     :+
        jsr     CHRGET
:       jmp     GETBYT

; ------------------------------------------------------------
; fmode_check — file X must have been opened in mode A (FM_INPUT or
; FM_OUTPUT), else "Bad file mode". X kept.
; ------------------------------------------------------------
fmode_check:
        eor     f_mode,x
        asl     a                       ; (not FM_DEVICE)
        bne     fm_bad
        rts

; fmode_not — file X must not have been opened in mode A (FM_INPUT or
; FM_OUTPUT), else "Bad file mode". X kept; A = the mode without
; FM_DEVICE, EOR the A it came with, times 2, as EOF_FN uses it.
fmode_not:
        eor     f_mode,x
        asl     a
        beq     fm_bad
        rts

; ------------------------------------------------------------
; match_word — match the word at mw_words+X (upper-case letters, then 0)
; at TXTPTR, after any spaces. A token in the text counts as the letters
; of its name, since the tokenizer may have found a keyword inside the
; word ("APPEND" is stored as A P P END); the word must end where a
; token's name ends. C=0: matched, TXTPTR past it, A and flags as
; CHRGOT. C=1: no match, TXTPTR as it was.
; ------------------------------------------------------------
; o5x_as — AS must come next (OPEN, FIELD, NAME), else Syntax error; it
; is passed over, C=0, A and flags as CHRGOT.
o5x_as:
        ldx     #mw_as - mw_words
        jsr     match_word
        jcs     SYNERR
        rts
; mw_tok is st_u+3 (ram.asm), clear of st_u to st_u+2: OPEN's
; f_new_mode and f_new_len live there across its calls.
match_word:
        scr_wrap SC_MW, mw_tok, 1, mw_want, 1
        jsr     CHRGOT
        lda     TXTPTR          ; its 64 KB place, for @fail
        pha
        lda     TXTPG
        pha
        stz     mw_tok
@next:  lda     mw_words,x
        beq     @end
        sta     mw_want
        lda     mw_tok
        bne     @intok
@rd:    lda     (TXTPTR)
        jsr     txt_inc         ; text.asm
.if DIALECT == 5
        ; A name (dialect 5: NAMPFX, its bucket, its letters, var.asm): its
        ; letters are compared as typed, as GW-BASIC's SYNCHR compares
        ; raw letters; the word may end inside it, the rest then read as
        ; plain characters (AS2: AS, then 2; OUTPUTAS 2). The rest is no
        ; name, so AS K is a Syntax error (PTRGET).
        cmp     #NAMPFX
        bne     :+
        jsr     txt_inc         ; past the bucket
        bra     @rd
:
.end
        cmp     #$80
        bcc     @cmp
        cmp     #$FF                    ; C=1: a function, its token
        bcc     :+                      ; follows. C goes on to token_name
                                        ; (program.asm: C=1 picks the
                                        ; function names): LDA and INC
                                        ; keep it
        lda     (TXTPTR)
        jsr     txt_inc
:       jsr     token_name              ; INDEX = its name
@intok: lda     (INDEX)
        jsr     inc_index               ; program.asm; keeps A
        stz     mw_tok
        cmp     #$80                    ; bit 7: the name's last letter
        and     #$7F                    ; (C kept)
        bcs     @cmp
        sta     mw_tok                  ; (non-zero) inside the name
@cmp:   cmp     mw_want
        bne     @fail
        inx
        bra     @next
@end:   lda     mw_tok
        bne     @fail
        pla
        pla
        jsr     CHRGOT
        clc
        rts
@fail:  ply                     ; back to where it was (its page
        pla                     ; may have gone from RAM: txt_set)
        jsr     txt_set
        sec
        rts

mw_words:
mw_as:          .byte   "AS", 0         ; FLAG: first (mw_offs-1)
mw_base:        .byte   "BASE", 0       ; OPTION BASE (flow1.asm)
mw_all:         .byte   "ALL", 0        ; CHAIN ...,ALL (chain.asm)
mw_output:      .byte   "OUTPUT", 0
mw_append:      .byte   "APPEND", 0
mw_random:      .byte   "RANDOM", 0     ; FLAG: this 0 is also AS's
                                        ; place (mw_as - mw_words) in the
                                        ; list program.asm's cl_word reads
                                        ; from mw_offs-1 (dialect 5)
mw_offs:        uint8   [mw_output - mw_words, mw_append - mw_words,
                         mw_random - mw_words]
mw_modes:       uint8   FM_OUTPUT, FM_APPEND, FM_RANDOM
.assert mw_as == mw_words and mw_offs-1 == mw_random+6, "cl_word's AS"


; ============================================================
; CLOSE [[#]n[,[#]n...]] — no number closes every file. A number not
; open is no error, as GW-BASIC.
; RESET — close every file.
; ============================================================
CLOSE:
        beq     RESET                   ; Z: the statement's CHRGET (end)
@list:  jsr     fnum_get                ; [#]n
        jsr     file_close
        jcs     ria_error
        jsr     CHKMORE                 ; eval.asm
        bcs     @list
        rts

RESET:
        jsr     close_all_files
        bra     close_raise

; ------------------------------------------------------------
; file_close — close file X (any number; one not open is left alone).
; C=1 when the OS reported an error closing it (RIA_ERRNO). X kept.
; ------------------------------------------------------------
file_close:
        dex                             ; 1 to F_MAX: 0 to F_MAX-1 (and
        cpx     #F_MAX                  ; file 0 is $FF): C=1 for no file
        inx                             ; (INX keeps C)
        bcs     @none
        lda     f_mode,x
        beq     @none
        and     #$7F
        cmp     #FM_RANDOM
        bne     :+
        jsr     rb_free
:       stz     f_mode,x
        phx
        lda     f_fd,x
        jsr     ria_close
        txa                             ; $FF on failure
        plx
        asl     a
        rts
@none:  clc
        rts

; ------------------------------------------------------------
; close_all_files — close every file. Each is marked closed before the
; OS closes it, so a close that fails is never tried again, and the
; rest are still closed. The first failure is kept for close_raise (C=1
; while one is kept). Called by CLEARC (NEW, RUN, CLEAR, LOAD, and every
; line entered), END, RESET, CLOSE and a dialect switch. While LOAD
; reads its file, CLEARC runs for every line, and the files stay (LOAD
; has closed them, or ,R keeps them). While MERGE reads, a line that goes
; in closes them, as a typed line does: GW-BASIC's MERGE protects only
; the file it reads (NLONLY=1, DSKCOM.ASM 442-445; CLSFIL, GIO86.ASM
; 880-885), and the Altair 4.0 manual says MERGE acts as if the lines
; were typed (2811-2812). The file MERGE reads is not one of the numbered
; files.
; ------------------------------------------------------------
close_all_files:
        clc                             ; C=0 for the early returns (LDA
        lda     lsav_chain              ; and STZ keep it): LOAD reads C.
        bne     @done                   ; CHAIN leaves them open (chain.asm)
        bbs7    lsav_mode,@done
        lda     lsav_keep: #$00         ; self-modified: lsav_keep
                                        ; the RUN after LOAD ,R or RUN ,R:
        beq     :+                      ; the files stay open (Altair 4.0
        stz     lsav_keep               ; manual 2-5c; GW-BASIC's RUNFLG)
        rts
:
        jsr     io_restore
        ldx     #F_MAX
@loop:  jsr     file_close
        bcc     :+
        lda     f_err                   ; the first failure is the one
        bne     :+                      ; raised
        phx
        jsr     ria_errno
        stx     f_err
        plx
:       dex
        bne     @loop
        lda     f_err
        cmp     #1                      ; C=1: one failed
@done:  rts

; close_raise — raise the close error close_all_files kept; return when
; there is none.
close_raise:
        ldx     f_err: #0               ; self-modified: f_err
        beq     :+
        stz     f_err
        jmp     ERROR
:       rts

; ============================================================
; PRINT # and WRITE #: the output goes to the file, with the file's own
; column in POSX.
; ============================================================

; file_out_open — #n, at TXTPTR: the file must be open for output, or
; random (a random file's output goes into its record buffer, as
; GW-BASIC's does); then output goes to it. Returns with A and flags as
; CHRGOT.
file_out_open:
        jsr     fnum_open
        lda     #FM_INPUT
        jsr     fmode_not
        phx
        jsr     CHKCOM
        plx
        stx     CURDVC
        lda     f_fd,x
        ldy     f_mode,x
        cpy     #FM_RANDOM              ; a file, not a device
        bne     :+
        lda     #RB_FD
:       sta     out_fd
        jsr     col_swap
        jmp     CHRGOT

; io_restore — output back to the terminal after PRINT # or WRITE #,
; also after an error or a break part-way through one.
io_restore:
        jsr     dir_close               ; FILES or KILL cut short: its
        jsr     fs_give                 ; directory closed, and its (or
                                        ; NAME's) frames given back
        ldx     CURDVC
        bmi     :+
        lda     #$FF
        sta     CURDVC
        tty_fd  lda
        sta     out_fd
; col_swap — POSX and file X's column (f_col) change places: the file's
; column is POSX while PRINT # runs, the terminal's kept in f_col. So do
; col_esc and f_esc: an escape sequence left open in a file is not the
; terminal's. A and Y changed.
col_swap:
        lda     POSX
        ldy     f_col,x
        sta     f_col,x
        sty     POSX
        lda     col_esc                 ; (print.asm)
        ldy     f_esc,x
        sta     f_esc,x
        sty     col_esc
:       rts

; ------------------------------------------------------------
; WRITE [#n,] list — items separated by commas, strings in quotes,
; numbers without the space for a plus sign, then a new line. Both
; dialects, to the screen too.
; ------------------------------------------------------------
WRITE:
        beq     write_nl                ; Z: the statement's CHRGET
        cmp     #'#'
        bne     write_item
        jsr     file_out_open
        jsr     write_go
        bra     io_restore
write_go:                               ; Z: file_out_open's CHRGOT
        beq     write_end
write_item:
        jsr     FRMEVL
        bbs7    VALTYP,@str
        jsr     FOUT                    ; Y,A = the number's text, at
        ldx     FOUTBUF+1               ; FOUTBUF+1
        cpx     #' '
        bne     :+
        inc     a                       ; (FOUTBUF is inside one page)
.assert >(FOUTBUF+1) == >(FOUTBUF+2), "WRITE: FOUT's text in one page"
:       jsr     STROUT
        bra     @next
@str:   lda     #'"'
        jsr     OUTDO
        jsr     STRPRT
        lda     #'"'
        jsr     OUTDO
@next:  jsr     CHRGOT
        beq     write_end
        cmp     #';'
        beq     :+
        cmp     #','
        jne     SYNERR
:       jsr     CHRGET
        lda     #','
        jsr     OUTDO
        bra     write_item

; write_end — the new line. Into a random file's record, as GW-BASIC's
; WRITE # does (FIVEO.ASM, WRTFIN): spaces first, so the new line ends
; the record. When the new line's byte is all the room left, GW-BASIC's
; count of spaces runs on past 0, and the record overflows.
write_end:
        lda     out_fd
        cmp     #RB_FD
        bne     write_nl
        ldx     CURDVC
        lda     f_reclen,x
        clc
        sbc     f_bpos,x                ; the room less the new line's byte
        bcc     write_nl                ; none
        tay
:       jsr     OUTSP
        dey
        bne     :-
write_nl:
        jmp     CRDO

; ============================================================
; INPUT #n, variables — items as GW-BASIC reads them: leading spaces
; are skipped; a string may be in quotes; an unquoted string ends at a
; comma or a line end and loses its trailing spaces; a number ends at a
; space, comma or line end. A line end is LF, CR or CR LF, each read as
; GW-BASIC reads CR and an optional LF. The end of the file ends an item;
; an item that finds nothing left, or only spaces, is "Input past end"
; (see in_item).
; ============================================================
INPUT_FILE:
        jsr     file_in_open
@var:   jsr     PTRFOR
        lda     f_in: #0                ; self-modified: f_in
        sta     f_cur
        scr_hold SC_INF, f_cnt, 1
        jsr     in_item
        jsr     in_assign
        jsr     CHRGOT
        beq     @done
        jsr     CHKCOM
        bra     @var
@done:  rts

; file_in_open — #n, at TXTPTR: the file must be open for input.
; Random: the record buffer is read (fget).
file_in_open:
        jsr     fnum_open
        lda     #FM_OUTPUT
        jsr     fmode_not
        stx     f_in
        jmp     CHKCOM

; ------------------------------------------------------------
; LINE INPUT [;]["prompt"{;|,}]v$ and LINE INPUT #n,v$
; ------------------------------------------------------------
LINE:
        cmp     #TOKEN_INPUT    ; anything else: the graphics form (gfx.asm)
        jne     g_line
        jsr     CHRGET
        cmp     #'#'
        bne     @keys
        jsr     file_in_open
        jsr     line_var
        lda     f_in
        sta     f_cur
        scr_hold SC_INF, f_cnt, 1
        jsr     in_line
        bra     in_str

@keys:  jsr     in_prompt
        jsr     line_var
        jsr     inlin_nl                ; on into in_str

; in_str — the text in INBUF, to its 0, to the string variable at FORPNT.
in_str:
        jsr     inbuf_str
        jmp     PUTSTR

; in_assign — give the item in INBUF to the variable at FORPNT, of type
; VALTYP: a number is read as VAL reads it (what follows the number is
; ignored, as GW-BASIC does).
in_assign:
        bbs7    VALTYP,in_str
        jsr     txt_inbuf               ; FIN reads at TXTPTR (text.asm):
                                        ; read as the variable takes it
        jsr     var_fin                 ; (3d2 is 300);
                                        ; FLAG: A and C as CHRGET left them
        jsr     txt_s2
        ldy     VALTYP+1
        jmp     LET2

; inbuf_str — the text in INBUF, to its 0, made a new string (STRLT2
; copies a buffer's text into string space; an error when it does not
; fit, even after a merge: Out of string space, gc.asm):
; a temporary, its descriptor's address in FAC_LAST-1.
; LINE INPUT's line, and INPUT #'s and LINE INPUT #'s string items.
inbuf_str:
        stz     CHARAC
        stz     ENDCHR
        lda     #<INBUF                 ; INBUF's 64 KB address
        ldy     #PG_INBUF
        jmp     STRLT2

; in_prompt — INPUT's and LINE INPUT's [;]["prompt"{;|,}]. A = the byte
; at TXTPTR. A ";" first is passed over and sets lin_semi: Enter leaves
; the cursor on the line (BASIC-80 5.0, GW-BASIC's SCNSEM). A prompt is
; printed. Returns A = X = 0 (Z=1) after a prompt and ",", else $FF:
; INPUT prints "? " then.
in_prompt:
        scr_hold SC_INP, lin_semi, 1
        stz     lin_semi
        cmp     #';'
        bne     :+
        dec     lin_semi
        jsr     CHRGET
:       ldx     #$FF
        cmp     #'"'
        bne     @done
        jsr     STRTXT                  ; FLAG: C=1 from the cmp (eval.asm's
                                        ; STRTXT skips the quote with it)
        jsr     CHRGOT
        ldx     #0
        cmp     #','                    ; GW-BASIC's QTINP takes either
        beq     :+
        dex
        lda     #';'
:       phx
        jsr     SYNCHR
        jsr     STRPRT
        plx
@done:  txa
        rts

; inlin_nl — INLIN for a statement: LINE INPUT, and input.asm's INPUT.
; Ctrl-C is a Break, and CONT asks again. When lin_semi says so (INPUT;
; and LINE INPUT;) the line editor's newline is suppressed, then turned
; back on, and in_semi_nl tells con_read (console.asm), so POSX and
; tty_row go on from where they were over the reply, as if BASIC had
; printed it.
inlin_nl:
        lda     lin_semi                ; 0 or $FF; only bit 0 is used
        scr_drop SC_INP, lin_semi, 1
        jsr     @sup
        scr_take SC_INAT, in_at, 1
        jsr     INLIN
        scr_drop SC_INAT, in_at, 1
        pha
        lda     #0
        jsr     @sup
        pla
        cmp     #$03
        jeq     CONTROL_C_TYPED         ; (flow1.asm)
        rts
@sup:   and     #$01
        sta     in_semi_nl
        tax
        lda     #RIA_ATTR_RLN_SUPPRESS_NL
        jmp     ria_set_attr

; The string variable to read into: FORPNT.
line_var:
        jsr     PTRFOR
        jmp     CHKSTR

; PTRFOR — PTRGET, and its address (Y,A) in FORPNT too; flags as PTRGET
; leaves them. FOR, INPUT #, INPUT and READ, LINE INPUT.
PTRFOR:
        jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
        rts

; fget_req — fget at the start of an item: the end is "Input past end".
fget_req:
        jsr     fget
        bcc     :+
in_past:
        ldx     #ERR_INPAST
        jmp     ERROR
:       rts

; ------------------------------------------------------------
; in_item — read one INPUT # item for a variable of type VALTYP into
; INBUF (put), ending it with 0. The end of the file
; before the item starts is "Input past end".
; Only spaces are skipped: a line end there ends the item empty, 0 or
; "", as GW-BASIC's INPDOR does (DSKCOM.ASM, ICASLF), so a blank line, or
; a comma at the end of a line, is an item. Both dialects: file I/O is
; one implementation.
; ------------------------------------------------------------
in_item:
        stz     f_cnt
@skip:  jsr     fget_txt                ; leading spaces
        bcs     in_past
        cmp     #' '
        beq     @skip
        cmp     #LF
        beq     in_end
        bbr7    VALTYP,@unq
        cmp     #'"'
        bne     @unq
@q:     jsr     fget                    ; a quoted string: all to the quote
        bcs     in_end
        cmp     #'"'
        beq     @after
        jsr     put
        bcc     @q
        bra     in_end
@after: jsr     fget_txt                ; after the quote: spaces, then a
        bcs     in_end                  ; comma or a line end is taken
        cmp     #' '
        beq     @after
        cmp     #','
        beq     in_end
        cmp     #LF
        beq     in_end
        jsr     unget
        bra     in_end
@unq:   cmp     #','
        beq     @trim
        cmp     #LF
        beq     @trim
        cmp     #' '
        bne     @keep
        bbr7    VALTYP,@after           ; a space ends a number
@keep:  jsr     put
        bcs     @trim
        jsr     fget_txt
        bcc     @unq
@trim:  ldy     f_cnt                   ; an unquoted string drops its
        beq     in_end                  ; trailing spaces
        lda     INBUF-1,y
        cmp     #' '
        bne     in_end
        dec     f_cnt
        bra     @trim

; in_line — read one line for LINE INPUT # into INBUF (put):
; everything to a line end, which is dropped.
in_line:
        stz     f_cnt
        jsr     fget_txt
        bcs     in_past
@l:     cmp     #LF
        beq     in_end
        jsr     put
        bcs     in_end
        jsr     fget_txt
        bcc     @l
in_end: ldx     f_cnt
        stz     INBUF,x
        rts

; fget_txt — fget for INPUT # and LINE INPUT #: a line end, CR, CR LF
; or LF, is returned as one LF.
fget_txt:
        jsr     fget
        bcs     fget_rts
        cmp     #CR
        bne     fget_ok
        jsr     in_peek                 ; the LF of a CR LF is taken
        bcs     @lf
        cmp     #LF
        bne     @lf
        jsr     fget
@lf:    lda     #LF
fget_ok:                                ; (put's too)
        clc
fget_rts:
        rts

; ------------------------------------------------------------
; The item is read into INBUF: room for up to LINE_MAX bytes and the 0
; after them. INBUF holds no line now: INPUT # and LINE INPUT # are
; statements, and no statement runs while a line read into INBUF is still
; wanted (ram.asm, INBUF's users). A number's text then takes no string
; space at all, and a string only its own length, when in_str makes it: a
; string that does not fit is an error there (Out of string space, after
; a merge: gc.asm), never a line cut short.
;
; put — add A to the item (a 0 byte is dropped, as GW-BASIC does).
; C=1 when the item is full: LINE_MAX bytes, INBUF less the 0 after them.
; ------------------------------------------------------------
put:
        tay
        beq     fget_ok
        ldy     f_cnt
        sta     INBUF,y
        iny
        sty     f_cnt
        cpy     #LINE_MAX
        rts

; ============================================================
; Byte input with look-ahead, for file f_cur.
; ============================================================

; fget — the next byte: C=0, A = the byte; C=1 at the end of a file. A
; device waits for one (in_peek till it has one), and Ctrl-C there is a
; Break.
fget:
        ldx     f_cur
        lda     f_mode,x
        cmp     #FM_RANDOM
        beq     rb_get
@peek:  jsr     in_peek                 ; X = f_cur
        bcc     @take
        lda     f_mode,x
        bpl     fg_eof                  ; a file: the end
        jsr     dev_break               ; a device: nothing yet
        jsr     tm_wait                 ; ON TIMER keeps counting (events.asm)
        bra     @peek
@take:  stz     f_la,x                  ; the look-ahead taken
        rts
fg_end: lda     #$FF                    ; the end: no more reads
        sta     f_la,x
fg_eof: sec
        rts

; unget — keep A, just read, as the look-ahead (a random file: step
; back over it).
unget:
        ldx     f_cur
        ldy     f_mode,x
        cpy     #FM_RANDOM
        bne     :+
        dec     f_bpos,x
        clc
        rts
:       sta     f_lab,x
        lda     #1
        sta     f_la,x
        rts

; in_peek — C=0 when a byte is waiting, kept as the look-ahead (A = it).
; C=1 at the end of a file, or when nothing is waiting on a device. X =
; f_cur.
in_peek:
        ldx     f_cur
        lda     f_mode,x
        cmp     #FM_RANDOM
        bne     :+
        jsr     rb_get                  ; a random file: the next byte of
        bra     unget                   ; the record (C=0)
:       lda     f_la,x
        bmi     @none
        bne     @have
        lda     #1                      ; one byte, not waiting
        jsr     rd_file                 ; (console.asm)
        beq     @no
        lda     RIA_XSTACK
        ldx     f_cur
        ldy     f_mode,x
        bpl     :+
        jsr     dev_break_byte          ; a device: the byte may be Ctrl-C
:       jsr     unget                   ; X = f_cur
@have:  lda     f_lab,x
        clc
        rts
@no:    ldx     f_cur
        lda     f_mode,x
        bpl     fg_end                  ; a file: the end
@none:  sec                             ; a device: nothing waiting now
        rts

; ------------------------------------------------------------
; A random file's record buffer as a stream, as GW-BASIC has it: PRINT #
; and WRITE # write into it, INPUT # and LINE INPUT # read from it, at
; one position (f_bpos) that OPEN, GET and PUT set to its start. Past
; the record's end is "FIELD overflow", reading or writing.
; ------------------------------------------------------------

; The buffer's page is looked up at each byte: PRINT # and INPUT #
; evaluate expressions between bytes, and those may look up anything.

; rb_get — the next byte of file X's record (X = f_cur): A, C=0. X kept.
rb_get:
        jsr     rb_next
        jsr     pg_r
        ldx     f_cur
        sta     rb_gpg+1
        lda     rb_gpg: $FF00,y         ; self-modified: the buffer's page
        clc
        rts

; rb_put — A into the next byte of the record of CURDVC, the file PRINT
; # writes. A kept.
rb_put:
        pha
        ldx     CURDVC
        jsr     rb_next
        jsr     pg_w
        sta     rb_ppg+1
        pla
        sta     rb_ppg: $FF00,y         ; self-modified: the buffer's page
        rts

; rb_next — Y = the place of the next byte of file X's record and A its
; page (to be looked up); the position moves past it.
rb_next:
        lda     f_bpos,x
        cmp     f_reclen,x
        beq     rb_over
        tay
        inc     f_bpos,x
        lda     f_bufhi,x
        rts
rb_over:
        ldx     #ERR_FIELDOV
        jmp     ERROR

; rb_mapw — DEST = file f_cur's record buffer, looked up, to be written.
; A and X changed; Y kept.
rb_mapw:
        ldx     f_cur
        lda     f_bufhi,x
        jsr     pg_w
        sta     DEST+1
        stz     DEST
        rts

; dev_break — while a read waits on a device: Ctrl-C is a Break, as at
; INPUT; CONT runs the statement again. When the device is CON: and its
; read has the line editor reading a line (RLN_PEEK fails when it does
; not, api.rst), a poked Ctrl-C ends that line. Not otherwise: a poke
; with no line being read starts one (api.rst RLN_POKE), which the $03
; would end at once with ^C shown, and the next read of con: would get
; that empty line. Nothing waiting on the device is thrown away.
; A and C are kept when there was no Ctrl-C.
dev_break:
        jsr     sig_get                 ; V = the Ctrl-C latch; cleared
        bvs     dev_brk
        rts
; dev_break_byte — the same, just after a read returned the byte in A.
; On a Break the byte is kept as the look-ahead, unless it is the $03
; TTY: delivers for the Ctrl-C itself.
dev_break_byte:
        jsr     sig_get
        bvs     :+
        rts
:       cmp     #$03
        beq     dev_brk
        jsr     unget
dev_brk:
        lda     #ria_rln_peek.op
        jsr     ria_call                 ; (extra.asm) N: no line being read
        ria_zxstack                     ; the line's text (flags kept)
        bmi     :+
        lda     #$03
        sta     RIA_XSTACK
        jsr     rln_poke              ; tabcomp.asm
:       jmp     CONTROL_C_TYPED

; ============================================================
; EOF(n), LOC(n), LOF(n)
; ============================================================

; fn_file — the function's argument is an open file's number: X and
; f_cur.
fn_file:
        jsr     CONINT
fn_filex:
        jsr     fnum_check
        jsr     fnum_isopen
        stx     f_cur
        rts

; EOF(n): -1 when an input file has no more, or nothing is waiting on a
; device read; a random file, when the last GET's record did not lie
; wholly inside the file. Output: "Bad file mode", as GW-BASIC. EOF(0)
; is 0, as GW-BASIC 3.23 has it (LOC(0) and LOF(0) are "Bad file
; number").
EOF_FN:
        jsr     CONINT
        txa
        beq     fn_false
        jsr     fn_filex
        lda     #FM_OUTPUT
        jsr     fmode_not               ; A = the mode EOR FM_OUTPUT, * 2
        cmp     #2 * (FM_RANDOM ^ FM_OUTPUT)
        bne     @in
        lda     f_mode,x
        bmi     @in                     ; a random device: nothing waiting
        lda     f_la,x
        bmi     fn_true
        bra     fn_false
@in:    jsr     in_peek
        bcc     fn_false
fn_true:
        lda     #$FF
        .byte   $2C             ; BIT abs: skip the next lda
fn_false:
        lda     #0
        tay
        jmp     GIVINT          ; an integer, as GW-BASIC's

; LOC(n), as GW-BASIC's (GIO86.ASM 610-616), but the whole number, an
; integer when it fits (GW-BASIC keeps 16 bits: 40000 is -25536).
;   A random file: the record last read or written, 0 before any GET or
; PUT (DSKLOC, GIODSK.ASM 104-110, gives FD.LOG; the open zeroes it,
; 263-268; DSKRND sets it to the record, 480-490).
;   A sequential file: the bytes before the next one read or written,
; the OS position less the look-ahead byte, if one is kept.
;   A device: 1 when a byte is waiting, else 0. (GW-BASIC's COM: gives
; the characters waiting, 255 at most: COMLOC, GIOCOM.ASM 596-608.)
LOC_FN:
        scr_wrap SC_LOC, f_pos, 9
        jsr     fn_file
        lda     f_mode,x
        bmi     @dev
        cmp     #FM_RANDOM
        beq     @rec
        jsr     f_tellpos                 ; f_pos = the OS position
        ldx     f_cur
        ldy     #0                      ; (float_pos: f_pos's)
        lda     f_la,x                  ; 1: a byte kept, read from the OS
        dec     a                       ; but not yet taken: less 1 (the
        bne     float_pos               ; position is 1 at least)
        tax
@dec:   dec     f_pos,x                 ; a byte that was 0 borrows
        lda     f_pos,x
        inx
        cmp     #$FF
        beq     @dec
        bra     float_pos
@rec:   ldy     #fs_num-f_pos
        jsr     rec_rd
        bra     float_fs
@dev:   and     #$7F
        cmp     #FM_OUTPUT
        beq     :+                      ; (C=1)
        jsr     in_peek                 ; C=0: a byte waiting
:       lda     #0
        tay
        bcs     :+
        iny
:       jmp     GIVINT

; LOF(n): the length of a file in bytes, a whole number in the smallest type
; that holds it (whole_int); 0 for a device. (GW-BASIC gives a double:
; DSKLOF, GIODSK.ASM 116-127, sets VALTYP 8.)
LOF_FN:
        scr_wrap SC_LOC, f_pos, 9
        jsr     fn_file
        lda     f_mode,x
        bmi     fn_false        ; a device: 0
        jsr     f_tellpos                 ; f_pos = where it is
        lda     #1                      ; fs_num (FILES's, idle here) =
        ldx     #fs_num-f_pos           ; the length (SEEK_END)
        jsr     f_rewind
        jsr     f_setpos                  ; back where it was
float_fs:
        ldy     #fs_num-f_pos

; float_pos — FAC = the 4 bytes at f_pos+Y, low byte first, unsigned, a
; whole number in the smallest type that holds it (whole_int): LOC, LOF and
; TIMER. float_fs: fs_num's.
float_pos:
        lda     #VT_DBL
        sta     VALTYP          ; (the file number may have been VT_INT)
        ldx     #3
:       lda     f_pos,y         ; FACM's first 4 bytes, high first
        sta     FACM,x
        stz     FACM+4,x
        iny
        dex
        bpl     :-
        stz     FACSIGN
        lda     #$80+32
        sta     FAC
        jmp     wide_nrm        ; (eval.asm)

; rec_rd — file X's record number (f_rec) to the 4 bytes at f_pos+Y, low
; first. A and X changed; Y moves past them.
rec_rd:
        lda     f_rec,x
        sta     f_pos,y
        iny
        txa
        clc
        adc     #F_MAX                  ; the next byte's array
        tax
        cmp     #F_MAX * REC_BYTES + 1
        bcc     rec_rd
        rts

; ------------------------------------------------------------
; f_seek0 — move file f_cur to A (cc65's numbering: 0 SEEK_CUR, where it
; is; 1 SEEK_END), and put the new position in the 4 bytes at f_pos+X (0:
; f_pos, or fs_num-f_pos), low byte first. f_tell: f_pos = where the file
; is. C=1 when it failed (a device can't seek). Y changed.
; f_rewind, f_tellpos: the same, and a failure is a RIA error.
; f_setpos: move it to f_pos. Y = 0 after.
; ------------------------------------------------------------
f_tell:
        scr_wrap SC_FTELL, f_pos, 4
        lda     #0
        tax
f_seek0:
        sta     RIA_XSTACK
        phx
        lda     #LSEEK_CC65
        jsr     fd_op
        ply
        sta     f_pos,y
        txa
        sta     f_pos+1,y
        lda     RIA_SREG
        sta     f_pos+2,y
        lda     RIA_SREG+1
        sta     f_pos+3,y
        asl     a                       ; only -1, a failure, is negative
f_seek_rts:
        rts

f_setpos: ldx     #3                      ; the place, high byte first
:       lda     f_pos,x
        sta     RIA_XSTACK
        dex
        bpl     :-
        inx                             ; X = 0: f_pos
        lda     #2                      ; SEEK_SET
        bra     f_rewind
f_tellpos:
        lda     #0
        tax
f_rewind:
        jsr     f_seek0
        bcc     f_seek_rts
        bra     ria_error

; name_op — RIA operation A with RIA_A = X and fs_desc's string pushed
; (fs_take): A as the call returns it; a failure is its RIA error. The
; temporary stays.
name_op:
        pha
        phx
        jsr     fs_take
        jsr     ria_push_name           ; (extra.asm)
        pla
        plx
; ria_do — RIA operation X with RIA_A = A (extra.asm ria_callx): A and X as it
; returns them; a failure, -1, is its RIA error. Y kept.
ria_do:  jsr     ria_callx
        bpl     f_seek_rts

; ============================================================
; ria_error — raise the BASIC error for the RIA operation that just failed:
; RIA_ERRNO, in cc65's numbering (set at start-up, init.asm), through
; one table, as GW-BASIC words them. Anything else is "Device I/O Error".
; ============================================================
ria_error:
        jsr     ria_errno
        jmp     ERROR                   ; (which empties the XSTACK)

; ria_errno — errno_num for the RIA operation that just failed. errno_num — X =
; the BASIC error for the errno in A (low) and Y (high), through the one
; table (and header.asm fatal_errno). A and Y changed.
ria_errno:
        lda     RIA_ERRNO
        ldy     RIA_ERRNO+1
errno_num:
        ldx     #ERR_DEVIO
        cpy     #0
        bne     @rts
        tay
        cpy     #size(errno_errors)
        bcs     @rts
        ldx     errno_errors,y
@rts:   rts

errno_errors:
        uint8   [
        ERR_DEVIO,                      ; 0
        ERR_NOTFOUND,                   ; 1 ENOENT
        ERR_MEMFULL,                    ; 2 ENOMEM
        ERR_ACCESS,                     ; 3 EACCES
        ERR_DEVUNAVAIL,                 ; 4 ENODEV
        ERR_TOOMANY,                    ; 5 EMFILE
        ERR_FILEOPEN,                   ; 6 EBUSY
        ERR_BADNAME,                    ; 7 EINVAL
        ERR_DISKFULL,                   ; 8 ENOSPC
        ERR_FILEEXISTS,                 ; 9 EEXIST
        ERR_DEVIO,                      ; 10 EAGAIN
        ERR_DEVIO,                      ; 11 EIO
        ERR_DEVIO,                      ; 12 EINTR
        ERR_DEVIO,                      ; 13 ENOSYS
        ERR_DEVIO,                      ; 14 ESPIPE
        ERR_DEVIO,                      ; 15 ERANGE
        ERR_BADFILENUM                  ; 16 EBADF
        ]

; fd_op — start RIA operation A on file f_cur's descriptor; A, X as
; RIA_SPIN returns them, N = the sign of X (RIA_SPIN's LDX: the callers'
; jmi ria_error reads it). Y is lost.
; fd_opy — the same for the descriptor in Y.
fd_op:
        ldx     f_cur
        ldy     f_fd,x
fd_opy: sty     RIA_A
        jmp     ria_call                 ; extra.asm; N, Z = RIA_SPIN's X

; ============================================================
; Random files, as GW-BASIC has them. Each open random file has a
; record buffer: a page of its own, in the record buffers' region of
; the 64 KB (region.asm), from RBTAB up to VARPG; f_bufhi holds its page
; (the buffer starts at the page's start). An OPEN takes the page at
; VARPG, the variables and the arrays moving up a page to make room; a
; CLOSE gives its page up, what lies above it moving down a page. Every
; page number that points into what moved is fixed up (the FOR frames'
; variables, dialect 5's links, f_bufhi), and every string that FIELD
; put in a buffer that moved (rb_walk); those in the closed file's
; buffer are emptied. FIELD points string variables into a buffer; it
; lies below the strings, so string space never moves or frees them,
; and LSET and RSET write into them in place.
; ============================================================

; ------------------------------------------------------------
; rb_room — before a random file opens: a page free for its record
; buffer; else "Out of memory" (region.asm rg_room).
; ------------------------------------------------------------
rb_room:
        lda     #1
        jmp     rg_room

; ------------------------------------------------------------
; rb_take — file f_cur (in X too) has just opened: its record buffer is
; the page at VARPG, the simple variables and the arrays moving up a
; page (region.asm rg_mv, with their fix-ups); the page is zeros (fresh,
; paging.asm pg_free). rb_room has made sure there is one.
; ------------------------------------------------------------
rb_take:
        lda     VARPG
        sta     f_bufhi,x
        sta     rg_from
        lda     #1
        sta     rg_k
        lda     #$A0                    ; the simple variables move too,
        sta     rg_what                 ; and the FOR frames' with them
        jsr     rg_mv
        ldx     VARPG                   ; its page, just below the simple
        dex                             ; variables now: zeros
        jmp     pg_free

; ------------------------------------------------------------
; rb_free — file X, a random file, is closing: its page is given up, and
; what lies above it (the record buffers above it, the variables, the
; arrays) moves down a page; strings that were FIELDed into it become
; empty, as GW-BASIC does, and those in the buffers above move with
; them (rb_walk). X and LOWTR kept: entering a program line closes every
; file (CLEARC) while LOWTR holds where the line goes.
; ------------------------------------------------------------
rb_free:
        scr_wrap SC_RL, rl_lo, 5
        phx
        lda     LOWTR
        pha
        lda     LOWTR+1
        pha
        lda     f_bufhi,x
        sta     rl_ep                   ; its strings emptied, those above
        inc     a                       ; it down a page
        sta     rl_lo
        sta     rg_from
        lda     VARPG
        sta     rl_hi
        lda     #$FF
        sta     rl_d
        sta     rg_k
        sta     rl_e
        jsr     rb_walk
        jsr     rb_each                 ; (region.asm) the buffers above it
        ldx     #$A0                    ; the variables and the arrays
                                        ; down, and the FOR frames'
        lda     VAREND                  ; (when there are simple variables:
        bne     :+                      ; else no frame is live, and SAVSTK
        lda     VAREND+1                ; may be from another time: CLEARC)
        cmp     VARPG
        bne     :+
        ldx     #$80
:       stx     rg_what
        jsr     rg_mv
        pla
        sta     LOWTR+1
        pla
        sta     LOWTR
        plx
        rts

; rb_walk — the walk over every string descriptor (temporaries,
; variables, arrays: string.asm dsc_walk), with rb_desc fixing each one up.
rb_walk:
        lda     #<rb_desc
        ldx     #>rb_desc
        jmp     dsc_each

; rb_desc — from dsc_walk's CHECK_VARIABLE: the descriptor at INDEX (page
; gc_pg) has a length that is not 0; A = its text's page, X its low
; byte, Y = the offset of the page byte. Text in pages rl_lo up to rl_hi
; (not included) moves rl_d pages; with bit 7 of rl_e, text in page
; rl_ep is gone, so the string becomes empty.
rb_desc:
        bbr7    rl_e,@mv
        cmp     rl_ep
        beq     @empty
@mv:    cmp     rl_lo
        bcc     @done                   ; below what moved
        cmp     rl_hi
        bcs     @done                   ; above it
        adc     rl_d                    ; (C=0)
@put:   pha
        lda     gc_pg                   ; (written)
        jsr     pg_vw
        pla
        sta     (INDEX),y
@done:  jmp     CHECK_BUMP
@empty: dey                             ; its length, 0
        dey
        lda     #0
        bra     @put

; ============================================================
; FIELD [#]n, width AS v$ [, width AS v$ ...] — the variables point
; into file n's record buffer, one after another from its start. More
; than the record length: "FIELD overflow".
; ============================================================
FIELD:
        scr_hold SC_FIELD, lset_len, 1, f_rnd, 1, fld_used, 1
        jsr     rnd_file
        stz     fld_used
@next:  lda     (TXTPTR)
        cmp     #','
        bne     @done
        jsr     GTBYTC                  ; the width
        phx
        jsr     o5x_as
        jsr     line_var                ; FORPNT = the string variable
        pla
        sta     lset_len
        clc
        adc     fld_used
        bcs     @over
        jsr     rnd_cur                 ; (a width or subscript may have
        cmp     f_reclen,x
        beq     :+
        bcs     @over                   ; called EOF of another file)
:       pha
        jsr     fp_map                  ; misc1.asm: INDEX, the descriptor
        scr_take SC_PS, ps_old, 3
        ldy     #2                      ; (written); its old value kept
:       lda     (INDEX),y
        sta     ps_old,y
        dey
        bpl     :-
        ldx     f_rnd
        lda     fld_used                ; the buffer's page, at fld_used
        ldy     #1
        sta     (INDEX),y
        lda     f_bufhi,x
        iny
        sta     (INDEX),y
        lda     lset_len
        sta     (INDEX)
        lda     ps_old                  ; the old value dies (gc.asm)
        ldx     ps_old+1
        ldy     ps_old+2
        scr_drop SC_PS, ps_old, 3
        jsr     sp_free
        pla
        sta     fld_used
        bra     @next
@over:  jmp     rb_over
@done:  rts

; rnd_file — [#]n at TXTPTR: an open random file; X, f_cur and f_rnd.
; rnd_file1 — the same for the file number in X, 1 to 15.
; An expression after it may call EOF, LOC or LOF of another file, which
; moves f_cur, so rnd_cur sets it again from f_rnd.
rnd_file:
        jsr     fnum_open
rnd_file1:
        lda     #FM_RANDOM
        jsr     fmode_check
        stx     f_rnd
rnd_cur:
        ldx     f_rnd
        stx     f_cur
        rts

; ============================================================
; LSET v$ = x$ and RSET v$ = x$ — x$ goes into v$'s own bytes, at the
; left or the right, cut to v$'s length or filled with spaces. v$ may
; be any string variable; one whose text is in the program gets a copy
; of its own first, as GW-BASIC does. An empty v$ stays empty.
; ============================================================
LSET:   sec
        .byte   $24                     ; BIT zp: skips the CLC
RSET:   clc
        scr_hold SC_LSET, lset_len, 1, lset_flag, 2
        ror     lset_flag
        jsr     line_var                ; FORPNT = the variable
        jsr     str_own                 ; (string.asm) A,Y: its descriptor
        jsr     CHKEQ
        jsr     FRMSTK                  ; A = its length, INDEX = its text
        scr_take SC_MV, mv_cnt, 3       ; (mv_cnt+1 is kept from one move
        jsr     @put                    ; to the next)
        scr_drop SC_MV, mv_cnt, 3       ; (string.asm: its temporary freed
        jmp     fr_late                 ; once it is put)
@put:   pha
        lda     FORPNT                  ; DEST = the descriptor's RAM
        sta     DEST                    ; address, written
        lda     FORPNT+1
        jsr     pg_vw
        sta     DEST+1
        plx
        lda     (DEST)
        beq     @done
        sta     lset_len
        ldy     #1                      ; DEST: v$'s text, a 64 KB address
        lda     (DEST),y
        pha
        iny
        lda     (DEST),y
        sta     DEST+1
        pla
        sta     DEST
        cpx     lset_len                ; X = the bytes of x$ that go in
        bcc     :+
        ldx     lset_len
:       stx     mv_cnt                  ; (text.asm mv_down and mv_fill: v$
        stz     mv_cnt+1                ; and x$ may each cross a page)
        lda     lset_len                ; the spaces: the rest
        sec
        sbc     mv_cnt
        sta     lset_pad
        bbr7    lset_flag,@right
        jsr     mv_down                 ; LSET: x$, then the spaces
        bra     @pad
@right: lda     mv_cnt                  ; RSET: the spaces, then x$
        pha
        jsr     @pad
        pla
        sta     mv_cnt
        jmp     mv_down
@pad:   lda     lset_pad                ; (DEST: past what went before)
        sta     mv_cnt                  ; (mv_cnt+1 is 0 still)
        lda     #' '
        jmp     mv_fill
@done:  rts

; ============================================================
; GET [#]n[,record] and PUT [#]n[,record] — read or write record n of
; a random file, from 1; with no record, the one after the last.
; Records run to 4,294,967,295, as GW-BASIC 3.23 takes them as doubles;
; others are "Bad record number". GET past the end of the file reads
; zeros where there is nothing, as GW-BASIC (and Altair BASIC) did,
; and EOF is true when the record does not lie wholly inside the file,
; as GW-BASIC 3.23 has it; PUT leaves EOF alone. On a device the record
; number is not used: GET waits for a record's worth of bytes, and
; Ctrl-C breaks the wait.
; ============================================================
GET:    clc
        .byte   $24                     ; BIT zp: skips the SEC
PUT:    sec
        scr_hold SC_GETPUT, rnd_put, 1
        ror     rnd_put
        jsr     g_gp                    ; (gfx.asm) the graphics form
        jsr     fnum_nz              ; as GW-BASIC 3.23: 0 is "Bad file
                                        ; number"; any other number that
                                        ; is not an open random file, up to
        cpx     #F_MAX+1                ; 255, "Bad file mode"
        jcs     fm_bad
        scr_hold SC_GETPUT, rnd_cnt, 2
        jsr     rnd_file1
        jsr     CHRGOT
        beq     @next
        jsr     CHKCOM
        jsr     FRMNUM
        scr_hold SC_GETPUT, f_pos, 13
        jsr     rnd_cur                 ; (the record may call EOF, LOC or
        jsr     rec_get                 ; LOF of another file)
        bra     @have
@next:  scr_hold SC_GETPUT, f_pos, 13
        ldx     f_cur                   ; the last one, plus 1
        ldy     #rnd_rec-f_pos
        jsr     rec_rd
        ldx     #<-4
:       inc     z:rnd_rec+4,x           ; (zero page wraps)
        bne     @have
        inx
        bne     :-
        bra     bad_rec
@have:  ldx     f_cur
        lda     f_mode,x
        bmi     :+                      ; a device: f_bpos is its f_lab
        stz     f_bpos,x                ; PRINT # and INPUT # start again
        jsr     rec_offset              ; f_pos = where the record starts
        ldx     f_cur                   ; (checked before LOC moves)
:       lda     rnd_rec                 ; LOC's record
        sta     f_rec,x
        lda     rnd_rec+1
        sta     f_rec+F_MAX,x
        lda     rnd_rec+2
        sta     f_rec+2*F_MAX,x
        lda     rnd_rec+3
        sta     f_rec+3*F_MAX,x
        lda     f_mode,x
        bmi     rnd_dev
        bbs7    rnd_put,@put
        lda     #1                      ; a seek past the end would
        ldx     #fs_num-f_pos           ; lengthen the file, so see where
        jsr     f_rewind                ; the end is first: fs_num
        jsr     rb_mapw                 ; the buffer, looked up now: no
                                        ; lookup from rd_mem's push till
                                        ; its last byte is pulled
        ldx     #<-4                    ; fs_num - f_pos - 1: C=0 when the
        clc                             ; record starts at or past the
:       lda     z:fs_num+4,x            ; end, and nothing is read
        sbc     z:f_pos+4,x             ; (zero page wraps)
        inx
        bne     :-
        ldy     #0
        bcc     @fill
        jsr     f_setpos                  ; to the record; Y = 0 after it
        ldx     f_cur
        lda     f_reclen,x
        jsr     rd_mem                  ; (console.asm)
@fill:  ldx     f_cur                   ; Y bytes were read: EOF (bit 7)
        tya                             ; unless the record was read whole
        eor     f_reclen,x              ; (GW-BASIC 3.23: record * length
        beq     :+                      ; past LOF)
        lda     #$FF
:       sta     f_la,x
@zero:  tya                             ; zeros past the end
        cmp     f_reclen,x
        beq     @done
        lda     #0
        sta     (DEST),y
        iny
        bra     @zero
@done:  rts
@put:   jsr     f_setpos                  ; (past the end, the OS fills the
                                        ; gap with zeros)
        bra     rnd_write               ; EOF stays as the last GET left it

bad_rec:
        ldx     #ERR_BADREC
        jmp     ERROR

; A device: GET waits for each byte of the record; PUT writes it.
rnd_dev:
        bbs7    rnd_put,rnd_write
        stz     rnd_cnt
:       jsr     fget                    ; waits; Ctrl-C is a Break
        pha                             ; (the byte is off the XSTACK)
        jsr     rb_mapw
        pla
        ldy     rnd_cnt                 ; the bytes moved so far
        sta     (DEST),y
        iny
        sty     rnd_cnt
        tya
        ldx     f_cur
        cmp     f_reclen,x
        bne     :-
        rts

; rnd_write — write file f_cur's record buffer, as any output is written
; (wr_to, print.asm), file or device alike. out_fd is the terminal's again
; after it, as after an error or a Break (lsav_panic, lsav_abort).
rnd_write:
        ldx     f_cur
        lda     f_fd,x
        sta     out_fd
        stz     INDEX
        lda     f_bufhi,x
        sta     INDEX+1
        lda     f_reclen,x
        jsr     str_map                 ; (string.asm: pinned)
        stz     wr_n
        tay
        jsr     wr_to
        jsr     str_unpin
        tty_fd  lda
        sta     out_fd
        rts

; rec_get — rnd_rec = the record number in FAC, its fraction dropped, as
; GW-BASIC 3.23 does (GET 1,2.9 is record 2; .9 is 0); 1 to
; 4,294,967,295, else "Bad record number".
rec_get:
        jsr     CDBLF                   ; a single as the same double
        bbs7    FACSIGN,bad_rec
        lda     FAC
        cmp     #$A1
        bcs     bad_rec                 ; 2^32 or more
        cmp     #$81
        bcc     bad_rec                 ; under 1
        ldx     #REC_BYTES-1            ; the top 32 bits of the mantissa,
        ldy     #1                      ; shifted right till only the
:       lda     FAC,y                   ; whole part is left
        sta     rnd_rec,x
        iny
        dex
        bpl     :-
        lda     #$A0                    ; (C=1: the CMP #$81)
        sbc     FAC
        beq     @rts
        tax
:       lsr     rnd_rec+3
        ror     rnd_rec+2
        ror     rnd_rec+1
        ror     rnd_rec
        dex
        bne     :-
@rts:   rts

; rec_offset — f_pos = (rnd_rec - 1) * file f_cur's record length,
; where the record starts. Where the OS can go is the OS's to say: the
; seek refuses what it can't reach, through the one table. A start of
; 2^32 or more, which no seek can be given, is "Bad record number".
rec_offset:
        ldx     #<-4                    ; fs_num = rnd_rec - 1, f_pos = 0
        clc                             ; (zero page wraps)
:       lda     z:rnd_rec+4,x
        sbc     #0
        sta     z:fs_num+4,x
        stz     z:f_pos+4,x
        inx
        bne     :-
        ldx     f_cur
        lda     f_reclen,x
        sta     rnd_cnt
@bit:   lsr     rnd_cnt
        bcc     @shift
        ldx     #<-4
        clc
:       lda     z:f_pos+4,x
        adc     z:fs_num+4,x
        sta     z:f_pos+4,x
        inx
        bne     :-
        bcs     @to_bad_rec             ; 2^32 or more
@shift: lda     rnd_cnt
        beq     @end
        asl     fs_num
        rol     fs_num+1
        rol     fs_num+2
        rol     fs_num+3
        bcc     @bit
@to_bad_rec:                            ; more to add, and it is 2^32 or
        jmp     bad_rec                 ; more
@end:   rts

; ============================================================
; MKI$(n), MKS$(n), CVI(s$), CVS(s$) — numbers as the bytes GW-BASIC
; keeps them in: an integer is 2 bytes, low byte first; a single is 4
; bytes of Microsoft Binary Format, the lowest mantissa byte first and
; the exponent last. MBF's exponent bias and mantissa layout are this
; interpreter's own, so MKS$ is its packed number reversed, and CVS
; gives back exactly the number MKS$ was given.
; ============================================================
MKI_FN:
        scr_wrap SC_CV, cv_num, BYTES_VAL
        jsr     CHKNUM
        jsr     RNDINT                  ; GW-BASIC's CINT, Overflow, in
        lda     FAC+2                   ; both dialects: high byte first,
        sta     cv_num                  ; as mk_copy reverses it
        lda     FAC+3
        sta     cv_num+1
        ldy     #1
        bra     mk_copy

MKS_FN:
        scr_wrap SC_CV, cv_num, BYTES_VAL
        jsr     CHKNUM
        ldx     #<cv_num
        ldy     #>cv_num
        jsr     STORE_FAC_AT_YX
        ldy     #3
; mk_copy — a new string of cv_num's first Y+1 bytes, reversed (FAC+1,
; a 64 KB address: string.asm wr64), which is then the result. fp.asm's
; MKD$ too.
mk_copy:
        sty     cv_k
        iny
        tya
        jsr     STRSPA
        ldy     #0
:       ldx     cv_k: #0                ; self-modified: cv_k, the place
                                        ; in cv_num
        lda     cv_num,x
        ldx     #FAC+1
        jsr     wr64
        iny
        dec     cv_k
        bpl     :-
        jmp     PUTNEW                  ; back to UNARY, which just returns

CVI_FN:
        scr_wrap SC_CV, cv_num, BYTES_VAL
        ldy     #1
        jsr     cv_copy
        lda     cv_num                  ; the high byte
        ldy     cv_num+1
        jmp     GIVINT          ; an integer

CVS_FN:
        scr_wrap SC_CV, cv_num, BYTES_VAL
        ldy     #3
        jsr     cv_copy
        jmp     LOAD_FAC_FROM_YA
; cv_copy — the string argument's (GETSTK) first Y+1 bytes, reversed,
; into cv_num; a shorter string is "Illegal function call". (Y,A) =
; cv_num. CVI, CVS and fp.asm's CVD.
cv_copy:
        phy
        jsr     GETSTK                  ; Y = the length, INDEX = the text
        sty     cv_k                    ; (freed once read: fr_late)
        ply
        cpy     cv_k
        jcs     IQERR
        ldx     #0
:       jsr     idx_rd                  ; (string.asm: it may cross a page)
        sta     cv_num,x
        inx
        dey
        bpl     :-
        jsr     fr_late                 ; (string.asm: the string read)
        lda     #<cv_num
        ldy     #>cv_num
        rts

; ============================================================
; Directories, as GW-BASIC has them, in both dialects:
;
;   FILES [spec$]       KILL spec$       NAME old$ AS new$
;   CHDIR path$         MKDIR path$      RMDIR path$
;
; A spec is a directory part, up to its last "/", "\" or ":", and a
; pattern after it, where "*" matches any run of characters and "?" any
; one, ignoring case; "." is a character like any other, as a Linux
; shell has it ("*.*" is the names with a dot). The OS lists every
; entry, so BASIC matches them. Hidden and system entries are left out.
;
; FILES, a KILL with a pattern, and NAME work in frames borrowed from
; the cache (paging.asm pg_borrow): plain RAM that no lookup takes, so
; their RIA operations push and pull with no lookup in between (a lookup that
; misses uses the XSTACK itself). fs_fr holds them (0: none); they go
; back at the statement's end, and io_restore gives back any left after
; an error or a Break (fs_give).
;   A, fs_fr[0] the spec: its directory part, then its pattern, then a
;               0 (fs_copy; a spec is at most 255 bytes). FILES's header
;               puts the listed path over it, so FILES copies it again.
;               NAME: the new name.
;   B, fs_fr[1] an entry's name, from READDIR, ending with a 0. FILES's
;               header: the current directory.
;   C, fs_fr[2] FILES's header: the named drive's folder.
; FILES borrows 3, KILL 2 and NAME 1, so with CHRGET's pinned frame 4
; frames are enough (the test build's CACHE_FRAMES). A is filled from
; the spec before B and C are borrowed: its lookups still have a frame.
; ============================================================
FA_HIDSYS       = $06                   ; fattrib: Hidden, System
FA_DIR          = $10                   ; fattrib: Directory

; dir_fd — the open directory, $FF none: dir_close's operand.
fs_pat          = f_pos                 ; the pattern (fs_copy): f_pos is
                                        ; idle in FILES and KILL, and
                                        ; pu_number leaves it alone
; fs_desc, fs_len and the directory statements' other bytes are in zero
; page's scratch run (ram.asm).

; fs_eval — a string expression at TXTPTR: its descriptor in fs_desc,
; still a temporary.
fs_eval:
        jsr     FRMEVL
        jsr     CHKSTR
        scr_hold SC_FSD, fs_desc, 1, fs_desch, 1
        lda     FAC_LAST-1
        sta     fs_desc
        lda     FAC_LAST
        sta     fs_desch
        rts

; fs_give — every frame in fs_fr goes back to the cache (FILES, KILL,
; NAME, and io_restore). A, X and Y changed.
fs_give:
        ldy     #2
@fr:    lda     fs_fr,y
        beq     :+
        jsr     pg_give
        lda     #0
        sta     fs_fr,y
:       dey
        bpl     @fr
        rts

; fs_take — fs_len, A and INDEX: fs_desc's string (its length and
; text), which stays a temporary till fs_drop, once the RIA operation that
; reads it is done (a free may slide strings over it: gc.asm sp_free; and
; no lookup may come between the pushes and the call). An error frees it
; with the rest (gc.asm tmp_drop). An empty name is the OS's to judge, as
; any other.
fs_take:
        lda     fs_desc
        ldy     fs_desch
        jsr     fr_get                  ; (string.asm)
        sta     fs_len
        rts
; fs_drop — fs_desc's temporary freed (string.asm FRETMP). A kept; X and
; Y changed.
fs_drop:
        pha
        lda     fs_desc
        ldy     fs_desch
        scr_drop SC_FSD, fs_desc, 1, fs_desch, 1
        jsr     FRETMP
        pla
        rts

; fs_op — RIA operation A: C=1 when it failed.
fs_op:  jsr     ria_call                 ; extra.asm
        cpx     #$80                    ; C = the sign of the result
        rts

; name_drop — RIA operation A for the name fs_desc. f_open — open it with
; the flags in A: A = its fd. Each: the name's temporary freed after
; the call (fs_drop); a failure is its RIA error. (OPEN and LOAD's, and
; the directory statements', which are overlays.)
name_drop:
        jsr     name_op
        bra     fs_drop
f_open: tax
        lda     #open_file.op
        bra     name_drop

; fs_shr — fs_num = fs_num >> X (1 or more places), rounded: plus the
; last bit shifted out: ON TIMER's milliseconds
; (events.asm). X changed; Y kept.
fs_shr:
:       lsr     fs_num+4
        ror     fs_num+3
        ror     fs_num+2
        ror     fs_num+1
        ror     fs_num                  ; C = the bit out
        dex
        bne     :-
        bcc     @rts
:       inc     fs_num,x                ; X = 0: add C (the top byte,
        bne     @rts                    ; shifted, takes the carry)
        inx
        bra     :-
@rts:   rts

; ------------------------------------------------------------
; The directory statements are overlays (overlay.asm): FILES is the group
; directory, the others disk, each in XRAM, copied to the window and called by
; its stub (ov_run); each has its copy of fsdir.inc. What stays
; resident above (fs_eval, fs_give, fs_take, fs_drop, fs_op, name_drop,
; f_open) and below (fs_shr, dir_close) has resident callers too: OPEN,
; LOAD, SAVE, ON TIMER, init.asm, io_restore. Nothing resident may jump,
; branch or fall into a group: its labels are private (msbasic.asm).
; ------------------------------------------------------------
; disk's entry and table are in overlay.asm (BLOAD and BSAVE, loadsave.asm,
; are disk's too, and come first in the source).
.overlay disk
.segment OV

; ------------------------------------------------------------
; NAME old$ AS new$ — the OS's rename, nothing more: a RIA error goes
; through the errno table. AS is matched as letters.
; ------------------------------------------------------------
ov_name:
        jsr     fs_eval
        lda     fs_desc
        pha
        lda     fs_desch
        pha
        jsr     o5x_as
        jsr     fs_eval_end
        jsr     fs_take                 ; the new name (the later temporary
        ldx     #0                      ; goes first), to frame A: no lookup
        jsr     fs_borrow               ; may come once the old is pushed
        jsr     fs_copy
        jsr     fs_drop                 ; (copied: its temporary is freed)
        lda     fs_len
        sta     fs_len2
        pla
        sta     fs_desch
        pla
        sta     fs_desc
        jsr     fs_take                 ; the old name
        jsr     ria_push_name           ; old, then new on top of it with
        stz     RIA_XSTACK              ; its 0
        ldx     #0
        jsr     fs_page
        lda     fs_len2
        jsr     ria_push_ram
        ldx     #rename.op              ; (a failure gives the frames back:
        jsr     ria_do                   ; ERROR's io_restore)
        jsr     fs_give
        jmp     fs_drop                 ; the old name's temporary

; ------------------------------------------------------------
; CHDIR path$, MKDIR path$ — the RIA operations, nothing more: a RIA error
; goes through the errno table, as every command's does.
; ------------------------------------------------------------
ov_chdir:
        lda     #chdir.op
        .byte   $2C                     ; BIT abs: skips the LDA
ov_mkdir:
        lda     #f_mkdir.op
        pha
        jsr     fs_eval_end
        pla
        jmp     name_drop

; fs_eval_end — fs_eval for a name that ends the statement, checked
; before any RIA operation, as OPEN checks it.
fs_eval_end:
        jsr     fs_eval
        jmp     CHKEND

; ------------------------------------------------------------
; RMDIR path$ — directories only: a file is "Path not found", as
; GW-BASIC 3.23 has it. The OS has one remove call for both, so the type
; is checked first; a RIA error, the stat's or the remove's, goes through
; the errno table.
; ------------------------------------------------------------
ov_rmdir:
        jsr     fs_eval_end
        jsr     fs_stat
        beq     fs_pathnf
        bra     fs_remove

; ------------------------------------------------------------
; KILL spec$ — remove files: a directory is "File not found", as
; GW-BASIC 3.23 has it (the OS has one remove call for both, so the type
; is checked first; any RIA error goes through the errno table). A
; pattern removes every file that matches; none is "File not found".
; ------------------------------------------------------------
ov_kill:
        jsr     fs_eval_end
        jsr     fs_take                 ; the temporary stays for now
        tay
        beq     @one
:       dey                             ; a pattern?
        jsr     idx_rd                  ; (string.asm)
        cmp     #'*'
        beq     kill_pat
        cmp     #'?'
        beq     kill_pat
        tya
        bne     :-
@one:   jsr     fs_stat
        bne     fs_notfound             ; a directory
; fs_remove — remove the file named by fs_desc; its temporary freed
; after the call (name_drop); a failure is its RIA error.
fs_remove:
        lda     #remove.op
        jmp     name_drop
kill_pat:
        ror     fs_spec                 ; bit 7 (C=1: the CMP's)
        jsr     fs_setup                ; A: the spec
        ldx     #1                      ; B: the names
        jsr     fs_borrow
kill_again:
        jsr     fs_opendir
kill_next:
        jsr     fs_readdir
        bcs     fs_finish
        lda     fs_attr
        and     #FA_DIR
        bne     kill_next
        stx     fs_found                ; (X: fs_readdir's, not 0)
        jsr     dir_close               ; the OS lists the directory again
        lda     fs_dlen                 ; after each removal
        clc
        adc     fs_nlen
        bcs     fs_badname              ; a path over 255 bytes
        ldx     #1                      ; the path: the name, then the
        jsr     fs_page                 ; directory part under it
        lda     fs_nlen
        jsr     ria_push_ram
        jsr     fs_pushdir
        ldx     #remove.op
        jsr     ria_do
        bra     kill_again

; fs_stat — stat the name fs_desc: Z=0 when it is a directory; a
; failure is a RIA error.
fs_stat:
        lda     #f_stat.op
        jsr     name_op
        ldx     #12                     ; fsize, fdate, ftime, crdate,
        jsr     fs_skip                 ; crtime: 12 bytes, then fattrib
        ria_zxstack
        and     #FA_DIR
        rts

; ria_push_ram — push A bytes at INDEX in plain RAM (a borrowed frame)
; onto RIA_XSTACK in reverse order, as extra.asm's ria_push_name does for
; a string: no lookup, no pin. A, X and Y changed. None pushes nothing.
ria_push_ram:
        tay
        beq     :+
        jsr     str_ram                 ; (string.asm)
        jmp     rp_loop                 ; (extra.asm)
:       rts

fs_pathnf:
        ldx     #ERR_PATHNF
        .byte   $2C                     ; BIT abs: skips the LDX
fs_badname:
        ldx     #ERR_BADNAME
        .byte   $2C                     ; into fsdir.inc's fs_notfound
        .include "fsdir.inc"

.end

; ------------------------------------------------------------
; FILES [spec$] — prints a directory: its absolute path, then the
; entries that match, one to a line: " <DIR> name" for a directory, else
; the size as PRINT USING "######" has it or, past 999999 bytes, "###.#"
; in K, M or G and the letter (1024-based; a size that would round to
; 1000.0 of a unit is shown in the next, as 1.0), then a space and the
; name. A name longer than the terminal's width less 7 is cut to fit and
; its last 3 characters become "...". The output pages at --More--, as
; LIST's does. No match is "File not found".
; ------------------------------------------------------------
.overlay directory
.segment OV
; The group's entry, at the window's start: A, Z and C as CHRGET left
; them (CHRGOT gives them again). FILES is its only statement.
        jsr     CHRGOT
        stz     fs_spec                 ; no spec: every entry. Z is the
        beq     :+                      ; statement's CHRGET (STZ keeps it)
        dec     fs_spec
        jsr     fs_eval                 ; a name ends the statement, checked
        jsr     CHKEND                  ; before any RIA operation, as OPEN's is
:       jsr     fs_setup                ; A: the spec
        jsr     fs_opendir              ; a bad path fails before the header
        PAGER_ARM                       ; --More--, as LIST has it (macros.asm)
        ldx     #1                      ; B and C
        jsr     fs_borrow
        ldx     #2
        jsr     fs_borrow
        jsr     fs_header
        lda     fs_dlen                 ; the header's path went over the
        beq     @next                   ; spec: copied again, with C given
        lda     fs_fr[2]                ; back for its lookups
        stz     fs_fr[2]
        jsr     pg_give
        jsr     fs_take
        jsr     fs_copy
@next:  jsr     fs_readdir
        bcs     fs_finish
        stx     fs_found                ; (X: not 0)
        jsr     fs_entry
        bra     @next

        .include "fsdir.inc"

; fs_chdir0 — CHDIR to the first A bytes of the spec (frame A).
fs_chdir0:
        ldx     #0
; fs_chdir — CHDIR to the first A bytes of the borrowed frame X (0 to 2:
; fs_fr); C=1 when it failed.
fs_chdir:
        ldy     fs_fr,x
        sty     INDEX+1
        stz     INDEX
        tay                             ; (not 0)
        jsr     str_ram                 ; (string.asm)
        jsr     rp_loop                 ; (extra.asm)
        lda     #chdir.op
        jmp     fs_op

; cwd_page — GETCWD to the borrowed frame X, INDEX at it: C=0, A = its
; length (not 0); C=1 when it failed.
cwd_page:
        jsr     fs_page
        lda     #getcwd.op
        jsr     fs_op
        bcs     @fail
        jsr     fs_name                 ; (255 at most: dir.c; C kept)
        sta     fs_c
        bne     cwd_rts
@fail:  ria_zxstack
        sec
cwd_rts:
        rts

; fs_header — print the absolute path of the directory listed, in lines
; of the terminal's width. The OS resolves it: CHDIR to the directory
; part, GETCWD, then CHDIR back to where the drive it names was, and to
; the directory that was current. A path the OS can't give (GETCWD's
; ERANGE) is no line at all.
; The frames (above): the current directory in B, the drive's folder in
; C, the listed path in A, over the spec.
fs_header:
        lda     tty_width               ; the lines (fs_w), and a name at
        sta     fs_w                    ; most 7 less (fs_nm, fs_entry):
                                        ; when that is less than 0 it is 249
                                        ; up, more than a line holds, so all
                                        ; of it
        sec
        sbc     #7
        sta     fs_nm
        stz     fs_ylen
        ldx     #1                      ; the current directory, to B
        jsr     cwd_page
        bcs     cwd_rts
        ldx     fs_dlen
        beq     @print                  ; A = its length
        sta     fs_olen
        jsr     fs_path                 ; a drive named? its folder, to C
        ldy     #0
:       lda     (STRNG1),y
        iny
        cmp     #':'
        beq     @drive
        cpy     fs_dlen
        bne     :-
        bra     @go
@drive: tya                             ; the drive name, its colon too
        jsr     fs_chdir0
        bcs     @back
        ldx     #2
        jsr     cwd_page
        bcs     @back
        sta     fs_ylen
@go:    lda     fs_dlen                 ; the directory part
        jsr     fs_chdir0
        bcs     @back
        ldx     #0                      ; its path, over the spec (opened
        jsr     cwd_page             ; already)
@back:  php                             ; C=1: no path (fs_chdir0's
                                        ; or cwd_page's)
        lda     fs_ylen                 ; back to the drive's folder
        beq     :+
        ldx     #2
        jsr     fs_chdir
:       lda     fs_olen                 ; and to the current directory
        ldx     #1
        jsr     fs_chdir
        plp
        bcs     @rts
        ldx     #0
        jsr     fs_page
@print:                                 ; fs_c bytes (cwd_page's) at
        lda     INDEX+1                 ; INDEX, a page's start, in lines
        sta     fs_tmp+1                ; of fs_w; fs_tmp: the place in them
        stz     fs_tmp
@line:  lda     fs_c
        sec
        sbc     fs_tmp
        beq     @rts
        cmp     fs_w
        bcc     :+
        lda     fs_w
:       tax
        ldy     fs_tmp
        sty     INDEX
        ldy     fs_tmp+1
        sty     INDEX+1
        clc
        adc     fs_tmp
        sta     fs_tmp
        txa
        jsr     str_ram                 ; (string.asm)
        jsr     strprt_m                ; (print.asm)
        jsr     CRDO
        bra     @line
@rts:   rts

; fs_entry — print the entry fs_readdir has read: " <DIR> " or its
; size, PRINT USING's "######" (bytes) or "###.#" and K, M or G, and a
; space; then its name, cut to fs_nm with "..." when longer.
fs_entry:
        lda     fs_attr
        and     #FA_DIR
        beq     @file
        lda     #<fs_dirpre
        ldy     #>fs_dirpre
        jsr     STROUT                  ; (print.asm)
        bra     @name
@file:  jsr     float_fs                ; FAC = the size, made a double
        jsr     FRCFLT                  ; (eval.asm) so every digit is
        jsr     CDBLF                   ; exact (fp.asm)
        ldx     #0                      ; X = the limits it reaches
:       txa
        asl     a
        asl     a
        tay
        lda     fs_num
        cmp     fs_lims,y
        lda     fs_num+1
        sbc     fs_lims+1,y
        lda     fs_num+2
        sbc     fs_lims+2,y
        lda     fs_num+3
        sbc     fs_lims+3,y
        bcc     :+
        inx
        cpx     #3
        bne     :-
:       scr_drop SC_FSNUM, fs_num, 5
        lda     #6                      ; "######"
        ldy     #0
        dex
        bmi     @put                    ; up to 999999: bytes
        lda     FAC                     ; / 2^10, 2^20 or 2^30
        sec
        sbc     fs_shift,x
        sta     FAC
        lda     #3                      ; "###.#"
        ldy     #2
@put:   sta     pu_e                    ; the field (using.asm), as
        sty     pu_c                    ; PRINT USING sets it
        stz     pu_flags                ; (fs_dlen's byte: dead here)
        phx
        jsr     pu_number
        plx
        bmi     :+
        lda     fs_units,x
        jsr     OUTDO
:       jsr     OUTSP
@name:  ldx     #1                      ; INDEX = the name (frame B)
        jsr     fs_page
        lda     fs_nm
        cmp     fs_nlen
        bcs     @all                    ; it fits (C=1)
        sbc     #2                      ; C=0: fs_nm - 3, then "..."
        bcs     @cut                    ; (fs_nm under 3: all of it)
@all:   lda     fs_nlen
        clc
@cut:   php
        jsr     str_ram                 ; (string.asm)
        jsr     strprt_m                ; (print.asm)
        plp
        bcc     @nl
        ldx     #3
        lda     #'.'
:       jsr     OUTDO
        dex
        bne     :-
@nl:    jmp     CRDO

fs_dirpre:      .byte   " <DIR> ", 0
fs_lims:        uint32  [
                1000000,                ; past 999999: K
                1023949,                ; size / 1024 rounds to 1000.0: M
                1048523572              ; size / 2^20 rounds to 1000.0: G
                ]
fs_units:       .byte   "KMG"
fs_shift:       uint8   10, 20, 30      ; div = 2^shift

.end

; dir_close — close the directory FILES or KILL has open, if any. Also
; called after an error or a break (io_restore).
dir_close:
        ldy     dir_fd: #$FF            ; self-modified: dir_fd
        bmi     :+
        lda     #f_closedir.op
        jsr     fd_opy
        lda     #$FF
        sta     dir_fd
:       rts
