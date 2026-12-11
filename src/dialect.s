; Dialect switching: NEW DIALECT <label> typed at the prompt, the
; "REM Picocomputer 6502 BASIC dialect <label>" line that SAVE writes
; first and LOAD reads, and the call into the loader. See system.inc.

.segment "CODE"

; 1 while LOAD has read no line of its file yet: only the first line may
; be the dialect line.
lsav_first:
        .byte   0

; ------------------------------------------------------------
; dialect_new — the main loop calls this with a typed line that has no
; line number, TXTPTR at its first character. Returns if the line is not
; NEW DIALECT <label>. Otherwise does it and goes to RESTART: a plain NEW
; for the running dialect, else a switch, or an error message when the
; dialect can't be loaded, with the program untouched.
; ------------------------------------------------------------
dialect_new:
        ldx     #dialect_pat_new - dialect_pats
        jsr     dialect_match
        bcs     @no
        pla                             ; neither way back returns
        pla
        jsr     dialect_is_running
        bne     @switch
        jsr     SCRTCH
        jmp     RESTART
@switch:
        lda     #SYS_MODE_NEW
        jsr     dialect_switch
        jmp     RESTART
@no:    rts

; ------------------------------------------------------------
; dialect_load_line — LOAD read a line with no line number. The first
; line of a file may be the dialect line: for the running dialect it is
; skipped, for another dialect BASIC switches to it, which goes on
; reading the file. Anything else is bad data, as before.
; ------------------------------------------------------------
dialect_load_line:
        lda     lsav_first
        beq     @bad
        stz     lsav_first
        ldx     #dialect_pat_rem - dialect_pats
        jsr     dialect_match
        bcs     @bad
        jsr     dialect_is_running
        bne     @switch
        jmp     L2351                   ; this dialect: read on
@switch:
        lda     lsav_fd
        sta     SYS_FD
        lda     auto_run                ; 1: RUN after the load
        and     #$01
        ora     #SYS_MODE_LOAD
        jsr     dialect_switch
        jsr     lsav_panic              ; could not switch: drop the file
        jmp     RESTART
@bad:   ldx     #ERR_DIRECTFILE         ; GW-BASIC's "Direct statement in file"
        jmp     lsav_load_err

; ------------------------------------------------------------
; dialect_match — match the pattern at dialect_pats+X against the line at
; TXTPTR, letters in either case. A space in the pattern matches one or
; more spaces. On a match the rest of the line, less trailing spaces and
; upper-cased, is the label: C=0 and INDEX points at it. C=1 when the
; pattern does not match or no label follows.
; ------------------------------------------------------------
dialect_match:
        lda     TXTPTR
        sta     INDEX
        lda     TXTPTR+1
        sta     INDEX+1
        ldy     #0
@next:  lda     dialect_pats,x
        beq     @matched
        cmp     #' '
        beq     @space
        lda     (INDEX),y
        jsr     dialect_upper
        cmp     dialect_pats,x
        bne     @fail
        iny
        inx
        bra     @next
@space: lda     (INDEX),y
        cmp     #' '
        bne     @fail
:       iny
        lda     (INDEX),y
        cmp     #' '
        beq     :-
        inx
        bra     @next
@matched:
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
        beq     @fail                   ; no label
        lda     (INDEX),y
        cmp     #' '
        bne     @done
        lda     #0
        sta     (INDEX),y
        bra     @trim
@done:  lda     INDEX                   ; keep it where printing can't
        sta     dialect_label
        lda     INDEX+1
        sta     dialect_label+1
        clc
        rts
@fail:  sec
        rts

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
        cmp     SYS_LABEL,y
        bne     :+
        tax
        bne     :-
:       rts

; ------------------------------------------------------------
; dialect_switch — A = SYS_MODE for the new dialect; the label is the one
; dialect_match found.
; Does not return when the switch works. When the dialect can't be
; loaded, prints "Unable to load dialect <label>" and returns, with
; the program and its variables as they were.
; ------------------------------------------------------------
dialect_switch:
        pha
        lda     dialect_label
        ldx     dialect_label+1
        jsr     SYS_PROBE
        bcs     @fail
        lda     lsav_fd                 ; close_all_files keeps the files
        pha                             ; while LOAD is reading; here they
        stz     lsav_fd                 ; must go, or the fds are lost
        jsr     close_all_files
        pla
        sta     lsav_fd
        ; The next dialect opens the console again for itself.
        lda     tty_fd
        jsr     ria_close
        lda     con_fd
        jsr     ria_close
        pla
        sta     SYS_MODE
        lda     dialect_label
        ldx     dialect_label+1
        jsr     SYS_LOAD
        ; The asset opened a moment ago and now does not.
        lda     lsav_fd                 ; ria_init_io forgets it
        pha
        jsr     ria_init_io
        pla
        sta     lsav_fd
        pha
@fail:  pla
        jsr     CRDO
        lda     #<dialect_unable
        ldy     #>dialect_unable
        jsr     STROUT
        lda     dialect_label
        ldy     dialect_label+1
        jsr     STROUT
        jmp     CRDO

dialect_label:
        .word   0

; ------------------------------------------------------------
; dialect_save_line — SAVE writes this line before the program.
; ------------------------------------------------------------
dialect_save_line:
        lda     #<dialect_rem
        ldy     #>dialect_rem
        jsr     STROUT
        lda     #<SYS_LABEL
        ldy     #>SYS_LABEL
        jsr     STROUT
        jmp     CRDO

dialect_pats:
dialect_pat_new:
        .byte   "NEW DIALECT ", 0
dialect_pat_rem:
        .byte   "REM PICOCOMPUTER 6502 BASIC DIALECT ", 0

.if DIALECT = 4
dialect_rem:
        .byte   "REM PICOCOMPUTER 6502 BASIC DIALECT ", 0
dialect_unable:
        .byte   "UNABLE TO LOAD DIALECT ", 0
.else
dialect_rem:
        .byte   "REM Picocomputer 6502 BASIC dialect ", 0
dialect_unable:
        .byte   "Unable to load dialect ", 0
.endif
