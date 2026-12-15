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
        beq print_comma
        cmp #';'
        beq print_advance
        cmp #TOKEN_USING          ; PRINT USING (using.s) ends the PRINT
        jeq prinus
        jsr FRMEVL                ; evaluate expression
        bit VALTYP
        bpl @num                  ; type bit 7 set → string
        jsr FREFAK                ; A = length, INDEX = the bytes (the
        jsr str_map               ; temporary freed once printed:
        jsr print_fit             ; fr_late; string.s: in the 64 KB,
                                  ; pinned)
        jsr strprt_u
        bra @next
@num:   jsr FOUT                  ; its text, in FOUTBUF, printed from
        sta INDEX                 ; there: no string space
        sty INDEX+1
        ; A number always gets a space after it, even when a comma
        ; follows (GW-BASIC 3.23: "ABCDEFGHI";123,"X" puts X at column
        ; 29, not 15), and the space counts in the fit check.
        lda #' '
        jsr dfo_put               ; (numout.s: over the text's 0)
        tya                       ; its length
        jsr str_ram
        jsr print_fit
        jsr strprt_m
@next:  jsr CHRGOT
        bra print_go

; ----------------------------------------------------------
; print_fit — before PRINT outputs an item, the A bytes at INDEX (read
; with str_byte: string.s str_map or str_ram has set them up), start a
; new line if the item will not fit on
; the rest of this one (GW-BASIC's check in PRINT, GIO86.ASM). Only
; whole items move: nothing is split, and an item longer than the line
; is printed whole for the terminal to wrap. No new line at column 0,
; nor to a file. The columns are counted as out_col counts them, so an
; escape sequence's bytes after the ESC count as columns, and a CR
; inside the item goes back to column 0. Returns A = the length,
; INDEX and str_byte's string kept.
; ----------------------------------------------------------
print_fit:
        sta @pflen                ; kept in the operand below
        jsr out_width
        inc a
        beq @done                 ; no limit: a file
        ldx POSX
        beq @done                 ; at column 0 already
        ldy #0
@byte:  cpy #$00                  ; self-modified: the length
@pflen = * - 1
        beq @done
        jsr str_byte
        iny
        jsr col_adv               ; the column after it, as out_col counts
        cpx pr_width              ; (255, past the end, is past any
        bcc @byte                 ; width here)
        beq @byte
        lda #CR                   ; past the width: a new line (not CRDO,
        jsr OUTDO                 ; which would lose str_byte's string)
        lda #LF
        jsr OUTDO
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
        bra o6_xspaces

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
; doesn't reset the column). Files use LF only. INDEX, A, X and Y
; changed, and str_byte's string (STROUT).
; ----------------------------------------------------------
CRDO:
        jsr o6_isterm
        bne :+
        lda #msg_crlf-msgs        ; (message.s)
        jsr msg_out
        bra :++
:       lda #LF
        jsr OUTDO
:       stz POSX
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
; again. Y = the length on return (strprt_m's). It sets
; str_byte up (str_ram), so it is never called while str_byte reads
; another string.
; ----------------------------------------------------------
STROUT:
        jsr str_len
        jsr str_ram
        bra strprt_m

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
; strprt_x — STRPRT for the A bytes at INDEX (FRESTK's temporary).
strprt_x:                         ; once printed: string.s fr_late)
        jsr str_map
; strprt_u — strprt_m, then the pins go and the temporary is freed.
strprt_u:
        jsr strprt_m
        jsr str_unpin
        jmp fr_late
; strprt_m — print the A bytes str_map or str_ram set up (str_byte):
; one write (wr_to), once POSX has gone past them. A byte that needs the
; LIST pager's key first splits it. Into a random file's record, or
; while CHROUT is a buffer or a count (list_to, program.s), a byte at a
; time. Returns Y = A.
strprt_m:
        tay
        beq strprt_done
        sta wr_len
        stz wr_n
        ldy #0
        lda chrout_vec
        cmp #<chrout_fd
        bne strprt_one
        lda out_fd
        cmp #RB_FD
        beq strprt_one
@col:   jsr str_byte
        jsr out_col
        bcc :+
        jsr wr_to                 ; a new page: what comes before it, then
        jsr more_prompt           ; the key
:       iny
        cpy wr_len
        bne @col
; wr_to — write str_byte's string from wr_n up to byte Y (not included)
; to out_fd: one call, and more for what it does not take (wr_call).
; wr_n = Y then. A and X changed, Y kept.
wr_to:
        sty wr_end
@more:  cpy wr_n
        beq strprt_done
:       dey                       ; the last byte first, so the first is
        jsr str_byte              ; on top
        sta RIA_XSTACK
        cpy wr_n
        bne :-
        jsr wr_call
        clc
        adc wr_n
        sta wr_n
        ldy wr_end
        bra @more
strprt_one:
        jsr str_byte
        jsr OUTDO
        iny
        cpy wr_len
        bne strprt_one
strprt_done:
        rts
.assert <chrout_fd <> <chrout_buf && <chrout_fd <> <list_count, lderror, "strprt_m: chrout_vec's low byte must tell chrout_fd"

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
; OUTDO — write A through CHROUT. A, X and Y kept.
; ----------------------------------------------------------
OUTDO:
        jmp (chrout_vec)          ; tail call

; out_col — A is about to go to out_fd: POSX moves past it, for PRINT's
; commas, TAB and SPC. C=1 when the LIST pager wants a key first
; (pager.s). A and Y kept, X changed.
out_col:
        ldx POSX
        jsr col_adv
        cmp #$20
        bcc @keep                 ; a printable character: a line of
        cpx tty_width             ; the terminal filled to its width:
        bne @keep                 ; the terminal goes on to the next
        cpx #255                  ; line at the next character, so the
        beq @keep                 ; column is 0 (POS 1 in GW-BASIC).
        pha                       ; Not with no width (255), nor to a
        jsr o6_isterm             ; file.
        bne :+
        ldx #0
:       pla
@keep:  stx POSX
        ldx more_height           ; not 0: the pager is on
        jne pager_chk
        clc
        rts

; col_adv — X = the column after character A from column X, as the
; terminal moves: CR to 0, tab to the next multiple of 8, backspace back
; one (not past 0; decision "Column counting"), other control characters
; none, the rest one; counting up to 255 and staying there. A and Y
; kept.
col_adv:
        cmp #$20
        bcs @inc                  ; (nearly always)
        cmp #CR
        bne :+
        ldx #0
        rts
:       cmp #$09
        bne :+
        pha
        txa
        ora #$07
        tax
        pla
@inc:   inx
        bne @rts
        dex
@rts:   rts
:       cmp #$08
        bne @rts
        cpx #0
        beq @rts
        dex
        rts
