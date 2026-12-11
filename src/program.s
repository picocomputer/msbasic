.segment "CODE"

MEMERR:
        ldx     #ERR_MEMFULL

; ----------------------------------------------------------------------------
; HANDLE AN ERROR
;
; (X) = ERROR NUMBER, AS GW-BASIC NUMBERS THEM
;
; As GW-BASIC does it (GWMAIN.ASM, ERROR to ERRFIN): ERR = the number,
; ERL = the current line (65535 for a direct statement). With a trap set
; by ON ERROR GOTO, the error is trapped unless a handler is running
; already (a direct statement's error is trapped even then, as GW-BASIC
; has it): the stack goes back to where it was at the start of the
; failing statement, so FOR and GOSUB survive, and the handler line
; runs. Otherwise the message is printed and BASIC stops.
; No push or JSR may come before the trap's txs: a RETURN WITHOUT GOSUB
; has dropped the FOR frames above it from SP but not from memory.
; ----------------------------------------------------------------------------
ERROR:
        stx     ERRNUM
        lda     val_end+1               ; VAL's FIN failed: put back the
        beq     @fn                     ; byte after its string
        lda     val_byte
        sta     (val_end)
        stz     val_end+1
@fn:
        ldx     FNSTK                   ; FN calls the error cut short:
        beq     @fndone                 ; their parameters get back the
@frame:                                 ; values they had (frame at SP+1:
        lda     $0102,x                 ; outer FNSTK, the variable's
        sta     INDEX                   ; address, TXTPTR, the value)
        lda     $0103,x
        sta     INDEX+1
        lda     $0106,x
        sta     (INDEX)
        ldy     #$01
        lda     $0107,x
        sta     (INDEX),y
        iny
        lda     $0108,x
        sta     (INDEX),y
        iny
        lda     $0109,x
        sta     (INDEX),y
        lda     $0101,x
        tax
        bne     @frame
        stx     FNSTK
@fndone:
        lda     CURLIN
        sta     ERRLIN
        lda     CURLIN+1
        sta     ERRLIN+1
; Enter here with X = ERRNUM to raise ERR again at ERL: ON ERROR GOTO 0
; in a handler stops with the error that ran it.
ERRESM:
        lda     TRAPPTR+1
        beq     ERRFATAL                ; no trap
        lda     ERRLIN
        and     ERRLIN+1
        inc     a
        beq     @trap                   ; direct statement: trapped
        bit     ONEFLG
        bmi     ERRFATAL                ; in a handler already
@trap:
        ldx     SAVSTK
        lda     ERRNUM
        cmp     #ERR_MEMFULL            ; out of memory drops every FOR
        bne     :+                      ; and GOSUB, as GW-BASIC's OMERR
        ldx     #STACK_TOP              ; does, so the handler has room
:       txs
        jsr     err_clean
        ldx     #TEMPST
        stx     TEMPPT
        stz     SUBFLG
        stz     input_fin_sp
.if DIALECT = 5
        stz     ovf_mode
.endif
        dec     ONEFLG                  ; $FF: in the handler
        lda     SAVTXT
        sta     ERRTXT
        lda     SAVTXT+1
        sta     ERRTXT+1
        lda     TRAPPTR
        sta     TXTPTR
        lda     TRAPPTR+1
        sta     TXTPTR+1
        jmp     NEWSTT

ERRFATAL:
        stz     ONEFLG
        ldx     #TEMPST                 ; free the string temporaries: " ERROR"
        stx     TEMPPT                  ; is printed with STROUT, which needs one
        jsr     err_clean
        jsr     CRDONZ                  ; (io_restore in err_clean put
                                        ; the terminal's column in POSX)
.if DIALECT = 4
        jsr     OUTQUES
.endif
        ldx     ERRNUM
        jsr     err_words
        jsr     STKINI
        lda     ERRLIN                  ; " in" the line ERL names
        sta     CURLIN
        lda     ERRLIN+1
        sta     CURLIN+1
        bra     PRINT_LINNUM

; ----------------------------------------------------------------------------
; PRINT STRING AT (Y,A)
; PRINT CURRENT LINE # UNLESS IN DIRECT MODE
; FALL INTO WARM RESTART
; ----------------------------------------------------------------------------
PRINT_ERROR_LINNUM:
        jsr     STROUT
PRINT_LINNUM:
        ldy     CURLIN+1
        iny
        beq     RESTART
        jsr     INPRT

; ----------------------------------------------------------------------------
; WARM RESTART ENTRY
; ----------------------------------------------------------------------------
RESTART:
        lsr     Z14
        jsr     tty_width_get
        lda     auto_run                ; cold-boot auto-load suppresses
        bne     L2351                   ; the first "OK" so the program
                                        ; runs straight from the banner
        jsr     CRDONZ
        lda     #<QT_OK
        ldy     #>QT_OK
        jsr     STROUT
        jsr     chrout_vec_reset        ; disarms LIST's --More-- pager AFTER
                                        ; QT_OK so its CR LFs are counted
                                        ; (rather than scrolling unwatched).
                                        ; Idempotent when the pager wasn't
                                        ; armed (non-LIST RESTART paths).
L2351:
        jsr     INLIN
        stx     TXTPTR
        sty     TXTPTR+1
        jsr     CHRGET
        tax
        bne     :+
        stz     lsav_first              ; a blank line: a file's dialect
        bra     L2351                   ; line can't come after it
:       ldx     #$FF
        stx     CURLIN
        stx     CURLIN+1
        ldx     #<fake_end              ; an error before the line runs
        stx     SAVTXT                  ; (a bad numbered line) resumes
        ldx     #>fake_end              ; at an end of program, as
        stx     SAVTXT+1                ; GW-BASIC's MAIN sets ENDPRG
        bcc     NUMBERED_LINE
        ; First non-space char isn't a digit. If LOAD is feeding lines,
        ; only the dialect line may lack a number, and only as the first
        ; line; anything else is bad data. Without this guard, a stray
        ; non-numbered line would execute mid-LOAD as if typed.
        lda     lsav_fd
        jne     dialect_load_line
        jsr     dialect_new             ; NEW DIALECT is typed-only
        jsr     PARSE_INPUT_LINE
        ldx     #0                      ; the line runs from KBUF, so an
:       lda     __INBUF_START__,x       ; INPUT or LINE INPUT reply, read
        sta     KBUF,x                  ; into INBUF, leaves it alone
        inx                             ; (GW-BASIC's KBUF and BUF)
        bne     :-
        lda     #':'                    ; KBUF-1 lies in start-up code
        sta     KBUF-1                  ; (header.s)
        lda     #<(KBUF-1)              ; the first statement of a typed
        sta     TXTPTR                  ; line skips NEWSTT, so note its
        sta     SAVTXT                  ; start here (see NEWSTT)
        lda     #>(KBUF-1)
        sta     TXTPTR+1
        sta     SAVTXT+1
        tsx
        stx     SAVSTK
        jmp     NEWSTT2

; A fake end of program (GW-BASIC's ENDPRG): ":", then a line end and a
; zero link. RESUME and RESUME NEXT after a trapped error in a typed line
; that never ran come here, and the program ends.
fake_end:
        .byte   ':', 0, 0, 0

; ----------------------------------------------------------------------------
; HANDLE NUMBERED LINE
; ----------------------------------------------------------------------------
; Its errors, such as a bad line number, are trapped by ON ERROR GOTO
; with ERL 65535, as GW-BASIC's are; the trap is cleared (CLEARC, in
; SETPTRS) only once the line goes in, before the memory move, so out
; of memory there is not trapped.
NUMBERED_LINE:
        stz     lsav_first              ; a file's dialect line comes first
        jsr     LINGET
        jsr     PARSE_INPUT_LINE
        sty     EOLPNTR
        jsr     FNDLIN
        bcs     @found
        lda     __INBUF_START__         ; a bare number for a line that
        jne     PUT_NEW_LINE            ; does not exist: GW-BASIC's
        ldx     #ERR_UNDEFSTAT          ; USERR
        jmp     ERROR
@found:
        ldy     #$01
        lda     (LOWTR),y
        sta     INDEX+1
        lda     VARTAB
        sta     INDEX
        lda     LOWTR+1
        sta     DEST+1
        lda     LOWTR
        dey
        sbc     (LOWTR),y
        clc
        adc     VARTAB
        sta     VARTAB
        sta     DEST
        lda     VARTAB+1
        adc     #$FF
        sta     VARTAB+1
        sbc     LOWTR+1
        tax
        sec
        lda     LOWTR
        sbc     VARTAB
        tay
        bcs     L23A5
        inx
        dec     DEST+1
L23A5:
        clc
        adc     INDEX
        bcc     L23AD
        dec     INDEX+1
        clc
L23AD:
        lda     (INDEX),y
        sta     (DEST),y
        iny
        bne     L23AD
        inc     INDEX+1
        inc     DEST+1
        dex
        bne     L23AD
; ----------------------------------------------------------------------------
PUT_NEW_LINE:
        jsr     SETPTRS
        jsr     LE33D
        lda     __INBUF_START__
        jeq     L2351
        clc
        lda     VARTAB
        sta     HIGHTR
        adc     EOLPNTR
        sta     HIGHDS
        ldy     VARTAB+1
        sty     HIGHTR+1
        bcc     L23D6
        iny
L23D6:
        sty     HIGHDS+1
        jsr     BLTU
        lda     STREND
        ldy     STREND+1
        sta     VARTAB
        sty     VARTAB+1

; ---COPY LINE INTO PROGRAM-------
; Tokenized-line format at (LOWTR):
;   +0..+1   link to next line ($0101 placeholder; FIX_LINKS rewrites)
;   +2..+3   line number (LINNUM)
;   +4..     tokenized text plus trailing $00 terminator
; EOLPNTR is the total length (header + text + null). The link
; placeholder just needs link-high ≠ 0 so FIX_LINKS doesn't treat
; the new line as end-of-program before patching.
L23E6:
        ldy     #$00
        lda     #$01
        sta     (LOWTR),y                 ; link low (placeholder)
        iny
        sta     (LOWTR),y                 ; link high (placeholder, A=$01)
        iny
        lda     LINNUM
        sta     (LOWTR),y
        iny
        lda     LINNUM+1
        sta     (LOWTR),y

        ; Text-copy loop: walks Y from EOLPNTR-1 down to 4. INBUF
        ; offset 0 lines up with (LOWTR) offset 4, so the `-4` on the
        ; src keeps src and dest sharing Y.
        ldy     EOLPNTR
@txt:
        dey
        cpy     #$04
        bcc     @done
        lda     __INBUF_START__-4,y
        sta     (LOWTR),y
        bra     @txt
@done:

; ----------------------------------------------------------------------------
; CLEAR ALL VARIABLES
; RE-ESTABLISH ALL FORWARD LINKS
; ----------------------------------------------------------------------------
FIX_LINKS:
        jsr     SETPTRS
        jsr     LE33D
        jmp     L2351
LE33D:
        lda     #<(__TXTTAB_START__+1)
        ldy     #>(__TXTTAB_START__+1)
        sta     INDEX
        sty     INDEX+1
        clc
L23FA:
        ldy     #$01
        lda     (INDEX),y
        beq     RET3
        ldy     #$04
L2405:
        iny
        lda     (INDEX),y
        bne     L2405
        iny
        tya
        adc     INDEX
        tax
        ldy     #$00
        sta     (INDEX),y
        lda     INDEX+1
        adc     #$00
        iny
        sta     (INDEX),y
        stx     INDEX
        sta     INDEX+1
        bra     L23FA

; ----------------------------------------------------------------------------

RET3:
        rts

.include "inline.s"

; ----------------------------------------------------------------------------
; TOKENIZE THE INPUT LINE
; ----------------------------------------------------------------------------
PARSE_INPUT_LINE:
        ldx     TXTPTR
        ldy     #$04
        sty     DATAFLG
L246C:
        lda     __INBUF_START__,x
        cmp     #$20
        beq     L24AC
        sta     ENDCHR
        cmp     #$22
        beq     L24D0
        bit     DATAFLG
        bvs     L24AC
        cmp     #$3F
        bne     L2484
        lda     #TOKEN_PRINT
        bne     L24AC
L2484:
        cmp     #$30
        bcc     L248C
        cmp     #$3C
        bcc     L24AC
; ----------------------------------------------------------------------------
; SEARCH TOKEN NAME TABLE FOR MATCH STARTING
; WITH CURRENT CHAR FROM INPUT LINE
; ----------------------------------------------------------------------------
L248C:
        ; Reset bin-A pointer on every matcher entry. Earlier successful
        ; matches in this line may have left TOKBASE/TOKBASE_TOKEN
        ; pointing at bin B (e.g. the '=' operator), which would make
        ; this matcher invocation skip bin A entirely.
        lda     #<TOKEN_NAME_TABLE_A
        sta     TOKBASE
        lda     #>TOKEN_NAME_TABLE_A
        sta     TOKBASE+1
        lda     #$80
        sta     TOKBASE_TOKEN
        sty     STRNG2
        ldy     #$00
        sty     EOLPNTR
        dey
        stx     TXTPTR
        dex
L2496:
        iny
L2497:
        inx
L2498:
        lda     __INBUF_START__,x
        ; Reject high-bit-set input chars: the sbc-equals-$80 endmark below
        ; must only fire for the table's bit-7 terminator, never for the
        ; input byte. Must run BEFORE any cmp — cmp clobbers N with the
        ; comparison result, not the original A's bit 7.
        bmi     L24D7
        ; Case-fold a-z → A-Z so keywords are case-insensitive. The fold
        ; only happens here in the keyword-match path, NOT in the quoted-
        ; string copy path (L24D0), so string literals preserve case.
        cmp     #'a'
        bcc     L2498_NOFOLD
        cmp     #'z'+1
        bcs     L2498_NOFOLD
        and     #$DF
L2498_NOFOLD:
        sec
        sbc     (TOKBASE),y
        beq     L2496
        cmp     #$80
        bne     L24D7
        ora     EOLPNTR
        ; Inject bin base ($80 or $C0) into the matched-token byte.
        ; A is currently $80 | EOLPNTR; ORing with TOKBASE_TOKEN
        ; converts to $C0 | EOLPNTR when we're scanning bin B.
        ; EOLPNTR is bin-local: reset on every L248C entry (fresh
        ; matcher invocation) and again on bin switch in L24DB. It
        ; never accumulates across bins — the eval.s TAND/OR reuse
        ; of this slot is on a different code path.
        ora     TOKBASE_TOKEN
; ----------------------------------------------------------------------------
; STORE CHARACTER OR TOKEN IN OUTPUT LINE
; ----------------------------------------------------------------------------
L24AA:
        ldy     STRNG2
L24AC:
        inx
        iny
        cmp     #'a'                  ; fold a-z → A-Z so variable
        bcc     :+                    ; names match keyword behavior
        cmp     #'z'+1                ; (TOKEN bytes ≥$80 and digits
        bcs     :+                    ; <'a' both skip the fold)
        and     #$DF
:
        sta     __INBUF_START__-5,y
        lda     __INBUF_START__-5,y
        beq     L24EA
        sec
        sbc     #$3A
        beq     L24BF
        cmp     #$49
        bne     L24C1
L24BF:
        sta     DATAFLG
L24C1:
        sec
        sbc     #TOKEN_REM-':'
        bne     L246C
        sta     ENDCHR
; ----------------------------------------------------------------------------
; HANDLE LITERAL (BETWEEN QUOTES) OR REMARK,
; BY COPYING CHARS UP TO ENDCHR.
; ----------------------------------------------------------------------------
L24C8:
        lda     __INBUF_START__,x
        beq     L24AC
        cmp     ENDCHR
        beq     L24AC
        cmp     #$20                    ; silently drop control chars
        bcc     :+                      ; ($01..$1F) inside string/REM
                                        ; literals: the LIST --More--
                                        ; pager assumes ASCII-clean
                                        ; output, and there is no
                                        ; legitimate reason for a
                                        ; tokenized program to carry
                                        ; raw control bytes through a
                                        ; SAVE/LOAD roundtrip.
L24D0:
        iny
        sta     __INBUF_START__-5,y
:       inx
        bne     L24C8
; ----------------------------------------------------------------------------
; ADVANCE POINTER TO NEXT TOKEN NAME
; ----------------------------------------------------------------------------
L24D7:
        ldx     TXTPTR
        inc     EOLPNTR
L24DB:
        ; Y enters here at the position where the matcher's last sbc
        ; happened — that byte may be a regular char OR a high-bit
        ; terminator (mismatch on the LAST byte of a keyword). Check
        ; the terminator case explicitly before scanning forward.
        lda     (TOKBASE),y
        bmi     @past_term      ; already at terminator: just step past
@scan:
        iny
        lda     (TOKBASE),y
        bpl     @scan           ; scan forward to high-bit terminator
@past_term:
        iny
        lda     (TOKBASE),y
        bne     L2498
        ; Hit the bin's null terminator. If we're still in bin A,
        ; switch to bin B and resume scanning at its first keyword.
        ; If already in bin B, treat the input char as a literal.
        lda     TOKBASE_TOKEN
        cmp     #$C0
        bcs     @no_match
        lda     #<TOKEN_NAME_TABLE_B
        sta     TOKBASE
        lda     #>TOKEN_NAME_TABLE_B
        sta     TOKBASE+1
        lda     #$C0
        sta     TOKBASE_TOKEN
        ldy     #$00            ; index at bin B's first keyword
        stz     EOLPNTR
        jmp     L2498           ; out of bra range after the L24C8 ctrl-char
                                ; filter added 4 bytes upstream

@no_match:
        lda     __INBUF_START__,x
        bpl     L24AA
        ; High-bit byte outside a string literal — neither a keyword
        ; (the bmi guard in L2498 prevented a match) nor a valid
        ; literal char. Substitute $7F and let the line tokenize so
        ; the user can edit it; the parser will syntax-error on the
        ; $7F at run time.
        lda     #$7F
        bra     L24AA
; ---END OF LINE — reached via L24AC's beq when a $00 has been stored.
; The line terminator is in place at INBUF[Y-5]. Also stamp a $00 at
; INBUF[Y-3] (A=0 on the beq path): NEWSTT's direct-mode lookahead
; reads (TXTPTR),2 as the synthetic "next-line link high" byte and
; needs to see $00 to fall back to RESTART. Without this store,
; residual input bytes left in INBUF (e.g. 'T' at INBUF[3] after
; "LIST" is tokenized to 2 bytes) drive NEWSTT into a phantom-line
; path that SYNERRs with a garbage CURLIN.
; INBUF is page-aligned (assert in defines.s), so <(INBUF-1)=$FF wraps
; and we compensate with dec TXTPTR+1.
L24EA:
        sta     __INBUF_START__-3,y
        dec     TXTPTR+1
        lda     #<(__INBUF_START__-1)
        sta     TXTPTR
        rts

; ----------------------------------------------------------------------------
; SEARCH FOR LINE
;
; (LINNUM) = LINE # TO FIND
; IF NOT FOUND:  CARRY = 0
;    LOWTR POINTS AT NEXT LINE
; IF FOUND:      CARRY = 1
;    LOWTR POINTS AT LINE
; ----------------------------------------------------------------------------
FNDLIN:
        lda     #<(__TXTTAB_START__+1)
        ldx     #>(__TXTTAB_START__+1)
FL1:
        ldy     #$01
        sta     LOWTR
        stx     LOWTR+1
        lda     (LOWTR),y
        beq     L251F
        iny
        iny
        lda     LINNUM+1
        cmp     (LOWTR),y
        bcc     L2520
        beq     L250D
        dey
        bne     L2516
L250D:
        lda     LINNUM
        dey
        cmp     (LOWTR),y
        bcc     L2520
        beq     L2520
L2516:
        dey
        lda     (LOWTR),y
        tax
        dey
        lda     (LOWTR),y
        bcs     FL1
L251F:
        clc
L2520:
        rts

; ----------------------------------------------------------------------------
; "NEW" STATEMENT
; ----------------------------------------------------------------------------
NEW:
        bne     L2520
SCRTCH:
        stz     __TXTTAB_START__+1
        stz     __TXTTAB_START__+2
        lda     #<(__TXTTAB_START__+3)
        sta     VARTAB
        lda     #>(__TXTTAB_START__+3)
        sta     VARTAB+1
; ----------------------------------------------------------------------------
SETPTRS:
        jsr     STXTPT
        bra     CLEARC

; ----------------------------------------------------------------------------
; "CLEAR" STATEMENT
; ----------------------------------------------------------------------------
CLEAR:
        bne     L256A
CLEARC:
        stz     TRAPPTR+1               ; as GW-BASIC's CLEARC: no trap,
        stz     ONEFLG                  ; no handler, ERL = 0; ERR stays
        stz     ERRLIN
        stz     ERRLIN+1
        lda     VARTAB                  ; no variables, temporaries or
        ldy     VARTAB+1                ; strings now, so closing a random
        sta     ARYTAB                  ; file has nothing to move (NEW
        sty     ARYTAB+1                ; has already dropped the
        sta     STREND                  ; variables, leaving ARYTAB stale)
        sty     STREND+1
        ldx     #TEMPST
        stx     TEMPPT
        lda     strtop
        ldy     strtop+1
        sta     FRETOP
        sty     FRETOP+1
        jsr     close_all_files
        lda     strtop                  ; string space ends below any
        ldy     strtop+1                ; record buffers still open (LOAD)
        sta     FRETOP
        sty     FRETOP+1
        jsr     RESTORE
; ----------------------------------------------------------------------------
STKINI:
        ldx     #TEMPST
        stx     TEMPPT
        ply                       ; Y = return-low (was pla; tay)
        pla                       ; A = return-high
        ldx     #STACK_TOP
        txs
        pha                       ; push return-high
        phy                       ; push return-low (was tya; pha)
        stz     OLDTEXT+1
        stz     FNSTK
        stz     val_end+1
        stz     SUBFLG
        stz     input_fin_sp      ; no INPUT is parsing a reply now
.if DIALECT = 5
        stz     ovf_mode          ; every overflow message prints again
.endif
L256A:
        rts

; ----------------------------------------------------------------------------
; SET TXTPTR TO BEGINNING OF PROGRAM
; ----------------------------------------------------------------------------
STXTPT:
        lda     #<__TXTTAB_START__
        sta     TXTPTR
        lda     #>__TXTTAB_START__
        sta     TXTPTR+1
        rts

; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; "LIST" STATEMENT
; ----------------------------------------------------------------------------
LIST:
        bcc     L2581
        beq     L2581
        cmp     #TOKEN_MINUS
        bne     L256A
L2581:
        jsr     LINGET
        jsr     FNDLIN
        jsr     CHRGOT
        beq     L2598
        cmp     #TOKEN_MINUS
        jne     L2520
        jsr     CHRGET
        jsr     LINGET
        jne     L2520
L2598:
        lda     LINNUM
        ora     LINNUM+1
        bne     L25A6
        lda     #$FF
        sta     LINNUM
        sta     LINNUM+1
L25A6:
        jsr     pager_arm               ; arms --More-- (gates on direct mode,
                                        ; no PRINT # under way, out_fd == tty,
                                        ; terminal dims). Placed
                                        ; AFTER LIST's arg-dispatch so it
                                        ; doesn't clobber the carry/zero flags
                                        ; that bcc/beq L2581 above need, and
                                        ; placed BEFORE L25A6X (a separate
                                        ; entry) so tab completion's direct
                                        ; jsr L25A6X bypasses the arm and keeps
                                        ; chrout_vec pointed at chrout_buf.
                                        ; Matching disarm: chrout_vec_reset
                                        ; at RESTART (after QT_OK), so the
                                        ; trailing CR/LF still flow through
                                        ; the pager's row counter.
L25A6X:
        ldy     #$01
        lda     (LOWTRX),y
        beq     L25E5
        jsr     ISCNTC
        iny
        lda     (LOWTRX),y
        tax
        iny
        lda     (LOWTRX),y
        cmp     LINNUM+1
        bne     L25C1
        cpx     LINNUM
        beq     L25C3
L25C1:
        bcs     L25E5
; ---LIST ONE LINE----------------
L25C3:
        sty     FORPNT
        jsr     LINPRTNS
        lda     #$20
L25CA:
        ldy     FORPNT
        and     #$7F
L25CE:
        jsr     OUTDO
        iny
        beq     L25E5
        lda     (LOWTRX),y
        bne     L25E8
        ; End of line: emit a trailing LF and advance to next line.
        ; Putting CRDO here (rather than at L25A6X's top) keeps the
        ; file format clean: each line is followed by exactly one LF,
        ; no leading blank line, and the last line is also LF-terminated
        ; so LOAD's INLIN can finish reading it before EOF.
        jsr     CRDO
        tay
        lda     (LOWTRX),y
        tax
        iny
        lda     (LOWTRX),y
        stx     LOWTRX
        sta     LOWTRX+1
        bne     L25A6X                  ; per-line loop top; skip pager_arm
                                        ; which is one-shot per LIST and lives
                                        ; in the L25A6 entry prologue.
L25E5:
        rts
L25E8:
        bpl     L25CE
        sty     FORPNT          ; save program-memory Y BEFORE clobbering for table lookup
        ; Bit 7 always set on tokens, so "bit 6 set" ≡ "byte ≥ $C0".
        ; CMP preserves A and leaves carry already set for bin B's SBC.
        cmp     #$C0
        bcs     @bin_b
        sec
        sbc     #$7F            ; A = 1-based index in bin A
        ldx     #<TOKEN_NAME_TABLE_A
        ldy     #>TOKEN_NAME_TABLE_A
        bra     @set_base
@bin_b:
        sbc     #$BF            ; A = 1-based index in bin B (carry already set)
        ldx     #<TOKEN_NAME_TABLE_B
        ldy     #>TOKEN_NAME_TABLE_B
@set_base:
        stx     TOKBASE
        sty     TOKBASE+1
        tax
        ldy     #$FF
L25F2:
        dex
        beq     L25FD
L25F5:
        iny
        lda     (TOKBASE),y
        bpl     L25F5
        bmi     L25F2
L25FD:
        iny
        lda     (TOKBASE),y
        bmi     L25CA
        jsr     OUTDO
        bra     L25FD

; ----------------------------------------------------------------------------
; err_words — print the words of error X: dialect 5 as the table has
; them, dialect 4 in upper case followed by " ERROR" unless they end in
; "error". A number with no words prints as "Unprintable error". Nothing
; on the output path uses INDEX.
err_words:
        txa
        bmi     @unprintable            ; no number above 127 has words
@search:
        lda     #<ERROR_MESSAGES
        sta     INDEX
        lda     #>ERROR_MESSAGES
        sta     INDEX+1
@entry:
        lda     (INDEX)                 ; the number byte
        beq     @unprintable            ; end of the table
        txa
        eor     (INDEX)
        asl     a                       ; drop the "ends in error" bit
        beq     @found
@skip:
        jsr     @step                   ; past the number, then the words
        lda     (INDEX)
        bpl     @skip
        jsr     @step
        bra     @entry
@unprintable:
        ldx     #ERR_UNPRINT
        bra     @search
@found:
        lda     (INDEX)
        pha                             ; bit 7: the words end in "error"
@char:
        jsr     @step
        lda     (INDEX)
        and     #$7F
.if DIALECT = 4
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF
:
.endif
        jsr     OUTDO
        lda     (INDEX)
        bpl     @char
        pla
.if DIALECT = 4
        bmi     @done
        lda     #<QT_ERROR
        ldy     #>QT_ERROR
        jmp     STROUT
.endif
@done:
        rts
@step:
        inc     INDEX
        bne     :+
        inc     INDEX+1
:       rts

; ----------------------------------------------------------------------------
; err_clean — put I/O back to the terminal after an error: tear down
; LOAD/SAVE (if LOAD was feeding lines, e.g. OUT OF MEMORY in
; NUMBERED_LINE, close the file and unhook getln_vec, or RESTART would
; loop right back into the file), and end any PRINT # or WRITE #
; output. Files stay open.
; ----------------------------------------------------------------------------
err_clean:
        ria_zxstack                     ; bytes pushed for an OS call the
                                        ; error cut short (OPEN's name)
        jsr     lsav_panic
        lsr     Z14
        jmp     io_restore

