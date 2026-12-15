; Dialect switching: NEW DIALECT <label> typed at the prompt, the
; "REM Picocomputer 6502 BASIC dialect <label>" line that SAVE writes
; first and LOAD reads (any first line "REM ... DIALECT <label>"), and
; the call into the loader. See system.inc.
;
; Each dialect knows its own label, dialect_self, from its build: a dialect
; asked to switch to itself goes on as it is, and does not load again.

.segment "CODE"

; 1 while LOAD has read no line of its file yet: only the first line may
; be the dialect line.
lsav_first:
        .byte   0
; 1 while MERGE reads its file (typed.s), not LOAD.
lsav_merge:
        .byte   0
; 1 from LOAD ,R or RUN ,R until the RUN that follows the load: that
; RUN's CLEARC keeps the files open (close_all_files).
lsav_keep:
        .byte   0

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
        jsr     dialect_is_running      ; (no PHP/PLP round SCRTCH: its
        bne     @switch                 ; STKINI resets the stack)
        jsr     SCRTCH
        jmp     RESTART
@switch:
        jsr     SCRTCH
        lda     #SYS_MODE_NEW
        jsr     dialect_switch
        jmp     RESTART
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
        lda     lsav_first
        beq     @bad
        stz     lsav_first
        jsr     dialect_shebang
        bcs     @bad
        jsr     dialect_is_running
        bne     @switch
        jmp     L2351                   ; this dialect: read on
@switch:
        ldx     #ERR_BADMODE            ; MERGE and ,R can't switch: Bad
        lda     lsav_merge              ; file mode (decision 75: a mismatch
        ora     lsav_chain              ; during MERGE or CHAIN is an error;
        ora     lsav_keep               ; ,R keeps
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
        jsr     o6_index
        jsr     o6_word
        beq     o6_matched
o6_nomatch:
        sec
        rts
; dialect_shebang ends here too, with Y at its label (upper case already,
; ended by a NUL with no blank before it, so the loops below change
; nothing and find it whole).
o6_matched:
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
        beq     o6_nomatch              ; no label
        lda     (INDEX),y
        cmp     #' '
        bne     @done
        lda     #0
        sta     (INDEX),y
        bra     @trim
@done:
        lda     INDEX                   ; keep it where printing can't
        sta     dialect_label
        lda     INDEX+1
        sta     dialect_label+1
        clc
        rts

; o6_index — INDEX = TXTPTR, Y = 0: the line, for dialect_match and
; dialect_shebang. A RAM pointer: the line is in INBUF or KBUF, which
; are always in RAM (text.s).
o6_index:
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
; (spaces or tabs) after it. On a match, C=0 and
; INDEX and dialect_label point at the label, upper-cased and ended with
; a NUL in the line. C=1 otherwise.
; ------------------------------------------------------------
dialect_shebang:
        jsr     o6_index
        ldx     #dialect_kw_rem - dialect_pats
        jsr     o6_word
        bne     @fail
        stz     @last
@scan:  lda     (INDEX),y               ; find the last DIALECT that is
        beq     @end                    ; a whole word: right after REM,
        cpy     #3                      ; or with a blank before it
        beq     :+
        dey
        lda     (INDEX),y
        iny
        cmp     #' '                    ; a blank (o6: see dialect_blank)
        bne     @nxt
:       phy
        ldx     #dialect_kw_dialect - dialect_pats
        jsr     o6_word
        bne     :+
        lda     (INDEX),y               ; and a blank or the end after it
        beq     @hit
        cmp     #' '                    ; a blank (o6: see dialect_blank)
        bne     :+
@hit:   sty     @last                   ; just after it
:       ply
@nxt:   iny
        bra     @scan
@end:   ldy     @last
        beq     @fail
        lda     (INDEX),y               ; at least one blank
        cmp     #' '                    ; a blank (o6: see dialect_blank)
        bne     @fail
:       iny
        lda     (INDEX),y
        cmp     #' '                    ; a blank (o6: see dialect_blank)
        beq     :-
        sty     @last                   ; the label starts here
@label: lda     (INDEX),y
        beq     @ends
        cmp     #' '                    ; a blank (o6: see dialect_blank)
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
        cmp     #' '                    ; a blank (o6: see dialect_blank)
        beq     :-
        ply
@fail:  sec
        rts
:       ply
        lda     #0
        sta     (INDEX),y               ; end the label
        ldy     @last
        jmp     o6_matched              ; INDEX and dialect_label, C=0
@last:  .byte   0

; o6_word — Z=1 if the pattern at dialect_pats+X is at (INDEX),Y, letters
; in either case; Y then points past it. A space in the pattern matches
; one or more spaces (only "NEW DIALECT " has one).
o6_word:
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
        bra     o6_word
@space: lda     (INDEX),y
        cmp     #' '
        bne     @wrts                   ; Z=0
:       iny
        lda     (INDEX),y
        cmp     #' '
        beq     :-
        inx
        bra     o6_word
@wrts:  rts

; dialect_blank was "Z=1 if A is a space or a tab"; it is CMP #' ' at
; each place now. A loaded line has every tab made a space before it is
; read (decision "Control characters in loaded lines"), and the dialect
; line is only read from a file, so no tab ever reaches here. "Spaces
; and tabs both separate words" still holds: the tab is a space by then.

; dialect_upper — A in upper case, if a letter. Also used by file.s (FILES
; patterns), program.s and float.s.
dialect_upper:
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF
:       rts

; ------------------------------------------------------------
; dialect_is_running — Z=1 when the label dialect_match found (still at
; INDEX) names the running dialect. Both are upper case.
; ------------------------------------------------------------
dialect_is_running:
        ldy     #$FF
:       iny
        lda     (INDEX),y
        cmp     dialect_self,y
        bne     :+
        tax
        bne     :-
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
        lda     #SYS_MODE_TRIAL
        jsr     dialect_call            ; C=1: it can't be loaded
        bcc     @go
        pla                             ; the mode
        jsr     CRDONZ
        lda     #dialect_unable-msgs
        jsr     msg_out
        lda     dialect_label
        ldy     dialect_label+1
        jsr     STROUT
        jmp     CRDO
@go:    lda     lsav_fd                 ; close_all_files keeps the files
        pha                             ; while LOAD is reading; here they
        stz     lsav_fd                 ; must go, or the fds are lost
        jsr     close_all_files
        pla
        sta     lsav_fd
        jsr     close_raise             ; a close failed: no switch
        ; The next dialect opens the console and its working memory
        ; again for itself. (Every switch comes with the program empty:
        ; NEW DIALECT's NEW, or LOAD's first line; MERGE, CHAIN and ,R
        ; refuse to switch.)
        lda     tty_fd
        jsr     ria_close
        lda     con_fd
        jsr     ria_close
        lda     swap_fd
        jsr     ria_close
        pla                             ; the mode: no return
; dialect_call — the loader, mode A, X = lsav_fd, with the label on the
; XSTACK, its last character first.
dialect_call:
        pha
        ldy     #$FF
:       iny                             ; its end
        jsr     dialect_getc
        bne     :-
:       tya
        beq     :+
        dey
        jsr     dialect_getc
        sta     RIA_XSTACK
        bra     :-
:       pla
        ldx     lsav_fd
        jmp     SYS_LOAD

; dialect_getc — A = the label's character Y; Z=1 at its end.
dialect_getc:
        lda     $FFFF,y
        rts
dialect_label = dialect_getc+1          ; the label's pointer (o6_matched)

; ------------------------------------------------------------
; dialect_save_line — SAVE writes this line before the program.
; ------------------------------------------------------------
dialect_save_line:
        lda     #dialect_rem-msgs
        jsr     msg_out
        lda     #dialect_self-msgs
        jsr     msg_out
        jmp     CRDO

; dialect_self, this dialect's label, is in message.s.

dialect_pats:
dialect_pat_new:
        .byte   "NEW DIALECT ", 0
dialect_kw_rem:
        .byte   "REM", 0
dialect_kw_dialect:
        .byte   "DIALECT", 0

; dialect_rem and dialect_unable are in message.s.
