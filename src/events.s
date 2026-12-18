; ----------------------------------------------------------------------------
; EVENT TRAPPING, both dialects: ON event GOSUB
; line and event ON / OFF / STOP, checked before each statement, as
; GW-BASIC 3.23's traps (BIMISC.ASM 344-541, GOTRP; GWSTS.ASM 935-1290;
; GWMAIN.ASM 1670-1676 NEWSTT, 2154-2180 RETURN). The events are TIMER,
; and in G builds VSYNC and KEY too (tick.s); the table (ram.s) has a
; state byte and a line for each of EV_N events. The builds without G
; have the code for the one event, TIMER; G builds loop over the table
; (here, and region.s's stack walk).
;
; The state bits (defines.s), as GW-BASIC's:
;   EV_ON    on: the event is watched (ON; STOP keeps the bit)
;   EV_STOP  stopped: an event is remembered, not run (STOP, and while
;            its own subroutine runs, until that GOSUB's RETURN)
;   EV_REQ   it happened, and its subroutine has not run yet
; event ON keeps a remembered event and ends a stop; OFF forgets
; everything; STOP adds the stop. An event is remembered only while on,
; and only while a program line runs (none in a typed line). It runs as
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
; through ev_jsr (flow1.s), and ev_patch points that call at ev_hook only
; while an event is on. Self-modifying: every change of state ends in
; ev_patch, and ev_init (CLEARC) patches again.
;
; It lives in HEADER, below the interpreter: the image is placed by its
; top, so code added low moves none of the busy code above it.
; ----------------------------------------------------------------------------

.segment "HEADER"

.if GRAPHICS
.assert EV_N = 3 .and EV_FRAME = 1, error, "events.s: three events, frames 1 to 3"
.else
.assert EV_N = 1 .and EV_TIMER = 0, error, "events.s is written for one event, TIMER"
.endif

; ev_init — every event off, with no line and no ON TIMER; NEWSTT back
; to ISCNTC.
ev_init:
        ldx     #ev_end-ev_state-1
:       stz     ev_state,x
        dex
        bpl     :-
                                ; on into ev_patch
; ev_patch — NEWSTT calls ev_hook while some event is on, else ISCNTC.
ev_patch:
        lda     ev_state
.if GRAPHICS
        ora     ev_state+1
        ora     ev_state+2
.endif
        ldx     #<ISCNTC
        ldy     #>ISCNTC
        lsr     a               ; C: EV_ON (bit 0) in some event
        bcc     :+
        ldx     #<ev_hook
        ldy     #>ev_hook
:       stx     ev_jsr+1
        sty     ev_jsr+2
        rts

; ev_hook — NEWSTT's call before each statement while an event is on
; (SAVTXT and SAVSTK already set). The timer is counted (tm_tick), and
; in G builds what the tick saw is taken (ev_latch, tick.s); then an
; event runs if it may (GW-BASIC's GOTRP): KEY's first, then VSYNC's,
; then TIMER's. Ends in ISCNTC.
ev_hook:
        jsr     tm_tick
.if GRAPHICS
        jsr     ev_latch
.endif
        bit     ONEFLG
        bmi     @none           ; an ON ERROR handler runs: wait
        jsr     ev_typed
        beq     @none           ; a typed line: wait
.if GRAPHICS
        ldy     #EV_N-1
@find:  lda     ev_state,y
        cmp     #EV_ON|EV_REQ   ; on, happened, not stopped
        bne     @next
        lda     ev_hi,y
        bne     @gosub
@next:  dey
        bpl     @find
.else
        lda     ev_state
        cmp     #EV_ON|EV_REQ   ; on, happened, not stopped
        bne     @none
        lda     ev_hi
        bne     @gosub
.endif
@none:  jmp     ISCNTC

; The event's GOSUB, as GOSUB makes it, with its own token: the return
; that NEWSTT2's call pushes (NEWSTT_RET), TXTPTR (at this statement's
; ":" or line end), CURLIN, then EV_FRAME. RETURN (flow2.s) puts
; TXTPTR and CURLIN back, so this statement runs next.
@gosub: lda     #$03            ; room for it, as GOSUB's (an error is
        jsr     CHKMEM          ; this statement's, before any change)
        lda     #EV_REQ|EV_STOP ; happened -> stopped (GW-BASIC's FRETRP,
.if GRAPHICS                    ; STPTRP); event Y (CHKMEM keeps it)
        eor     ev_state,y
        sta     ev_state,y
.else
        eor     ev_state
        sta     ev_state
.endif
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
.if GRAPHICS
        tya                     ; EV_FRAME (1) plus the event
        inc     a
        pha
        ldx     ev_lo,y
        lda     ev_hi,y
        tay
        txa
.else
        lda     #EV_FRAME
        pha
        lda     ev_lo
        ldy     ev_hi
.endif
        jsr     txt_set
        jmp     NEWSTT

; ev_typed — Z=1: CURLIN is 65535, a typed line. A changed; C, X and Y
; kept.
ev_typed:
        lda     CURLIN
        and     CURLIN+1
        inc     a
        rts

; ev_ret — RETURN (flow2.s) found a frame that is not a GOSUB's, token A,
; X its place for RETURN's TXS (kept; called before the TXS, so its call
; writes below the frames): an event's GOSUB ends its event's stop if the
; event is still on (GW-BASIC's RSTTRP); anything else is RETURN without
; GOSUB. Y kept.
ev_ret:
.if GRAPHICS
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
.else
        cmp     #EV_FRAME
        bne     @none
        lda     ev_state
        lsr     a               ; C: on
        bcc     @rts
        rol     a
        and     #<~EV_STOP
        sta     ev_state
@rts:   rts
.endif
@none:  ldx     #ERR_NOGOSUB
        jmp     ERROR

; ----------------------------------------------------------------------------
; TIMER ON / OFF / STOP. MIDSTMT (string.s) comes here with TXTPTR at the
; $FF and A the token after it; any token but TIMER is a Syntax error.
; Nothing may follow (GW-BASIC's EOSCH1).
; TIMER ON starts the count again, as GW-BASIC 3.23's (measured: the
; event comes n after it, whatever ran before); STOP lets it go on.
; G builds: VSYNC ON / OFF / STOP the same, and KEY ON / OFF / STOP
; (tick.s KEY_STMT) comes in at ev_word with A the word after KEY and Y
; the event. VSYNC ON starts its count again too; KEY ON forgets what
; the keys did while KEY was off (tick.s ev_start).
; ----------------------------------------------------------------------------
TIMER_STMT:
.if GRAPHICS
        ldy     #EV_VSYNC
        cmp     #TOKEN_VSYNC
        beq     :+
        ldy     #EV_TIMER
        cmp     #TOKEN_TIMER
        bne     :++             ; (@to_SYNERR's)
:       jsr     CHRGET          ; the TIMER or VSYNC token
        jsr     CHRGET          ; ON, OFF or STOP
ev_word:
.else
        cmp     #TOKEN_TIMER
        bne     @to_SYNERR
        jsr     CHRGET          ; the TIMER token
        jsr     CHRGET          ; ON, OFF or STOP
.endif
        tax
        jsr     CHRGET
        bne     @to_SYNERR
        cpx     #TOKEN_STOP
        beq     @stop
        cpx     #TOKEN_OFF
        beq     @off
        cpx     #TOKEN_ON
        beq     @past_SYNERR
@to_SYNERR:
:
        jmp     SYNERR
@past_SYNERR:
.if GRAPHICS
        jsr     ev_start        ; (tick.s; Y kept)
        lda     #EV_REQ         ; ON: a remembered event stays, a stop
        and     ev_state,y      ; goes (GW-BASIC's ONTRP)
        ora     #EV_ON
        bra     @set
@stop:  lda     #EV_STOP        ; (GW-BASIC's STPTRP: on or not)
        ora     ev_state,y
        .byte   $2C             ; BIT abs: skip the lda
@off:   lda     #0
@set:   sta     ev_state,y
.else
        jsr     tm_start
        lda     #EV_REQ         ; ON: a remembered event stays, a stop
        and     ev_state        ; goes (GW-BASIC's ONTRP)
        ora     #EV_ON
        bra     @set
@stop:  lda     #EV_STOP        ; (GW-BASIC's STPTRP: on or not)
        ora     ev_state
        .byte   $2C             ; BIT abs: skip the lda
@off:   lda     #0
@set:   sta     ev_state
.endif
        jmp     ev_patch

; ----------------------------------------------------------------------------
; ON TIMER(n) GOSUB line (ON, flow2.s, with TXTPTR at the $FF). n in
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
        jsr     par_sng         ; a single (eval.s)
        lda     FACSIGN
        bmi     @fc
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
:       lda     FAC+1           ; the mantissa, in fs_num's top 3 bytes
        sta     fs_num+4        ; of 5 (FILES's, idle in a statement)
        lda     FAC+2
        sta     fs_num+3
        lda     FAC+3
        sta     fs_num+2
        stz     fs_num+1
        stz     fs_num
        lda     #$A8            ; shifted right till only the whole
        sec                     ; part is left: 13 to 40 places,
        sbc     FAC             ; rounded (file.s)
        tax
        jsr     fs_shr
.if GRAPHICS
        jsr     ev_gosub        ; (tick.s)
.else
        lda     #TOKEN_GOSUB
        jsr     SYNCHR
        sbc     #PTRCON         ; LINCON or PTRCON, as GOTO's (C=1:
        cmp     #2              ; no digit)
        bcs     :--
        jsr     linget_con
        jsr     lc_line0        ; (misc1.s; GOSUB 0: no subroutine)
.endif
        sta     ev_lo
        sty     ev_hi
        ldx     #3              ; n in ms, low byte first
:       lda     fs_num,x
        sta     tm_n,x
        dex
        bpl     :-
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
        stx     tm_base+1
        bra     tm_addn
tm_rts: rts

; tm_wait — tm_tick from a loop where BASIC waits and runs no statement
; (con_read's wait for a typed line, wr_wait, dev_break, WAIT, the LIST
; pager), so the count keeps up while it waits: the 16-bit difference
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
        lda     ev_state
        lsr     a               ; C: on (or stopped)
        bcc     tm_rts
        lda     tm_set
        beq     tm_rts
        ldy     #0              ; A, X: the ms clock's low 16 bits
        jsr     clk_get         ; now (timer.s)
        tay
        sec
        sbc     tm_base         ; the ms gone, low byte
        sty     tm_base
        pha
        txa
        sbc     tm_base+1       ; and high
        stx     tm_base+1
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
        tsb     ev_state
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
