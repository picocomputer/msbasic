.segment "EXTRA"

; ------------------------------------------------------------
; chrout_buf — tab completion's CHROUT target. Appends A to
; INBUF[inbuf_off], saturating at $FF so a long detokenized line
; can't walk past INBUF ($02FF at most) into KBUF above it;
; ria_tab_completion checks inbuf_off == $FF after L25A6X to
; detect overflow and abandon the completion.
; Preserves A, X, Y.
; ------------------------------------------------------------
chrout_buf:
        phy
        ldy inbuf_off
        cpy #$FF                  ; buffer full → silently drop
        beq @done
        sta INBUF,y
        inc inbuf_off
@done:
        ply
        rts

; ------------------------------------------------------------
; ria_tab_completion
;   Called from CHRIN's wait loop when the user presses TAB.
;   Peeks the current readline buffer; if it parses as a single
;   decimal line number (with an optional single trailing space)
;   that exists in the program, replaces the editor's contents with
;   `<lineno> <detokenized text>` so the user can edit the line in
;   place.
;   Caller drains xstack after return (paths that bail early may
;   leave bytes on it).
; ------------------------------------------------------------
ria_tab_completion:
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
        ; LINNUM = LINNUM*10 + digit; past 65529 → @bad (no such line
        ; can exist, so FNDLIN would not find it either).
        ldx #LINNUM
        jsr o4_x10                ; Y kept
        bcs @bad
        iny
        bra @parse                ; (as before: leading zeros could count Y
                                  ; on, but the editor holds under 256)

@space:
        ; Accept a single space after the digits
        cpy #0
        beq @bad
        lda RIA_XSTACK
        bne @bad                  ; more bytes after the space → not a bare lineno
        bra @parsed

@bad:
        ; Bail with leftover digits on xstack — caller drains.
        rts

@parsed:
        tya                       ; empty buffer (Y=0) → skip
        beq @done
        jsr FNDLIN                ; C=1 if line found, LOWTR=line ptr
        bcc @done

        ; --- Phase C: list the line into INBUF via redirect. ---
        ; Install chrout_buf into chrout_vec so LIST's CHROUT calls
        ; sink into INBUF[inbuf_off]. Enter LIST's per-line emitter
        ; at L25A6X with LOWTRX (= LOWTR) pre-loaded by FNDLIN;
        ; LINNUM is both range bounds, so the walker prints the
        ; matched line, CRDOs, advances to the next line, then
        ; exits via the range check (next line number is strictly
        ; higher).
        stz inbuf_off
        lda #<chrout_buf
        sta chrout_vec
        lda #>chrout_buf
        sta chrout_vec+1
        jsr L25A6X
        jsr chrout_vec_reset      ; back to default chrout_fd
        ; chrout_buf saturates at $FF on overflow — pushing a
        ; truncated listing would corrupt the edit buffer, so bail.
        lda inbuf_off
        cmp #$FF
        beq @done
        sec
        sbc #2                    ; -2 for CR LF
        tay                       ; Y = listing length

        ; --- Phase D: push poke to xstack. ---
        ; LIFO: listing in reverse, then the ANSI clear-line prefix
        ; in reverse. The OS pops ESC[H (home), then ESC[256P (DCH
        ; ×256 wipes the line), then the listing bytes; the
        ; trailing 0 terminator comes from short-stacking past the
        ; bottom.
        jsr push_inbuf
        ldx #(esc_clear_line_end - esc_clear_line - 1)
        bra o4_poke               ; Phase E in o4_poke
@done:
        rts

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

; ------------------------------------------------------------
; o4_poke — push esc_clear_line's first X+1 bytes, last first, then
; replace the readline buffer with what is on xstack (RLN_POKE).
; Returns as RIA_SPIN does. Tab completion and offer_poke (typed.s).
; ------------------------------------------------------------
o4_poke:
        lda esc_clear_line,x
        sta RIA_XSTACK
        dex
        bpl o4_poke
; o4_rlnpoke — the RLN_POKE alone (file.s's dev_brk pushes its own $03).
o4_rlnpoke:
        lda #RIA_OP_RLN_POKE
        jmp o6_call               ; extra.s

; Its first 5 bytes, ESC [ H ESC [, are also offer_poke's (typed.s).
esc_clear_line: .byte $1B, '[', 'H', $1B, '[', '2', '5', '6', 'P'
esc_clear_line_end:
