.segment "EXTRA"

; ------------------------------------------------------------
; chrout_buf — list_buf's CHROUT (program.s): A goes into INBUF at
; inbuf_off. A listed line is LINE_MAX characters at most (kbuf_fits),
; so it fits. Preserves A, X, Y.
; ------------------------------------------------------------
chrout_buf:
        phy
        ldy inbuf_off
        sta INBUF,y
        inc inbuf_off
        ply
        rts

; ------------------------------------------------------------
; ria_tab_completion
;   Called from con_read's wait loop with a key the line editor did not
;   take, Y its last byte: TAB, or an arrow (hist_key).
;   Only the main loop's own read recalls a line: L2351 (program.s) sets
;   SAVSTK and calls INLIN, which calls con_read, so SP is 6 below it
;   here; a statement's read (INPUT, LINE INPUT, RANDOMIZE) is deeper.
;   Peeks the current readline buffer; if it parses as a single
;   decimal line number (with an optional single trailing space)
;   that exists in the program, replaces the editor's contents with
;   `<lineno> <detokenized text>` so the user can edit the line in
;   place.
;   Caller drains xstack after return (paths that bail early may
;   leave bytes on it).
; ------------------------------------------------------------
ria_tab_completion:
        tsx
        txa
        clc
        adc #6
        eor SAVSTK
        bne @bad                  ; not the prompt
        cpy #$09                  ; TAB?
        bne hist_key
        ; --- Phase A: peek current readline buffer onto xstack. ---
        lda #RIA_OP_RLN_PEEK
        jsr o6_call               ; extra.s
        lda RIA_XSTACK            ; discard cursor pos byte at top

        ; --- Phase B: parse digits off xstack into LINNUM. ---
        ; Pop top-down: chars come out in forward order, terminated
        ; by 0 (short-stacking past the buffer end). One trailing
        ; space before the terminator is allowed (see @space).
        ; Non-digit, overflow, or empty buffer → abort.
        stz LINNUM
        stz LINNUM+1
        ldy #$00                  ; digit count
@parse:
        lda RIA_XSTACK
        beq @parsed               ; 0 terminator → done
        cmp #' '
        beq @space                ; one trailing space allowed (see @space)
        sec
        sbc #'0'
        cmp #10
        bcs @bad                  ; not a digit
        ; LINNUM = LINNUM*10 + digit; past 65534 → @bad (no such line
        ; can exist, so FNDLIN would not find it either).
        ldx #LINNUM
        jsr o4_xln                ; Y kept
        bcs @bad
        iny
        bra @parse                ; (as before: leading zeros could count Y
                                  ; on, but the editor holds under 256)

@space:
        ; Accept a single space after the digits (none: @parsed sees it)
        lda RIA_XSTACK
        beq @parsed               ; more bytes after the space → not a bare lineno

@bad:
        ; Bail with leftover digits on xstack — caller drains.
        rts

@parsed:
        tya                       ; empty buffer (Y=0) → skip
        beq @bad
        jsr FNDLIN                ; C=1 if line found, LOWTR=line ptr
        bcc @bad

        ; --- Phase C: list the line into INBUF. ---
        lda LOWTR
        ldx LOWTR+1
        jsr list_buf              ; (program.s)
        jsr ln_free
        ldy inbuf_off             ; the listing's length

        ; --- Phase D: push poke to xstack. ---
        ; LIFO: listing in reverse, then the ANSI clear-line prefix
        ; in reverse. The OS pops ESC[H (home), then ESC[256P (DCH
        ; ×256 wipes the line), then the listing bytes; the
        ; trailing 0 terminator comes from short-stacking past the
        ; bottom.
        jsr push_inbuf
tab_poke:
        ldx #(esc_clear_line_end - esc_clear_line - 1)
@esc:   lda esc_clear_line,x      ; --- Phase E: the poke. ---
        sta RIA_XSTACK
        dex
        bpl @esc
; ------------------------------------------------------------
; o4_rlnpoke — RLN_POKE what is on xstack. Returns as RIA_SPIN does.
; Tab completion, offer_poke (typed.s), con_read's Ctrl-C (console.s)
; and file.s's dev_brk.
; ------------------------------------------------------------
o4_rlnpoke:
        lda #RIA_OP_RLN_POKE
        jmp o6_call               ; extra.s

; ------------------------------------------------------------
; push_inbuf — INBUF's first Y bytes (Y not 0) pushed to xstack, last
; first. A and Y changed (Y = 0). Tab completion and offer_poke
; (typed.s).
; ------------------------------------------------------------
push_inbuf:
        dey
        lda INBUF,y
        sta RIA_XSTACK
        tya
        bne push_inbuf
        rts

esc_clear_line: .byte $1B, '[', 'H', $1B, '[', '2', '5', '6', 'P'
esc_clear_line_end:

; ------------------------------------------------------------
; The prompt's history: the commands typed there, a line with no number,
; in XRAM (defines.s XR_HIST), round and round. hist_n is the line being
; typed and hist_at the one that shows. The line after hist_n is always
; HIST_END, as is every one not used yet (init.s), so the arrows stop at
; both ends.
; hist_key — ria_tab_completion's, Y the last byte of the key's sequence:
; Up (A) and Down (B). The line that shows is kept as it is, edited or
; not, and the one before or after it takes its place.
; hist_add — INBUF's line becomes the newest (program.s).
; hist_ptr — portal 0 at line A's first character, going down. X = $FF.
; Y kept.
; ------------------------------------------------------------
HIST_END = $FF
hist_key:
        tya
        sec
        sbc #'A'
        cmp #2
        bcs hist_rts
        asl a                     ; -1, or 1
        dec a
        pha
        lda #RIA_OP_RLN_PEEK
        jsr o6_call
        lda RIA_XSTACK            ; (the cursor's place)
        lda #$00                  ; self-modified: hist_at
hist_at = * - 1
        jsr hist_ptr
:       lda RIA_XSTACK
        sta RIA_RW0
        bne :-
        pla
        clc
        adc hist_at
        tay
        jsr hist_ptr
        lda RIA_RW0
        inc a
        beq hist_rts              ; HIST_END
        sty hist_at
        lda #1                    ; its page from the bottom up, so its
        sta RIA_ADDR0             ; first character is pushed last; a 0
        sta RIA_STEP0             ; empties the XSTACK of what is past it
:       lda RIA_RW0
        bne :+
        stz RIA_OP
:       sta RIA_XSTACK
        dex
        bne :--
        bra tab_poke
hist_add:
        lda #$00                  ; self-modified: hist_n
hist_n = * - 1
        jsr hist_ptr
:       inx
        lda INBUF,x
        sta RIA_RW0
        bne :-
        inc hist_n
        lda hist_n
        inc a
        jsr hist_ptr
        stx RIA_RW0               ; HIST_END
hist_rts:
        rts
hist_ptr:
        and #HIST_N-1
        ora #>XR_HIST
        sta RIA_ADDR0+1
        ldx #$FF
        stx RIA_ADDR0
        stx RIA_STEP0
        rts
.assert HIST_END = $FF, error, "hist_add: hist_ptr's X"
