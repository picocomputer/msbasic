.segment "CODE"

; ----------------------------------------------------------
; PRINT statement entry. A holds the next char (CHRGOT-style
; — Z=1 means end-of-statement, $00 or ':').
; ----------------------------------------------------------
PRINT:
        beq :+                    ; bare PRINT → newline
        cmp #'#'                  ; PRINT # n, ... (file.s)
        bne print_dispatch        ; (Z=0: not the end)
        jsr file_out_open
        jsr print_go
        jmp io_restore
print_go:
        bne :++
:
        jmp CRDO                  ; end of statement → newline
:
print_dispatch:
        jeq L29DD                 ; end of statement → exit
        cmp #TOKEN_TAB
        beq @to_print_tab_or_spc
        cmp #TOKEN_SPC            ; (TAB comes with C=1: its CMP matched)
        clc                       ; carry clear flags SPC
        bne @past_print_tab_or_spc
@to_print_tab_or_spc: jmp print_tab_or_spc
@past_print_tab_or_spc:
        cmp #','
        jeq print_comma
        cmp #';'
        jeq print_advance
        cmp #TOKEN_USING          ; PRINT USING (using.s) ends the PRINT
        jeq prinus
        jsr FRMEVL                ; evaluate expression
        bit VALTYP
        bpl @num                  ; type bit 7 set → string
        jsr FREFAK                ; A = length, INDEX = the bytes (the
        jsr str_map               ; temporary freed once printed:
        ldy #0                    ; fr_late; string.s: in the 64 KB,
                                  ; pinned); a string: no columns after
        bra @item
@num:   jsr FOUTV                 ; format number into string buffer
        jsr str_len               ; printed from FOUTBUF itself: no
        jsr str_ram               ; string space (STROUT)
        ; A number always gets a space after it, even when a comma
        ; follows (GW-BASIC 3.23: "ABCDEFGHI";123,"X" puts X at column
        ; 29, not 15), and the space counts in the fit check.
        ldy #1
@item:  phy                       ; Y, for after the item
        jsr print_fit
        jsr strprt_m
        pla
        bne :+
        jsr str_unpin             ; a string: its pins go, and its
        jsr fr_late               ; temporary
        bra :++
:       jsr OUTSP                 ; the number's space
:       jsr CHRGOT
        bra print_go

; ----------------------------------------------------------
; print_fit — before PRINT outputs an item, the A bytes at INDEX (read
; with str_byte: string.s str_map or str_ram has set them up) and
; then Y more columns, start a new line if the item will not fit on
; the rest of this one (GW-BASIC's check in PRINT, GIO86.ASM). Only
; whole items move: nothing is split, and an item longer than the line
; is printed whole for the terminal to wrap. No new line at column 0,
; nor to a file. The columns are counted as OUTDO counts them, so an
; escape sequence's bytes after the ESC count as columns, and a CR
; inside the item goes back to column 0. Returns A = the length,
; INDEX kept.
; ----------------------------------------------------------
print_fit:
        sta @pflen                ; both kept in operands below
        sty @pfmore
        jsr out_width
        inc a
        beq @done                 ; no limit: a file
        ldx POSX
        beq @done                 ; at column 0 already
        ldy #0
@byte:  cpy #$00                  ; self-modified: the length
@pflen = * - 1
        beq @end
        jsr str_byte
        iny
        cmp #CR
        bne :+
        ldx #0                    ; CR: back to column 0
        bra @byte
:       cmp #$09
        bne :+
        txa                       ; tab: to the next multiple of 8
        ora #$07
        tax
        inx
        beq @new                  ; past 255
        bra @check
:       cmp #$08
        bne :+
        txa                       ; backspace: back one, not past 0
        beq @byte
        dex
        bra @byte
:       cmp #$20
        bcc @byte                 ; other control characters: none
        inx
        beq @new                  ; past 255
@check: cpx pr_width
        bcc @byte
        beq @byte
        bra @new                  ; past the width
@end:   txa                       ; then the columns after it
        clc
        adc #$00                  ; self-modified: the columns after
@pfmore = * - 1
        bcs @new
        cmp pr_width
        bcc @done
        beq @done
@new:   jsr CRDO
@done:  lda @pflen
        rts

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
        bra print_advance
@mod:   lda POSX
:       sec
        sbc #14
        bcs :-
        eor #$FF
        inc a                     ; A = 14 - (POSX mod 14), 1 to 14
        tax
        jmp o6_xspaces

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

; tty_width_get — read the terminal's width from the line editor into
; tty_width (decision "WIDTH": the screen mode sets it); 255, no limit,
; when it has none. Read at every start (ria_init_io); a
; change of canvas changes the width, so whatever changes the canvas
; calls this again. PRINT,
; the column count, FILES and the LIST pager all use tty_width.
tty_width_get:
        lda #RIA_ATTR_RLN_WIDTH
        sta RIA_A
        lda #RIA_OP_ATTR_GET
        jsr o6_call
        cmp #2
        bcs :+
        lda #255
:       sta tty_width
        rts

; tty_width and pr_width are in ram.s; pr_comma in INBUF (in_u,
; ram.s).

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
        bcc print_advance         ; n < POSX → no movement
        beq print_advance         ; n == POSX
        tax
print_emit_x_spaces:
o6_xspaces:                       ; X spaces (0: none), then on with PRINT
        inx
:       dex
        beq print_advance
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
        jsr FRMADR                ; LINNUM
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
        beq o6_xsdone                 ; there now
        bcs @n                    ; ahead: the difference
        phx
        jsr CRDO                  ; passed: on the next line
        plx
        txa
@n:     tax
@spaces:
o6_xspaces:                       ; X spaces (0: none), then on with PRINT
        inx
:       dex
        beq o6_xsdone
        jsr OUTSP
        bra :-
o6_xsdone:  jmp print_advance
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
        jsr o6_isterm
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
; msg_out — STROUT for one of message.s's messages: A = its offset from
; msgs (lda #name-msgs). Falls into STROUT.
; ----------------------------------------------------------
msg_out:
        clc
        adc #<msgs
        ldy #>msgs
        bcc STROUT
        iny
; ----------------------------------------------------------
; STROUT(Y:A) — print the text at Y:A, up to a 0 or a quote (STRLIT's
; ends), straight from where it lies: nothing goes into string space,
; so a message or a number (FOUTBUF) prints with string space full,
; and the " in N" of an Out of string space error can't raise it
; again. Y = the length, X = 0, Z=1 on return (strprt_a's).
; ----------------------------------------------------------
STROUT:
        jsr str_len
        bra strprt_a

; str_len — INDEX = Y:A, A = the length of the text there, up to a 0
; or a quote.
str_len:
        sta INDEX
        sty INDEX+1
        ldy #$FF
:       iny
        lda (INDEX),y
        beq :+
        cmp #'"'
        bne :-
:       tya
        rts

; ----------------------------------------------------------
; STRPRT — print BASIC string (descriptor in FAC). Its text is in the
; 64 KB, its pages pinned while it prints (string.s str_map): OUTDO may
; look a page up (a random file's record buffer). An error on the way
; (Break, a file's) unpins them in ERROR.
; ----------------------------------------------------------
STRPRT:
        jsr FREFAK                ; A = length, INDEX = pointer (freed
        jsr str_map               ; once printed: string.s fr_late)
        jsr strprt_m
        jsr str_unpin
        jmp fr_late
; strprt_m — print the A bytes str_map or str_ram set up (str_byte).
strprt_m:
        tax
        ldy #$00
        inx
:       dex
        beq strprt_done
        jsr str_byte
        jsr OUTDO
        iny
        bra :-
; strprt_a — print the A bytes at INDEX, in plain RAM (STROUT).
strprt_a:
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
        inc a
        bne @tab
        dec a                     ; stays at 255
@tab:   sta POSX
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
        pha                       ; a printable character: one column,
        lda POSX                  ; counting up to 255 and staying there
        inc a
        beq @keep
        sta POSX
        cmp tty_width             ; A line of the terminal filled to its
        bne @keep                 ; width: the terminal goes on to the
        inc a                     ; next line at the next character, so
        beq @keep                 ; the column is 0 (POS 1 in GW-BASIC).
        jsr o6_isterm             ; Not with no width (255), nor to a
        bne @keep                 ; file.
        stz POSX
@keep:  pla
outdo_emit:
        jmp (chrout_vec)          ; tail call
outdo_done:
        rts
