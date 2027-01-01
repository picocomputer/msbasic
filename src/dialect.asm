; Dialect switching: NEW DIALECT <label> typed at the prompt, the
; "REM Picocomputer BASIC dialect <label>" line that SAVE writes
; first and LOAD reads (any first line "REM ... DIALECT <label>"), and
; the call into the loader. See system.inc.
;
; Each dialect knows its own label, dialect_self, from its build: a dialect
; asked to switch to itself goes on as it is, and does not load again.

.segment CODE

; LOAD's own. lsav_first and lsav_keep are each the operand of its
; reader, 0 in the image; lsav_mode is in zero page.
; lsav_first (dialect_load_line): 1 while LOAD has read no line of its
; file yet: only the first line may be the dialect line.
; lsav_mode (inline.asm INLIN): not 0 while INLIN reads lines from a file,
; lsav_fd: $80 LOAD (RUN "file", and CHAIN), 1 MERGE (and CHAIN MERGE).
; lsav_keep (file.asm close_all_files): not 0 ('R') from LOAD ,R or RUN ,R
; until the RUN that follows the load: that RUN's CLEARC keeps the files
; open.

; ------------------------------------------------------------
; dialect_new — the main loop calls this with a typed line that has no
; line number, TXTPTR at its first character. Returns if the line is not
; NEW DIALECT <label>. Otherwise does it and goes to RESTART: a plain NEW
; for the running dialect, else a NEW and then a switch. When the dialect
; can't be loaded, BASIC says so and goes on, after the NEW, in the running
; dialect.
; ------------------------------------------------------------
dialect_new:
        ldx     #dialect_pat_new - dialect_pats
        jsr     dialect_match
        bcs     @no
        pla                             ; neither way back returns
        pla
        jsr     SCRTCH                  ; (the label, in the line, stays)
        jsr     dialect_is_running
        beq     :+
        lda     #SYS_MODE_NEW
        jsr     dialect_switch
:       jmp     RESTART
@no:    rts

; ------------------------------------------------------------
; dialect_load_line — LOAD read a line with no line number. The very
; first line of a file (a blank line before it counts) may be the dialect
; line: REM, anything, then DIALECT <label> at its end, in either case.
; For the running dialect it is skipped, for another dialect BASIC
; switches to it, which goes on reading the file. Any other line with no
; number is "Direct statement in file", as GW-BASIC's DIRDO.
; ------------------------------------------------------------
dialect_load_line:
        lda     lsav_first: #$00        ; self-modified: lsav_first
        beq     @bad
        stz     lsav_first
        jsr     dialect_shebang
        bcs     @bad
        jsr     dialect_is_running
        jeq     main_loop               ; this dialect: read on
        ldx     #ERR_BADMODE            ; MERGE and ,R can't switch: Bad
        lda     lsav_mode               ; file mode (a mismatch
        and     #$01                    ; during MERGE or CHAIN is an error;
        ora     lsav_chain              ; ,R keeps
        ora     lsav_keep
        bne     @to_error               ; files, which a switch can't)
        lda     auto_run                ; 1: RUN after the load
        and     #$01
        ora     #SYS_MODE_LOAD
        jsr     dialect_switch
        jsr     lsav_panic              ; could not switch: drop the file
        jmp     RESTART
@bad:   ldx     #ERR_DIRECTFILE         ; GW-BASIC's "Direct statement in file"
@to_error:
        jmp     ERROR

; ------------------------------------------------------------
; dialect_match — match the pattern at dialect_pats+X against the line at
; TXTPTR, letters in either case. A space in the pattern matches one or
; more spaces. On a match the rest of the line, less trailing spaces and
; upper-cased, is the label: C=0 and INDEX points at it. C=1 when the
; pattern does not match or no label follows.
; ------------------------------------------------------------
dialect_match:
        jsr     dl_index
        jsr     dl_word
        beq     dl_matched
dl_nomatch:
        sec
        rts
; dialect_shebang ends here too, with Y at its label (upper case already,
; ended by a NUL with no blank before it, so the loops below change
; nothing and find it whole).
dl_matched:
        tya                             ; INDEX += Y: the label
        clc
        adc     INDEX
        sta     INDEX
        bcc     :+
        inc     INDEX+1
:       ldy     #$FF
@up:    iny                             ; upper-case it, find its end
        lda     (INDEX),y
        beq     @trim
        jsr     dialect_upper
        sta     (INDEX),y
        bra     @up
@trim:  dey                             ; drop trailing spaces
        cpy     #$FF
        beq     dl_nomatch              ; no label
        lda     (INDEX),y
        cmp     #' '
        bne     @done
        lda     #0
        sta     (INDEX),y
        bra     @trim
@done:
        scr_hold SC_DL, dialect_label, 2
        lda     INDEX                   ; keep it where printing can't
        sta     dialect_label
        lda     INDEX+1
        sta     dialect_label+1
        clc
        rts

; dl_index — INDEX = TXTPTR, Y = 0: the line, for dialect_match and
; dialect_shebang. A RAM pointer: the line is in INBUF or KBUF, which
; are always in RAM (text.asm).
dl_index:
        lda     TXTPTR
        sta     INDEX
        lda     TXTPTR+1
        sta     INDEX+1
        ldy     #0
        rts

; ------------------------------------------------------------
; dialect_shebang — is the line at TXTPTR "REM ... DIALECT <label>"?
; It starts with REM; the label is the one word after the last DIALECT
; (a whole word, in either case), 1 to 15 characters, with only blanks
; after it. A blank is a space: the line comes from a file, whose tabs
; are made spaces as it loads.
; On a match, C=0 and
; INDEX and dialect_label point at the label, upper-cased and ended with
; a NUL in the line. C=1 otherwise.
; ------------------------------------------------------------
dialect_shebang:
        jsr     dl_index
        ldx     #dialect_kw_rem - dialect_pats
        jsr     dl_word
        bne     @fail
        stz     @last
@scan:  lda     (INDEX),y               ; find the last DIALECT that is
        beq     @end                    ; a whole word: right after REM,
        cpy     #3                      ; or with a blank before it
        beq     :+
        dey
        lda     (INDEX),y
        iny
        cmp     #' '                    ; a blank
        bne     @nxt
:       phy
        ldx     #dialect_kw_dialect - dialect_pats
        jsr     dl_word
        bne     :+
        lda     (INDEX),y               ; and a blank or the end after it
        beq     @hit
        cmp     #' '                    ; a blank
        bne     :+
@hit:   sty     @last                   ; just after it
:       ply
@nxt:   iny
        bra     @scan
@end:   ldy     @last
        beq     @fail
        lda     (INDEX),y               ; at least one blank
        cmp     #' '                    ; a blank
        bne     @fail
:       iny
        lda     (INDEX),y
        cmp     #' '                    ; a blank
        beq     :-
        sty     @last                   ; the label starts here
@label: lda     (INDEX),y
        beq     @ends
        cmp     #' '                    ; a blank
        beq     @ends
        jsr     dialect_upper
        sta     (INDEX),y
        iny
        bra     @label
@ends:  tya
        sec
        sbc     @last
        beq     @fail                   ; no label
        cmp     #SYS_LABEL_MAX+1
        bcs     @fail                   ; too long
        phy
:       lda     (INDEX),y               ; only blanks after it
        beq     :+
        iny
        cmp     #' '                    ; a blank
        beq     :-
        ply
@fail:  sec
        rts
:       ply
        lda     #0
        sta     (INDEX),y               ; end the label
        ldy     @last: #$FF             ; self-modified: the label's start
        jmp     dl_matched              ; INDEX and dialect_label, C=0

; dl_word — Z=1 if the pattern at dialect_pats+X is at (INDEX),Y, letters
; in either case; Y then points past it. A space in the pattern matches
; one or more spaces (only "NEW DIALECT " has one).
dl_word:
        lda     dialect_pats,x
        beq     @wrts                   ; the end: Z=1
        cmp     #' '
        beq     @space
        lda     (INDEX),y
        jsr     dialect_upper
        cmp     dialect_pats,x
        bne     @wrts                   ; Z=0
        iny
        inx
        bra     dl_word
@space: lda     (INDEX),y
        cmp     #' '
        bne     @wrts                   ; Z=0
:       iny
        lda     (INDEX),y
        cmp     #' '
        beq     :-
        inx
        bra     dl_word
@wrts:  rts

; dialect_upper — A in upper case, if a letter. Also used by file.asm (FILES
; patterns), program.asm and float.asm.
dialect_upper:
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF
:       rts

; ------------------------------------------------------------
; dialect_is_running — Z=1 when the label dialect_match found
; (dialect_label) names the running dialect. Both are upper case.
; ------------------------------------------------------------
dialect_is_running:
        lda     (dialect_label) ; '0' + DIALECT alone (message.asm
        eor     #'0' + DIALECT  ; dialect_self, which is in XRAM)
        bne     :+
        ldy     #1
        lda     (dialect_label),y ; Z=1: its end
:       rts

; ------------------------------------------------------------
; dialect_switch — A = why (SYS_MODE_*), for the label dialect_match
; found; for SYS_MODE_LOAD and SYS_MODE_RUN, lsav_fd is the file being
; read. A trial asks the loader first. When the dialect can't be loaded,
; prints "Unable to load dialect <label>" and returns, with nothing
; closed. Otherwise the files are closed (a close that fails is an
; error, and no switch), then the console and the working memory, and
; the loader is called; it does not return.
; ------------------------------------------------------------
dialect_switch:
        pha                             ; the mode
        jsr     dialect_push
        lda     #SYS_MODE_TRIAL
        jsr     SYS_LOAD                ; C=1: it can't be loaded
        bcc     @go
        pla                             ; the mode
        lda     #dialect_unable-msgs
        jsr     msg_nl
        lda     dialect_label
        ldy     dialect_label+1
        jsr     STROUT
        jmp     CRDO
@go:    jsr     g_scr                   ; back to the console (gfx.asm)
        stz     lsav_mode               ; close_all_files keeps the files
        jsr     close_all_files         ; while LOAD is reading; here they
        jsr     close_raise             ; must go, or the fds are lost. A
                                        ; close failed: no switch
        ; The next dialect opens the console and its working memory
        ; again for itself. (Every switch comes with the program empty:
        ; NEW DIALECT's NEW, or LOAD's first line; MERGE, CHAIN and ,R
        ; refuse to switch.)
        tty_fd  lda
        jsr     ria_close
        lda     con_fd
        jsr     ria_close
        lda     swap_fd
        jsr     ria_close
        jsr     g_shut                  ; no tick, no device mapped (tick.asm)
        ; What INBUF still holds of LOAD's file goes to its start, for
        ; the next dialect's LOAD to go on from (init.asm): once the label,
        ; which lies in INBUF too, is on the XSTACK.
        jsr     dialect_push
        jsr     in_shift                ; (inline.asm)
        lda     (dialect_label)         ; its number: that dialect is in
        eor     #'0'                    ; from here on (loader.asm dialect)
        sta     dialect
        pla                             ; the mode: no return
        ldx     lsav_fd
        ldy     tty_row                 ; CSRLIN's row goes on
        jmp     SYS_LOAD

; dialect_push — the label onto the XSTACK, its last character first.
dialect_push:
        ldy     #$FF
:       iny                             ; its end
        lda     (dialect_label),y
        bne     :-
:       dey                             ; (never empty)
        lda     (dialect_label),y
        sta     RIA_XSTACK
        tya
        bne     :-
        rts
; (dialect_label, the label's pointer, dl_matched's: ram.asm, over TEMP3.)

; ------------------------------------------------------------
; dialect_save_line — SAVE writes this line before the program. With
; SAVE, an overlay (overlay.asm, program).
; ------------------------------------------------------------
.overlay program
.segment OV
dialect_save_line:
        lda     #dialect_rem-msgs
        jsr     msg_out
        lda     #dialect_self-msgs
        jsr     msg_out
        jmp     CRDO
.end

; dialect_self, this dialect's label, is in message.asm.

dialect_pats:
dialect_pat_new:
        .byte   "NEW DIALECT ", 0
dialect_kw_rem:
        .byte   "REM", 0
dialect_kw_dialect:
        .byte   "DIALECT", 0

; dialect_rem and dialect_unable are in message.asm.
