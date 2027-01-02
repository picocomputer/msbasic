.segment EXTRA

; ------------------------------------------------------------
; more_prompt — "--More--" on the terminal, then a key, whole as INKEY$
; reads it (console.asm ink_key), so an arrow leaves nothing behind it. q,
; Q and Ctrl-C are a Break; a LF is passed by, for a CR LF; any other
; goes on. The prompt is erased either way, with BS×8 SP×8 BS×8.
; A Ctrl-C is its latch (sig_get, tick.asm), never its $03: a Break on
; the byte would leave the latch for the Ok prompt's read, which ends
; its line with ^C shown (console.asm).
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

@wait_first:
        jsr     tm_tick                   ; ON TIMER keeps counting
        jsr     sig_get                   ; V: SIGINT latched while
        bvs     @break                    ; scrolling: a Break (tick.asm)
        jsr     ink_key
        lda     FOUTBUF                   ; its first byte: 0, none yet
        beq     @wait_first
        cmp     #$0A
        beq     @wait_first
        cmp     #$03                      ; a Ctrl-C's byte, read before the
        beq     @wait_first               ; tick latched it: the latch is
                                          ; the Break, and is not left set
        ora     #$20                      ; q or Q
        cmp     #'q'
        beq     @break
        jsr     @erase
        ply
        pla                               ; restore caller's byte
        rts

@break: jsr     @erase                    ; the prompt goes, then the Break,
        stz     POSX                      ; on the prompt's row: out_col
                                          ; counted a byte that never went
        jsr     tty_flush                 ; a Ctrl-C's $03, when its latch
        jmp     break_to_stop             ; was seen first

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
        rts

more_prompt_str: .byte "--MORE--", 0

; ------------------------------------------------------------
; pager_chk — out_col's (print.asm), while the LIST pager is on
; (more_height not 0): C=1 when the byte A would land on an overflow
; row: the caller prints what comes before it, then more_prompt.
; more_rows_left counts the rows left on the page down, as the cursor
; goes down them (print.asm row_dn), and is full again for the new page.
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
        inx                               ; 0, a character: the row it is on
        cmp     #$20
        bcc     @rts                      ; other control: C=0
:       cpx     more_rows_left: #$FF      ; self-modified: more_rows_left,
        clc                               ; the rows left on the page
        bne     @rts
        pha                               ; the last row: a new page, its
        txa                               ; rows less the prompt's, less
        adc     more_height               ; the one an LF goes on to
        sta     more_rows_left
        pla
        sec
@rts:   rts

; pager_arm, which arms the pager at LIST's and FILES's start, is the
; macro PAGER_ARM (macros.asm): those statements are overlays
; (overlay.asm), and each group holds its own copy.
