.segment "CODE"

; ----------------------------------------------------------
; PRINT statement entry. A holds the next char (CHRGOT-style
; — Z=1 means end-of-statement, $00 or ':').
; ----------------------------------------------------------
PRINT:
        jeq CRDO                  ; bare PRINT → newline
        cmp #'#'                  ; PRINT # n, ... (file.s)
        bne print_dispatch        ; (Z=0: not the end)
        jsr file_out_open
        jsr print_go
        jmp io_restore
print_go:
        jeq CRDO                  ; end of statement → newline
print_dispatch:
        jeq L29DD                 ; end of statement → exit
        cmp #TOKEN_TAB
        jeq print_tab_or_spc
        cmp #TOKEN_SPC
        clc                       ; carry clear flags SPC
        jeq print_tab_or_spc
        cmp #','
        jeq print_comma
        cmp #';'
        beq print_advance
        cmp #TOKEN_USING          ; PRINT USING (using.s) ends the PRINT
        jeq prinus
        jsr FRMEVL                ; evaluate expression
        bit VALTYP
        bmi PRSTRING              ; type bit 7 set → string
        jsr FOUT                  ; format number into string buffer
        jsr STRLIT                ; load descriptor for FOUT result
        ; A number gets a space after it, unless a comma follows and it
        ; ends just before a comma column, so the next item lands on that
        ; column (GW-BASIC, GIO86.ASM MODCOM).
        lda (FAC_LAST-1)          ; its length
        sta pr_len
        ldx #1                    ; X: 1 with the space
        jsr CHRGOT
        cmp #','
        bne @space
        jsr out_width
        lda POSX                  ; where it ends
        clc
        adc pr_len
        ldy pr_width
        iny
        beq @mod                  ; no limit
        cmp pr_comma
        bcs @space                ; a new line comes at the comma
@mod:   inc a
:       sec
        sbc #14
        beq @nospace
        bcs :-
        bra @space
@nospace:
        dex
@space: stx pr_space
        txa
        clc
        adc pr_len
        jsr print_fit
        jsr STRPRT
        lda pr_space
        beq print_after_item
        jsr OUTSP
        bra print_after_item

PRSTRING:
        lda (FAC_LAST-1)          ; its length
        jsr print_fit
        jsr STRPRT
print_after_item:
        jsr CHRGOT
        jmp print_go

print_advance:
        jsr CHRGET
        jmp print_dispatch

; Commas: zones of 14 columns, as Altair BASIC 4.x and GW-BASIC have
; them. From the last comma column on, a comma starts a new line instead
; (GW-BASIC's COMPRT; Altair's NLPPOS). A file has no width: zones only.
print_comma:
        jsr out_width
        inc a
        beq @mod                  ; no limit
        lda POSX
        cmp pr_comma
        bcc @mod
        jsr CRDO
        jmp print_advance
@mod:   lda POSX
:       sec
        sbc #14
        bcs :-
        eor #$FF
        inc a                     ; A = 14 - (POSX mod 14), 1 to 14
        tax
:       jsr OUTSP
        dex
        bne :-
        jmp print_advance

; ----------------------------------------------------------
; print_fit — before an item of A characters: a new line first when
; the line has something on it and the item would go past the width
; (GW-BASIC's LINCHK; Altair 4.0's LINCHK, Appendix L).
; ----------------------------------------------------------
print_fit:
        tax
        jsr out_width
        inc a
        beq @rts                  ; no limit
        lda POSX
        beq @rts
        stx pr_len
        clc
        adc pr_len
        bcs @cr                   ; past 255
        dec a
        cmp pr_width
        bcc @rts
@cr:    jmp CRDO
@rts:   rts

; ----------------------------------------------------------
; out_width — A = pr_width = the width of the output: the terminal's,
; or 255 for a file (no limit). pr_comma = the last comma column,
; W - (W MOD 14) - 14 (GW-BASIC's PTRWDC).
; ----------------------------------------------------------
out_width:
        lda #255
        ldy out_fd
        cpy tty_fd
        bne :+
        lda tty_width
:       sta pr_width
:       sec                       ; W MOD 14, less 14
        sbc #14
        bcs :-
        adc #28                   ; (W MOD 14) + 14
        eor #$FF
        sec
        adc pr_width
        sta pr_comma
        lda pr_width
        rts

; tty_width_get — the terminal's width, from the line editor (decision
; "WIDTH": the screen mode sets it); 255, no limit, when it has none.
tty_width_get:
        lda #RIA_ATTR_RLN_WIDTH
        sta RIA_A
        lda #RIA_OP_ATTR_GET
        sta RIA_OP
        jsr RIA_SPIN
        cmp #2
        bcs :+
        lda #255
:       sta tty_width
        rts

tty_width:      .byte 80
pr_width:       .byte 0
pr_comma:       .byte 0
pr_len:         .byte 0
pr_space:       .byte 0

.if DIALECT = 4
; TAB(n) and SPC(n), as Altair BASIC 4.x: n is 0 to 255, else FC; TAB
; counts from 0 and does nothing when the line is past n.
print_tab_or_spc:
        php                       ; save carry: TAB=1 / SPC=0
        jsr GTBYTC                ; parse byte arg, X = byte
        cmp #')'
        jne SYNERR4
        plp
        bcc print_emit_x_spaces   ; SPC(n) → X = n
        ; TAB(n): emit (n - POSX) spaces if n > POSX
        txa
        sec
        sbc POSX
        jcc print_advance         ; n < POSX → no movement
        jeq print_advance         ; n == POSX
        tax
print_emit_x_spaces:
        inx
:       dex
        jeq print_advance
        jsr OUTSP
        bra :-
.else
; TAB(n) and SPC(n), as GW-BASIC's TABER (GIO86.ASM): n is read as an
; address is (FRQINT: rounded, Overflow outside -32768 to 65535); 0 or
; less is 0; TAB counts from 1; both are taken MOD the width. TAB to a
; column already passed goes there on the next line.
print_tab_or_spc:
        php                       ; save carry: TAB=1 / SPC=0
        jsr CHRGET
        jsr FRMNUM
        jsr GETADR                ; LINNUM
        lda LINNUM+1
        bmi @zero                 ; 32768 to 65535 are negative here
        ora LINNUM
        beq @zero
        plp
        php
        bcc @mod                  ; SPC
        lda LINNUM                ; TAB: from 1
        bne :+
        dec LINNUM+1
:       dec LINNUM
        bra @mod
@zero:  stz LINNUM
        stz LINNUM+1
@mod:   jsr out_width
        ldx LINNUM
        inc a
        beq @close                ; no limit: the low byte
        lda #0                    ; LINNUM MOD the width
        ldx #16
@div:   asl LINNUM
        rol LINNUM+1
        rol a
        bcs @sub
        cmp pr_width
        bcc @next
@sub:   sbc pr_width
@next:  dex
        bne @div
        tax
@close: jsr CHRGOT
        cmp #')'
        jne SYNERR4
        plp
        bcc @spaces               ; SPC: X spaces
        txa                       ; TAB: to column X
        sec
        sbc POSX
        beq @done                 ; there now
        bcs @n                    ; ahead: the difference
        phx
        jsr CRDO                  ; passed: on the next line
        plx
        txa
@n:     tax
@spaces:
        inx
:       dex
        beq @done
        jsr OUTSP
        bra :-
@done:  jmp print_advance
.endif

L29DD:
        rts

; ----------------------------------------------------------
; CRDO — end-of-line for current output target. tty: needs CR+LF
; (the terminal expects raw bytes; LF alone advances the row but
; doesn't reset the column). SAVE files use LF only. We branch
; on out_fd to pick the form. POSX is reset explicitly because
; OUTDO's CR-handler only fires for the tty path.
; ----------------------------------------------------------
CRDO:
        lda out_fd
        cmp tty_fd
        bne crdo_lf
        lda #CR
        jsr OUTDO
crdo_lf:
        lda #LF
        jsr OUTDO
        lda #$00                  ; NOT stz POSX: callers (e.g. LIST's
        sta POSX                  ; per-line loop `jsr CRDO; tay; lda
                                  ; (LOWTRX),y`) depend on A=0 here to
                                  ; use as a Y=0 indirect index.
        rts

; ----------------------------------------------------------
; CRDONZ — end the line unless POSX is already 0 (GW-BASIC's CRDONZ,
; GIO86.ASM). Errors, Break and Ok start this way, so they never leave
; a blank line.
; ----------------------------------------------------------
CRDONZ:
        lda POSX
        bne CRDO
        rts

; ----------------------------------------------------------
; STROUT(Y:A) — print null-terminated string at Y:A.
; Goes through STRLIT/FREFAC so temporary BASIC strings get
; freed correctly (matches upstream contract).
; ----------------------------------------------------------
STROUT:
        jsr STRLIT
        ; falls into STRPRT

; ----------------------------------------------------------
; STRPRT — print BASIC string (descriptor in FAC).
; ----------------------------------------------------------
STRPRT:
        jsr FREFAC                ; A = length, INDEX = pointer
        tax
        ldy #$00
        inx
:       dex
        beq strprt_done
        lda (INDEX),y
        jsr OUTDO
        iny
        bra :-
strprt_done:
        rts

; ----------------------------------------------------------
; OUTSP — output a space.
; OUTQUES — output '?'.
; ----------------------------------------------------------
OUTSP:
        lda #$20
        bra OUTDO

OUTQUES:
        lda #$3F
        ; falls into OUTDO

; ----------------------------------------------------------
; OUTDO — write A through CHROUT.
;   - Z14 bit 7 suppresses output (BASIC's "no output" flag).
;   - POSX is incremented for printable chars (>= $20) so that
;     PRINT comma/TAB/SPC alignment works.
; ----------------------------------------------------------
OUTDO:
        bit Z14
        bmi outdo_done            ; Z14 bit 7 set → suppress
        cmp #CR
        bne :+                    ; CR returns to col 0 → reset POSX
        stz POSX                  ;   (and falls through into cmp #$20
:       cmp #$09                  ;   path below — CR is < $20 so emit
        bne :+                    ;   without inc)
        ; TAB advances POSX to the next multiple of 8:
        ;   POSX = (POSX | 7) + 1
        pha
        lda POSX
        ora #$07
        sta POSX
        inc POSX
        pla
        bra outdo_emit
:       cmp #$08                  ; backspace: back one column, not
        bne :+                    ; past 0 (decision "Column counting")
        pha
        lda POSX
        beq @bs
        dec POSX
@bs:    pla
        bra outdo_emit
:       cmp #$20
        bcc outdo_emit            ; other control chars: emit, no inc
        pha                       ; a printable character at the width
        lda POSX                  ; of the terminal goes on a new line:
        cmp tty_width             ; dialect 4 sends CR LF first, as
        bcc :+                    ; Altair BASIC's terminal WIDTH and
        lda out_fd                ; GW-BASIC's CRIFEL for devices do;
        cmp tty_fd                ; dialect 5 lets the terminal wrap the
        bne :+                    ; line, as GW-BASIC's screen driver
.if DIALECT = 4                   ; does (SCNDRV.ASM: one logical line)
        jsr CRDO
.else
        stz POSX
.endif
:       pla
        inc POSX
outdo_emit:
        jmp (chrout_vec)          ; tail call
outdo_done:
        rts
