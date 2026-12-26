.segment "CODE"

; ----------------------------------------------------------
; CRDO — end-of-line for current output target. tty: needs CR+LF
; (the terminal expects raw bytes; LF alone advances the row but
; doesn't reset the column). Files use LF only. A changed; X, Y,
; INDEX and str_byte's string kept.
; ----------------------------------------------------------
CRDO:
        jsr o6_isterm
        bne :+
        lda #CR
        jsr OUTDO
:       lda #LF
        jsr OUTDO
        stz POSX
L29DD:  rts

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
; PRINT statement entry. A holds the next char (CHRGOT-style
; — Z=1 means end-of-statement, $00 or ':').
; ----------------------------------------------------------
PRINT:
        beq CRDO                  ; bare PRINT → newline
        cmp #'#'                  ; PRINT # n, ... (file.s)
        bne print_dispatch        ; (Z=0: not the end)
        jsr file_out_open
        jsr print_go
        jmp io_restore
print_go:
        beq CRDO                  ; end of statement → newline
print_dispatch:
        beq L29DD                 ; end of statement → exit
        cmp #TOKEN_TAB
        beq print_tab_or_spc
        cmp #TOKEN_SPC            ; (TAB comes with C=1: its CMP matched)
        clc                       ; carry clear flags SPC
        beq print_tab_or_spc
        cmp #','
        beq print_comma
        cmp #';'
        beq print_advance
        cmp #TOKEN_USING          ; PRINT USING (using.s) ends the PRINT
        jeq prinus
        cmp #TOKEN_COLOR          ; COLOR( and PALETTE(: the text's colors
        jeq pr_color              ; (screen.s), items that print nothing
        cmp #TOKEN_PALETTE
        jeq pr_pal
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
        jsr str_ram               ; (not strprt_u: its fr_late would
        jsr print_fit             ; free a temporary a function left,
        jsr strprt_m              ; POS("A"), misc/pos_basic)
@next:  jsr CHRGOT
        bra print_go

print_advance:
        jsr CHRGET
        bra print_dispatch

; Commas: zones of 14 columns, as Altair BASIC 4.x and GW-BASIC have
; them. When the next zone would not fit whole, a comma starts a new
; line instead (GW-BASIC's COMPRT, from W - (W MOD 14) - 14 on; Altair's
; NLPPOS). A file has no width: zones only.
print_comma:
        lda POSX
:       sec
        sbc #14
        bcs :-
        eor #$FF
        inc a                     ; A = 14 - (POSX mod 14), 1 to 14
        tax
        jsr out_width             ; (X kept)
        inc a
        beq o6_xspaces            ; no limit
        txa                       ; (C=1: out_width's CPY, the terminal)
        adc #12                   ; the next zone's start, plus 13: at the
        adc POSX                  ; width or past it (or past 255), it
        bcs :+                    ; does not fit
        cmp pr_width
        bcc o6_xspaces
:       jsr CRDO
        bra print_advance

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
        jsr CRDO                  ; passed: on the next line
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

; ----------------------------------------------------------
; out_width — A = pr_width = the width of the output: the terminal's,
; or 255 for a file (no limit). X kept; C=1 for the terminal.
; ----------------------------------------------------------
out_width:
        lda #255
        ldy out_fd
        tty_fd cpy
        bne :+
        lda tty_width
:       sta pr_width
        rts

; tty_width and pr_width are in ram.s.

; ----------------------------------------------------------
; print_fit — before PRINT outputs an item, the A bytes at INDEX (read
; with str_byte: string.s str_map or str_ram has set them up), start a
; new line if the item will not fit on
; the rest of this one (GW-BASIC's check in PRINT, GIO86.ASM). Only
; whole items move: nothing is split, and an item longer than the line
; is printed whole for the terminal to wrap. No new line at column 0,
; nor to a file. The columns are counted as out_col counts them, so an
; escape sequence takes none, and a CR inside the item goes back to
; column 0. Returns A = the length,
; INDEX and str_byte's string kept.
; ----------------------------------------------------------
print_fit:
        sta @pflen                ; kept in the operand below
        jsr out_width
        inc a
        beq @done                 ; no limit: a file
        ldx POSX
        beq @done                 ; at column 0 already
        lda #0                    ; self-modified: col_esc (col_adv; it
@col_esc = * - 1                  ; is measured, not printed, and comes
        pha                       ; back)
        ldy #0
@byte:  cpy #$00                  ; self-modified: the length
@pflen = * - 1
        beq @fit                  ; (C=1: it fits)
        jsr str_byte
        iny
        jsr col_adv               ; the column after it, as out_col counts
        cpx pr_width              ; (255, past the end, is past any
        bcc @byte                 ; width here)
        beq @byte
        clc                       ; C=0: past the width
@fit:   pla
        sta col_esc
        bcs @done
        jsr CRDO                  ; past the width: a new line
@done:  lda @pflen
        rts
col_esc = @col_esc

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
so_ram: jsr str_ram
        bra strprt_m
; buf_prt — strprt_m for the A bytes in INBUF's page from X (its low
; byte): what chrout_buf put there (a listed line, PRINT USING's number).
buf_prt:
        stx INDEX
        ldx #>INBUF
        stx INDEX+1
        bra so_ram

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
        lda chrout_vec            ; CHROUT not chrout_fd (both bytes: a
        cmp #<chrout_fd           ; buffer's or a count's may share either)
        bne strprt_one
        lda chrout_vec+1
        cmp #>chrout_fd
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
        ldy #0                    ; self-modified: wr_end, where to stop
@wr_end = * - 1
        bra @more
wr_end = @wr_end
strprt_one:
        jsr str_byte
        jsr OUTDO
        iny
        cpy wr_len
        bne strprt_one
strprt_done:
        rts

; ----------------------------------------------------------
; OUTSP — output a space.
; OUTQUES — output '?'.
; ----------------------------------------------------------
OUTSP:
        lda #$20
        .byte $2C                 ; BIT abs: skips the lda #$3F (it
                                  ; reads $3FA9, plain RAM)

OUTQUES:
        lda #$3F
        ; falls into OUTDO

; ----------------------------------------------------------
; OUTDO — write A through CHROUT. A, X and Y kept.
; chrout_vec — CHROUT's target, the jump's operand: chrout_fd; while a
; line is listed (program.s list_to) chrout_buf or list_count; and
; chrout_buf for PRINT USING's number.
; ----------------------------------------------------------
OUTDO:
        jmp chrout_fd             ; self-modified: chrout_vec (tail call)
chrout_vec = * - 2

; out_col — A is about to go to out_fd: POSX moves past it, for PRINT's
; commas, TAB and SPC, and on the terminal tty_row with it, for CSRLIN.
; C=1 when the LIST pager wants a key first (pager.s). A and Y kept, X
; changed.
out_col:
        ldx POSX
        jsr col_adv
        pha
        jsr o6_isterm
        bne @keep                 ; a file: its column alone
        pla
        pha
        cpx POSX
        beq @still                ; a character that moved it: on the
        bit tty_wrap              ; next row when a row was filled
        bpl :+
@dn:    jsr row_dn
:       cpx tty_width             ; a line of the terminal filled to its
        bne @keep                 ; width: the terminal goes on to the
        dex                       ; next line at the next character, so
        cmp #$09                  ; the column is 0 (POS 1 in GW-BASIC)
        beq @keep                 ; and the row waits for it (tty_wrap).
                                  ; Not after a TAB: it stops at the last
                                  ; column.
        ldx #0
        dec tty_wrap
@still: eor #$08                  ; one that didn't: $08-$0F end the wait;
        cmp #$08                  ; of them LF, VT and FF ($0A-$0C) go a
        bcs @keep                 ; row down, the others (BS, CR) leave
        sbc #1                    ; the row (C=0: less 2)
        cmp #3
        bcc @dn
        stz tty_wrap
@keep:  pla
        stx POSX
        ldx #$00                  ; self-modified: more_height, the LIST
more_height = * - 1               ; pager's rows on a page, less the
        jne pager_chk             ; prompt's. Not 0: the pager is on
        clc
        rts

; row_dn — tty_row a row down, but not past the last row (tty_height):
; the screen scrolls there. No wrap is pending then, and the LIST pager
; has a row fewer left on its page (pager.s pager_chk). A changed.
row_dn: dec more_rows_left
        lda #0                    ; self-modified: tty_row, the terminal's
tty_row = * - 1                   ; cursor row, from 0, for CSRLIN: the
                                  ; loader's Y at start-up (init.s)
        inc a
        cmp tty_height
        bcs :+
        sta tty_row
:       stz tty_wrap
        rts

; col_adv — X = the column after character A from column X, as the
; terminal (term.rst) moves: a character one on, counting up to 255 and
; staying there; CR to 0, tab to the next multiple of 8, backspace back one
; (not past 0); the control codes the terminal shows (0x01-0x06,
; 0x10-0x17, 0x19, 0x1C-0x1F) one on, the others and DEL none. An escape
; sequence moves nothing: col_esc follows it across calls. A and Y kept.
; col_esc: 0 none, else bit 7 and: 1 after ESC; 2 a CSI, to its final
; byte (0x40 up); $43 (bit 6 too) a string (OSC, DCS, SOS, PM, APC), to
; BEL or ST
; (ESC \); 4 after an intermediate (0x20-0x2F: ESC ( 0, ESC # 6), to its
; final byte; 6 and 5 VT52's ESC Y, its row and column bytes. C0 codes
; act inside a sequence; ESC starts one again, CAN and SUB end it. It
; is print_fit's operand.
col_adv:
        cmp     #$20
        bcc     @ctl
        bit     col_esc
        bmi     @esc
        cmp     #$7F            ; DEL: none
        beq     @rts
@inc:   inx
        bne     @rts
        dex
@rts:   rts
@ctl:   cmp     #$1B            ; ESC, CAN, SUB: in any state
        beq     @to1
        cmp     #$18
        beq     @to0
        cmp     #$1A
        beq     @to0
        bit     col_esc         ; a string (bit 6): BEL ends it, the rest
        bvc     @c0             ; nothing
        cmp     #$07
        bne     @rts
@to0:   stz     col_esc
        rts
@to1:   pha
        lda     #$81
@setp:  sta     col_esc
        pla
        rts
@c0:    cmp     #CR
        bne     :+
        ldx     #0
        rts
:       cmp     #$09
        bne     :+
        pha
        txa
        ora     #$07
        tax
        pla
        bra     @inc
:       cmp     #$08
        bne     :+
        cpx     #0
        beq     @rts
        dex
        rts
:       cmp     #$10            ; shown: 0x10 up (CAN, SUB and ESC are
        bcs     @inc            ; taken above), and 0x01-0x06
        cmp     #$07
        bcs     @rts
        cmp     #$01
        bcs     @inc
        rts
@esc:   pha                     ; (A is 0x20 or more)
        phy
        ldy     col_esc
        cpy     #$C3            ; a string: nothing
        beq     @out
        cpy     #$81
        beq     @s1
        cpy     #$85            ; VT52's ESC Y: two bytes
        bcs     @y
        cmp     #$30            ; a CSI ends at 0x40 up, an intermediate's
        bcc     @out            ; sequence at 0x30 up
        cpy     #$82
        bne     @end
        cmp     #$40
        bcc     @out
@end:   stz     col_esc
@out:   ply
        pla
        rts
@y:     dec     col_esc
        cpy     #$86
        beq     @out
        bra     @end
@s1:    ldy     #@tn-1          ; after ESC: what starts a sequence
:       cmp     @tc,y
        beq     :+
        dey
        bpl     :-
        cmp     #$30            ; an intermediate, or one more: done (ST,
        lda     #$84            ; SS2, ...)
        bcc     @sety
        bra     @end
:       lda     @ts,y
@sety:  sta     col_esc
        bra     @out
@tc:    .byte   "[]PX^_Y"
@tn = * - @tc
@ts:    .byte   $82, $C3, $C3, $C3, $C3, $C3, $86
