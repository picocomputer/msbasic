.segment "EXTRA"

; ------------------------------------------------------------
; more_prompt — emit "--More--" to tty, then run the pico-firmware
; monitor's 3-state escape-sequence eater (mon.c) — WAIT →
; WAIT_ESC → WAIT_CSI → END — block-waiting on GETIN at every
; transition. q/Q/Ctrl-C in WAIT trigger ?BREAK; inside
; WAIT_ESC/WAIT_CSI they're just sequence bytes. On dismissal,
; erase the prompt with BS×8 SP×8 BS×8.
;
; Block-wait (not bounded poll) is deliberate: terminals over
; slow links can send the bytes of an escape sequence seconds
; apart, and a poll budget drops late arrivals into the next OK
; prompt. The tradeoff is that bare Esc parks the pager in
; WAIT_ESC until the user presses another key.
;
; Overlay bytes (--More--, BS/SP/BS erase) go through chrout_raw: no
; column and no pager.
;
; Preserves A and Y (pushed at entry, pulled before rts), for the
; caller to go on with its byte; X changed. @break jmps to
; break_to_stop and never returns; STKINI discards the stray pushes.
; ------------------------------------------------------------
more_prompt:
        pha                               ; save caller's byte
        phy
        ldx     #0
:       lda     more_prompt_str,x
        beq     @wait_first
        jsr     chrout_raw
        inx
        bra     :-

@wait_first:                              ; state: WAIT
        jsr     tm_tick                   ; ON TIMER keeps counting
        jsr     ISCNTC                    ; SIGINT latched while scrolling:
                                          ; a Break
        jsr     GETIN
        beq     @wait_first               ; block-spin until a byte arrives
        cmp     #$0A                      ; n
        beq     @wait_first
        cmp     #$03                      ; Ctrl-C byte from tty:
        beq     @break
        cmp     #'q'
        beq     @break
        cmp     #'Q'
        beq     @break
        cmp     #$1B                      ; ESC → WAIT_ESC
        bne     @erase                    ; non-ESC → END

@wait_esc:                                ; state: WAIT_ESC
        jsr     GETIN
        beq     @wait_esc                 ; block-spin for next byte
        cmp     #'['
        beq     @wait_csi
        cmp     #'O'
        bne     @erase                    ; non-CSI-intro → END

@wait_csi:                                ; state: WAIT_CSI
        jsr     GETIN
        beq     @wait_csi                 ; block-spin for next byte
        cmp     #$40
        bcc     @wait_csi                 ; <$40: param/intermediate byte
        cmp     #$7F
        bcs     @wait_csi                 ; ≥$7F: not a CSI final byte
        ; $40..$7E → CSI final → END, fall through to erase

@erase: ldx     #24                       ; BS x8, SP x8, BS x8: X 24 to
:       lda     #' '                      ; 17 BS, 16 to 9 SP, 8 to 1 BS
        cpx     #17
        bcs     :+
        cpx     #9
        bcs     @out
:       lda     #$08
@out:   jsr     chrout_raw
        dex
        bne     :--
        ply
        pla                               ; restore caller's byte
        rts

@break:
        jmp     break_to_stop

more_prompt_str: .byte "--MORE--", 0

; ------------------------------------------------------------
; pager_chk — out_col's (print.s), while the LIST pager is on
; (more_height not 0): the byte A moves the pager's cursor, and C=1 when
; it would land on an overflow row: the caller prints what comes before
; it, then more_prompt. more_rows_left is full again for the new page.
;
; Rule per byte:
;   $0A (LF)        — row-advance. Its check comes first (rows_left == 0
;                     means a prior advance already pushed us to
;                     overflow); then dec rows_left.
;   $0D (CR)        — more_col := 0. No row tracking.
;   < $20 (other)   — no tracking.
;   ≥ $20 printable — if more_col == more_width, the terminal
;                     auto-wraps this byte to col 1 of the NEXT
;                     row (no explicit CR/LF emitted). dec
;                     rows_left (the wrap IS the row-advance), then
;                     check the new state: the wrapped char is the first
;                     of the new row. Else check, and inc more_col.
;
; A and Y kept, X changed.
; ------------------------------------------------------------
pager_chk:
        cmp     #$0A
        beq     @lf
        cmp     #$0D
        beq     @cr
        cmp     #$20
        bcc     @rts                      ; other control: C=0
        ldx     more_col
        inc     more_col
        cpx     more_width
        bne     @room
        ldx     #1                        ; it wraps to col 1
        stx     more_col
        ldx     more_rows_left
        beq     @room                     ; already 0: don't underflow
        dec     more_rows_left
@room:  ldx     more_rows_left
        clc
        bne     @rts
        ldx     more_height               ; a new page: one row fewer, for
        dex                               ; the prompt
        stx     more_rows_left
        sec
@rts:   rts
@cr:    stz     more_col
        clc
        rts
@lf:    jsr     @room
        dec     more_rows_left            ; (C kept) >0 after @room
        rts

; ------------------------------------------------------------
; pager_arm — call at LIST entry. Validates the pager-enable
; gates; on success takes the width read at start-up (tty_width)
; and reads the height from RIA and primes the row budget; a
; more_height that is not 0 turns the pager on (out_col, print.s).
;
; Gates:
;   - direct mode only (CURLIN+1 == $FF). LIST from inside a
;     running program keeps upstream's straight-through behavior.
;   - no PRINT # under way (CURDVC == $FF), which LIST never is
;     today; kept as the reliable signal should one ever list.
;   - out_fd == tty_fd (catches SAVE, which swaps out_fd to a
;     file fd without touching CURDVC — no --More-- bytes should
;     land in saved files).
;   - terminal dims ≥ 2 in each axis (degenerate values disable).
;
; Preserves nothing; called once per LIST.
; ------------------------------------------------------------
pager_arm:
        stz     more_height               ; default = disarmed
        lda     CURLIN+1
        inc     a                         ; $FF: direct
        bne     @ret
        lda     CURDVC                    ; PRINT # under way?
        inc     a
        bne     @ret                      ; yes — not the terminal
        lda     out_fd
        cmp     tty_fd
        bne     @ret
        lda     tty_width
        cmp     #255                      ; no width
        beq     @ret
        sta     more_width
        lda     #RIA_ATTR_RLN_HEIGHT
        jsr     ria_attr_get            ; extra.s
        cmp     #2
        bcc     @ret
        sta     more_height               ; the pager is on
        dec     a                         ; reserve one row for the prompt
        sta     more_rows_left
        stz     more_col
@ret:   rts
