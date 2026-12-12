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
; The file table: one array per field, indexed by file number. Entry 0
; is never used, so a file number indexes it directly.
; ------------------------------------------------------------
F_MAX           = 15

FM_INPUT        = 1                     ; f_mode, as GW-BASIC's MD.SQI..
FM_OUTPUT       = 2
FM_RANDOM       = 3
FM_APPEND       = 4                     ; OPEN only: becomes FM_OUTPUT
FM_DEVICE       = $80                   ; bit 7: a device, not a file

f_fd            = LFTAB       ; the OS file descriptor
.assert FOUTBUF - LFTAB >= F_MAX+1, error, "LFTAB too small for the file table"
f_mode:         .res F_MAX+1            ; 0 closed, else FM_* | FM_DEVICE
f_reclen:       .res F_MAX+1            ; record length, 1-255
f_reclo:        .res F_MAX+1            ; random: record last read/written,
f_rechi:        .res F_MAX+1            ;  low byte first (LOC). Sequential
f_recbk:        .res F_MAX+1            ;  output: the OPEN's position, its
                                        ;  low 24 bits (LOC)
f_buflo:        .res F_MAX+1            ; random: the record buffer
f_bufhi:        .res F_MAX+1
f_bpos:         .res F_MAX+1            ; random: where PRINT # and INPUT #
                                        ;  are in it; OPEN, GET, PUT zero it
f_col:          .res F_MAX+1            ; PRINT # column
f_la:           .res F_MAX+1            ; look-ahead: 0 none, 1 f_lab holds
f_lab:          .res F_MAX+1            ;  a byte, $FF end of file seen.
                                        ;  A random file: $FF when the
                                        ;  last GET's record did not lie
                                        ;  wholly inside the file (EOF)

f_cur:          .byte 0                 ; the file being read or measured
f_in:           .byte 0                 ; the file INPUT # reads: a subscript
                                        ; may call EOF, which moves f_cur
f_rnd:          .byte 0                 ; the file of FIELD, GET or PUT
f_pos:          .res 4                  ; a file position, low byte first
f_save:         .res 4
f_cnt:          .byte 0                 ; bytes in the item being read
f_cap:          .byte 0                 ; most bytes the item may have
f_err:          .byte 0                 ; a close failed, not yet raised:
f_errno:        .res 2                  ;  its RIA_ERRNO (close_raise)
clr_keep:       .byte 0                 ; CLEARC keeps a close error (edit)
tty_posx:       .byte 0                 ; terminal column during PRINT #
; OPEN's arguments while it reads them
f_new_num:      .byte 0
f_new_mode:     .byte 0
f_new_len:      .word 0                 ; the record length, as given
f_name:         .word 0                 ; the name's string descriptor
lin_semi:       .byte 0                 ; LINE INPUT; keeps the cursor
mw_tok:         .byte 0                 ; match_word: inside a token's name
mw_want:        .byte 0
; Random files
strtop:         .word 0                 ; string space's top; the record
                                        ; buffers lie from here to MEMTOP
gc_reloc:       .byte 0                 ; bit 7: GARBAG's walk relocates
rl_lo:          .word 0                 ; rb_desc: strings in [rl_lo,
rl_mid:         .word 0                 ;  rl_mid) move by rl_d; those in
rl_hi:          .word 0                 ;  [rl_mid, rl_hi) are emptied
rl_d:           .word 0
rl_p:           .word 0
rnd_put:        .byte 0                 ; bit 7: PUT, else GET
rnd_rec:        .res 3                  ; the record number
rnd_cnt:        .byte 0                 ; bytes moved so far
rnd_eof:        .byte 0                 ; GET: bit 7 when EOF is to be true
fld_used:       .byte 0                 ; FIELD: bytes given out so far
lset_flag:      .byte 0                 ; bit 7: LSET, else RSET
lset_len:       .byte 0                 ; the variable's length
lset_pad:       .byte 0                 ; spaces to add
cv_num:         .res 4                  ; MKS$ and CVS: a packed number

; ============================================================
; OPEN
; ============================================================
OPEN:
        jsr     FRMEVL                  ; the mode, or (keyword form) the name
        jsr     CHRGOT
        cmp     #','
        jne     open_keyword
        ; Letter form: as GW-BASIC, the first letter of the mode string
        ; picks the mode, in either case.
        jsr     FRESTR                  ; A = length, INDEX = the text
        tay
        beq     open_badmode
        lda     (INDEX)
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
        jeq     open_go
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
@words: lda     #FM_OUTPUT
        sta     f_new_mode
        ldx     #mw_output - mw_words
        jsr     match_word
        bcc     @as
        lda     #FM_APPEND
        sta     f_new_mode
        ldx     #mw_append - mw_words
        jsr     match_word
        bcc     @as
        lda     #FM_RANDOM
        sta     f_new_mode
        ldx     #mw_random - mw_words
        jsr     match_word
        jcs     SYNERR
@as:    ldx     #mw_as - mw_words
        jsr     match_word
        jcs     SYNERR
        jsr     open_fnum
        jsr     CHRGOT
        cmp     #$FF                    ; LEN is a function: $FF, its token
        jne     open_go
        ldy     #1
        lda     (TXTPTR),y
        cmp     #TOKEN_LEN
        jne     open_go
        jsr     CHRGET
        jsr     CHRGET
        lda     #TOKEN_EQUAL
        jsr     SYNCHR
        jsr     open_reclen

; Every argument is read; open the file. The checks come in GW-BASIC
; 3.23's order: the file number 0 (open_fnum); an empty name; a record
; length below 1; a file number above 15; a record length above 255;
; the file open already.
open_go:
        jsr     CHRGOT
        jne     SYNERR                  ; as GW-BASIC: checked before opening
        lda     f_name
        sta     INDEX
        lda     f_name+1
        sta     INDEX+1
        lda     (INDEX)
        jeq     fnum_bad                ; no name: "Bad file number"
        lda     f_new_len+1
        jmi     IQERR
        ora     f_new_len
        jeq     IQERR
        ldx     f_new_num
        jsr     fnum_check
        lda     f_new_len+1
        jne     IQERR
        lda     f_mode,x
        beq     :+
        ldx     #ERR_FILEOPEN
        jmp     ERROR
:       lda     f_new_mode              ; a random file needs room for its
        cmp     #FM_RANDOM              ; record: found before the open,
        bne     :+                      ; taken after it
        jsr     rb_room
:       lda     f_name                  ; the name's temporary goes now:
        ldy     f_name+1                ; nothing can make strings before
        jsr     FRETMP                  ; its bytes are pushed
        sta     fs_len                  ; kept for open_oserr
        lda     INDEX
        sta     fs_ptr
        lda     INDEX+1
        sta     fs_ptr+1
        jsr     fs_push
        ldx     f_new_mode
        lda     open_flags-1,x
        jsr     ria_open
        jcs     open_oserr
        ldx     f_new_num
        stx     f_cur
        sta     f_fd,x
        lda     f_new_len
        sta     f_reclen,x
        stz     f_col,x
        stz     f_la,x
        stz     f_bpos,x
        stz     f_reclo,x
        stz     f_rechi,x
        stz     f_recbk,x
        jsr     f_tell                  ; a file can tell where it is;
        ldx     f_cur                   ; a device can't
        lda     #FM_DEVICE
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
        lda     f_new_mode
        cmp     #FM_RANDOM
        jeq     rb_take
        rts

open_flags:
        .byte   O_RDONLY                        ; FM_INPUT
        .byte   O_WRONLY | O_CREAT | O_TRUNC    ; FM_OUTPUT
        .byte   O_RDWR | O_CREAT                ; FM_RANDOM
        .byte   O_WRONLY | O_CREAT | O_APPEND   ; FM_APPEND

; The name: a string, kept as a temporary until open_go.
open_name:
        jsr     FRMEVL
open_name1:
        jsr     CHKSTR
        lda     FAC_LAST-1
        sta     f_name
        lda     FAC_LAST
        sta     f_name+1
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
        jsr     fnum_get
        txa
        jeq     fnum_bad
        stx     f_new_num
        rts

; open_oserr — the OS refused the open. As GW-BASIC 3.23 words it: a
; drive the OS doesn't have (ENODEV for a name drive_form calls a
; drive's) is "Path not found", and any other device it doesn't have
; "Bad file number"; a name to create in a directory that isn't there
; (ENOENT) is "Path not found". The OS gives ENOENT for a missing file
; and a missing directory alike, so for input both are "File not
; found". The rest go through the errno table.
open_oserr:
        jsr     errno_low
        cmp     #ERRNO_ENODEV
        bne     @noent
        jsr     drive_form              ; the name is still at fs_ptr
        ldx     #ERR_PATHNF
        bcs     os_raise
        ldx     #ERR_BADFILENUM
        bra     os_raise
@noent: cmp     #ERRNO_ENOENT
        jne     os_error
        lda     f_new_mode
        cmp     #FM_INPUT
        jeq     os_error
        ldx     #ERR_PATHNF
os_raise:
        ria_zxstack
        jmp     ERROR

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
        sta     mw_want
        lda     f_mode,x
        and     #$7F
        cmp     mw_want
        jne     open_badmode
        rts

; fmode_not — file X must not have been opened in mode A (FM_INPUT or
; FM_OUTPUT), else "Bad file mode". X kept.
fmode_not:
        sta     mw_want
        lda     f_mode,x
        and     #$7F
        cmp     mw_want
        jeq     open_badmode
        rts

; ------------------------------------------------------------
; match_word — match the word at mw_words+X (upper-case letters, then 0)
; at TXTPTR, after any spaces. A token in the text counts as the letters
; of its name, since the tokenizer may have found a keyword inside the
; word ("APPEND" is stored as A P P END); the word must end where a
; token's name ends. C=0: matched, TXTPTR past it, A and flags as
; CHRGOT. C=1: no match, TXTPTR as it was.
; ------------------------------------------------------------
match_word:
        jsr     CHRGOT
        lda     TXTPTR
        pha
        lda     TXTPTR+1
        pha
        stz     mw_tok
@next:  lda     mw_words,x
        beq     @end
        sta     mw_want
        lda     mw_tok
        bne     @intok
        lda     (TXTPTR)
        inc     TXTPTR
        bne     :+
        inc     TXTPTR+1
:       cmp     #$80
        bcc     @cmp
        cmp     #$FF                    ; C=1: a function, its token
        bcc     :+                      ; follows
        lda     (TXTPTR)
        inc     TXTPTR
        bne     :+
        inc     TXTPTR+1
:       jsr     token_name              ; INDEX = its name
@intok: lda     (INDEX)
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       sta     mw_tok                  ; bit 7: the name's last letter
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
@fail:  pla
        sta     TXTPTR+1
        pla
        sta     TXTPTR
        sec
        rts

mw_words:
mw_as:          .byte   "AS", 0
mw_output:      .byte   "OUTPUT", 0
mw_append:      .byte   "APPEND", 0
mw_random:      .byte   "RANDOM", 0


; ============================================================
; CLOSE [[#]n[,[#]n...]] — no number closes every file. A number not
; open is no error, as GW-BASIC.
; RESET — close every file.
; ============================================================
CLOSE:
        beq     RESET
@list:  cmp     #'#'
        bne     :+
        jsr     CHRGET
:       jsr     GETBYT
        jsr     close_file
        bcs     @err
        jsr     CHRGOT
        cmp     #','
        bne     @done
        jsr     CHRGET
        bra     @list
@err:   jmp     os_error
@done:  rts

RESET:
        jsr     close_all_files
        jmp     close_raise

; ------------------------------------------------------------
; close_file — close file X (any number; one not open is left alone).
; C=1 when the OS reported an error closing it (RIA_ERRNO). X kept.
; ------------------------------------------------------------
close_file:
        cpx     #F_MAX+1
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
        clc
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
        jsr     dir_close               ; FILES or KILL cut short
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
; numbers without the space for a plus sign, then a new line. Dialect 4
; has WRITE # only: file I/O is one implementation in both dialects, but
; WRITE to the screen came with BASIC-80 5.0.
; ------------------------------------------------------------
WRITE:
.if DIALECT = 4
        cmp     #'#'
        jne     SYNERR
.else
        jeq     CRDO
        cmp     #'#'
        bne     write_item
.endif
        jsr     file_out_open
        jsr     write_go
        jmp     io_restore
write_go:
        jeq     write_end
write_item:
        jsr     FRMEVL
        bit     VALTYP
        bmi     @str
        jsr     FOUT                    ; Y,A = the number's text
        sta     INDEX
        sty     INDEX+1
        lda     (INDEX)
        cmp     #' '
        bne     :+
        inc     INDEX
        bne     :+
        inc     INDEX+1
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
        jne     CRDO
        ldx     CURDVC
        lda     f_reclen,x
        clc
        sbc     f_bpos,x                ; the room less the new line's byte
        jcc     CRDO                    ; none
        tay
:       lda     #' '
        jsr     OUTDO
        dey
        bne     :-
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
@var:   jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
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
; LINE INPUT [;]["prompt";]v$ and LINE INPUT #n,v$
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
.if DIALECT = 5
        ; LINE INPUT; : Enter leaves the cursor on the line (BASIC-80
        ; 5.0, GW-BASIC's SCNSEM). Dialect 4 has LINE INPUT ["prompt";]
        ; v$ only (Altair 4.0 manual, addenda item 1), so a ";" there,
        ; or a "," after the prompt, is a Syntax error.
        cmp     #';'
        bne     :+
        dec     lin_semi
        jsr     CHRGET
:
.endif
        cmp     #'"'
        bne     @var
        jsr     STRTXT
.if DIALECT = 5
        jsr     CHRGOT
        cmp     #','                    ; GW-BASIC's QTINP takes either
        beq     :+
        cmp     #';'
        jne     SYNERR
:       jsr     CHRGET
.else
        lda     #';'
        jsr     SYNCHR
.endif
        jsr     STRPRT
@var:   jsr     line_var
        lda     POSX
        pha
        ldx     lin_semi
        jsr     rln_suppress            ; X = 0 or $FF; only bit 0 is used
        jsr     INLIN
        pha
        ldx     #0
        jsr     rln_suppress
        pla
        cmp     #$03                    ; Ctrl-C: Break, CONT asks again
        bne     :+
        sec
        jmp     CONTROL_C_TYPED
:       stz     CHARAC
        stz     ENDCHR
        lda     #<INBUF
        ldy     #>INBUF
        jsr     STRLT2                  ; copies the line out of INBUF
        pla
        bit     lin_semi
        bpl     :+
        clc                             ; the cursor stayed after the text
        adc     FAC
        sta     POSX
:       jmp     PUTSTR

rln_suppress:
        txa
        and     #$01
        tax
        lda     #RIA_ATTR_RLN_SUPPRESS_NL
        jmp     ria_attr_set

; The string variable to read into: FORPNT.
line_var:
        jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
        jmp     CHKSTR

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
; scratch_setup — the item is read into the free memory between the
; arrays and the strings: DEST = STREND, f_cap = room for up to 255
; bytes and the 0 after them. Nothing makes a variable or a string
; while an item is read.
; ------------------------------------------------------------
scratch_setup:
        stz     f_cnt
        lda     STREND
        sta     DEST
        lda     STREND+1
        sta     DEST+1
        jsr     @room
        bcs     @full
        jsr     GARBAG
        jsr     @room
        bcs     @full
        cpx     #2
        bcs     :+
        ldx     #ERR_STRSPACE
        jmp     ERROR
:       dex
        txa
        bra     @cap
@full:  lda     #255
@cap:   sta     f_cap
        rts
@room:  lda     FRETOP                  ; X = free bytes, low byte;
        sec                             ; C=1: 256 or more
        sbc     STREND
        tax
        lda     FRETOP+1
        sbc     STREND+1
        cmp     #1
        rts

; put — add A to the item (a 0 byte is dropped, as GW-BASIC does).
; C=1 when the item is full.
put:
        ora     #0
        beq     @nul
        ldy     f_cnt
        sta     (DEST),y
        iny
        sty     f_cnt
        cpy     f_cap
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
        lda     TXTPTR                  ; FIN reads at TXTPTR
        sta     STRNG2
        lda     TXTPTR+1
        sta     STRNG2+1
        lda     DEST
        bne     :+
        dec     DEST+1
:       dec     a
        sta     TXTPTR
        lda     DEST+1
        sta     TXTPTR+1
        jsr     CHRGET
        ldx     #FM_D                   ; 3d2 is 300 (GW-BASIC 3.23)
        jsr     FIN
        jsr     POINT
        lda     VALTYP+1
        jmp     LET2
@str:   lda     f_cnt                   ; a new string, then the item
        jsr     STRSPA                  ; copied into it (PUTSTR would
        ldx     DEST                    ; take a string below FRETOP as
        ldy     DEST+1                  ; program text, and not copy it).
        jsr     MOVSTR                  ; The copy runs down, so it may
        jsr     PUTNEW                  ; overlap the item; GARBAG moves
        jmp     PUTSTR                  ; nothing below FRETOP.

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
        bcs     @dev
        jmp     dev_break_byte          ; a Ctrl-C typed before the read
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
        jmp     unget                   ; the record (C=0)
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

; rb_get — the next byte of file f_cur's record: A, C=0.
rb_get:
        jsr     rb_next
        lda     (rb_ptr),y
        clc
        rts

; rb_put — A into the next byte of the record of CURDVC, the file PRINT
; # writes. A kept.
rb_put:
        pha
        ldx     CURDVC
        jsr     rb_next
        pla
        sta     (rb_ptr),y
        rts

; rb_next — rb_ptr,Y = the next byte of file X's record; the position
; moves past it.
rb_next:
        lda     f_buflo,x
        sta     rb_ptr
        lda     f_bufhi,x
        sta     rb_ptr+1
        lda     f_bpos,x
        cmp     f_reclen,x
        beq     @over
        tay
        inc     f_bpos,x
        rts
@over:  ldx     #ERR_FIELDOV
        jmp     ERROR

; f_read1 — read one byte of file f_cur, not waiting. C=0, A = the byte;
; C=1 when there was none. An OS error is raised.
f_read1:
        lda     #$01
        sta     RIA_XSTACK
        ldx     f_cur
        lda     f_fd,x
        sta     RIA_A
        lda     #RIA_OP_READ_XSTACK
        sta     RIA_OP
        jsr     RIA_SPIN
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
        lda     #RIA_OP_RLN_POKE
        sta     RIA_OP
        jsr     RIA_SPIN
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
        lda     f_mode,x
        and     #$7F
        cmp     #FM_OUTPUT
        jeq     open_badmode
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
        tay
        jmp     GIVAYF
fn_false:
        lda     #0
        tay
        jmp     GIVAYF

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
        jsr     f_tell                  ; f_pos = the OS position
        jcs     os_error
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
@int:   lda     f_pos+1
        ldy     f_pos
        jmp     GIVAYF
@rec:   lda     f_rechi,x
        ldy     f_reclo,x
        jmp     GIVAYF
@dev:   and     #$7F
        cmp     #FM_OUTPUT
        jeq     fn_false
        jsr     in_peek
        jcs     fn_false
        lda     #0
        ldy     #1
        jmp     GIVAYF

; LOF(n): the length of a file in bytes; 0 for a device. GW-BASIC gives
; it as a double (DSKLOF, GIODSK.ASM 116-127, sets VALTYP 8); this
; BASIC's numbers are all singles, so lengths past 2^24 round.
LOF_FN:
        jsr     fn_file
        lda     f_mode,x
        jmi     fn_false
        jsr     f_tell                  ; where it is
        jcs     os_error
        ldx     #3
:       lda     f_pos,x
        sta     f_save,x
        stz     f_pos,x
        dex
        bpl     :-
        lda     #1                      ; SEEK_END: f_pos = the length
        jsr     f_lseek
        jcs     os_error
        ldx     #3
:       lda     f_pos,x                 ; swap the length and where it was
        ldy     f_save,x
        sta     f_save,x
        tya
        sta     f_pos,x
        dex
        bpl     :-
        lda     #2                      ; SEEK_SET: back where it was
        jsr     f_lseek
        jcs     os_error
        ldx     #3
:       lda     f_save,x
        sta     f_pos,x
        dex
        bpl     :-

; float_pos — FAC = f_pos, unsigned.
float_pos:
        lda     f_pos+3
        sta     FAC+1
        lda     f_pos+2
        sta     FAC+2
        lda     f_pos+1
        sta     FAC+3
        lda     f_pos
        sta     FACEXTENSION
        stz     FACSIGN
        lda     #$A0
        sta     FAC
        jmp     NORMALIZE_FAC2

; pos_blocks — f_pos = f_pos / 128.
pos_blocks:
        asl     f_pos
        rol     f_pos+1
        rol     f_pos+2
        rol     f_pos+3
        lda     f_pos+1
        sta     f_pos
        lda     f_pos+2
        sta     f_pos+1
        lda     f_pos+3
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
        stz     f_pos
        stz     f_pos+1
        stz     f_pos+2
        stz     f_pos+3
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
        ldx     f_cur
        lda     f_fd,x
        sta     RIA_A
        lda     #RIA_OP_LSEEK_CC65
        sta     RIA_OP
        jsr     RIA_SPIN
        sta     f_pos
        stx     f_pos+1
        lda     RIA_SREG
        sta     f_pos+2
        lda     RIA_SREG+1
        sta     f_pos+3
        asl     a                       ; only -1, a failure, is negative
        rts

; ============================================================
; Random files, as GW-BASIC has them. Each open random file has a
; record buffer as long as its records. The buffers lie above string
; space, from strtop up to MEMTOP: an OPEN moves string space down to
; make room for one, and a CLOSE moves what lies below it back up, as
; GW-BASIC's XFRSTR does. Every descriptor that points into what moved
; is fixed up, and those that pointed into the closed file's buffer are
; emptied. FIELD points string variables into a buffer. The collector
; only moves strings below strtop, so it never moves or frees them,
; and LSET and RSET write into them in place.
; ============================================================

; ------------------------------------------------------------
; rb_room — before a random file opens: room for a record of f_new_len
; bytes below string space, collecting garbage if need be; else "Out of
; memory".
; ------------------------------------------------------------
rb_room:
        jsr     @fits
        bcs     @ok
        jsr     GARBAG
        jsr     @fits
        bcs     @ok
        ldx     #ERR_MEMFULL
        jmp     ERROR
@fits:  lda     FRETOP                  ; C=1: FRETOP - STREND >= f_new_len
        sec
        sbc     STREND
        tax
        lda     FRETOP+1
        sbc     STREND+1
        bne     @ok                     ; 256 or more (C=1)
        cpx     f_new_len
@ok:    rts

; ------------------------------------------------------------
; rb_take — file f_cur has just opened: string space moves down by its
; record length, and the room freed at the top is its buffer, all
; zeros. rb_room has made sure the room is there.
; ------------------------------------------------------------
rb_take:
        ldx     f_cur
        lda     f_reclen,x
        sta     rl_p                    ; n
        lda     FRETOP                  ; strings in [FRETOP, strtop) move
        sta     rl_lo                   ; down n bytes
        sta     INDEX
        sec
        sbc     rl_p
        sta     FRETOP
        sta     DEST
        lda     FRETOP+1
        sta     rl_lo+1
        sta     INDEX+1
        sbc     #0
        sta     FRETOP+1
        sta     DEST+1
        lda     strtop
        sta     rl_mid
        sta     rl_hi                   ; nothing is emptied
        sec
        sbc     rl_p
        sta     strtop
        sta     f_buflo,x
        lda     strtop+1
        sta     rl_mid+1
        sta     rl_hi+1
        sbc     #0
        sta     strtop+1
        sta     f_bufhi,x
        lda     #0                      ; rl_d = -n
        sec
        sbc     rl_p
        sta     rl_d
        lda     #$FF
        sta     rl_d+1
        lda     rl_mid                  ; rl_p = the bytes to move
        sec
        sbc     rl_lo
        sta     rl_p
        lda     rl_mid+1
        sbc     rl_lo+1
        sta     rl_p+1
        ldy     #0                      ; copy up from the bottom
        ldx     rl_p+1
        beq     @part
@page:  lda     (INDEX),y
        sta     (DEST),y
        iny
        bne     @page
        inc     INDEX+1
        inc     DEST+1
        dex
        bne     @page
@part:  ldx     rl_p
        beq     @moved
@byte:  lda     (INDEX),y
        sta     (DEST),y
        iny
        dex
        bne     @byte
@moved: jsr     rb_walk
        ldx     f_cur
        lda     f_buflo,x
        sta     DEST
        lda     f_bufhi,x
        sta     DEST+1
        ldy     f_reclen,x
        lda     #0
:       dey
        sta     (DEST),y
        bne     :-
        rts

; ------------------------------------------------------------
; rb_free — file X, a random file, is closing: what lies below its
; buffer (string space and any lower buffers) moves up over it, and
; strings that were FIELDed into it become empty, as GW-BASIC does.
; X and LOWTR kept: entering a program line closes every file (CLEARC)
; while LOWTR holds where the line goes.
; ------------------------------------------------------------
rb_free:
        phx
        lda     LOWTR
        pha
        lda     LOWTR+1
        pha
        lda     f_reclen,x
        sta     rl_d
        stz     rl_d+1
        lda     f_buflo,x               ; [FRETOP, the buffer) moves up
        sta     rl_mid                  ; n bytes, and strings in [the
        sta     HIGHTR                  ; buffer, its end) are emptied
        clc
        adc     rl_d
        sta     rl_hi
        sta     HIGHDS
        lda     f_bufhi,x
        sta     rl_mid+1
        sta     HIGHTR+1
        adc     #0
        sta     rl_hi+1
        sta     HIGHDS+1
        lda     FRETOP
        sta     rl_lo
        sta     LOWTR
        clc
        adc     rl_d
        sta     FRETOP
        lda     FRETOP+1
        sta     rl_lo+1
        sta     LOWTR+1
        adc     #0
        sta     FRETOP+1
        lda     strtop
        clc
        adc     rl_d
        sta     strtop
        bcc     :+
        inc     strtop+1
:       jsr     BLTU2
        jsr     rb_walk
        ldx     #F_MAX
@buf:   lda     f_mode,x                ; a buffer below the one freed
        and     #$7F                    ; moves up too
        cmp     #FM_RANDOM
        bne     @next
        lda     f_buflo,x
        cmp     rl_mid
        lda     f_bufhi,x
        sbc     rl_mid+1
        bcs     @next
        lda     f_buflo,x               ; C=0
        adc     rl_d
        sta     f_buflo,x
        bcc     @next
        inc     f_bufhi,x
@next:  dex
        bne     @buf
        pla
        sta     LOWTR+1
        pla
        sta     LOWTR
        plx
        rts

; rb_walk — GARBAG's walk over every string descriptor (temporaries,
; variables, arrays), with rb_desc fixing each one up in place of the
; collection.
rb_walk:
        lda     #$80
        sta     gc_reloc
        ldx     FRETOP
        lda     FRETOP+1
        jsr     FINDHIGHESTSTRING
        stz     gc_reloc
        rts

; rb_desc — from GARBAG's CHECK_VARIABLE: the descriptor at INDEX has a
; length that is not 0; X,A = where its text is, Y = the offset of the
; high byte of that. Text in [rl_lo, rl_mid) moves by rl_d; text in
; [rl_mid, rl_hi) is gone, so the string becomes empty.
rb_desc:
        stx     rl_p
        sta     rl_p+1
        cpx     rl_lo
        sbc     rl_lo+1
        bcc     @done                   ; below what moved
        lda     rl_p
        cmp     rl_mid
        lda     rl_p+1
        sbc     rl_mid+1
        bcc     @move
        lda     rl_p
        cmp     rl_hi
        lda     rl_p+1
        sbc     rl_hi+1
        bcs     @done                   ; above it
        dey
        dey
        lda     #0
        sta     (INDEX),y
        bra     @done
@move:  dey
        lda     rl_p
        clc
        adc     rl_d
        sta     (INDEX),y
        iny
        lda     rl_p+1
        adc     rl_d+1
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
        ldx     #mw_as - mw_words
        jsr     match_word
        jcs     SYNERR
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
        lda     f_buflo,x
        clc
        adc     fld_used
        ldy     #1
        sta     (FORPNT),y
        lda     f_bufhi,x
        adc     #0
        iny
        sta     (FORPNT),y
        lda     lset_len
        sta     (FORPNT)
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
        ldy     #2
        lda     (FORPNT),y
        cmp     VARTAB+1
        bcc     @copy
        bne     @eval
        dey
        lda     (FORPNT),y
        cmp     VARTAB
        bcs     @eval
@copy:  lda     (FORPNT)                ; its text is in the program
        beq     @eval
        jsr     GETSPA                  ; FRETOP = FRESPC = the new room
        pha
        ldy     #1
        lda     (FORPNT),y
        tax
        iny
        lda     (FORPNT),y
        tay
        pla
        jsr     MOVSTR
        ldy     #1
        lda     FRETOP
        sta     (FORPNT),y
        iny
        lda     FRETOP+1
        sta     (FORPNT),y
@eval:  lda     #TOKEN_EQUAL
        jsr     SYNCHR
        jsr     FRMEVL
        jsr     FRESTR                  ; A = its length, INDEX = its text
        tax
        lda     (FORPNT)
        beq     @done
        sta     lset_len
        ldy     #1
        lda     (FORPNT),y
        sta     DEST
        iny
        lda     (FORPNT),y
        sta     DEST+1
        cpx     lset_len                ; X = the bytes of x$ that go in
        bcc     :+
        ldx     lset_len
:       bit     lset_flag
        bpl     @right
        stx     lset_pad                ; LSET: x$ in [0, X)
        stz     rnd_cnt
        bra     @go
@right: stx     rnd_cnt                 ; RSET: x$ in [len - X, len)
        lda     lset_len
        sec
        sbc     rnd_cnt
        sta     rnd_cnt
        lda     INDEX                   ; x$ is read from INDEX - that
        sec
        sbc     rnd_cnt
        sta     INDEX
        bcs     :+
        dec     INDEX+1
:       lda     lset_len
        sta     lset_pad
@go:    ldy     #0
@byte:  lda     #' '
        cpy     rnd_cnt
        bcc     @put
        cpy     lset_pad
        bcs     @put
        lda     (INDEX),y
@put:   sta     (DEST),y
        iny
        cpy     lset_len
        bne     @byte
@done:  rts

; ============================================================
; GET [#]n[,record] and PUT [#]n[,record] — read or write record n of
; a random file, from 1; with no record, the one after the last.
; Records run to 16,777,215, as the GW-BASIC 3.2 manual has them;
; others are "Bad record number". GET past the end of the file reads
; zeros where there is nothing, as GW-BASIC (and Altair BASIC) did,
; and EOF is true when the record does not lie wholly inside the file,
; as GW-BASIC 3.23 has it; PUT leaves EOF alone. On a device the record number is not used: GET
; waits for a record's worth of bytes, and Ctrl-C breaks the wait.
; ============================================================
GET:    clc
        .byte   $24                     ; BIT zp: skips the SEC
PUT:    sec
        ror     rnd_put
        jsr     fnum_get                ; as GW-BASIC 3.23: 0 is "Bad file
        txa                             ; number"; any other number that
        jeq     fnum_bad                ; is not an open random file, up to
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
        jcs     bad_rec
@have:  ldx     f_cur
        stz     f_bpos,x                ; PRINT # and INPUT # start again
        lda     f_mode,x
        bmi     :+
        jsr     rec_offset              ; f_pos = where the record starts
        ldx     f_cur                   ; (checked before LOC moves)
:       lda     rnd_rec
        sta     f_reclo,x
        lda     rnd_rec+1
        sta     f_rechi,x
        lda     rnd_rec+2
        sta     f_recbk,x
        lda     f_buflo,x
        sta     DEST
        lda     f_bufhi,x
        sta     DEST+1
        lda     f_mode,x
        jmi     rnd_dev
        bit     rnd_put
        jmi     @put
        ldx     #3                      ; a seek past the end would
:       lda     f_pos,x                 ; lengthen the file, so see where
        sta     f_save,x                ; the end is first
        stz     f_pos,x
        dex
        bpl     :-
        lda     #1                      ; SEEK_END: f_pos = the length
        jsr     f_lseek
        jcs     os_error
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
        ldy     #0
        bra     @fill
@read:  ldx     #3
:       lda     f_save,x
        sta     f_pos,x
        dex
        bpl     :-
        lda     #2                      ; SEEK_SET
        jsr     f_lseek
        jcs     os_error
        stz     RIA_XSTACK              ; the count, high byte first
        ldx     f_cur
        lda     f_reclen,x
        sta     RIA_XSTACK
        lda     f_fd,x
        sta     RIA_A
        lda     #RIA_OP_READ_XSTACK
        sta     RIA_OP
        jsr     RIA_SPIN
        jmi     os_error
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
        tya
        cmp     f_reclen,x
        beq     @done
:       lda     #0                      ; zeros past the end
        sta     (DEST),y
        iny
        tya
        cmp     f_reclen,x
        bne     :-
@done:  rts
@put:   lda     #2                      ; SEEK_SET (past the end, the OS
        jsr     f_lseek                 ; fills the gap with zeros)
        jcs     os_error
        jmp     rnd_write               ; EOF stays as the last GET left it

bad_rec:
        ldx     #ERR_BADREC
        jmp     ERROR

; A device: GET waits for each byte of the record; PUT writes it.
rnd_dev:
        bit     rnd_put
        bmi     rnd_write
        stz     rnd_cnt
:       jsr     fget                    ; waits; Ctrl-C is a Break
        ldy     rnd_cnt
        sta     (DEST),y
        iny
        sty     rnd_cnt
        tya
        ldx     f_cur
        cmp     f_reclen,x
        bne     :-
        rts

; rnd_write — write file f_cur's record buffer (at DEST). -1 is an OS
; error (a full disk is ENOSPC, "Disk full"); what is not taken is tried
; again, file or device alike, and Ctrl-C while it waits is a Break.
rnd_write:
        stz     rnd_cnt
@again: ldx     f_cur
        ldy     f_reclen,x
:       dey                             ; the last byte first, so the
        lda     (DEST),y                ; first is on top
        sta     RIA_XSTACK
        cpy     rnd_cnt
        bne     :-
        lda     f_fd,x
        sta     RIA_A
        lda     #RIA_OP_WRITE_XSTACK
        sta     RIA_OP
        jsr     RIA_SPIN
        jmi     os_error
        ria_zxstack
        clc
        adc     rnd_cnt
        sta     rnd_cnt
        ldx     f_cur
        cmp     f_reclen,x
        bcs     @done
        jsr     wr_wait
        bra     @again
@done:  rts

; rec_get — rnd_rec = the record number in FAC, its fraction dropped, as
; GW-BASIC 3.23 does (GET 1,2.9 is record 2; .9 is 0); 1 to 16,777,215,
; else "Bad record number".
rec_get:
        lda     FACSIGN
        jmi     bad_rec
        lda     FAC
        cmp     #$98
        beq     @big                    ; 2^23 or more: the mantissa is it
        jcs     bad_rec                 ; 2^24 or more
        jsr     QINT
@big:   lda     FAC+3
        sta     rnd_rec
        lda     FAC+2
        sta     rnd_rec+1
        lda     FAC+1
        sta     rnd_rec+2
        ora     rnd_rec+1
        ora     rnd_rec
        jeq     bad_rec
        rts

; rec_offset — f_pos = (rnd_rec - 1) * file f_cur's record length; a
; record that ends past 2 GB (2^31 - 1, the OS's limit) is "Bad record
; number".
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
        stz     f_save+3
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
@shift: asl     f_save
        rol     f_save+1
        rol     f_save+2
        rol     f_save+3
        lda     rnd_cnt
        bne     @bit
        ldx     f_cur                   ; the record's last byte past
        lda     f_reclen,x              ; 2^31 - 1, where the OS can't
        dec     a                       ; go: "Bad record number"
        clc
        adc     f_pos
        lda     f_pos+1
        adc     #0
        lda     f_pos+2
        adc     #0
        lda     f_pos+3
        adc     #0
        jmi     bad_rec
        rts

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
        ldy     #1
        pla
        sta     (FAC+1),y
        pla
        sta     (FAC+1)
        bra     mk_done

MKS_FN:
        jsr     CHKNUM
        ldx     #<cv_num
        ldy     #>cv_num
        jsr     STORE_FAC_AT_YX_ROUNDED
        lda     #4
        jsr     STRSPA
        ldy     #3
        ldx     #0
:       lda     cv_num,x
        sta     (FAC+1),y
        inx
        dey
        bpl     :-
mk_done:
        pla                             ; a string: not back to UNARY's
        pla                             ; CHKNUM
        jmp     PUTNEW

CVI_FN:
        jsr     GETSTR                  ; Y = the length, INDEX = the text
        cpy     #2
        jcc     IQERR
        ldy     #1
        lda     (INDEX),y
        pha
        lda     (INDEX)
        tay
        pla
        jmp     GIVAYF

CVS_FN:
        jsr     GETSTR
        cpy     #4
        jcc     IQERR
        ldy     #3
        ldx     #0
:       lda     (INDEX),y
        sta     cv_num,x
        inx
        dey
        bpl     :-
        lda     #<cv_num
        ldy     #>cv_num
        jmp     LOAD_FAC_FROM_YA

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
; FILES and a KILL with a pattern work in the free memory between the
; arrays and the strings (fs_setup): the pattern at STREND, then the path
; (the directory part, then each entry's name) at STREND+256. FILES
; also takes STREND+512 and STREND+768 for paths and its line buffer.
; ============================================================
FS_KILL_PAGES   = 3                     ; 256 pattern + 512 path bytes
FS_FILES_PAGES  = 4                     ; and 256 for paths and a line
FA_HIDSYS       = $06                   ; fattrib: Hidden, System
FA_DIR          = $10                   ; fattrib: Directory

dir_fd:         .byte $FF               ; the open directory, $FF none
fs_desc:        .word 0                 ; a name's string descriptor
fs_len:         .byte 0                 ; a name: its length and text
fs_ptr:         .word 0
fs_len2:        .byte 0                 ; NAME's new name
fs_ptr2:        .word 0
fs_dlen:        .byte 0                 ; FILES/KILL: the directory part
fs_nlen:        .byte 0                 ; the entry's name length
fs_attr:        .byte 0                 ; the entry's attributes
fs_found:       .byte 0                 ; entries matched
fs_spec:        .byte 0                 ; bit 7: there is a spec
fs_pages:       .byte 0                 ; the free memory needed, pages
fs_size:        .res 4                  ; the entry's size
fs_width:       .byte 0                 ; FILES: the terminal's width
fs_num:         .res 5                  ; FILES: a number to print
fs_tmp:         .res 5
fs_addend:      .byte 0
fs_unit:        .byte 0                 ; 0 K, 1 M, 2 G
fs_tenth:       .byte 0
fs_olen:        .byte 0                 ; the current directory's length
fs_ylen:        .byte 0                 ; the named drive's folder's
fs_c:           .byte 0
fs_w:           .byte 0
fs_ok:          .byte 0
fs_neg:         .byte 0
fs_nm:          .byte 0                 ; a name's most characters
fs_lp:          .byte 0
fs_cnt:         .byte 0

; fs_eval — a string expression at TXTPTR: its descriptor in fs_desc,
; still a temporary.
fs_eval:
        jsr     FRMEVL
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
        jsr     CHRGOT
        jne     SYNERR
        rts

; fs_peek — Y = the length of fs_desc's string, STRNG2 = its text; Z
; set when it is empty.
fs_peek:
        lda     fs_desc
        sta     INDEX
        lda     fs_desc+1
        sta     INDEX+1
        ldy     #1
        lda     (INDEX),y
        sta     STRNG2
        iny
        lda     (INDEX),y
        sta     STRNG2+1
        lda     (INDEX)
        tay
        rts

; fs_take — free fs_desc's temporary: fs_len and fs_ptr are its text,
; which stays where it is until a new string is made. An empty name is
; "Bad file name".
fs_take:
        lda     fs_desc
        ldy     fs_desc+1
        jsr     FRETMP                  ; A = length, INDEX = the text
        sta     fs_len
        tax
        jeq     fs_badname
        lda     INDEX
        sta     fs_ptr
        lda     INDEX+1
        sta     fs_ptr+1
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
fs_op:  sta     RIA_OP
        jsr     RIA_SPIN
        cpx     #$80                    ; C = the sign of the result
        rts

; fs_stat — stat the name at fs_ptr: C=0, A = its attributes; C=1 when
; the call failed.
fs_stat:
        lda     #RIA_OP_STAT
        jsr     fs_call
        bcs     @rts
        ldx     #12                     ; fsize, fdate, ftime, crdate,
:       lda     RIA_XSTACK              ; crtime: 12 bytes, then fattrib
        dex
        bne     :-
        lda     RIA_XSTACK
        ria_zxstack
        clc
@rts:   rts

; ------------------------------------------------------------
; CHDIR path$, MKDIR path$ — the OS calls, nothing more: an OS error
; goes through the errno table, as every command's does, but for
; dir_oserr's.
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
        jsr     fs_call
        jcs     dir_oserr
        rts

; dir_oserr — CHDIR, MKDIR or RMDIR failed: ENOENT, which here can only
; be a directory that isn't there (CHDIR to a file is one too), is "Path
; not found", as GW-BASIC 3.23 has it; else os_error.
dir_oserr:
        jsr     errno_low
        cmp     #ERRNO_ENOENT
        jne     os_error
fs_pathnf:
        ldx     #ERR_PATHNF
        jmp     os_raise
fs_badname:
        ldx     #ERR_BADNAME
        jmp     ERROR

; ------------------------------------------------------------
; RMDIR path$ — directories only: a file is "Path not found", as
; GW-BASIC 3.23 has it. The OS has one remove call for both, so the type
; is checked first; an OS error, the stat's or the remove's, goes through
; dir_oserr.
; ------------------------------------------------------------
RMDIR:
        jsr     fs_eval_end
        jsr     fs_take
        jsr     fs_stat
        jcs     dir_oserr
        and     #FA_DIR
        beq     fs_pathnf
        lda     #RIA_OP_REMOVE
        jsr     fs_call
        jcs     dir_oserr
        rts

; ------------------------------------------------------------
; NAME old$ AS new$ — the OS's rename, nothing more: an OS error goes
; through the errno table, but for ENODEV (name_nodev). AS is matched
; as letters.
; ------------------------------------------------------------
NAME:
        jsr     fs_eval
        lda     fs_desc
        pha
        lda     fs_desc+1
        pha
        ldx     #mw_as - mw_words
        jsr     match_word
        jcs     SYNERR
        jsr     fs_eval
        jsr     CHRGOT
        jne     SYNERR
        jsr     fs_take                 ; the new name (the later temporary
        jsr     fs_swap                 ; goes first)
        pla
        sta     fs_desc+1
        pla
        sta     fs_desc
        jsr     fs_take                 ; the old name
        jsr     fs_push                 ; old, then new on top of it with
        jsr     fs_swap                 ; its 0
        stz     RIA_XSTACK
        jsr     fs_push
        lda     #RIA_OP_RENAME
        jsr     fs_op
        bcc     :+
        jsr     errno_low
        cmp     #ERRNO_ENODEV
        jne     os_error
        bra     name_nodev
:       rts

; name_nodev — the rename failed with ENODEV, which the OS gives for a
; name on a drive or device it doesn't have and for a new name on
; another drive. A stat of each name, the old first, tells them apart,
; as GW-BASIC 3.23 has it: the old name's drive not there is "Path not
; found", the new name's "Path/File access error", a device either name
; has that isn't a drive "Bad file name"; else the drives differ,
; "Rename across disks". fs_len and fs_ptr are the new name, fs_len2
; the old.
name_nodev:
        ria_zxstack
        jsr     fs_swap
        ldx     #ERR_PATHNF
        jsr     name_drive
        jsr     fs_swap
        ldx     #ERR_ACCESS
        jsr     name_drive
        ldx     #ERR_RENAME
        jmp     os_raise

; name_drive — the error X when the name at fs_ptr is on a drive the OS
; doesn't have, "Bad file name" when on another device it doesn't have;
; else back.
name_drive:
        phx
        jsr     fs_stat
        plx
        bcc     @rts                    ; fs_stat emptied the XSTACK
        jsr     errno_low
        cmp     #ERRNO_ENODEV
        bne     @back
        jsr     drive_form
        bcs     @raise
        ldx     #ERR_BADNAME
@raise: jmp     os_raise
@back:  ria_zxstack
@rts:   rts

; drive_form — C=1 when the name at fs_ptr (fs_len bytes) starts with a
; drive's device name, before a ':' that comes before any '/' or '\':
; one letter or digit (a Windows drive letter or a USB drive's short
; name), MSC and a digit, FS or SAVE, in either case. Any other device
; name isn't a drive. The OS says ENODEV for a drive and a device
; alike; this tells them apart for the error number. X kept.
drive_form:
        phx
        lda     fs_ptr
        sta     INDEX
        lda     fs_ptr+1
        sta     INDEX+1
        ldy     #0
@scan:  cpy     fs_len
        beq     @no
        lda     (INDEX),y
        cmp     #':'
        beq     @colon
        cmp     #'/'
        beq     @no
        cmp     #'\'
        beq     @no
        cpy     #4                      ; no drive's name is longer
        bcs     @no
        cmp     #'a'                    ; upper case
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF
:       sta     fs_tmp,y
        iny
        bra     @scan
@colon: sty     fs_c                    ; the device name's length
        cpy     #1
        bne     @table
        lda     fs_tmp                  ; one letter or digit
        cmp     #'A'
        bcc     @digit
        cmp     #'Z'+1
        bcs     @no
        bra     @yes
@digit: jsr     is_digit
        bra     @done
@table: ldx     #0
@entry: ldy     #0
@cmp:   lda     drive_names,x
        cpy     fs_c
        beq     @end
        cmp     #'#'
        beq     @dig
        cmp     fs_tmp,y
        bne     @next
@ok:    inx
        iny
        bra     @cmp
@dig:   lda     fs_tmp,y
        jsr     is_digit
        bcs     @ok
        bra     @next
@end:   cpy     #4                      ; the whole name matched: the
        beq     @yes                    ; pattern must end here too
        cmp     #0
        beq     @yes
@next:  txa                             ; the next 4-byte pattern
        ora     #3
        tax
        inx
        cpx     #drive_names_end - drive_names
        bcc     @entry
@no:    clc
        bra     @done
@yes:   sec
@done:  plx
        rts

; is_digit — C=1 when A is '0' to '9'.
is_digit:
        cmp     #'9'+1
        bcs     :+
        cmp     #'0'
        rts
:       clc
        rts

; Drive names longer than one character; '#' is a digit.
drive_names:
        .byte   "FS", 0, 0
        .byte   "SAVE"
        .byte   "MSC#"
drive_names_end:
        .byte   0                       ; @cmp reads one past at length 4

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
; KILL spec$ — remove files: a directory is "File not found", as
; GW-BASIC 3.23 has it (the OS has one remove call for both, so the type
; is checked first; any OS error goes through the errno table). A
; pattern removes every file that matches; none is "File not found".
; ------------------------------------------------------------
KILL:
        jsr     fs_eval_end
        jsr     fs_peek                 ; the temporary stays for now
        beq     @one
:       dey                             ; a pattern?
        lda     (STRNG2),y
        cmp     #'*'
        beq     kill_pat
        cmp     #'?'
        beq     kill_pat
        tya
        bne     :-
@one:   jsr     fs_take
        jsr     fs_stat
        jcs     os_error
        and     #FA_DIR
        jne     fs_notfound
fs_remove:
        lda     #RIA_OP_REMOVE
        jsr     fs_call
        jcs     os_error
        rts
kill_pat:
        lda     #$80
        sta     fs_spec
        lda     #FS_KILL_PAGES
        sta     fs_pages
        jsr     fs_setup
@again: jsr     fs_opendir
@next:  jsr     fs_readdir
        bcs     @end
        lda     fs_attr
        and     #FA_DIR
        bne     @next
        jsr     dir_close               ; the OS lists the directory again
        lda     DEST+1                  ; after each removal
        inc     a
        sta     fs_ptr+1                ; the path: STREND+256
        lda     DEST
        sta     fs_ptr
        lda     fs_dlen
        clc
        adc     fs_nlen
        sta     fs_len
        jcs     fs_badname              ; a path over 255 bytes
        jsr     fs_remove
        inc     fs_found
        bra     @again
@end:   jsr     dir_close
        lda     fs_found
        jeq     fs_notfound
        rts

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
        stz     fs_spec                 ; no spec: every entry
        beq     :+
        dec     fs_spec
        jsr     fs_eval_end
:       lda     #FS_FILES_PAGES
        sta     fs_pages
        jsr     fs_setup
        jsr     fs_opendir              ; a bad path fails before the header
        lda     #RIA_ATTR_RLN_WIDTH
        sta     RIA_A
        lda     #RIA_OP_ATTR_GET
        sta     RIA_OP
        jsr     RIA_SPIN
        sta     fs_width
        jsr     pager_arm               ; --More--, as LIST has it
        jsr     fs_header
@next:  jsr     fs_readdir
        bcs     @end
        inc     fs_found
        jsr     fs_entry
        bra     @next
@end:   jsr     dir_close
        lda     fs_found
        jeq     fs_notfound
        rts

; fs_header — print the absolute path of the directory listed, as the
; monitor does: in lines of the terminal's width (126 at most). The OS
; resolves it: CHDIR to the directory part, GETCWD, then CHDIR back to
; where the drive it names was, and to the directory that was current.
; A path the OS can't give (GETCWD's ERANGE) is no line at all.
fs_header:
        stz     fs_ylen
        lda     fs_dlen
        bne     @dir
        lda     #1                      ; the current directory, to the
        jsr     fs_page                 ; path buffer
        jsr     fs_cwd
        jcs     @rts
        jmp     @print
@dir:   lda     #2                      ; the current directory, to the
        jsr     fs_page                 ; path buffer's second page
        jsr     fs_cwd
        jcs     @rts
        sta     fs_olen
        jsr     fs_path                 ; a drive named? its folder, to the
        ldy     #0                      ; fourth page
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
        lda     #3
        jsr     fs_page
        jsr     fs_cwd
        bcs     @back
        sta     fs_ylen
@go:    lda     fs_dlen                 ; the directory part
        jsr     fs_chdir1
        bcs     @back
        lda     #1                      ; its path, over the directory part
        jsr     fs_page                 ; (opened already)
        jsr     fs_cwd
@back:  ror     fs_ok                   ; bit 7: no path
        sta     fs_c
        lda     fs_ylen                 ; back to the drive's folder
        beq     :+
        lda     #3
        jsr     fs_page
        lda     fs_ylen
        jsr     fs_chdir
:       lda     #2                      ; and to the current directory
        jsr     fs_page
        lda     fs_olen
        jsr     fs_chdir
        bit     fs_ok
        bmi     @rts
        lda     #1
        jsr     fs_page
        lda     fs_c
@print: sta     fs_c                    ; fs_c bytes at INDEX
        lda     fs_width                ; in lines of at most 126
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

; fs_chdir1 — CHDIR to the first A bytes of the path buffer.
fs_chdir1:
        pha
        lda     #1
        jsr     fs_page
        pla
; fs_chdir — CHDIR to the A bytes at INDEX; C=1 when it failed.
fs_chdir:
        jsr     ria_push_name
        lda     #RIA_OP_CHDIR
        jmp     fs_op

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

; fs_page — INDEX = STREND + A pages (DEST is STREND).
fs_page:
        clc
        adc     DEST+1
        sta     INDEX+1
        lda     DEST
        sta     INDEX
        rts

; fs_entry — print the entry fs_readdir has read, as the monitor's
; fil_dir_entry_response makes the line: in a line buffer (the fourth
; page), as snprintf would into 128 bytes, then printed.
fs_entry:
        lda     DEST                    ; STRNG1 = the line buffer
        sta     STRNG1
        lda     DEST+1
        clc
        adc     #3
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
@file:  ldx     #0                      ; fs_num = the size
:       lda     fs_size,x
        sta     fs_num,x
        inx
        cpx     #4
        bne     :-
        stz     fs_num+4
        ldx     #0                      ; up to 999999: "%6u "
        jsr     fs_cmpsize
        bcs     @big
        lda     #6
        jsr     fs_digits
        jmp     @sp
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
        asl     fs_num                  ; tenths: (size * 10 + div / 2)
        rol     fs_num+1                ; / div
        rol     fs_num+2
        rol     fs_num+3
        rol     fs_num+4
        ldx     #4
:       lda     fs_num,x
        sta     fs_tmp,x
        dex
        bpl     :-
        ldx     #2
:       asl     fs_num
        rol     fs_num+1
        rol     fs_num+2
        rol     fs_num+3
        rol     fs_num+4
        dex
        bne     :-
        clc
        ldx     #0
:       lda     fs_num,x
        adc     fs_tmp,x
        sta     fs_num,x
        inx
        txa                             ; (C kept)
        eor     #5
        bne     :-
        ldx     fs_unit                 ; + div / 2
        lda     fs_halfval,x
        sta     fs_addend
        lda     fs_halfidx,x
        tax
        clc
:       lda     fs_num,x
        adc     fs_addend
        sta     fs_num,x
        stz     fs_addend
        inx
        txa                             ; (C kept)
        eor     #5
        bne     :-
        ldx     fs_unit                 ; / div
        lda     fs_shift,x
        tax
:       lsr     fs_num+4
        ror     fs_num+3
        ror     fs_num+2
        ror     fs_num+1
        ror     fs_num
        dex
        bne     :-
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
@name:  lda     fs_width                ; the name: at most the width less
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
        beq     @cut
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

; fs_cmpsize — C=1 when fs_size >= fs_lims entry X.
fs_cmpsize:
        txa
        asl     a
        asl     a
        tax
        lda     fs_size
        cmp     fs_lims,x
        lda     fs_size+1
        sbc     fs_lims+1,x
        lda     fs_size+2
        sbc     fs_lims+2,x
        lda     fs_size+3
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
        lda     fs_num
        ora     fs_num+1
        ora     fs_num+2
        ora     fs_num+3
        ora     fs_num+4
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

; fs_div10 — fs_num = fs_num / 10, A = the remainder. Clobbers X.
fs_div10:
        lda     #0
        ldx     #40
@bit:   asl     fs_num
        rol     fs_num+1
        rol     fs_num+2
        rol     fs_num+3
        rol     fs_num+4
        rol     a
        cmp     #10
        bcc     :+
        sbc     #10
        inc     fs_num
:       dex
        bne     @bit
        rts

fs_dirpre:      .byte   " <DIR> "
fs_lims:        .dword  1000000         ; past 999999: K
                .dword  1000 * 1024     ; size / 1024 >= 1000: M
                .dword  1000 * 1024 * 1024 ; G
fs_units:       .byte   "KMG"
fs_shift:       .byte   10, 20, 30      ; div = 2^shift
fs_halfidx:     .byte   1, 2, 3         ; div / 2: $200, $80000,
fs_halfval:     .byte   $02, $08, $20   ; $20000000

fs_notfound:
        ldx     #ERR_NOTFOUND
        jmp     ERROR

; ------------------------------------------------------------
; fs_setup — for FILES and a KILL pattern: make room, take the spec (if
; fs_desc+1 is not 0), and split it: the directory part at STREND+256
; (fs_dlen bytes), the pattern at STREND, ending with 0. DEST = STREND.
; fs_found = 0.
; ------------------------------------------------------------
fs_setup:
        jsr     @room
        bcs     :+
        jsr     GARBAG
        jsr     @room
        bcs     :+
        ldx     #ERR_MEMFULL
        jmp     ERROR
:       stz     fs_found
        lda     STREND
        sta     DEST
        lda     STREND+1
        sta     DEST+1
        stz     fs_len
        bit     fs_spec
        bpl     :+
        jsr     fs_take
:       lda     fs_ptr                  ; the spec, to STREND+256
        sta     INDEX
        lda     fs_ptr+1
        sta     INDEX+1
        jsr     fs_path                 ; STRNG1 = STREND+256
        ldy     #0
        sty     fs_dlen
@copy:  cpy     fs_len
        beq     @split
        lda     (INDEX),y
        sta     (STRNG1),y
        iny
        cmp     #'/'
        beq     @dir
        cmp     #'\'
        beq     @dir
        cmp     #':'
        bne     @copy
@dir:   sty     fs_dlen                 ; the directory part so far
        bra     @copy
@split: lda     INDEX                   ; the pattern: what follows it
        clc
        adc     fs_dlen
        sta     INDEX
        bcc     :+
        inc     INDEX+1
:       lda     fs_len
        sec
        sbc     fs_dlen
        tax
        ldy     #0
        lda     #'*'                    ; no pattern: every name
        sta     (DEST),y
        iny
        txa
        beq     :++
        dey
:       lda     (INDEX),y
        sta     (DEST),y
        iny
        dex
        bne     :-
:       lda     #0
        sta     (DEST),y
        rts
@room:  lda     FRETOP                  ; C=1: fs_pages pages free
        sec
        sbc     STREND
        lda     FRETOP+1
        sbc     STREND+1
        cmp     fs_pages
        rts

; fs_path — STRNG1 = the path buffer, STREND+256.
fs_path:
        lda     DEST
        sta     STRNG1
        lda     DEST+1
        inc     a
        sta     STRNG1+1
        rts

; fs_nameptr — INDEX = the place for a name in the path buffer, after
; the directory part.
fs_nameptr:
        jsr     fs_path
        lda     STRNG1
        clc
        adc     fs_dlen
        sta     INDEX
        lda     STRNG1+1
        adc     #0
        sta     INDEX+1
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
        jcs     os_error
        sta     dir_fd
        rts

; fs_readdir — the next entry that matches: C=0, its name at INDEX
; (after the directory part in the path buffer), fs_nlen, fs_attr and
; fs_size. C=1 at the end. Ctrl-C is a Break. An entry the
; OS cannot read (ENOENT or EACCES) is skipped, as the OS goes on to
; the next one.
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
        jmp     os_error
@got:   ldx     #0                      ; fsize
:       lda     RIA_XSTACK
        sta     fs_size,x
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
        jsr     fs_nameptr              ; the name goes after the
        ldy     #0                      ; directory part
:       lda     RIA_XSTACK
        sta     (INDEX),y
        beq     :+
        iny
        bne     :-
:       sty     fs_nlen
        ria_zxstack
        tya
        sec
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
        jsr     fs_upper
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
        jsr     fs_upper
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

fs_star:        .byte 0
fs_starn:       .byte 0
fs_ch:          .byte 0

; fs_upper — A in upper case, if a letter.
fs_upper:
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF
:       rts

; dir_close — close the directory FILES or KILL has open, if any. Also
; called after an error or a break (io_restore).
dir_close:
        lda     dir_fd
        bmi     :+
        sta     RIA_A
        lda     #RIA_OP_CLOSEDIR
        sta     RIA_OP
        jsr     RIA_SPIN
        lda     #$FF
        sta     dir_fd
:       rts

; ============================================================
; os_error — raise the BASIC error for the OS call that just failed:
; RIA_ERRNO, in cc65's numbering (set at start-up, ria_init_io), through
; one table, as GW-BASIC words them. Anything else is "Device I/O error".
; ============================================================
os_error:
        lda     RIA_ERRNO
        ldy     RIA_ERRNO+1
; errno_error — the same for the errno in A (low) and Y (high).
errno_error:
        ria_zxstack
        ldx     #ERR_DEVIO
        cpy     #0
        bne     @raise
        tay
        cpy     #errno_errors_end - errno_errors
        bcs     @raise
        ldx     errno_errors,y
@raise: jmp     ERROR

; errno_low — A = RIA_ERRNO when it is under 256, else $FF.
errno_low:
        lda     RIA_ERRNO
        ldy     RIA_ERRNO+1
        beq     :+
        lda     #$FF
:       rts

ERRNO_ENOENT    = 1                     ; cc65's numbering
ERRNO_ENODEV    = 4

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
        .byte   ERR_ACCESS              ; 9 EEXIST, and a directory not
                                        ;  empty (GW-BASIC 3.23: 75)
        .byte   ERR_DEVIO               ; 10 EAGAIN
        .byte   ERR_DEVIO               ; 11 EIO
        .byte   ERR_DEVIO               ; 12 EINTR
        .byte   ERR_DEVIO               ; 13 ENOSYS
        .byte   ERR_DEVIO               ; 14 ESPIPE
        .byte   ERR_DEVIO               ; 15 ERANGE
        .byte   ERR_BADFILENUM          ; 16 EBADF
errno_errors_end:
