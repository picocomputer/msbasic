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
; (more_height not 0): C=1 when the byte A would land on an overflow
; row: the caller prints what comes before it, then more_prompt.
; more_rows_left counts the rows left on the page down, as the cursor
; goes down them (print.s row_dn), and is full again for the new page.
;
;   $0A (LF)        — the row it leaves is checked: row_dn has counted
;                     it, so the last row is rows_left $FF.
;   < $20 (other)   — no check.
;   ≥ $20 printable — the row it lands on (after a pending wrap) is
;                     checked: the last row is rows_left 0.
;
; A and Y kept, X changed.
; ------------------------------------------------------------
pager_chk:
        ldx     #$FF                      ; LF: the row it leaves
        cmp     #$0A
        beq     :+
        ldx     #0                        ; a character: the row it is on
        cmp     #$20
        bcc     @rts                      ; other control: C=0
:       cpx     more_rows_left
        clc
        bne     @rts
        pha                               ; the last row: a new page, its
        txa                               ; rows less the prompt's, less
        adc     more_height               ; the one an LF goes on to
        sta     more_rows_left
        pla
        sec
@rts:   rts

; ------------------------------------------------------------
; pager_arm — call at LIST entry. Validates the pager-enable
; gates; on success takes the height read at start-up (tty_height),
; less a row for the prompt, as more_height and the row budget; a
; more_height that is not 0 turns the pager on (out_col, print.s).
;
; Gates:
;   - direct mode only (CURLIN is 65535). LIST from inside a
;     running program keeps upstream's straight-through behavior.
;   - out_fd == tty_fd (not SAVE or LIST to a file: no --More--
;     bytes should land in saved files).
;   - a terminal height (init.s: 255 when it has none).
;
; Preserves nothing; called once per LIST.
; ------------------------------------------------------------
pager_arm:
        stz     more_height               ; default = disarmed
        jsr     ev_typed                  ; (events.s)
        bne     @ret
        jsr     o6_isterm                 ; (console.s)
        bne     @ret
        lda     tty_height
        cmp     #255                      ; no height
        beq     @ret
        dec     a                         ; one row for the prompt
        sta     more_height               ; the pager is on
        sta     more_rows_left
@ret:   rts
