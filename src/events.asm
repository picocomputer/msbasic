; ----------------------------------------------------------------------------
; EVENT TRAPPING, both dialects: ON event GOSUB
; line and event ON / OFF / STOP, checked before each statement, as
; GW-BASIC 3.23's traps (BIMISC.ASM 344-541, GOTRP; GWSTS.ASM 935-1290;
; GWMAIN.ASM 1670-1676 NEWSTT, 2154-2180 RETURN). The events are PLAY,
; TIMER, VSYNC, KEYBOARD, GAMEPAD and TABLET (tick.asm); the table (ram.asm) has a state byte and
; a line for each of EV_N events, and the code loops over it (here, and
; region.asm's stack walk).
;
; The state bits (defines.asm), as GW-BASIC's:
;   EV_ON    on: the event is watched (ON; STOP keeps the bit)
;   EV_STOP  stopped: an event is remembered, not run (STOP, and while
;            its own subroutine runs, until that GOSUB's RETURN)
;   EV_REQ   it happened, and its subroutine has not run yet
; event ON keeps a remembered event and ends a stop; OFF forgets
; everything, but PLAY's remembered event; STOP adds the stop. An event
; is remembered only while on, and only while a program line runs (none
; in a typed line), but for PLAY's, which is remembered while off and in
; a typed line too (ev_latch, tick.asm): the sound's tick sees it come due
; only while PLAY is on or stopped (snd.asm en_trap). It runs as
; a GOSUB before the next statement, when it is on, not stopped and has
; a line, unless an ON ERROR handler is running or the statement is in a
; typed line; then it waits. Its GOSUB stops it until the RETURN, which
; ends the stop if the event is still on (so a STOP in the subroutine
; lasts only to its RETURN, as in GW-BASIC).
; CLEARC (RUN, CLEAR, NEW, LOAD, a line typed, ...) turns every event
; off and forgets its line (GW-BASIC's INITRP); a reset ends BASIC.
; CONT keeps them.
;
; The check costs nothing while no event is on: NEWSTT calls ISCNTC
; through ev_jsr (flow1.asm; and only after a Ctrl-C: nst_cc, console.asm),
; and ev_patch points that call at ev_hook only
; while an event is on. Self-modifying: every change of state ends in
; ev_patch, and ev_init (CLEARC) patches again.
;
; It lives in HEADER, below the interpreter: the image is placed by its
; top, so code added low moves none of the busy code above it.
; ----------------------------------------------------------------------------

.segment HEADER

.assert EV_N == 6 and EV_FRAME == 1, "events.asm: six events, frames 1 to 6"
.assert IRQ_PLAY == $01 and IRQ_VSYNC == $04 and IRQ_SIGINT == $40, "irq_flags: RMB0, RMB2 and SMB2, RMB6"

; ev_init — every event off, with no line and no ON TIMER, ON PLAY
; not armed (pl_arm) and a trap of it the tick saw forgotten (ev_latch
; keeps PLAY's even while it is off); NEWSTT back to ISCNTC. The
; tablet's cursor and status are the arrow and SHARED again, and its
; wheel and pan count from now (tick.asm tb_init).
ev_init:
        jsr     tb_init
        stz     scr_cv          ; the program's cursor: the terminal's
        stz     scr_cs          ; own (screen.asm scr_edit)
        ldx     #ev_end-ev_state-1
:       stz     ev_state,x
        dex
        bpl     :-
        stz     vs_left+1       ; (zero page: ON VSYNC's count, idle;
        stz     vs_left         ; the high byte first, as the loop did)
        rmb0    irq_flags       ; IRQ_PLAY (after pl_arm: the tick sets
                                ; it no more)
                                ; on into ev_patch
; ev_patch — NEWSTT calls ev_hook while some event is on, else nst_cc
; (console.asm), ISCNTC, which ends its own call till a Ctrl-C comes: so
; the opcode is JSR here, always. A, X, Y changed.
ev_patch:
        ldx     #EV_N-1
        lda     #0
:       ora     ev_state,x
        dex
        bpl     :-
        ldx     #<nst_cc
        ldy     #>nst_cc
        lsr     a               ; C: EV_ON (bit 0) in some event
        bcc     :+
        ldx     #<ev_hook
        ldy     #>ev_hook
:       stx     ev_jsr+1
        sty     ev_jsr+2
        lda     #$20            ; JSR
        sta     ev_jsr
        rts

; ev_hook — NEWSTT's call before each statement while an event is on
; (SAVTXT and SAVSTK already set). The timer is counted (tm_tick), and
; what the tick saw is taken (ev_latch, tick.asm); then an
; event runs if it may (GW-BASIC's GOTRP): TABLET's first, then
; GAMEPAD's, KEYBOARD's, VSYNC's, TIMER's, then PLAY's. Ends in ISCNTC.
ev_hook:
        jsr     tm_tick
        jsr     ev_latch
        bbs7    ONEFLG,@none    ; an ON ERROR handler runs: wait
        jsr     ev_typed
        beq     @none           ; a typed line: wait
        ldy     #EV_N-1
@find:  lda     ev_state,y
        cmp     #EV_ON|EV_REQ   ; on, happened, not stopped
        bne     @next
        lda     ev_hi,y
        bne     @gosub
@next:  dey
        bpl     @find
@none:  jmp     ISCNTC

; The event's GOSUB, as GOSUB makes it, with its own token: the return
; that NEWSTT2's call pushes (NEWSTT_RET), TXTPTR (at this statement's
; ":" or line end), CURLIN, then the frame token. RETURN (flow2.asm) puts
; TXTPTR and CURLIN back, so this statement runs next.
@gosub: CHKMEM  3               ; room for it, as GOSUB's (an error is
                                ; this statement's, before any change)
        lda     #EV_REQ|EV_STOP ; happened -> stopped (GW-BASIC's FRETRP,
        eor     ev_state,y
        sta     ev_state,y
        pla                     ; NEWSTT's call
        pla
        lda     #>NEWSTT_RET
        pha
        lda     #<NEWSTT_RET
        pha
        lda     TXTPG           ; TXTPTR's 64 KB place
        pha
        lda     TXTPTR
        pha
        lda     CURLIN+1
        pha
        lda     CURLIN
        pha
        iny                     ; EV_FRAME (1) plus the event
        phy
        ldx     ev_lo-1,y
        lda     ev_hi-1,y
        tay
        txa
        jmp     run_at          ; (program.asm)

; ev_typed — Z=1: CURLIN is 65535, a typed line. A changed; C, X and Y
; kept.
ev_typed:
        lda     CURLIN
        and     CURLIN+1
        inc     a
        rts

; ev_ret — RETURN (flow2.asm) found a frame that is not a GOSUB's, token A,
; X its place for RETURN's TXS (kept; called before the TXS, so its call
; writes below the frames): an event's GOSUB ends its event's stop if the
; event is still on (GW-BASIC's RSTTRP); anything else is RETURN without
; GOSUB, and so is the stack's top, where the walk gives A = $FF
; (memory.asm GTFORPNT), whatever $0200 holds. Y kept.
ev_ret:
        dec     a               ; the event: token less EV_FRAME (1)
        cmp     #EV_N
        bcs     @none
        phy
        tay
        lda     ev_state,y
        lsr     a               ; C: on
        bcc     :+
        rol     a
        and     #<~EV_STOP
        sta     ev_state,y
:       ply
        rts
@none:  ldx     #ERR_NOGOSUB
        jmp     ERROR

; ----------------------------------------------------------------------------
; TIMER ON / OFF / STOP. MIDSTMT (string.asm) comes here with TXTPTR at the
; $FF and A the token after it; any token but TIMER, PLAY and VSYNC to
; TABLET is a Syntax error. Nothing may follow (GW-BASIC's EOSCH1).
; PLAY ON / OFF / STOP the same; PLAY with anything else after it is the
; PLAY statement (sound.asm PLAY_STMT), entered with TXTPTR at what follows.
; TIMER ON starts the count again, as GW-BASIC 3.23's (measured: the
; event comes n after it, whatever ran before); STOP lets it go on.
; VSYNC, KEYBOARD, GAMEPAD and TABLET ON / OFF / STOP the same, their
; event the token's place after VSYNC's. VSYNC ON starts its count again
; too; a device's ON forgets what it did while it was off (tick.asm
; ev_start). TABLET( is TABLET(n)=v (tick.asm tb_set).
; ----------------------------------------------------------------------------
TIMER_STMT:
        sec                     ; VSYNC to TABLET: the event, in the
        sbc     #TOKEN_VSYNC    ; tokens' order (tick.asm ON_VSYNC)
        cmp     #EV_N-EV_VSYNC
        bcs     :+
        adc     #EV_VSYNC
        tay
        bra     @word
:       ldy     #EV_TIMER
        cmp     #<(TOKEN_TIMER-TOKEN_VSYNC)
        beq     @word
        ldy     #EV_PLAY
        cmp     #<(TOKEN_PLAY-TOKEN_VSYNC)
        bne     ev_syn
@word:  jsr     CHRGET          ; the function's token
        jsr     CHRGET          ; ON, OFF or STOP
        cpy     #EV_TABLET
        bne     :+
        cmp     #'('
        jeq     tb_set
:       cpy     #EV_PLAY
        bne     ev_word
        cmp     #TOKEN_ON       ; PLAY: one of the three words, else its
        beq     ev_word         ; statement
        cmp     #TOKEN_OFF
        beq     ev_word
        cmp     #TOKEN_STOP
        beq     ev_word
        jmp     PLAY_STMT
ev_syn: jmp     SYNERR
ev_word:
        tax
        jsr     CHRGET
        bne     ev_syn
        cpx     #TOKEN_STOP
        beq     @stop
        cpx     #TOKEN_OFF
        beq     @off
        cpx     #TOKEN_ON
        bne     ev_syn
        jsr     ev_start        ; (tick.asm; Y kept)
        lda     #EV_REQ         ; ON: a remembered event stays, a stop
        and     ev_state,y      ; goes (GW-BASIC's ONTRP)
        ora     #EV_ON
        bra     @set
@stop:  lda     #EV_STOP        ; (GW-BASIC's STPTRP: on or not)
        ora     ev_state,y
        bra     @set
@off:   lda     #0              ; OFF: all forgotten, but a PLAY trap
        cpy     #EV_PLAY        ; waiting to run, which PLAY ON runs
        bne     @set            ; (basic.rst, ON PLAY)
        lda     #EV_REQ
        and     ev_state,y
@set:   sta     ev_state,y
        jmp     ev_patch

; ----------------------------------------------------------------------------
; ON TIMER(n) GOSUB line (ON, flow2.asm, with TXTPTR at the $FF). n in
; seconds, fractions too, more than 0 and at most 86400 (GW-BASIC's
; most; it takes no fraction, and nothing under 1). n is made whole
; milliseconds (rounded; under half of one is Illegal function call)
; and counted down to the millisecond (tm_tick), so
; the first event comes n after the count starts and the rest n apart,
; as GW-BASIC's. A line of 0 is no subroutine: the event is remembered
; but nothing runs, as in GW-BASIC. A missing line is Undefined line
; number, and then nothing has changed. The count starts again (as
; GW-BASIC 3.23's); on, off or stopped stays as it was.
; ----------------------------------------------------------------------------
ON_TIMER:
        jsr     CHRGET          ; the TIMER token
        jsr     CHRGET          ; "("
        jsr     par_sng         ; a single (eval.asm)
        bbs7    FACSIGN,@fc
        lda     #<tm_max
        ldy     #>tm_max
        jsr     FCOMP           ; A = 1: 86400 < n
        dec     a
        beq     @fc
        lda     #<tm_1000
        ldy     #>tm_1000
        jsr     LOAD_ARG_FROM_YA
        jsr     fp_sng
        jsr     FMULTT          ; n * 1000, under 2^27
        lda     FAC
        cmp     #$80
        bcs     :+              ; a half or more
@fc:    jmp     IQERR
:       scr_take SC_ONTM, fs_num, 5
        lda     FAC+1           ; the mantissa, in fs_num's top 3 bytes
        sta     fs_num+4        ; of 5 (FILES's, idle in a statement)
        lda     FAC+2
        sta     fs_num+3
        lda     FAC+3
        sta     fs_num+2
        stz     fs_num+1
        stz     fs_num
        lda     #$A8            ; shifted right till only the whole
        sec                     ; part is left: 13 to 40 places,
        sbc     FAC             ; rounded (file.asm)
        tax
        jsr     fs_shr
        jsr     ev_gosub        ; (tick.asm)
        ldx     #EV_TIMER
        jsr     ev_line
        ldx     #3              ; n in ms, low byte first
:       lda     fs_num,x
        sta     tm_n,x
        dex
        bpl     :-
        scr_drop SC_ONTM, fs_num, 5
        stx     tm_set          ; ($FF: an ON TIMER given)
                                ; on into tm_start: the count starts
; tm_start — the count starts again: n ms from now (none before any ON
; TIMER). tm_left is n-1, so it goes negative when n ms have gone by.
tm_start:
        lda     tm_set          ; ($FF once given: ON_TIMER's stx)
        beq     tm_rts
        ldx     #3              ; tm_left = -1, then + n (tm_addn, which
:       sta     tm_left,x       ; adds it once: n is 1 ms or more)
        dex
        bpl     :-
        ldy     #0              ; the ms clock
        jsr     clk_get
        sta     tm_base
        stx     tm_bhi
        bra     tm_addn
tm_rts: rts

; tm_wait — tm_tick from a loop where BASIC waits and runs no statement
; (wr_wait, and through it INPUT$; a device's read, file.asm fget; PLAY and
; SFX, snd.asm sn_brk; the strings' GC; a typed line, console.asm con_read;
; the prompt, program.asm RESTART), so the count keeps up while it waits: the 16-bit difference
; would wrap after about 65 s without a tick. The event's GOSUB still
; waits for the next statement, as GW-BASIC's (INPUT is not cut off).
; A, X, Y and the flags kept.
tm_wait:
        php
        pha
        phx
        phy
        jsr     tm_tick
        ply
        plx
        pla
        plp
        rts

; tm_tick — while TIMER is on (or stopped) after an ON TIMER: the ms gone
; since the last tick, from the low 16 bits of the ms clock, come off
; tm_left. Only the low two bytes change, but for a borrow, every 65 s.
; When tm_left goes negative the event happened (remembered only in a
; program line, as GW-BASIC's) and n is added back, as often as it takes:
; the next one is due n after this one was, so nothing drifts, and after
; a long stall the event comes once. A, X, Y changed.
tm_tick:
        lda     ev_state[EV_TIMER]
        lsr     a               ; C: on (or stopped)
        bcc     tm_rts
        lda     tm_set
        beq     tm_rts
        ldy     #0              ; A, X: the ms clock's low 16 bits
        jsr     clk_get         ; now (timer.asm)
        tay
        sec
        sbc     tm_base: #0     ; the ms gone, low byte (self-modified:
                                ; tm_base, the ms clock's low 16 bits
        sty     tm_base         ; when last read)
        pha
        txa
        sbc     tm_bhi: #0      ; and high (self-modified: tm_bhi)
        stx     tm_bhi
        eor     #$FF            ; tm_left - d = tm_left + ~d + 1
        tax
        pla
        eor     #$FF
        sec
        adc     tm_left
        sta     tm_left
        txa
        adc     tm_left+1
        sta     tm_left+1
        bcs     @sign           ; no borrow
        lda     tm_left+2
        bne     :+
        dec     tm_left+3
:       dec     tm_left+2
@sign:  bit     tm_left+3
        bpl     tm_rts          ; not due
        jsr     ev_typed
        beq     tm_addn         ; a typed line: nothing remembered
        lda     #EV_REQ
        tsb     ev_state[EV_TIMER]
tm_addn:
        ldx     #0              ; tm_left + n
        ldy     #4
        clc
:       lda     tm_left,x
        adc     tm_n,x
        sta     tm_left,x
        inx
        dey                     ; (keeps C)
        bne     :-
        tax                     ; N: still negative
        bmi     tm_addn
        rts

tm_max:  .byte   $91,$28,$C0,$00 ; 86400, packed
tm_1000: .byte   $8A,$7A,$00,$00 ; 1000, packed
