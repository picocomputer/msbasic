; ----------------------------------------------------------------------------
; THE TICK, both dialects: the RIA's VSYNC interrupt, 60 a
; second (api.rst, IRQ; ria.rst, Registers: RIA_IRQ, bit 7 VSYNC, bit 6
; SIGINT). No VIA timer and no OS call in it. It serves ON VSYNC and ON
; KEY (events.s has their GOSUBs, as for ON TIMER) and keeps the Ctrl-C
; that reading RIA_IRQ clears.
;
; Reading RIA_IRQ ends the request and clears both bits, so the tick
; keeps SIGINT in irq_flags (ram.s) and BASIC's Ctrl-C check reads it
; there (sig_get). SIGINT is enabled too, so a Ctrl-C reaches irq_flags
; at once, and still does with no VGA, when VSYNC never comes.
;
; Frames are counted from the RIA's frame counter (RIA_VSYNC), not from
; interrupts: on the Pico one frame may interrupt twice, its number
; guessed and then put right (rp6502 host/pico/ria/sys/vga.c), so each
; tick takes the frames the counter moved since the last (vs_last), and
; one that finds it unmoved does nothing more. While VSYNC is on it
; counts ON VSYNC's frames down by those (vs_left) and sets IRQ_VSYNC
; when they run out, then starts again from n, so nothing drifts.
; When SCREEN has a page to show (g_flip, gfx.s), it writes that page's
; address into the bitmap's configuration, between frames, so the
; picture does not tear. While KEY is on, it reads the RIA's key map
; (XR_KEYBOARD, defines.s) and compares it with its copy (kb_copy): a key
; that went down, even while another is held, sets IRQ_KEY. The compare
; is here, not between statements, so it costs once a frame, not once a
; statement, and a key held down only while a long statement runs
; (INPUT, a sort) is still seen. ev_latch (between statements) makes
; those bits the events' EV_REQ. While the sound is read (snd_on,
; sound.s), it calls the sound code's SND_TICK (snd.s) each frame, with
; portal 1 kept. A Ctrl-C is kept twice: for BASIC (IRQ_SIGINT), and for
; the sound (IRQ_SNDC), which BASIC's check doesn't clear.
;
; Its cycles (65C02), counted: about 100 a frame with neither KEY nor a
; page to show; about 700 with KEY on and no key changed; about 780 at
; most with that, a page shown and ON VSYNC's GOSUB due; each byte of
; the key map that changed (8 keys; a USB keyboard changes a few at
; once) adds about 42. At 100 kHz a frame is about 1,666 (ria.rst,
; PHI2). With the sound read, measured in the emulator with the VIA's
; T2 (sound batch 3, stage 9; SND_TICK again since it plays only the
; channels in use): about 210 a frame with nothing playing (SND_TICK's
; 40 and portal 1 kept); with music, SND_TICK's own: about 710 a frame
; with one part and no note starting, 2,370 with nine, about 11,500
; when nine notes start at once, 15,400 when each of them loads a new
; instrument, and about 21,600 at worst seen (nine parts of L64 at
; T255 under nine such effects, a note started on every channel each
; frame). That is 16% of a frame at 8 MHz; under about 1.3 MHz such a
; frame outlasts a frame, and the notes that fall behind are not heard.
;
; Portal 1's ADDR and STEP are kept round its use and put back, as the
; RIA manual says a handler must (ria.rst, XRAM Portals), so BASIC's own
; users of portal 1, which a tick may interrupt (the pager; the
; messages, the maths' tables and the overlays in XRAM; PCOPY; the
; sound's statements), are undisturbed. They, and A, X and Y, are kept
; on the stack: at most 9 bytes under SP with the CPU's own 3, wherever
; SP is, and 16 with the call of SND_TICK and its own (snd.s: two JSR
; levels and en_tlw's one push; measured, sound batch 3, stage 9). No
; BASIC code reads below SP (checked over every TXS when this was
; written), and CHKMEM keeps SPACE_FOR_GOSUB (32) bytes free, so those
; bytes harm nothing.
;
; It lives in HEADER, below the interpreter, as events.s does.
; ----------------------------------------------------------------------------

.segment "HEADER"

; The tick's way out (here, so that the early exits reach it).
irq_out:
        ply
        plx
        pla
        rti

irq:
        pha
        phx
        phy
        lda     RIA_IRQ         ; what happened; the read clears it
        tay
        and     #IRQ_SIGINT
        tsb     irq_flags       ; a Ctrl-C, kept for sig_get
        lsr     a               ; and for the sound (IRQ_SNDC)
        tsb     irq_flags
        tya
        bpl     irq_out         ; no VSYNC: Ctrl-C alone
        lda     RIA_VSYNC       ; the frames since the last tick, by the
        tax                     ; counter
        sec
        sbc     vs_last
        beq     irq_out         ; none: no new frame
        stx     vs_last
        sta     irq_t
        lda     ev_state+EV_VSYNC
        lsr     a               ; C: VSYNC on (or stopped)
        bcc     @dev
        lda     vs_left
        ora     vs_left+1
        beq     @dev            ; idle: no ON VSYNC
        lda     vs_left         ; (C=1)
        sbc     irq_t
        sta     vs_left
        lda     vs_left+1
        sbc     #0
        sta     vs_left+1
        bmi     :+              ; run out (or past, frames missed)
        ora     vs_left
        bne     @dev
:       lda     vs_n            ; n more frames from now
        sta     vs_left
        lda     vs_n+1
        sta     vs_left+1
        lda     #IRQ_VSYNC
        tsb     irq_flags
@dev:   lda     g_flip          ; through portal 1: a page to show, the
        ora     snd_on          ; sound read, or KEY on (or stopped)
        bne     :+
        lda     ev_state+EV_KEY
        lsr     a
        bcc     irq_out
:       lda     RIA_ADDR1       ; portal 1, kept
        pha
        lda     RIA_ADDR1+1
        pha
        lda     RIA_STEP1
        pha
        lda     #1
        sta     RIA_STEP1
        lda     #>XR_CFG        ; (the key map's page too)
        sta     RIA_ADDR1+1
        lda     g_flip          ; the page SCREEN shows (gfx.s): its
        beq     @keys           ; address into the bitmap's configuration
        lda     #<(XR_CFG + 10) ; (xram_data_ptr), between frames
        sta     RIA_ADDR1
        lda     g_fv
        sta     RIA_RW1
        lda     g_fv+1
        sta     RIA_RW1
        stz     g_flip
@keys:  lda     ev_state+EV_KEY
        lsr     a               ; C: KEY on (or stopped)
        bcc     @snd
        lda     #<XR_KEYBOARD
        sta     RIA_ADDR1
        ldx     #<-32           ; (to 0: kb_copy-$E0,x is byte X+32)
        lda     RIA_RW1         ; byte 0: its four low bits are no key
        ora     #$0F            ; (no key down, the locks): always set,
        bra     @in             ; so they never go down
@key:   lda     RIA_RW1
@in:    cmp     kb_copy-$E0,x
        bne     @chg            ; (the rare case, out of the loop)
@nx:    inx
        bne     @key
        stz     kb_prime        ; (KEY ON's copy is made)
@snd:   lda     snd_on          ; the sound code's frame (snd.s)
        beq     @back
        jsr     SND_TICK
@back:  pla                     ; portal 1 back
        sta     RIA_STEP1
        pla
        sta     RIA_ADDR1+1
        pla
        sta     RIA_ADDR1
        ply                     ; (irq_out is out of reach)
        plx
        pla
        rti
@chg:   tay                     ; a byte that changed: the keys in it
        ora     kb_copy-$E0,x   ; that went down, (new | old) ^ old, set
        eor     kb_copy-$E0,x   ; IRQ_KEY, but not in KEY ON's copy
        beq     :+              ; (kb_prime). No scratch byte: irq_t
        lda     kb_prime        ; holds the frames, for SND_TICK
        bne     :+
        lda     #IRQ_KEY
        tsb     irq_flags
:       tya
        sta     kb_copy-$E0,x
        bra     @nx
.assert >XR_KEYBOARD = >(XR_CFG + 11), error, "the tick: the key map and the shown page's address in one page"

; sig_get — V=1: a Ctrl-C came since the last look, and the latch is
; cleared (only once it is seen set: the tick only sets it). A, X, Y and
; C kept; N and Z changed.
sig_get:
        bit     irq_flags
        bvc     :+
        pha
        lda     #IRQ_SIGINT
        trb     irq_flags
        pla
:       rts

; ev_latch — ev_hook's (events.s): what the tick saw becomes the event's
; EV_REQ, while the event is on and a program line runs, as tm_tick's
; TIMER; in a typed line, or with the event off, it is forgotten. But
; PLAY's is always kept: in a typed line, its GOSUB runs after CONT
; (ev_hook holds every EV_REQ while a typed line runs); with PLAY off,
; PLAY ON runs it (basic-g.rst, ON PLAY). The sound's tick sets it only
; while PLAY is on or stopped (snd.s en_trap), and ev_init forgets it.
; TIMER's bit is never set. A, X changed.
ev_latch:
        ldx     #EV_N-1         ; KEY, VSYNC, TIMER, then PLAY
        lda     #1 << (EV_N-1)  ; its bit in irq_flags
@ev:    pha
        trb     irq_flags       ; Z=1: not seen
        beq     @next
        txa                     ; PLAY's (index 0): kept
        beq     @req
        lda     ev_state,x
        lsr     a               ; C: on
        bcc     @next
        jsr     ev_typed        ; (X kept)
        beq     @next           ; a typed line
@req:   lda     #EV_REQ
        ora     ev_state,x
        sta     ev_state,x
@next:  pla
        lsr     a
        dex
        bpl     @ev
        rts
.assert EV_PLAY = 0, error, "ev_latch: PLAY is index 0"

; ev_start — event Y goes on (events.s, its ON): TIMER's count starts
; again (tm_start), and VSYNC's; KEY's next tick only copies the key
; map, if KEY was off, so a key held then is not one that went down.
; PLAY's has nothing to start: an IRQ_PLAY the tick set stays, so a
; trap that came due is not lost. Y kept.
ev_start:
        cpy     #EV_VSYNC
        beq     vs_start
        bcs     @key
        tya                     ; EV_PLAY (0)
        beq     @rts
        phy
        jsr     tm_start
        ply
        rts
@key:   lda     ev_state+EV_KEY
        lsr     a               ; C: on already: the copy is current
        bcs     :+
        lda     #IRQ_KEY        ; a key seen before is forgotten
        trb     irq_flags
        sta     kb_prime        ; (IRQ_KEY: not 0)
:
@rts:   rts
.assert EV_PLAY < EV_TIMER .and EV_TIMER < EV_VSYNC .and EV_VSYNC < EV_KEY, error, "ev_start: the events' order"

; ----------------------------------------------------------------------------
; ON VSYNC[(n)] GOSUB line (ON, flow2.s, with TXTPTR at the $FF): the
; subroutine every n frames, n 1 to 32767, 1 when none is given; 0 or
; negative is Illegal function call, more than 32767 Overflow. A line of
; 0 is no subroutine, and a missing line is Undefined line number, with
; nothing changed, as ON TIMER's. The count starts again; on, off or
; stopped stays as it was.
; ON PLAY(n) GOSUB line the same, but n must be given (none is a Syntax
; error), and anything outside 1 to 32767 is Illegal function call
; (basic-g.rst, ON PLAY). n goes to pl_n, which is just under vs_n
; (ram.s), so both are pl_n,x with X the event. Nothing is counted
; here: the sound's tick compares the music left with n.
; ----------------------------------------------------------------------------
; ON_VSYNC is entered with A the function token after ON: any other but
; VSYNC and PLAY starts an expression (flow2.s ON_EXPR).
ON_VSYNC:
        ldx     #EV_PLAY
        cmp     #TOKEN_PLAY
        beq     :+
        ldx     #EV_VSYNC
        cmp     #TOKEN_VSYNC
        jne     ON_EXPR
:       phx                     ; the event
        jsr     CHRGET          ; the VSYNC or PLAY token
        jsr     CHRGET          ; "(" or GOSUB (CHRGET keeps X)
        cpx     #EV_PLAY
        beq     @par            ; PLAY: "(" or a Syntax error (CHKOPN)
        ldx     #1              ; n: 1 when none is given
        ldy     #0
        cmp     #'('
        bne     @n
@par:   jsr     PARCHK
        jsr     CHKNUM
        jsr     FITINT          ; (array.s) C=1: out of range
        bcs     @big
        ldx     FAC_LAST
        ldy     FAC_LAST-1
        bmi     @fc             ; negative
        bne     @n
        txa
        bne     @n
@fc:    jmp     IQERR           ; 0 or negative
@big:   pla                     ; VSYNC: Overflow, as MKINT's; PLAY:
        beq     @fc             ; Illegal function call
        jmp     o3_iovf
@n:     phx
        phy
        jsr     ev_gosub
        pha                     ; the stack: the line's low byte, n's
        tsx                     ; high, n's low, the event
        lda     STACK+4,x
        tax
        pla
        sta     ev_lo,x
        tya
        sta     ev_hi,x
        pla
        sei                     ; (the sound's tick reads PLAY's n:
        sta     pl_n+1,x        ; never half written, snd.s en_trap)
        pla
        sta     pl_n,x
        cli
        pla                     ; the event: PLAY's ends here
        beq     vs_rts
                                ; on into vs_start
.assert vs_n - pl_n = EV_VSYNC .and EV_PLAY = 0, error, "ON PLAY, ON VSYNC: pl_n,x and vs_n,x"

; vs_start — VSYNC's count starts again: n frames from now (none before
; any ON VSYNC: vs_left 0, idle). Y kept.
vs_start:
        sei                     ; (the tick counts vs_left down)
        lda     vs_n
        sta     vs_left
        lda     vs_n+1
        sta     vs_left+1
        lda     #IRQ_VSYNC
        trb     irq_flags
        cli
vs_rts: rts

; ----------------------------------------------------------------------------
; ON KEY GOSUB line (ON, flow2.s, with TXTPTR at the KEY token): one trap
; for any key that goes down. ON KEY(n) is a Syntax error, so a GW-BASIC
; program shows where it needs porting. KEY ON / OFF / STOP (KEY_STMT)
; as TIMER's (events.s ev_word).
; ----------------------------------------------------------------------------
ON_KEY:
        jsr     CHRGET          ; GOSUB
        jsr     ev_gosub
        sta     ev_lo+EV_KEY
        sty     ev_hi+EV_KEY
        rts

KEY_STMT:
        ldy     #EV_KEY
        jmp     ev_word

; ev_gosub — "GOSUB line" at TXTPTR (ON TIMER, ON VSYNC, ON KEY): A, Y =
; the line's address less 1, as ev_lo and ev_hi keep it; Y 0 for line
; 0, no subroutine. A missing line is Undefined line number.
ev_gosub:
        lda     #TOKEN_GOSUB
        jsr     SYNCHR
        sbc     #PTRCON         ; LINCON or PTRCON, as GOTO's (C=1: no
        cmp     #2              ; digit)
        jcs     SYNERR
        jsr     linget_con
        jmp     lc_line0        ; (misc1.s; GOSUB 0: no subroutine)

; ----------------------------------------------------------------------------
; VSYNC: the RIA's frame counter, 0 to 255 (ria.rst, Registers).
; INKEY(n): true (-1) while HID key n is down (ria.rst, Keyboard), n 0 to
; 255; INKEY(0) is the RIA's "no key down" bit. UNARY jumps to each with
; A the character after the name.
; ----------------------------------------------------------------------------
VSYNC_FN:
        ldy     RIA_VSYNC
        jmp     SNGFLT

INKEYN_FN:
        jsr     PARCHK
        jsr     CONINT          ; X = n
        txa
        lsr     a
        lsr     a
        lsr     a
        ora     #<XR_KEYBOARD   ; (its byte: on a multiple of 32)
        sta     RIA_ADDR0       ; portal 0, as PEEK's (poke.s)
        lda     #>XR_KEYBOARD
        sta     RIA_ADDR0+1
        txa
        and     #7
        tax
        lda     #0
        sec
:       rol     a               ; its bit
        dex
        bpl     :-
        and     RIA_RW0
        beq     :+
        lda     #$FF
:       tay
        jmp     GIVINT          ; -1 or 0

; ----------------------------------------------------------------------------
; kb_map — the RIA's key map at XRAM X (low) and A (high), or none with
; $FFFF (xreg $0:0:00, ria.rst; api.rst XREG: the device, the channel
; and the register, then the value, high byte first). A refusal is
; ignored: INKEY(n) then reads keys up.
; g_shut — before a dialect switch (dialect.s): no tick, and no key map,
; so the next dialect finds the RIA as a program starts with it.
; ----------------------------------------------------------------------------
g_shut:
        stz     RIA_IRQ         ; no interrupt enabled
        sei
        lda     #$FF
        tax
kb_map:
        stz     RIA_XSTACK      ; the RIA
        stz     RIA_XSTACK      ; channel 0
        stz     RIA_XSTACK      ; KEYBOARD
        sta     RIA_XSTACK
        stx     RIA_XSTACK
        lda     #RIA_OP_XREG
        jmp     o6_call
