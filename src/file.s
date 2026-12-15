; Picocomputer BASIC files, as GW-BASIC 3.23 has them, the same in both
; dialects (file I/O is one implementation; dialect 4 lacks only WRITE
; to the screen).
;
;   OPEN mode$,[#]n,name$[,reclen]     both dialects; mode O, I, A or R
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
; -1 is an OS error, and a write that takes nothing is tried again
; (Ctrl-C breaks the wait).
;
; Files are read a byte at a time with one byte of look-ahead kept per
; file: EOF fills it to see whether more is coming, and a CR keeps the
; byte after it there unless it is the LF of a CR LF.

.segment "CODE"

; ------------------------------------------------------------
; The file table: one array per field, a byte for each file number, 1
; to F_MAX. Each name is the byte before its array (there is no file 0),
; so a file number in X indexes it directly: name,x. Every index is a
; file number checked to be 1 to F_MAX (fnum_check, o5_fnum_nz and GET's
; test, close_file's own, EOF(0)'s), or a loop from F_MAX down to 1.
; ------------------------------------------------------------
F_MAX           = 15

FM_INPUT        = 1                     ; f_mode, as GW-BASIC's MD.SQI..
FM_OUTPUT       = 2
FM_RANDOM       = 3
FM_APPEND       = 4                     ; OPEN only: becomes FM_OUTPUT
FM_DEVICE       = $80                   ; bit 7: a device, not a file

LFTAB:          .res F_MAX              ; the OS file descriptor
f_fd            = LFTAB-1
f_mode_t:       .res F_MAX              ; 0 closed, else FM_* | FM_DEVICE
f_mode          = f_mode_t-1
f_reclen_t:     .res F_MAX              ; record length, 1-255
f_reclen        = f_reclen_t-1
f_bufhi_t:      .res F_MAX              ; random: the record buffer's page
                                        ; in the 64 KB (rb_take; it starts
                                        ; at the page's start)
f_bufhi         = f_bufhi_t-1
; OPEN zeroes the arrays from f_reclo to f_la in one loop: keep them
; together, in any order.
f_reclo_t:      .res F_MAX              ; random: record last read/written,
f_reclo         = f_reclo_t-1           ;  low byte first (LOC). Sequential
f_rechi_t:      .res F_MAX              ;  output: the OPEN's position, its
f_rechi         = f_rechi_t-1           ;  low 24 bits (LOC)
f_recbk_t:      .res F_MAX
f_recbk         = f_recbk_t-1
.if DOUBLES
f_rec4_t:       .res F_MAX              ; random: the record's top byte
f_rec4          = f_rec4_t-1
.endif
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
f_bpos_t:       .res F_MAX
f_bpos          = f_bpos_t-1
f_lab           = f_bpos
f_col_t:        .res F_MAX              ; PRINT # column
f_col           = f_col_t-1
f_la_t:         .res F_MAX              ; look-ahead: 0 none, 1 f_lab holds
f_la            = f_la_t-1              ;  a byte, $FF end of file seen.
                                        ;  A random file: $FF when the
                                        ;  last GET's record did not lie
                                        ;  wholly inside the file (EOF)
o5_fzero_n      = (f_la - f_reclo) / F_MAX + 1

; f_cur, f_pos, f_save, f_cnt, f_new_mode, f_new_len, lin_semi, mw_tok,
; rnd_cnt, rl_lo, rl_hi, rl_d, rl_ep, rl_e, rnd_rec, lset_len,
; fs_num, fs_c and fs_dlen are in ram.s: in zero page but f_save
; (BUFFERS). f_cnt, f_new_mode, f_new_len, lin_semi, mw_tok, the rl_,
; lset_len, fs_c and fs_dlen share st_u, the statements' union.
f_in:           .byte 0                 ; the file INPUT # reads: a subscript
                                        ; may call EOF, which moves f_cur
f_err:          .byte 0                 ; a close failed, not yet raised:
f_errno:        .res 2                  ;  its RIA_ERRNO (close_raise)
clr_keep:       .byte 0                 ; CLEARC keeps a close error (edit)
tty_posx:       .byte 0                 ; terminal column during PRINT #
; Random files
.if DOUBLES
REC_BYTES       = 4                     ; a record number's bytes
.else
REC_BYTES       = 3
.endif
; f_rnd, f_new_num, mw_want, rnd_put, rnd_eof, fld_used, lset_flag and
; lset_pad are statements' own, in INBUF (in_u, ram.s).
cv_num:         .res BYTES_VAL          ; MKS$, CVS, MKD$, CVD: a packed number

; ============================================================
; OPEN
; ============================================================
OPEN:
        jsr     FRMEVL                  ; the mode, or (keyword form) the name
        jsr     CHRGOT
        cmp     #','
        bne     open_keyword
        ; Letter form: as GW-BASIC, the first letter of the mode string
        ; picks the mode, in either case.
        jsr     FRESTK                  ; A = length, INDEX = the text (the
        tay                             ; temporary freed once it is read:
        beq     open_badmode            ; fr_late)
        ldy     #0
        jsr     idx_rd                  ; (string.s: in the 64 KB)
        jsr     fr_late
        and     #$DF
        ldx     #open_letters_end - open_letters
:       cmp     open_letters-1,x
        beq     open_mode
        dex
        bne     :-
open_badmode:
        ldx     #ERR_BADMODE
        jmp     ERROR
open_mode:
        stx     f_new_mode              ; FM_* is the letter's place
        jsr     CHKCOM
        jsr     open_fnum
        jsr     CHKCOM
        jsr     open_name
        jsr     CHRGOT
        beq     open_go
        jsr     CHKCOM
        jsr     open_reclen
        bra     open_go

open_letters:
        .byte   "IORA"                  ; FM_INPUT, FM_OUTPUT, FM_RANDOM, FM_APPEND
open_letters_end:

; OPEN name$ [FOR mode] AS [#]n [LEN=reclen]. FOR and INPUT are
; keywords; OUTPUT, APPEND, RANDOM and AS are matched as letters.
open_keyword:
        jsr     open_name1
        lda     #FM_RANDOM              ; no FOR: random, as GW-BASIC
        sta     f_new_mode
        jsr     CHRGOT
        cmp     #TOKEN_FOR
        bne     @as
        jsr     CHRGET
        cmp     #TOKEN_INPUT
        bne     @words
        lda     #FM_INPUT
        sta     f_new_mode
        jsr     CHRGET
        bra     @as
@words: ldy     #o5_mw_modes_end - o5_mw_modes - 1
:       lda     o5_mw_modes,y           ; RANDOM, APPEND, OUTPUT: no word
        sta     f_new_mode              ; is the start of another, so the
        ldx     o5_mw_offs,y            ; order does not matter
        phy
        jsr     match_word
        ply                             ; (C kept)
        bcc     @as
        dey
        bpl     :-
        jmp     SYNERR
@as:    jsr     o5x_as
        jsr     open_fnum
        jsr     CHRGOT
        cmp     #$FF                    ; LEN is a function: $FF, its token
        bne     open_go
        ldy     #1
        jsr     txt_pk                  ; (the next page's, if it crosses)
        cmp     #TOKEN_LEN
        bne     open_go
        jsr     CHRGET
        jsr     CHRGET
        jsr     CHKEQ
        jsr     open_reclen

; Every argument is read; open the file. The checks come in GW-BASIC
; 3.23's order: the file number 0 (open_fnum); a record length below 1;
; a file number above 15; a record length above 255; the file open
; already. The name, even an empty one, is the OS's to judge.
open_go:
        jsr     CHKEND                  ; as GW-BASIC: checked before opening
        lda     f_new_len+1
        bmi     @to_iqerr
        ora     f_new_len
        bne     @past_iqerr
@to_iqerr: jmp     IQERR
@past_iqerr:
        ldx     f_new_num
        jsr     fnum_check
        lda     f_new_len+1
        bne     @to_iqerr
        lda     f_mode,x
        beq     :+
        ldx     #ERR_FILEOPEN
        jmp     ERROR
:       lda     f_new_mode              ; a random file needs room for its
        cmp     #FM_RANDOM              ; record: found before the open,
        bne     :+                      ; taken after it
        jsr     rb_room
:       jsr     fs_take                 ; the name, pushed (its temporary
        jsr     fs_push                 ; freed after the OS call: fs_drop)
        ldx     f_new_mode
        lda     open_flags-1,x
        jsr     ria_open
        jcs     os_error
        pha                             ; the name's temporary freed, now
        jsr     fs_drop                 ; that the OS has read it
        pla
        ldx     f_new_num
        stx     f_cur
        sta     f_fd,x
        lda     f_new_len
        sta     f_reclen,x
        ldy     #o5_fzero_n             ; f_reclo .. f_la, f_bpos and f_col
        clc                             ; among them, all 0
:       stz     f_reclo,x
        txa
        adc     #F_MAX                  ; (C stays 0: under 256)
        tax
        dey
        bne     :-
        jsr     f_tell                  ; a file can tell where it is;
        ldx     f_cur                   ; a device can't (C=1: f_tell's,
        lda     #FM_DEVICE              ; through the LDX and LDA)
        bcs     @kind
        lda     f_new_mode              ; output and append: LOC counts the
        cmp     #FM_RANDOM              ; bytes written from here, the end
        beq     @file                   ; for append (GW-BASIC 3.23)
        lda     f_pos
        sta     f_reclo,x
        lda     f_pos+1
        sta     f_rechi,x
        lda     f_pos+2
        sta     f_recbk,x
@file:  lda     #0
@kind:  sta     mw_want
        lda     f_new_mode
        cmp     #FM_APPEND              ; append writes as output
        bne     :+
        lda     #FM_OUTPUT
:       ora     mw_want
        sta     f_mode,x
        lda     f_new_mode              ; (f_new_mode's last use)
        cmp     #FM_RANDOM
        jeq     rb_take
        rts

open_flags:
        .byte   O_RDONLY                        ; FM_INPUT
        .byte   O_WRONLY | O_CREAT | O_TRUNC    ; FM_OUTPUT
        .byte   O_RDWR | O_CREAT                ; FM_RANDOM
        .byte   O_WRONLY | O_CREAT | O_APPEND   ; FM_APPEND

; The name: a string, kept as a temporary (fs_desc) until open_go.
; Nothing between can change fs_desc: the arguments after it are
; expressions, and no function touches it.
open_name:
        jsr     FRMEVL
open_name1:
        jsr     o5_fs_eval1
        lda     #128                    ; the default record length
        sta     f_new_len
        stz     f_new_len+1
        rts

; A record length: an integer, else "Overflow"; open_go checks it is 1
; to 255.
open_reclen:
        jsr     FRMNUM
        jsr     RNDINT
        lda     FAC_LAST
        sta     f_new_len
        lda     FAC_LAST-1
        sta     f_new_len+1
        rts

; The file number: 0 is "Bad file number" at once, as GW-BASIC 3.23 has
; it; one above 15 is found later (open_go).
open_fnum:
        jsr     o5_fnum_nz
        stx     f_new_num
        rts

; ------------------------------------------------------------
; fnum_parse — [#]n at TXTPTR: X = n, 1 to 15, else "Bad file number"
; (over 255, "Illegal function call").
; fnum_open — the same, and the file must be open.
; ------------------------------------------------------------
fnum_parse:
        jsr     fnum_get
fnum_check:
        txa
        beq     fnum_bad
        cpx     #F_MAX+1
        bcs     fnum_bad
        rts
fnum_open:
        jsr     fnum_parse
fnum_isopen:
        lda     f_mode,x
        beq     fnum_bad
        rts
fnum_bad:
        ldx     #ERR_BADFILENUM
        jmp     ERROR

; o5_fnum_nz — fnum_get, and 0 is "Bad file number" (OPEN, GET, PUT).
o5_fnum_nz:
        jsr     fnum_get
        txa
        beq     fnum_bad
        rts

; fnum_get — [#]n at TXTPTR: X = n, 0 to 255, else "Illegal function
; call".
fnum_get:
        jsr     CHRGOT
        cmp     #'#'
        bne     :+
        jsr     CHRGET
:       jmp     GETBYT

; ------------------------------------------------------------
; fmode_check — file X must have been opened in mode A (FM_INPUT or
; FM_OUTPUT), else "Bad file mode". X kept.
; ------------------------------------------------------------
fmode_check:
        jsr     o5_fmode
        bne     :+
        rts

; fmode_not — file X must not have been opened in mode A (FM_INPUT or
; FM_OUTPUT), else "Bad file mode". X kept; A = the mode without
; FM_DEVICE, as EOF_FN uses it.
fmode_not:
        jsr     o5_fmode
        bne     :++
:
        jmp     open_badmode
:
        rts

; o5_fmode — A = file X's mode without FM_DEVICE, compared with A.
o5_fmode:
        sta     @cmp+1                  ; (self-modifying)
        lda     f_mode,x
        and     #$7F
@cmp:   cmp     #0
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
; mw_tok is st_u+3 (ram.s), clear of st_u to st_u+2: OPEN's
; f_new_mode and f_new_len live there across its calls.
match_word:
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
        jsr     txt_inc         ; text.s
.if DIALECT = 5
        ; A name (dialect 5: NAMPFX, its bucket, its letters, var.s): its
        ; letters are compared as typed, as GW-BASIC's SYNCHR compares
        ; raw letters; the word may end inside it, the rest then read as
        ; plain characters (AS2: AS, then 2; OUTPUTAS 2). The rest is no
        ; name, so AS K is a Syntax error (PTRGET).
        cmp     #NAMPFX
        bne     :+
        jsr     txt_inc         ; past the bucket
        bra     @rd
:
.endif
        cmp     #$80
        bcc     @cmp
        cmp     #$FF                    ; C=1: a function, its token
        bcc     :+                      ; follows. C goes on to token_name
                                        ; (program.s: C=1 picks the
                                        ; function names): LDA and INC
                                        ; keep it
        lda     (TXTPTR)
        jsr     txt_inc
:       jsr     token_name              ; INDEX = its name
@intok: lda     (INDEX)
        jsr     o4_incidx               ; program.s; keeps A
        sta     mw_tok                  ; bit 7: the name's last letter
        and     #$7F
        bit     mw_tok
        bpl     :+
        stz     mw_tok
        bra     @cmp
:       sta     mw_tok                  ; (non-zero) inside the name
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
mw_as:          .byte   "AS", 0         ; FLAG: first (o5_mw_offs-1)
mw_base:        .byte   "BASE", 0       ; OPTION BASE (flow1.s)
mw_all:         .byte   "ALL", 0        ; CHAIN ...,ALL (chain.s)
mw_output:      .byte   "OUTPUT", 0
mw_append:      .byte   "APPEND", 0
mw_random:      .byte   "RANDOM", 0     ; FLAG: this 0 is also AS's
                                        ; place (mw_as - mw_words) in the
                                        ; list program.s's cl_word reads
                                        ; from o5_mw_offs-1 (dialect 5)
o5_mw_offs:     .byte   mw_output - mw_words, mw_append - mw_words
                .byte   mw_random - mw_words
o5_mw_modes:    .byte   FM_OUTPUT, FM_APPEND, FM_RANDOM
o5_mw_modes_end:
.assert mw_as = mw_words && o5_mw_offs-1 = mw_random+6, error, "cl_word's AS"


; ============================================================
; CLOSE [[#]n[,[#]n...]] — no number closes every file. A number not
; open is no error, as GW-BASIC.
; RESET — close every file.
; ============================================================
CLOSE:
        beq     RESET                   ; Z: the statement's CHRGET (end)
@list:  jsr     fnum_get                ; [#]n
        jsr     close_file
        bcs     @err
        jsr     CHKMORE                 ; eval.s
        bcs     @list
        rts
@err:   jmp     os_error

RESET:
        jsr     close_all_files
        bra     close_raise

; ------------------------------------------------------------
; close_file — close file X (any number; one not open is left alone).
; C=1 when the OS reported an error closing it (RIA_ERRNO). X kept.
; ------------------------------------------------------------
close_file:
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
; rest are still closed. The first failure is kept for close_raise
; (C=1 while one is kept). Called
; by CLEARC (NEW, RUN, CLEAR, LOAD, and every line entered), END,
; RESET, CLOSE and a dialect switch. While LOAD reads its file, CLEARC
; runs for every line, and the files stay (LOAD has closed them, or ,R
; keeps them). While MERGE reads, a line that goes in closes them, as a
; typed line does: GW-BASIC's MERGE protects only the file it reads
; (NLONLY=1, DSKCOM.ASM 442-445; CLSFIL, GIO86.ASM 880-885), and the
; Altair 4.0 manual says MERGE acts as if the lines were typed (2811-
; 2812). The file MERGE reads is not one of the numbered files.
; ------------------------------------------------------------
close_all_files:
        clc                             ; C=0 for the early returns (LDA
        lda     lsav_chain              ; and STZ keep it): LOAD reads C.
        bne     @done                   ; CHAIN leaves them open (chain.s)
        lda     lsav_fd
        beq     :+
        lda     lsav_merge
        beq     @done
:
        lda     lsav_keep               ; the RUN after LOAD ,R or RUN ,R:
        beq     :+                      ; the files stay open (Altair 4.0
        stz     lsav_keep               ; manual 2-5c; GW-BASIC's RUNFLG)
        rts
:
        jsr     io_restore
        ldx     #F_MAX
@loop:  jsr     close_file
        bcc     :+
        lda     f_err                   ; the first failure is the one
        bne     :+                      ; raised
        dec     f_err
        lda     RIA_ERRNO
        sta     f_errno
        lda     RIA_ERRNO+1
        sta     f_errno+1
:       dex
        bne     @loop
        lda     f_err
        cmp     #1                      ; C=1: one failed
@done:  rts

; close_raise — raise the close error close_all_files kept, through the
; errno table as CLOSE does; return when there is none.
close_raise:
        lda     f_err
        beq     :+
        stz     f_err
        lda     f_errno
        ldy     f_errno+1
        jmp     errno_error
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
        lda     POSX
        sta     tty_posx
        lda     f_col,x
        sta     POSX
        jmp     CHRGOT

; io_restore — output back to the terminal after PRINT # or WRITE #,
; also after an error or a break part-way through one.
io_restore:
        jsr     dir_close               ; FILES or KILL cut short: its
        jsr     fs_give                 ; directory closed, and its (or
                                        ; NAME's) frames given back
        ldx     CURDVC
        bmi     @done
        lda     POSX
        sta     f_col,x
        lda     tty_posx
        sta     POSX
        lda     #$FF
        sta     CURDVC
        lda     tty_fd
        sta     out_fd
@done:  rts

; ------------------------------------------------------------
; WRITE [#n,] list — items separated by commas, strings in quotes,
; numbers without the space for a plus sign, then a new line. Both
; dialects, to the screen too.
; ------------------------------------------------------------
WRITE:
        beq     hop_CRDO                ; Z: the statement's CHRGET
        cmp     #'#'
        bne     write_item
        jsr     file_out_open
        jsr     write_go
        bra     io_restore
write_go:                               ; Z: file_out_open's CHRGOT
        beq     write_end
write_item:
        jsr     FRMEVL
        bit     VALTYP
        bmi     @str
        jsr     FOUTV                   ; Y,A = the number's text
        sta     INDEX
        sty     INDEX+1
        lda     (INDEX)
        cmp     #' '
        bne     :+
        jsr     o4_incidx               ; program.s
:       lda     INDEX
        ldy     INDEX+1
        jsr     STROUT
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
        beq     :+
hop_SYNERR:
        jmp     SYNERR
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
        bne     @to_crdo
        ldx     CURDVC
        lda     f_reclen,x
        clc
        sbc     f_bpos,x                ; the room less the new line's byte
        bcc     @to_crdo                ; none
        tay
:       lda     #' '
        jsr     OUTDO
        dey
        bne     :-
@to_crdo:
hop_CRDO:
        jmp     CRDO

; ============================================================
; INPUT #n, variables — items as GW-BASIC reads them: leading spaces
; are skipped; a string may be in
; quotes; an unquoted string ends at a comma or a line end and loses its
; trailing spaces; a number ends at a space, comma or line end. A line
; end is LF, CR or CR LF (decision "Line endings"), each read as GW-BASIC
; reads CR and an optional LF. The end of the file ends an item; an item
; that finds nothing left, or only spaces, is "Input past end" (see
; in_item).
; ============================================================
INPUT_FILE:
        jsr     file_in_open
@var:   jsr     PTRFOR
        lda     f_in
        sta     f_cur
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
        lda     #TOKEN_INPUT
        jsr     SYNCHR
        cmp     #'#'
        bne     @keys
        jsr     file_in_open
        jsr     line_var
        lda     f_in
        sta     f_cur
        jsr     in_line
        jmp     in_assign

@keys:  stz     lin_semi
        ; LINE INPUT; : Enter leaves the cursor on the line (BASIC-80
        ; 5.0, GW-BASIC's SCNSEM), in both dialects.
        cmp     #';'
        bne     :+
        dec     lin_semi
        jsr     CHRGET
:
        cmp     #'"'
        bne     @var
        jsr     STRTXT                  ; FLAG: C=1 from the cmp (eval.s's
                                        ; STRTXT skips the quote with it)
        jsr     CHRGOT
        cmp     #','                    ; GW-BASIC's QTINP takes either
        beq     :+
        cmp     #';'
        jne     SYNERR
:       jsr     CHRGET
        jsr     STRPRT
@var:   jsr     line_var
        lda     POSX
        pha
        jsr     inlin_nl
        bne     :+                      ; Ctrl-C: Break, CONT asks again
        sec
        jmp     CONTROL_C_TYPED
:       jsr     inbuf_str
        pla
        bit     lin_semi
        bpl     :+
        clc                             ; the cursor stayed after the text
        adc     FAC
        sta     POSX
:       jmp     PUTSTR

; inbuf_str — the text in INBUF, to its 0, made a new string (STRLT2
; copies a buffer's text into string space; an error when it does not
; fit, even after a merge: Out of string space, gc.s):
; a temporary, its descriptor's address in FAC_LAST-1.
; LINE INPUT's line, and INPUT #'s and LINE INPUT #'s string items.
inbuf_str:
        stz     CHARAC
        stz     ENDCHR
        lda     #<INBUF                 ; INBUF's 64 KB address
        ldy     #PG_INBUF
        jmp     STRLT2

; inlin_nl — INLIN with the line editor's newline suppressed when
; lin_semi says so (INPUT; and LINE INPUT;), then turned back on.
; Returns INLIN's A, and Z=1 when it is $03 (Ctrl-C). Used by LINE INPUT
; and input.s's INPUT, which branch on that Z.
inlin_nl:
        lda     lin_semi                ; 0 or $FF; only bit 0 is used
        jsr     @sup
        jsr     INLIN
        pha
        lda     #0
        jsr     @sup
        pla
        cmp     #$03
        rts
@sup:   and     #$01
        tax
        lda     #RIA_ATTR_RLN_SUPPRESS_NL
        jmp     ria_attr_set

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

; ------------------------------------------------------------
; in_item — read one INPUT # item for a variable of type VALTYP into
; the scratch buffer at DEST, ending it with 0. The end of the file
; before the item starts is "Input past end".
; Only spaces are skipped: a line end there ends the item empty, 0 or
; "", as GW-BASIC's INPDOR does (DSKCOM.ASM, ICASLF), so a blank line, or
; a comma at the end of a line, is an item. Both dialects: file I/O is
; one implementation.
; ------------------------------------------------------------
in_item:
        jsr     scratch_setup
@skip:  jsr     fget                    ; leading spaces
        jcs     in_past
        cmp     #' '
        beq     @skip
        cmp     #CR
        beq     in_cr
        cmp     #LF
        beq     in_end
        bit     VALTYP
        bpl     @unq
        cmp     #'"'
        bne     @unq
@q:     jsr     fget                    ; a quoted string: all to the quote
        bcs     in_end
        cmp     #'"'
        beq     @after
        jsr     put
        bcc     @q
        bra     in_end
@after: jsr     fget                    ; after the quote: spaces, then a
        bcs     in_end                  ; comma or a line end is taken
        cmp     #' '
        beq     @after
        cmp     #','
        beq     in_end
        cmp     #CR
        beq     in_cr
        cmp     #LF
        beq     in_end
        jsr     unget
        bra     in_end
@unq:   cmp     #','
        beq     @trim
        cmp     #CR
        beq     @cr
        cmp     #LF
        beq     @trim
        cmp     #' '
        bne     @keep
        bit     VALTYP
        bpl     @after                  ; a space ends a number
@keep:  jsr     put
        bcs     @trim
        jsr     fget
        bcc     @unq
@trim:  ldy     f_cnt                   ; an unquoted string drops its
        beq     in_end                  ; trailing spaces
        dey
        lda     (DEST),y
        cmp     #' '
        bne     in_end
        sty     f_cnt
        bra     @trim
@cr:    jsr     fskip_lf
        bra     @trim
in_cr:  jsr     fskip_lf
in_end: ldy     f_cnt
        lda     #0
        sta     (DEST),y
        rts

; ------------------------------------------------------------
; in_line — read one line for LINE INPUT # into the scratch buffer:
; everything to a line end, which is dropped.
; ------------------------------------------------------------
in_line:
        jsr     scratch_setup
        jsr     fget_req
@l:     cmp     #CR
        beq     in_cr
        cmp     #LF
        beq     in_end
        jsr     put
        bcs     in_end
        jsr     fget
        bcc     @l
        bra     in_end

; ------------------------------------------------------------
; scratch_setup — the item is read into INBUF: DEST = INBUF, room for up
; to LINE_MAX bytes and the 0 after them. INBUF holds no line now: INPUT #
; and LINE INPUT # are statements, and no statement runs while a line
; read into INBUF is still wanted (ram.s, INBUF's users). A
; number's text then takes no string space at all, and a string only
; its own length, when in_assign makes it: a string that does not fit
; is an error there (Out of string space, after a merge: gc.s),
; never a line cut short.
; ------------------------------------------------------------
scratch_setup:
        stz     f_cnt
        lda     #<INBUF
        sta     DEST
        lda     #>INBUF
        sta     DEST+1
        rts

; put — add A to the item (a 0 byte is dropped, as GW-BASIC does).
; C=1 when the item is full: LINE_MAX bytes, INBUF less the 0 after them.
put:
        ora     #0
        beq     @nul
        ldy     f_cnt
        sta     (DEST),y
        iny
        sty     f_cnt
        cpy     #LINE_MAX
        rts
@nul:   clc
        rts

; ------------------------------------------------------------
; in_assign — give the item at DEST to the variable at FORPNT, of type
; VALTYP: a number is read as VAL reads it (what follows the number is
; ignored, as GW-BASIC does).
; ------------------------------------------------------------
in_assign:
        bit     VALTYP
        bmi     @str
        lda     TXTPTR                  ; FIN reads at TXTPTR: kept, as
        sta     STRNG2                  ; a 64 KB place
        lda     TXTPG
        sta     STRNG2+1
        lda     DEST                    ; TXTPTR at DEST-1, in INBUF
        sec                             ; (page 0 of the 64 KB, PG_INBUF,
        sbc     #1                      ; is RAM page >INBUF1)
        tax
        lda     DEST+1
        sbc     #>INBUF1 - PG_INBUF
        tay
        txa
        jsr     txt_set
        jsr     CHRGET                  ; read as the variable takes it
        jsr     var_fin                 ; (3d2 is 300 in the D builds);
                                        ; FLAG: A and C as CHRGET left them
        lda     STRNG2
        ldy     STRNG2+1
        jsr     txt_set
        lda     VALTYP+1
        jmp     LET2
@str:   jsr     inbuf_str               ; the item, a string in INBUF
        jmp     PUTSTR

; ============================================================
; Byte input with look-ahead, for file f_cur.
; ============================================================

; fget — the next byte: C=0, A = the byte; C=1 at the end of a file. A
; device waits for one, and Ctrl-C there is a Break.
fget:
        ldx     f_cur
        lda     f_mode,x
        cmp     #FM_RANDOM
        jeq     rb_get
        lda     f_la,x
        bmi     @eof
        beq     @read
        stz     f_la,x
        lda     f_lab,x
        clc
        rts
@read:  lda     f_mode,x
        bpl     @file
@dev:   jsr     dev_break
        jsr     f_read1
        bcc     :+
        jsr     tm_wait                 ; nothing yet: ON TIMER keeps
        bra     @dev                    ; counting (events.s)
:       jmp     dev_break_byte          ; a Ctrl-C typed before the read
                                        ; returned: the byte may be it
@file:  jsr     f_read1
        bcc     @rts
        ldx     f_cur
        lda     #$FF                    ; the end: no more reads
        sta     f_la,x
@eof:   sec
@rts:   rts

; fget_req — fget at the start of an item: the end is "Input past end".
fget_req:
        jsr     fget
        bcc     :+
in_past:
        ldx     #ERR_INPAST
        jmp     ERROR
:       rts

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
        jsr     f_read1
        bcs     @no
        ldx     f_cur
        ldy     f_mode,x
        bpl     :+
        jsr     dev_break_byte          ; a device: the byte may be Ctrl-C
:       jsr     unget
        ldx     f_cur
@have:  lda     f_lab,x
        clc
        rts
@no:    ldx     f_cur
        lda     f_mode,x
        bmi     @none                   ; a device: nothing waiting now
        lda     #$FF
        sta     f_la,x                  ; a file: the end
@none:  sec
        rts

; fskip_lf — after a CR: take the LF of a CR LF, if it is there.
fskip_lf:
        jsr     in_peek
        bcs     :+
        cmp     #LF
        bne     :+
        jsr     fget
:       rts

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
        phx
        jsr     pg_r
        plx
        sta     rb_ptr+1
        lda     (rb_ptr),y
        clc
        rts

; rb_put — A into the next byte of the record of CURDVC, the file PRINT
; # writes. A kept.
rb_put:
        pha
        ldx     CURDVC
        jsr     rb_next
        jsr     pg_w
        sta     rb_ptr+1
        pla
        sta     (rb_ptr),y
        rts

; rb_next — Y = the place of the next byte of file X's record, rb_ptr's
; low byte 0 and A its page (to be looked up); the position moves past
; it.
rb_next:
        lda     f_bpos,x
        cmp     f_reclen,x
        beq     @over
        tay
        inc     f_bpos,x
        stz     rb_ptr
        lda     f_bufhi,x
        rts
@over:  ldx     #ERR_FIELDOV
        jmp     ERROR

; rb_map — DEST = file f_cur's record buffer, looked up (rb_mapw: to be
; written). A and X changed; Y kept.
rb_mapw:
        ldx     f_cur
        lda     f_bufhi,x
        jsr     pg_w
        bra     rb_dest
rb_map:
        ldx     f_cur
        lda     f_bufhi,x
        jsr     pg_r
rb_dest:
        sta     DEST+1
        stz     DEST
        rts

; f_read1 — read one byte of file f_cur, not waiting. C=0, A = the byte;
; C=1 when there was none. An OS error is raised.
f_read1:
        lda     #$01
        sta     RIA_XSTACK
        lda     #RIA_OP_READ_XSTACK
        jsr     o5_fdop
        jmi     os_error
        cmp     #$01
        bcc     :+
        lda     RIA_XSTACK
        clc
        rts
:       sec
        rts

; dev_break — while a read waits on a device: Ctrl-C is a Break, as at
; INPUT; CONT runs the statement again. The line editor is told, in case
; the device is CON:. Nothing waiting on the device is thrown away.
; A and C are kept when there was no Ctrl-C.
dev_break:
        bit     RIA_IRQ                 ; V = the Ctrl-C latch; read clears
        bvs     dev_brk
        rts
; dev_break_byte — the same, just after a read returned the byte in A.
; On a Break the byte is kept as the look-ahead, unless it is the $03
; TTY: delivers for the Ctrl-C itself.
dev_break_byte:
        bit     RIA_IRQ
        bvs     :+
        rts
:       cmp     #$03
        beq     dev_brk
        jsr     unget
dev_brk:
        lda     #$03
        sta     RIA_XSTACK
        jsr     o4_rlnpoke              ; tabcomp.s
        sec
        jmp     CONTROL_C_TYPED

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
        jsr     fmode_not               ; A = the mode (fmode_not)
        cmp     #FM_RANDOM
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

; LOC(n), as GW-BASIC's (GIO86.ASM 610-616): an integer, through MAKINT,
; so the count's low 16 bits as a signed number (40000 is -25536).
;   A random file: the record last read or written, 0 before any GET or
; PUT (DSKLOC, GIODSK.ASM 104-110, gives FD.LOG; the open zeroes it,
; 263-268; DSKRND sets it to the record, 480-490).
;   A sequential file: F.CLOC, the 128-byte sectors read or written
; since the OPEN, which zeroes it (249-251); $READS adds 1 for each
; sector read (623), $WRITS for each written (664). These are worked
; out from the OS position, as this BASIC has no sector buffer:
;   Input reads the first sector at the OPEN (259), so LOC is 1 at once,
; even for an empty file ($READS counts before it reads). The next is
; read only when a byte is wanted and the buffer is empty (DSKINP
; 382-397; EOF looks at the next byte the same way, 80-85), so LOC is 1
; plus the sector of the furthest byte looked at: the end of the file
; once it has been seen (the OS position), else the last byte taken from
; the OS, which may be the look-ahead (the OS position less 1).
;   Output and append: n/128 after n bytes written since the OPEN, as
; GW-BASIC 3.23 has it (1 at the 128th byte; an append counts from 0
; whatever the file's length). OPEN keeps where it began in f_reclo..
; f_recbk; only the low 24 bits matter, as LOC keeps 16 bits of n/128.
;   A device: 1 when a byte is waiting, else 0. (GW-BASIC's COM: gives
; the characters waiting, 255 at most: COMLOC, GIOCOM.ASM 596-608.)
LOC_FN:
        jsr     fn_file
        lda     f_mode,x
        bmi     @dev
        cmp     #FM_RANDOM
        beq     @rec
        jsr     o5_tell                 ; f_pos = the OS position
        ldx     f_cur
        lda     f_mode,x
        cmp     #FM_INPUT
        bne     @out
        lda     f_la,x
        bmi     :+                      ; the end seen: the byte there
        jsr     pos_dec                 ; else the byte before (0 stays)
:       jsr     pos_blocks
        inc     f_pos                   ; sector numbers count from 1
        bne     @int
        inc     f_pos+1
        bra     @int
@out:   sec                             ; n = less where the OPEN began
        lda     f_pos
        sbc     f_reclo,x
        sta     f_pos
        lda     f_pos+1
        sbc     f_rechi,x
        sta     f_pos+1
        lda     f_pos+2
        sbc     f_recbk,x
        sta     f_pos+2
        stz     f_pos+3
        jsr     pos_blocks
@int:   lda     f_pos+1         ; an integer, as GW-BASIC's
        ldy     f_pos
        jmp     GIVINT
@rec:   lda     f_rechi,x
        ldy     f_reclo,x
        jmp     GIVINT
@dev:   and     #$7F
        cmp     #FM_OUTPUT
        beq     fn_false
        jsr     in_peek
        bcs     fn_false
        lda     #0
        ldy     #1
        jmp     GIVINT

; LOF(n): the length of a file in bytes; 0 for a device. GW-BASIC gives
; it as a double (DSKLOF, GIODSK.ASM 116-127, sets VALTYP 8); here it is
; a single in every build (decided with the D builds' record numbers),
; so lengths past 2^24 round.
LOF_FN:
        jsr     fn_file
        lda     f_mode,x
        bpl     :+
        lda     #0              ; a device: 0, a single
        tay
        jmp     GIVAYF
:
        jsr     o5_tell                 ; where it is
        jsr     o5_seek_end             ; f_pos = the length
        ldx     #3
:       lda     f_pos,x                 ; kept in fs_num (FILES's, idle
        sta     fs_num,x                ; here)
        dex
        bpl     :-
        jsr     o5_seek_save            ; back where it was

; float_pos — FAC = fs_num's low 4 bytes, unsigned, a single.
float_pos:
        stz     VALTYP          ; (the file number may have been VT_INT)
        lda     fs_num+3
        sta     FAC+1
        lda     fs_num+2
        sta     FAC+2
        lda     fs_num+1
        sta     FAC+3
        lda     fs_num
        sta     FACEXTENSION
        stz     FACSIGN
        stz     fp_sticky       ; all 32 bits are there: nothing below
        lda     #$A0
        sta     FAC
        jsr     NORMALIZE_FAC2
        jmp     ROUND_FAC       ; to the nearest single

; pos_blocks — f_pos = f_pos / 128 (its top bit is dropped first, as
; it always was; LOC keeps only 16 bits of the result).
pos_blocks:
        lda     f_pos
        asl     a                       ; C = bit 7
        lda     f_pos+1
        rol     a
        sta     f_pos
        lda     f_pos+2
        rol     a
        sta     f_pos+1
        lda     f_pos+3
        rol     a
        sta     f_pos+2
        stz     f_pos+3
        rts

; pos_dec — f_pos = f_pos - 1, C=1; when f_pos is 0 it stays 0, C=0.
pos_dec:
        lda     f_pos
        ora     f_pos+1
        ora     f_pos+2
        ora     f_pos+3
        clc
        beq     @done
        ldx     #0
:       dec     f_pos,x                 ; a byte that was 0 borrows
        lda     f_pos,x
        inx
        cmp     #$FF
        beq     :-
        sec
@done:  rts

; ------------------------------------------------------------
; f_tell — f_pos = where file f_cur is. C=1 when it can't seek: a
; device.
; f_lseek — move file f_cur to f_pos from A (cc65's numbering: 0
; SEEK_CUR, 1 SEEK_END, 2 SEEK_SET); f_pos = the new position. C=1 on
; failure.
; ------------------------------------------------------------
f_tell:
        ldx     #3
:       stz     f_pos,x
        dex
        bpl     :-
        lda     #0
f_lseek:
        pha
        ldx     #3
:       lda     f_pos,x                 ; high byte first
        sta     RIA_XSTACK
        dex
        bpl     :-
        pla
        sta     RIA_XSTACK
        lda     #RIA_OP_LSEEK_CC65
        jsr     o5_fdop
        sta     f_pos
        stx     f_pos+1
        lda     RIA_SREG
        sta     f_pos+2
        lda     RIA_SREG+1
        sta     f_pos+3
        asl     a                       ; only -1, a failure, is negative
o5_seek_rts:
        rts

; o5_tell — f_tell, and C=1 (a device, or a failure) is an OS error.
o5_tell:
        jsr     f_tell
        bra     o5_chk

; o5_seek_end — f_save = f_pos, then f_pos = the length of file f_cur
; (SEEK_END); a failure is an OS error.
o5_seek_end:
        ldx     #3
:       lda     f_pos,x
        sta     f_save,x
        stz     f_pos,x
        dex
        bpl     :-
        lda     #1                      ; SEEK_END
        bra     o5_lseek

; o5_seek_save — file f_cur back to f_save (SEEK_SET), f_pos = it; a
; failure is an OS error.
o5_seek_save:
        ldx     #3
:       lda     f_save,x
        sta     f_pos,x
        dex
        bpl     :-
        lda     #2                      ; SEEK_SET
; o5_lseek — f_lseek, and a failure is an OS error.
o5_lseek:
        jsr     f_lseek
o5_chk: bcc     o5_seek_rts             ; else on into os_error

; ============================================================
; os_error — raise the BASIC error for the OS call that just failed:
; RIA_ERRNO, in cc65's numbering (set at start-up, init.s), through
; one table, as GW-BASIC words them. Anything else is "Device I/O Error".
; ============================================================
os_error:
        lda     RIA_ERRNO
        ldy     RIA_ERRNO+1
; errno_error — the same for the errno in A (low) and Y (high).
errno_error:
        ria_zxstack
        jsr     errno_num
        jmp     ERROR

; errno_num — X = the BASIC error for the errno in A (low) and Y (high),
; through the one table (errno_error, and header.s fatal_errno).
errno_num:
        ldx     #ERR_DEVIO
        cpy     #0
        bne     @rts
        tay
        cpy     #errno_errors_end - errno_errors
        bcs     @rts
        ldx     errno_errors,y
@rts:   rts

errno_errors:
        .byte   ERR_DEVIO               ; 0
        .byte   ERR_NOTFOUND            ; 1 ENOENT
        .byte   ERR_MEMFULL             ; 2 ENOMEM
        .byte   ERR_ACCESS              ; 3 EACCES
        .byte   ERR_DEVUNAVAIL          ; 4 ENODEV
        .byte   ERR_TOOMANY             ; 5 EMFILE
        .byte   ERR_FILEOPEN            ; 6 EBUSY
        .byte   ERR_BADNAME             ; 7 EINVAL
        .byte   ERR_DISKFULL            ; 8 ENOSPC
        .byte   ERR_FILEEXISTS          ; 9 EEXIST
        .byte   ERR_DEVIO               ; 10 EAGAIN
        .byte   ERR_DEVIO               ; 11 EIO
        .byte   ERR_DEVIO               ; 12 EINTR
        .byte   ERR_DEVIO               ; 13 ENOSYS
        .byte   ERR_DEVIO               ; 14 ESPIPE
        .byte   ERR_DEVIO               ; 15 ERANGE
        .byte   ERR_BADFILENUM          ; 16 EBADF
errno_errors_end:

; o5_fdop — start RIA operation A on file f_cur's descriptor; A, X as
; RIA_SPIN returns them, N = the sign of X (RIA_SPIN's LDX: the callers'
; jmi os_error reads it). Y is lost.
; o5_fdopx — the same for file X; o5_opy — for the descriptor in Y.
o5_fdop:
        ldx     f_cur
o5_fdopx:
        ldy     f_fd,x
o5_opy: sty     RIA_A
        jmp     o6_call                 ; extra.s; N, Z = RIA_SPIN's X
; ============================================================
; Random files, as GW-BASIC has them. Each open random file has a
; record buffer: a page of its own, in the record buffers' region of
; the 64 KB (region.s), from RBTAB up to VARTAB; f_bufhi holds its page
; (the buffer starts at the page's start). An OPEN takes the page at
; VARTAB, the variables and the arrays moving up a page to make room; a
; CLOSE gives its page up, what lies above it moving down a page. Every page number that points
; into what moved is fixed up (the FOR frames' variables, dialect 5's
; links, f_bufhi), and every string that FIELD put in a buffer that
; moved (rb_walk); those in the closed file's buffer are emptied. FIELD
; points string variables into a buffer; it lies below the strings, so
; string space never moves or frees them, and LSET and RSET write into
; them in place.
; ============================================================

; ------------------------------------------------------------
; rb_room — before a random file opens: a page free for its record
; buffer; else "Out of memory" (region.s rg_room).
; ------------------------------------------------------------
rb_room:
        lda     #1
        jmp     rg_room

; ------------------------------------------------------------
; rb_take — file f_cur has just opened: its record buffer is the page
; at VARTAB, the simple variables and the arrays moving up a page
; (region.s rg_mv, with their fix-ups); the page is zeroed. rb_room has
; made sure there is one.
; ------------------------------------------------------------
rb_take:
        ldx     f_cur
        lda     VARTAB+1
        sta     f_bufhi,x
        sta     rg_from
        lda     #1
        sta     rg_k
        lda     #$A0                    ; the simple variables move too,
        sta     rg_what                 ; and the FOR frames' with them
        jsr     rg_mv
        ldx     f_cur                   ; its page, zeroed
        lda     f_bufhi,x
        jsr     pg_w
        sta     @put+2
        lda     #0
        tay
@put:   sta     $FF00,y                 ; (the frame, set above)
        iny
        bne     @put
        rts

; ------------------------------------------------------------
; rb_free — file X, a random file, is closing: its page is given up, and
; what lies above it (the record buffers above it, the variables, the
; arrays) moves down a page; strings that were FIELDed into it become
; empty, as GW-BASIC does, and those in the buffers above move with
; them (rb_walk). X and LOWTR kept: entering a program line closes every
; file (CLEARC) while LOWTR holds where the line goes.
; ------------------------------------------------------------
rb_free:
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
        lda     VARTAB+1
        sta     rl_hi
        lda     #$FF
        sta     rl_d
        sta     rg_k
        sta     rl_e
        jsr     rb_walk
        jsr     rb_each                 ; (region.s) the buffers above it
        lda     #$A0                    ; the variables and the arrays
        sta     rg_what                 ; down, and the FOR frames'
        lda     VAREND                  ; (when there are simple variables:
        cmp     #VAR_H                  ; else no frame is live, and SAVSTK
        bne     :+                      ; may be from another time: CLEARC)
        lda     VAREND+1
        cmp     VARTAB+1
        bne     :+
        lda     #$80
        sta     rg_what
:       jsr     rg_mv
        pla
        sta     LOWTR+1
        pla
        sta     LOWTR
        plx
        rts

; rb_walk — the walk over every string descriptor (temporaries,
; variables, arrays: string.s dsc_walk), with rb_desc fixing each one up.
rb_walk:
        lda     #<rb_desc
        sta     dsc_fn
        lda     #>rb_desc
        sta     dsc_fn+1
        jmp     dsc_walk

; rb_desc — from dsc_walk's CHECK_VARIABLE: the descriptor at INDEX (page
; gc_pg) has a length that is not 0; A = its text's page, X its low
; byte, Y = the offset of the page byte. Text in pages rl_lo up to rl_hi
; (not included) moves rl_d pages; with bit 7 of rl_e, text in page
; rl_ep is gone, so the string becomes empty.
rb_desc:
        bit     rl_e
        bpl     @mv
        cmp     rl_ep
        beq     @empty
@mv:    cmp     rl_lo
        bcc     @done                   ; below what moved
        cmp     rl_hi
        bcs     @done                   ; above it
        clc
        adc     rl_d
        pha
        lda     gc_pg                   ; (written)
        jsr     pg_vw
        pla
        sta     (INDEX),y
        bra     @done
@empty: lda     gc_pg
        jsr     pg_vw
        dey
        dey
        lda     #0
        sta     (INDEX),y
@done:  jmp     CHECK_BUMP

; ============================================================
; FIELD [#]n, width AS v$ [, width AS v$ ...] — the variables point
; into file n's record buffer, one after another from its start. More
; than the record length: "FIELD overflow".
; ============================================================
FIELD:
        jsr     rnd_file
        stz     fld_used
@next:  jsr     CHRGOT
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
        jsr     fp_map                  ; misc1.s: INDEX, the descriptor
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
        lda     ps_old                  ; the old value dies (gc.s)
        ldx     ps_old+1
        ldy     ps_old+2
        jsr     sp_free
        pla
        sta     fld_used
        bra     @next
@over:  ldx     #ERR_FIELDOV
        jmp     ERROR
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
        ror     lset_flag
        jsr     line_var                ; FORPNT = the variable
        jsr     lset_dsc                ; DEST: its descriptor
        ldy     #2                      ; its text in the program (below
        lda     (DEST),y                ; TXTEND; a FIELD buffer is past
        cmp     TXTEND+1                ; it, and stays)?
        bcc     @copy
        bne     @eval
        dey
        lda     (DEST),y
        cmp     TXTEND
        bcs     @eval
@copy:  lda     (DEST)                  ; its text is in the program
        beq     @eval
        jsr     GETSPA                  ; Y,X: the new room, kept
        phy
        phx
        pha
        jsr     lset_dsc                ; (GETSPA may merge: gc.s)
        ldy     #1
        lda     (DEST),y
        tax
        iny
        lda     (DEST),y
        tay
        pla
        jsr     MOVSTR                  ; (string.s: it looks pages up)
        jsr     lset_dsc
        ldy     #1
        pla
        sta     (DEST),y
        iny
        pla
        sta     (DEST),y
        lda     FORPNT                  ; the copy's header names v$ (gc.s)
        ldy     FORPNT+1
        jsr     bp_set
@eval:  jsr     CHKEQ
        jsr     FRMSTK                  ; A = its length, INDEX = its text
        jsr     @put                    ; (string.s: its temporary freed
        jmp     fr_late                 ; once it is put)
@put:   pha
        jsr     lset_dsc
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
:       stx     mv_cnt                  ; (text.s mv_down and mv_fill: v$
        stz     mv_cnt+1                ; and x$ may each cross a page)
        lda     lset_len                ; the spaces: the rest
        sec
        sbc     mv_cnt
        sta     lset_pad
        bit     lset_flag
        bpl     @right
        jsr     mv_down                 ; LSET: x$, then the spaces
        bra     @pad
@right: lda     mv_cnt                  ; RSET: the spaces, then x$
        pha
        jsr     @pad
        pla
        sta     mv_cnt
        stz     mv_cnt+1
        jmp     mv_down
@pad:   lda     lset_pad                ; (DEST: past what went before)
        sta     mv_cnt
        stz     mv_cnt+1
        lda     #' '
        jmp     mv_fill
@done:  rts

; lset_dsc — DEST = the RAM address of the descriptor at FORPNT (a 64 KB
; address), written. A and X changed.
lset_dsc:
        lda     FORPNT
        sta     DEST
        lda     FORPNT+1
        jsr     pg_vw
        sta     DEST+1
        rts

; ============================================================
; GET [#]n[,record] and PUT [#]n[,record] — read or write record n of
; a random file, from 1; with no record, the one after the last.
; Records run to 16,777,215 in the S builds, as the GW-BASIC 3.2 manual
; has them (the largest a single holds exactly), and to 4,294,967,295
; in the D builds, as GW-BASIC 3.23 takes them as doubles (owner review
; of the GW 3.23 "keep" items, item 1); others are "Bad record number". GET past the end of the file reads
; zeros where there is nothing, as GW-BASIC (and Altair BASIC) did,
; and EOF is true when the record does not lie wholly inside the file,
; as GW-BASIC 3.23 has it; PUT leaves EOF alone. On a device the record number is not used: GET
; waits for a record's worth of bytes, and Ctrl-C breaks the wait.
; ============================================================
GET:    clc
        .byte   $24                     ; BIT zp: skips the SEC
PUT:    sec
        ror     rnd_put
        jsr     o5_fnum_nz              ; as GW-BASIC 3.23: 0 is "Bad file
                                        ; number"; any other number that
                                        ; is not an open random file, up to
        cpx     #F_MAX+1                ; 255, "Bad file mode"
        jcs     open_badmode
        jsr     rnd_file1
        jsr     CHRGOT
        beq     @next
        jsr     CHKCOM
        jsr     FRMNUM
        jsr     rnd_cur                 ; (the record may call EOF, LOC or
        jsr     rec_get                 ; LOF of another file)
        bra     @have
@next:  ldx     f_cur
        lda     f_reclo,x
        clc
        adc     #1
        sta     rnd_rec
        lda     f_rechi,x
        adc     #0
        sta     rnd_rec+1
        lda     f_recbk,x
        adc     #0
        sta     rnd_rec+2
.if DOUBLES
        lda     f_rec4,x
        adc     #0
        sta     rnd_rec+3
.endif
        jcs     bad_rec
@have:  ldx     f_cur
        lda     f_mode,x
        bmi     :+                      ; a device: f_bpos is its f_lab
        stz     f_bpos,x                ; PRINT # and INPUT # start again
        jsr     rec_offset              ; f_pos = where the record starts
        ldx     f_cur                   ; (checked before LOC moves)
:       lda     rnd_rec
        sta     f_reclo,x
        lda     rnd_rec+1
        sta     f_rechi,x
        lda     rnd_rec+2
        sta     f_recbk,x
.if DOUBLES
        lda     rnd_rec+3
        sta     f_rec4,x
.endif
        lda     f_mode,x
        jmi     rnd_dev
        bit     rnd_put
        bmi     @put
        jsr     o5_seek_end             ; a seek past the end would
                                        ; lengthen the file, so see where
                                        ; the end is first
        stz     rnd_eof                 ; bit 7: EOF, when the record does
        ldx     #0                      ; not lie wholly inside the file
        ldy     #4                      ; (GW-BASIC 3.23: record * length
        sec                             ; past LOF)
:       lda     f_pos,x                 ; f_pos = the length less where
        sbc     f_save,x                ; the record starts
        sta     f_pos,x
        inx
        dey
        bne     :-
        bcc     @past                   ; it starts past the end
        lda     f_pos+1
        ora     f_pos+2
        ora     f_pos+3
        bne     @read                   ; 256 bytes or more are there
        lda     f_pos
        beq     @past                   ; it starts at the end
        ldx     f_cur
        cmp     f_reclen,x
        bcs     @read                   ; all of it is there
        dec     rnd_eof                 ; a part: EOF, and the part is read
        bra     @read
@past:  dec     rnd_eof                 ; nothing to read
        jsr     rb_mapw
        ldy     #0
        bra     @fill
@read:  jsr     o5_seek_save            ; SEEK_SET to the record
        jsr     rb_mapw                 ; the buffer, looked up now: no
        ldx     f_cur                   ; lookup from the count's push till
        lda     f_reclen,x              ; the last byte is pulled. The count;
        sta     RIA_XSTACK              ; its high byte short-stacks to 0
        lda     #RIA_OP_READ_XSTACK
        jsr     o5_fdopx
        bmi     hop_os_error
        ldy     #0
        tax
        beq     @fill
:       lda     RIA_XSTACK
        sta     (DEST),y
        iny
        dex
        bne     :-
@fill:  ldx     f_cur                   ; Y bytes were read
        lda     rnd_eof
        sta     f_la,x
@zero:  tya                             ; zeros past the end
        cmp     f_reclen,x
        beq     @done
        lda     #0
        sta     (DEST),y
        iny
        bra     @zero
@done:  rts
@put:   lda     #2                      ; SEEK_SET (past the end, the OS
        jsr     o5_lseek                ; fills the gap with zeros)
        bra     rnd_write               ; EOF stays as the last GET left it

bad_rec:
        ldx     #ERR_BADREC
        jmp     ERROR

; A device: GET waits for each byte of the record; PUT writes it.
rnd_dev:
        bit     rnd_put
        bmi     rnd_write
        stz     rnd_cnt
:       jsr     fget                    ; waits; Ctrl-C is a Break
        pha                             ; (the byte is off the XSTACK)
        jsr     rb_mapw
        pla
        ldy     rnd_cnt
        sta     (DEST),y
        iny
        sty     rnd_cnt
        tya
        ldx     f_cur
        cmp     f_reclen,x
        bne     :-
        rts

; rnd_write — write file f_cur's record buffer. -1 is an OS error (a
; full disk is ENOSPC, "Disk full"); what is not taken is tried again,
; file or device alike, and Ctrl-C while it waits is a Break. The buffer
; is looked up before each try's first push (wr_wait runs between).
rnd_write:
        stz     rnd_cnt
rnd_again:                              ; (named: the error JMP below can
        jsr     rb_map                  ; then take a name, a hop target)
        ldx     f_cur
        ldy     f_reclen,x
:       dey                             ; the last byte first, so the
        lda     (DEST),y                ; first is on top
        sta     RIA_XSTACK
        cpy     rnd_cnt
        bne     :-
        lda     #RIA_OP_WRITE_XSTACK
        jsr     o5_fdopx
        bpl     :+
hop_os_error:
        jmp     os_error
:
        ria_zxstack
        clc
        adc     rnd_cnt
        sta     rnd_cnt
        ldx     f_cur
        cmp     f_reclen,x
        bcs     @done
        jsr     wr_wait
        bra     rnd_again
@done:  rts

; rec_get — rnd_rec = the record number in FAC, its fraction dropped, as
; GW-BASIC 3.23 does (GET 1,2.9 is record 2; .9 is 0); 1 to 16,777,215
; (the D builds: 4,294,967,295, from a double too), else "Bad record
; number".
rec_get:
.if DOUBLES
        jsr     CDBLF                   ; a single as the same double
        lda     FACSIGN
        bmi     bad_rec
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
        lda     #$A0
        sec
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
.else
        lda     FACSIGN
        bmi     bad_rec
        lda     FAC
        cmp     #$98
        beq     @big                    ; 2^23 or more: the mantissa is it
        bcs     bad_rec                 ; 2^24 or more
        jsr     QINT
@big:   lda     FAC+3
        sta     rnd_rec
        lda     FAC+2
        sta     rnd_rec+1
        lda     FAC+1
        sta     rnd_rec+2
        ora     rnd_rec+1
        ora     rnd_rec
        beq     bad_rec
        rts
.endif

; rec_offset — f_pos = (rnd_rec - 1) * file f_cur's record length,
; where the record starts. Where the OS can go is the OS's to say: the
; seek refuses what it can't reach, through the one table. Only in the D
; builds can the start be 2^32 or more, which no seek can be given:
; "Bad record number". (In the S builds 16,777,214 * 255 is less.)
rec_offset:
        lda     rnd_rec
        sec
        sbc     #1
        sta     f_save
        lda     rnd_rec+1
        sbc     #0
        sta     f_save+1
        lda     rnd_rec+2
        sbc     #0
        sta     f_save+2
.if DOUBLES
        lda     rnd_rec+3
        sbc     #0
        sta     f_save+3
.else
        stz     f_save+3
.endif
        ldx     #3
:       stz     f_pos,x
        dex
        bpl     :-
        ldx     f_cur
        lda     f_reclen,x
        sta     rnd_cnt
@bit:   lsr     rnd_cnt
        bcc     @shift
        ldx     #0
        ldy     #4
        clc
:       lda     f_pos,x
        adc     f_save,x
        sta     f_pos,x
        inx
        dey
        bne     :-
.if DOUBLES
        bcs     @to_bad_rec             ; 2^32 or more
.endif
@shift: lda     rnd_cnt
        beq     @end
        asl     f_save
        rol     f_save+1
        rol     f_save+2
        rol     f_save+3
.if DOUBLES
        bcc     @past_bad_rec
@to_bad_rec: jmp     bad_rec            ; more to add, and it is 2^32 or
@past_bad_rec:
.endif                                  ; more
        bra     @bit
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
        jsr     CHKNUM
        jsr     RNDINT                  ; GW-BASIC's CINT, Overflow, in
        lda     FAC+3                   ; both dialects
        pha
        lda     FAC+2
        pha
        lda     #2
        jsr     STRSPA
        ldx     #FAC+1                  ; (a 64 KB address: string.s
        ldy     #1                      ; wr64)
        pla
        jsr     wr64
        dey
        pla
        jsr     wr64
        bra     mk_done

MKS_FN:
        jsr     CHKNUM
        ldx     #<cv_num
        ldy     #>cv_num
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #4
        jsr     STRSPA
        ldy     #3
; mk_copy — cv_num's first Y+1 bytes, reversed, into the new string
; (FAC+1, a 64 KB address: string.s wr64), which is then the result.
; double.s's MKD$ too.
mk_copy:
        sty     cv_k
        ldy     #0
:       ldx     cv_k
        lda     cv_num,x
        ldx     #FAC+1
        jsr     wr64
        iny
        dec     cv_k
        bpl     :-
mk_done:
        jmp     PUTNEW                  ; back to UNARY, which just returns

CVI_FN:
        jsr     GETSTK                  ; Y = the length, INDEX = the text
        cpy     #2                      ; (freed once read: fr_late)
        bcc     :+
        ldy     #1                      ; (string.s idx_rd: the string may
        jsr     idx_rd                  ; cross a page)
        pha
        dey
        jsr     idx_rd
        jsr     fr_late
        tay
        pla
        jmp     GIVINT          ; an integer

CVS_FN:
        jsr     GETSTK
        cpy     #4
        bcs     :++
:
        jmp     IQERR
:
        ldy     #3
.if DOUBLES
        jsr     cv_copy
        jmp     LOAD_FAC_FROM_YA
; cv_copy — the string's (INDEX) first Y+1 bytes, reversed, into cv_num;
; (Y,A) = cv_num. CVS and double.s's CVD.
cv_copy:
.endif
        ldx     #0
:       jsr     idx_rd                  ; (string.s: it may cross a page)
        sta     cv_num,x
        inx
        dey
        bpl     :-
        jsr     fr_late                 ; (string.s: the string read)
        lda     #<cv_num
        ldy     #>cv_num
.if DOUBLES
        rts
.else
        jmp     LOAD_FAC_FROM_YA
.endif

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
; entry, so BASIC matches them. Hidden and system entries are left out,
; as the monitor's DIR leaves them out.
;
; FILES, a KILL with a pattern, and NAME work in frames borrowed from
; the cache (paging.s pg_borrow): plain RAM that no lookup takes, so
; their OS calls push and pull with no lookup in between (a lookup that
; misses uses the XSTACK itself). fs_fr holds them (0: none); they go
; back at the statement's end, and io_restore gives back any left after
; an error or a Break (fs_give).
;   A, fs_fr+0  the spec: its directory part, then its pattern, then a
;               0 (fs_copy; a spec is at most 255 bytes). FILES's header
;               puts the listed path over it, so FILES copies it again.
;               NAME: the new name.
;   B, fs_fr+1  an entry's name, from READDIR, ending with a 0. FILES's
;               header: the current directory.
;   C, fs_fr+2  FILES: a line (fs_entry). Its header: the named drive's
;               folder.
; FILES borrows 3, KILL 2 and NAME 1, so with CHRGET's pinned frame 4
; frames are enough (the test build's CACHE_FRAMES). A is filled from
; the spec before B and C are borrowed: its lookups still have a frame.
; ============================================================
FA_HIDSYS       = $06                   ; fattrib: Hidden, System
FA_DIR          = $10                   ; fattrib: Directory

dir_fd:         .byte $FF               ; the open directory, $FF none
; fs_desc to fs_cnt, and fs_star, fs_starn and fs_ch, are the directory
; statements' and OPEN's own, in INBUF (in_u, ram.s).

; fs_eval — a string expression at TXTPTR: its descriptor in fs_desc,
; still a temporary.
fs_eval:
        jsr     FRMEVL
o5_fs_eval1:                            ; the same, evaluated already
        jsr     CHKSTR
        lda     FAC_LAST-1
        sta     fs_desc
        lda     FAC_LAST
        sta     fs_desc+1
        rts

; fs_eval_end — fs_eval for a name that ends the statement, checked
; before any OS call, as OPEN checks it.
fs_eval_end:
        jsr     fs_eval
        jmp     CHKEND

; fs_peek — Y = the length of fs_desc's string, STRNG2 = its text (a 64
; KB address); Z set when it is empty.
fs_peek:
        lda     fs_desc
        ldy     fs_desc+1
        jsr     dsc_get                 ; (string.s)
        stx     STRNG2
        sty     STRNG2+1
        tay
        rts

; fs_borrow — a frame borrowed from the cache into fs_fr+X. X kept; A
; = the frame, Y changed.
fs_borrow:
        phx
        jsr     pg_borrow
        plx
        sta     fs_fr,x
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

; fs_take — fs_len and fs_ptr: fs_desc's string, which stays a
; temporary till fs_drop, once the OS call that reads it is done (a free
; may slide strings over it: gc.s sp_free; and no lookup may come between
; the pushes and the call). An error frees it with the rest (gc.s
; tmp_drop). An empty name is the OS's to judge, as any other.
fs_take:
        lda     fs_desc
        ldy     fs_desc+1
        jsr     dsc_get                 ; A = length, Y,X = the text
        sta     fs_len
        stx     fs_ptr
        sty     fs_ptr+1
        rts
; fs_drop — fs_desc's temporary freed (string.s FRETMP). C kept; A, X and
; Y changed.
fs_drop:
        php
        lda     fs_desc
        ldy     fs_desc+1
        jsr     FRETMP
        plp
        rts

; fs_push — push fs_len bytes at fs_ptr for an OS call, last first.
fs_push:
        lda     fs_ptr
        sta     INDEX
        lda     fs_ptr+1
        sta     INDEX+1
        lda     fs_len
        jmp     ria_push_name

; fs_call — make OS call A with the name at fs_ptr on the XSTACK. C=1
; when it failed.
fs_call:
        pha
        jsr     fs_push
        pla
fs_op:  jsr     o6_call                 ; extra.s
        cpx     #$80                    ; C = the sign of the result
        rts

; fs_stat — stat the name at fs_ptr: A = its attributes; a failure is
; an OS error.
fs_stat:
        lda     #RIA_OP_STAT
        jsr     fs_call
        bcs     :++
        ldx     #12                     ; fsize, fdate, ftime, crdate,
:       lda     RIA_XSTACK              ; crtime: 12 bytes, then fattrib
        dex
        bne     :-
        lda     RIA_XSTACK
        ria_zxstack
        rts

; ------------------------------------------------------------
; NAME old$ AS new$ — the OS's rename, nothing more: an OS error goes
; through the errno table. AS is matched as letters.
; ------------------------------------------------------------
NAME:
        jsr     fs_eval
        lda     fs_desc
        pha
        lda     fs_desc+1
        pha
        jsr     o5x_as
        jsr     fs_eval_end
        jsr     fs_take                 ; the new name (the later temporary
        ldx     #0                      ; goes first), to frame A: no lookup
        jsr     fs_borrow               ; may come once the old is pushed
        jsr     fs_copy
        jsr     fs_drop                 ; (copied: its temporary is freed)
        jsr     fs_swap
        pla
        sta     fs_desc+1
        pla
        sta     fs_desc
        jsr     fs_take                 ; the old name
        jsr     fs_push                 ; old, then new on top of it with
        stz     RIA_XSTACK              ; its 0
        lda     #0
        jsr     fs_page
        lda     fs_len2
        jsr     ria_push_ram            ; (extra.s)
        lda     #RIA_OP_RENAME
        jsr     fs_op
        php
        jsr     fs_give
        plp
        bcc     :++
:
        jmp     os_error
:
        jmp     fs_drop                 ; the old name's temporary

; fs_swap — swap the old and new names (C kept).
fs_swap:
        ldx     #2
:       lda     fs_len,x
        ldy     fs_len2,x
        sta     fs_len2,x
        tya
        sta     fs_len,x
        dex
        bpl     :-
        rts

; ------------------------------------------------------------
; CHDIR path$, MKDIR path$ — the OS calls, nothing more: an OS error
; goes through the errno table, as every command's does.
; ------------------------------------------------------------
CHDIR:
        lda     #RIA_OP_CHDIR
        bra     :+
MKDIR:
        lda     #RIA_OP_MKDIR
:       pha
        jsr     fs_eval_end
        jsr     fs_take
        pla
        bra     fs_call_drop

fs_pathnf:
        ldx     #ERR_PATHNF
        jmp     ERROR

; ------------------------------------------------------------
; RMDIR path$ — directories only: a file is "Path not found", as
; GW-BASIC 3.23 has it. The OS has one remove call for both, so the type
; is checked first; an OS error, the stat's or the remove's, goes through
; the errno table.
; ------------------------------------------------------------
RMDIR:
        jsr     fs_eval_end
        jsr     fs_take
        jsr     fs_stat
        and     #FA_DIR
        beq     fs_pathnf
        bra     fs_remove

; ------------------------------------------------------------
; KILL spec$ — remove files: a directory is "File not found", as
; GW-BASIC 3.23 has it (the OS has one remove call for both, so the type
; is checked first; any OS error goes through the errno table). A
; pattern removes every file that matches; none is "File not found".
; ------------------------------------------------------------
KILL:
        jsr     fs_eval_end
        jsr     fs_peek                 ; the temporary stays for now
        beq     @one
        ldx     #STRNG2
:       dey                             ; a pattern?
        jsr     rd64                    ; (string.s)
        cmp     #'*'
        beq     kill_pat
        cmp     #'?'
        beq     kill_pat
        tya
        bne     :-
@one:   jsr     fs_take
        jsr     fs_stat
        and     #FA_DIR
        jne     fs_notfound             ; a directory
fs_remove:
        lda     #RIA_OP_REMOVE
; fs_call_drop — fs_call: a failure is an OS error; else the name's
; temporary is freed (fs_drop).
fs_call_drop:
        jsr     fs_call
        bcs     :+
        jmp     fs_drop
kill_pat:
        lda     #$80
        sta     fs_spec
        jsr     fs_setup                ; A: the spec
        ldx     #1                      ; B: the names
        jsr     fs_borrow
kill_again:
        jsr     fs_opendir
kill_next:
        jsr     fs_readdir
        bcs     o5_fs_end
        lda     fs_attr
        and     #FA_DIR
        bne     kill_next
        jsr     dir_close               ; the OS lists the directory again
        lda     fs_dlen                 ; after each removal
        clc
        adc     fs_nlen
        jcs     fs_badname              ; a path over 255 bytes
        lda     #1                      ; the path: the name, then the
        jsr     fs_page                 ; directory part under it
        lda     fs_nlen
        jsr     ria_push_ram            ; (extra.s)
        jsr     fs_pushdir
        lda     #RIA_OP_REMOVE
        jsr     fs_op
        bcc     :++
:
        jmp     os_error
:
        inc     fs_found
        bra     kill_again

; ------------------------------------------------------------
; FILES [spec$] — as the monitor's DIR prints a directory: the
; directory's absolute path, then the entries that match, one to a
; line: " <DIR> name" for a directory, else the size in 6 columns
; ("%6u") or, past 999999 bytes, in tenths of K, M or G ("%3u.%u" and
; the letter, 1024-based, rounded), then a space and the name. A name
; longer than the terminal's width less 7 is cut to fit and its last 3
; characters become "...". The output pages at --More--, as LIST's
; does. No match is "File not found".
; ------------------------------------------------------------
FILES:
        stz     fs_spec                 ; no spec: every entry. Z is the
        beq     :+                      ; statement's CHRGET (STZ keeps it)
        dec     fs_spec
        jsr     fs_eval_end
:       jsr     fs_setup                ; A: the spec
        jsr     fs_opendir              ; a bad path fails before the header
        jsr     pager_arm               ; --More--, as LIST has it
        ldx     #1                      ; B and C
        jsr     fs_borrow
        ldx     #2
        jsr     fs_borrow
        jsr     fs_header
        lda     fs_dlen                 ; the header's path went over the
        beq     @next                   ; spec: copied again, with C given
        lda     fs_fr+2                 ; back for its lookups
        stz     fs_fr+2
        jsr     pg_give
        jsr     fs_copy
        ldx     #2
        jsr     fs_borrow
@next:  jsr     fs_readdir
        bcs     o5_fs_end
        inc     fs_found
        jsr     fs_entry
        bra     @next
o5_fs_end:                              ; FILES and KILL: none is "File
        jsr     dir_close               ; not found"
        jsr     fs_give
        bit     fs_spec                 ; the spec's temporary, read for
        bpl     :+                      ; the last time
        jsr     fs_drop
:
        lda     fs_found
        jeq     fs_notfound
o5_fs_rts:
        rts

; fs_header — print the absolute path of the directory listed, as the
; monitor does: in lines of the terminal's width (126 at most). The OS
; resolves it: CHDIR to the directory part, GETCWD, then CHDIR back to
; where the drive it names was, and to the directory that was current.
; A path the OS can't give (GETCWD's ERANGE) is no line at all.
; The frames (above): the current directory in B, the drive's folder in
; C, the listed path in A, over the spec.
fs_header:
        stz     fs_ylen
        lda     #1                      ; the current directory, to B
        jsr     o5_cwd_page
        bcs     o5_fs_rts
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
        jsr     fs_chdir1
        bcs     @back
        lda     #2
        jsr     o5_cwd_page
        bcs     @back
        sta     fs_ylen
@go:    lda     fs_dlen                 ; the directory part
        jsr     fs_chdir1
        bcs     @back
        lda     #0                      ; its path, over the spec (opened
        jsr     o5_cwd_page             ; already)
@back:  ror     fs_ok                   ; bit 7: no path (C: fs_chdir1's
        sta     fs_c                    ; or fs_cwd's; A: fs_cwd's length)
        lda     fs_ylen                 ; back to the drive's folder
        beq     :+
        lda     #2
        jsr     fs_page
        lda     fs_ylen
        jsr     fs_chdir
:       lda     #1                      ; and to the current directory
        jsr     fs_page
        lda     fs_olen
        jsr     fs_chdir
        bit     fs_ok
        bmi     @rts
        lda     #0
        jsr     fs_page
        lda     fs_c
@print: sta     fs_c                    ; fs_c bytes at INDEX
        lda     tty_width               ; in lines of at most 126
        cmp     #126+1
        bcc     :+
        lda     #126
:       sta     fs_w
        ldy     #0
        ldx     #0
@char:  cpy     fs_c
        beq     @last
        lda     (INDEX),y
        jsr     OUTDO
        iny
        inx
        cpx     fs_w
        bne     @char
        jsr     CRDO
        ldx     #0
        bra     @char
@last:  txa
        beq     @rts
        jmp     CRDO
@rts:   rts

; fs_chdir1 — CHDIR to the first A bytes of the spec (frame A).
fs_chdir1:
        pha
        lda     #0
        jsr     fs_page
        pla
; fs_chdir — CHDIR to the A bytes at INDEX (in RAM); C=1 when it failed.
fs_chdir:
        jsr     ria_push_ram            ; (extra.s)
        lda     #RIA_OP_CHDIR
        jmp     fs_op

; o5_cwd_page — fs_page A, then fs_cwd.
o5_cwd_page:
        jsr     fs_page
; fs_cwd — GETCWD to INDEX: C=0, A = its length (not 0); C=1 when it
; failed.
fs_cwd:
        lda     #RIA_OP_GETCWD
        jsr     fs_op
        bcs     @fail
        sta     fs_c
        ldy     #0
:       cpy     fs_c
        beq     :+
        lda     RIA_XSTACK
        sta     (INDEX),y
        iny
        bra     :-
:       ria_zxstack
        lda     fs_c
        beq     @none
        clc
        rts
@fail:  ria_zxstack
@none:  sec
        rts

; fs_page — INDEX = the start of borrowed frame A (0 to 2: fs_fr). A
; and X changed.
fs_page:
        tax
        lda     fs_fr,x
        sta     INDEX+1
        stz     INDEX
        rts

; fs_entry — print the entry fs_readdir has read, as the monitor's
; fil_dir_entry_response makes the line: in a line buffer (frame C), as
; snprintf would into 128 bytes, then printed.
fs_entry:
        stz     STRNG1                  ; STRNG1 = the line buffer
        lda     fs_fr+2
        sta     STRNG1+1
        ldy     #0
        lda     fs_attr
        and     #FA_DIR
        beq     @file
        ldx     #0
:       lda     fs_dirpre,x
        sta     (STRNG1),y
        iny
        inx
        cpx     #7
        bne     :-
        jmp     @name
@file:  stz     fs_num+4                ; fs_num = the size (fs_readdir)
        ldx     #0                      ; up to 999999: "%6u "
        jsr     fs_cmpsize
        bcs     @big
        lda     #6
        jsr     fs_digits
        bra     @sp
@big:   ldx     #0                      ; X = the unit: K, M, G
:       phx
        inx
        jsr     fs_cmpsize
        plx
        bcc     :+
        inx
        cpx     #2
        bne     :-
:       stx     fs_unit
        jsr     o5_num_shl              ; tenths: (size * 10 + div / 2)
        ldx     #4                      ; / div, div = 2^s
:       lda     fs_num,x
        sta     fs_tmp,x
        dex
        bpl     :-
        jsr     o5_num_shl
        jsr     o5_num_shl
        clc
        ldx     #0
:       lda     fs_num,x
        adc     fs_tmp,x
        sta     fs_num,x
        inx
        txa                             ; (C kept)
        eor     #5
        bne     :-
        ldx     fs_unit                 ; (n + 2^(s-1)) >> s is n >> s plus
        lda     fs_shift,x              ; the last bit shifted out
        tax
        jsr     fs_shr
        phy
        jsr     fs_div10
        ply
        ora     #'0'
        sta     fs_tenth
        lda     #3                      ; "%3u.%u%c "
        jsr     fs_digits
        lda     #'.'
        sta     (STRNG1),y
        iny
        lda     fs_tenth
        sta     (STRNG1),y
        iny
        ldx     fs_unit
        lda     fs_units,x
        sta     (STRNG1),y
        iny
@sp:    lda     #' '
        sta     (STRNG1),y
        iny
@name:  lda     tty_width               ; the name: at most the width less
        sec                             ; 7, and 119; all of it when the
        sbc     #7                      ; width is less than 7
        ror     fs_neg                  ; bit 7 clear: less than 7
        cmp     #119+1
        bcc     :+
        lda     #119
:       sta     fs_nm
        stz     fs_c
@copy:  lda     fs_c
        cmp     fs_nlen
        beq     @nl
        bit     fs_neg
        bpl     :+
        cmp     fs_nm
        bcs     @nl
:       cpy     #127                    ; snprintf's 128 bytes, 0 last
        beq     @cut                    ; (C=1 from the CPY: @cut's ROR)
        phy
        ldy     fs_c
        lda     (INDEX),y
        ply
        sta     (STRNG1),y
        iny
        inc     fs_c
        bra     @copy
@nl:    cpy     #127                    ; the "\n", if it fits
@cut:   ror     fs_ok                   ; bit 7: it does not
        sty     fs_c
        bit     fs_neg                  ; a name cut short ends in "..."
        bpl     @out
        lda     fs_nm
        cmp     fs_nlen
        bcs     @out
        adc     #4
        tay
        lda     #'.'
        sta     (STRNG1),y
        iny
        sta     (STRNG1),y
        iny
        sta     (STRNG1),y
@out:   ldy     #0
:       cpy     fs_c
        beq     :+
        lda     (STRNG1),y
        jsr     OUTDO
        iny
        bra     :-
:       bit     fs_ok
        bmi     :+
        jmp     CRDO
:       rts

; fs_cmpsize — C=1 when the size (fs_num, not yet changed) >= fs_lims
; entry X.
fs_cmpsize:
        txa
        asl     a
        asl     a
        tax
        lda     fs_num
        cmp     fs_lims,x
        lda     fs_num+1
        sbc     fs_lims+1,x
        lda     fs_num+2
        sbc     fs_lims+2,x
        lda     fs_num+3
        sbc     fs_lims+3,x
        rts

; fs_digits — fs_num in decimal at least A wide, right-aligned, to the
; line buffer at Y (Y moves past it); "%*u".
fs_digits:
        sta     fs_w
        sty     fs_lp
        stz     fs_cnt
:       jsr     fs_div10
        ora     #'0'
        pha
        inc     fs_cnt
        ldx     #4                      ; (fs_div10 clobbers X)
        lda     #0
@nz:    ora     fs_num,x
        dex
        bpl     @nz
        tax                             ; Z: fs_num is 0
        bne     :-
        ldy     fs_lp
:       lda     fs_cnt
        cmp     fs_w
        bcs     :+
        lda     #' '
        sta     (STRNG1),y
        iny
        dec     fs_w
        bra     :-
:       pla
        sta     (STRNG1),y
        iny
        dec     fs_cnt
        bne     :-
        rts

; fs_shr — fs_num = fs_num >> X (1 or more places), rounded: plus the
; last bit shifted out. FILES's sizes and ON TIMER's milliseconds
; (events.s). X changed; Y kept.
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

; fs_div10 — fs_num = fs_num / 10, A = the remainder. Clobbers X.
fs_div10:
        lda     #0
        ldx     #40
@bit:   jsr     o5_num_shl              ; C = the bit out (A kept)
        rol     a
        cmp     #10
        bcc     :+
        sbc     #10
        inc     fs_num
:       dex
        bne     @bit
        rts

; o5_num_shl — fs_num = fs_num * 2; C = the bit shifted out. A, X, Y
; kept (fs_div10 reads C and A after it).
o5_num_shl:
        asl     fs_num
        rol     fs_num+1
        rol     fs_num+2
        rol     fs_num+3
        rol     fs_num+4
        rts

fs_dirpre:      .byte   " <DIR> "
fs_lims:        .dword  1000000         ; past 999999: K
                .dword  1000 * 1024     ; size / 1024 >= 1000: M
                .dword  1000 * 1024 * 1024 ; G
fs_units:       .byte   "KMG"
fs_shift:       .byte   10, 20, 30      ; div = 2^shift

fs_badname:
        ldx     #ERR_BADNAME
        .byte   $2C                     ; BIT abs: skips the next LDX (it
fs_notfound:                            ; reads $35A2, RAM)
        ldx     #ERR_NOTFOUND
        jmp     ERROR

; ------------------------------------------------------------
; fs_setup — for FILES and a KILL with a pattern: frame A borrowed, the
; spec taken (if fs_spec bit 7 is set: else none) and copied to it.
; fs_found = 0.
; ------------------------------------------------------------
fs_setup:
        stz     fs_found
        stz     fs_len
        bit     fs_spec
        bpl     :+
        jsr     fs_take
:       ldx     #0
        jsr     fs_borrow
; fs_copy — the fs_len bytes at fs_ptr (a 64 KB address: the spec) to
; frame A, then a 0. fs_dlen = its directory part's length (up to its
; last "/", "\" or ":"); DEST = the pattern after it, or fs_all when
; there is none.
fs_copy:
        lda     fs_ptr
        sta     INDEX
        lda     fs_ptr+1
        sta     INDEX+1
        jsr     fs_path
        ldy     #0
        sty     fs_dlen
@copy:  cpy     fs_len
        beq     @end
        jsr     idx_rd                  ; (string.s: the spec may cross a
        sta     (STRNG1),y              ; page)
        iny
        cmp     #'/'
        beq     @dir
        cmp     #'\'
        beq     @dir
        cmp     #':'
        bne     @copy
@dir:   sty     fs_dlen                 ; the directory part so far
        bra     @copy
@end:   lda     #0                      ; (Y: 255 at most)
        sta     (STRNG1),y
        lda     STRNG1+1
        ldx     fs_dlen
        cpy     fs_dlen
        bne     :+
        lda     #>fs_all                ; no pattern: every name
        ldx     #<fs_all
:       stx     DEST
        sta     DEST+1
        rts
fs_all: .byte   "*", 0

; fs_path — STRNG1 = the spec, frame A.
fs_path:
        stz     STRNG1
        lda     fs_fr
        sta     STRNG1+1
        rts

; fs_pushdir — push the directory part for an OS call.
fs_pushdir:
        jsr     fs_path
        ldy     fs_dlen
        beq     @done
:       dey
        lda     (STRNG1),y
        sta     RIA_XSTACK
        tya
        bne     :-
@done:  rts

; fs_opendir — open the directory part (none: the current directory).
fs_opendir:
        jsr     fs_pushdir
        lda     #RIA_OP_OPENDIR
        jsr     fs_op
        bcs     :+
        sta     dir_fd
        rts

; fs_readdir — the next entry that matches: C=0, its name at INDEX
; (frame B), fs_nlen, fs_attr and its size in fs_num's low 4 bytes. C=1
; at the end. Ctrl-C is a Break. An entry the OS cannot read (ENOENT or
; EACCES) is skipped, as the OS goes on to the next one.
fs_readdir:
        jsr     ISCNTC
        lda     dir_fd
        sta     RIA_A
        lda     #RIA_OP_READDIR
        jsr     fs_op
        bcc     @got
        lda     RIA_ERRNO
        cmp     #1                      ; ENOENT
        beq     fs_readdir
        cmp     #3                      ; EACCES
        beq     fs_readdir
:
        jmp     os_error
@got:   ldx     #0                      ; fsize, to fs_num (fs_entry)
:       lda     RIA_XSTACK
        sta     fs_num,x
        inx
        cpx     #4
        bne     :-
        ldx     #8                      ; fdate, ftime, crdate, crtime
:       lda     RIA_XSTACK
        dex
        bne     :-
        lda     RIA_XSTACK
        sta     fs_attr
        ldx     #13                     ; altname
:       lda     RIA_XSTACK
        dex
        bne     :-
        lda     #1                      ; the name, to frame B
        jsr     fs_page
        ldy     #0
:       lda     RIA_XSTACK
        sta     (INDEX),y
        beq     :+
        iny
        bne     :-
:       sty     fs_nlen
        ria_zxstack
        tya
        sec                             ; (SEC keeps Z: TYA's)
        beq     @rts                    ; an empty name: the end
        lda     fs_attr
        and     #FA_HIDSYS
        bne     fs_readdir
        jsr     fs_match
        bcs     fs_readdir
@rts:   rts

; fs_match — C=0 when the name at INDEX (0 at its end) matches the
; pattern at DEST: "*" any run, "?" any one character, letters in
; either case, "." like any other; at the end of the name, the pattern
; may still have "*"s.
fs_match:
        ldy     #0                      ; Y: the pattern, X: the name
        ldx     #0
        lda     #$FF
        sta     fs_star                 ; no "*" seen
@loop:  phy
        txa
        tay
        lda     (INDEX),y
        ply
        cmp     #0
        beq     @end
        jsr     dialect_upper
        sta     fs_ch
        lda     (DEST),y
        cmp     #'*'
        bne     :+
        sty     fs_star                 ; try it matching nothing first
        stx     fs_starn
        iny
        bra     @loop
:       cmp     #'?'
        beq     @one
        jsr     dialect_upper
        cmp     fs_ch
        bne     @back
        cmp     #0
        beq     @back
@one:   iny
        inx
        bra     @loop
@back:  ldy     fs_star                 ; the last "*" takes one more
        cpy     #$FF
        beq     @no
        iny
        inc     fs_starn
        ldx     fs_starn
        bra     @loop
@end:   lda     (DEST),y                ; the name is done
        cmp     #'*'
        bne     :+
        iny
        bra     @end
:       cmp     #1                      ; C=0 when at the pattern's end
        rts
@no:    sec
        rts

; dir_close — close the directory FILES or KILL has open, if any. Also
; called after an error or a break (io_restore).
dir_close:
        ldy     dir_fd
        bmi     :+
        lda     #RIA_OP_CLOSEDIR
        jsr     o5_opy
        lda     #$FF
        sta     dir_fd
:       rts
