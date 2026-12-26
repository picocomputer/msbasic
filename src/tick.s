; ----------------------------------------------------------------------------
; THE TICK, both dialects: the RIA's VSYNC interrupt, 60 a
; second (api.rst, IRQ; ria.rst, Registers: RIA_IRQ, bit 7 VSYNC, bit 6
; SIGINT). No VIA timer and no OS call in it. It serves ON VSYNC, ON
; KEYBOARD, ON GAMEPAD and ON TABLET (events.s has their GOSUBs, as for
; ON TIMER) and keeps the Ctrl-C that reading RIA_IRQ clears.
;
; The tick keeps SIGINT in irq_flags (ram.s) and BASIC's Ctrl-C check
; reads it there (sig_get); NEWSTT's call of that check is patched in
; only then (ev_jsr, flow1.s). SIGINT is enabled too, so a Ctrl-C
; reaches irq_flags
; at once, and still does with no VGA, when VSYNC never comes.
;
; Frames are counted from the RIA's frame counter (RIA_VSYNC), not from
; interrupts: on the Pico one frame may interrupt twice, its number
; guessed and then put right (rp6502 host/pico/ria/sys/vga.c), so each
; tick takes the frames the counter moved since the last (vs_last), and
; one that finds it unmoved does nothing more. It counts ON VSYNC's
; frames down by those (vs_left) and sets IRQ_VSYNC when they run out,
; then starts again from n. While KEYBOARD, GAMEPAD or TABLET is on (or
; stopped), it reads that device (defines.s XR_KEYBOARD, XR_GAMEPAD,
; XR_TABLET) and compares it with its copy (dv_copy): a key, a button or
; a contact that went down, even while another is held, sets the
; device's IRQ_ bit, and so does the tablet's wheel or pan moving. A
; device that is off is not read: it costs nothing. The compare is
; here, not between statements, so it costs once a frame, not once a
; statement, and a key held down only while a long statement runs
; (INPUT, a sort) is still seen. ev_latch (between statements) makes
; those bits the events' EV_REQ. While the sound is read (snd_on,
; sound.s), it calls the sound code's SND_TICK (snd.s) each frame, with
; portal 1 kept. A Ctrl-C is kept for BASIC (IRQ_SIGINT), and
; cuts the sound at once (SND_CUT).
;
; Portal 1's ADDR and STEP are kept round its use and put back, as the
; RIA manual says a handler must (ria.rst, XRAM Portals), so BASIC's own
; users of portal 1, which a tick may interrupt (the pager; the
; messages, the maths' tables and the overlays in XRAM; PCOPY; the
; sound's statements), are undisturbed. They, and A, X and Y, are kept
; on the stack: at most 12 bytes under SP with the CPU's own 3 and a
; device's dv_chg, wherever SP is, and 16 with the call of SND_TICK and
; its own (snd.s: two JSR levels and en_tlw's one push; measured, sound
; batch 3, stage 9). No BASIC code reads below SP (checked over every
; TXS when this was written), and CHKMEM keeps SPACE_FOR_GOSUB (32)
; bytes free, so those bytes harm nothing.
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
        beq     :+
        tsb     irq_flags       ; a Ctrl-C, kept for sig_get: NEWSTT
        lsr     a               ; calls its check again ($20, JSR:
        sta     ev_jsr          ; flow1.s; a one-byte store)
.assert IRQ_SIGINT >> 1 = $20, error, "the tick: IRQ_SIGINT halved is JSR's opcode"
        lda     snd_on          ; and the sound cut at once (snd.s)
        beq     :+
        jsr     SND_CUT
:       tya
        bpl     irq_out         ; no VSYNC: Ctrl-C alone
        lda     RIA_VSYNC       ; the frames since the last tick, by the
        tax                     ; counter
        sec
        sbc     #0              ; self-modified: vs_last, the counter at
vs_last = * - 1                 ; the last tick
        beq     irq_out         ; none: no new frame
        stx     vs_last
        sta     irq_t
        lda     vs_left         ; counted whether VSYNC is on or not:
        ora     vs_left+1       ; off, ev_latch forgets it, and VSYNC
        beq     @dev            ; ON starts the count again (vs_start);
        lda     vs_left         ; 0 is idle: no ON VSYNC
        sec
        sbc     #0              ; self-modified: irq_t, those frames
@irq_t = * - 1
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
@dev:   lda     ev_state+EV_KEYBOARD ; through portal 1: a device on (or
        ora     ev_state+EV_GAMEPAD  ; stopped), a page to show, or the
        ora     ev_state+EV_TABLET   ; sound read
        and     #EV_ON
        ora     g_flip
        ora     snd_on
        beq     irq_out
irq_t = @irq_t                  ; (its name, for snd.s en_adv)
        lda     RIA_ADDR1       ; portal 1, kept
        pha
        lda     RIA_ADDR1+1
        pha
        lda     RIA_STEP1
        pha
        lda     #1
        sta     RIA_STEP1
        lda     #>XR_CFG        ; (the devices' page too)
        sta     RIA_ADDR1+1
        lda     #0              ; self-modified: g_flip. The page SCREEN
g_flip = * - 1                  ; shows (gfx.s): its address into the
        beq     :+              ; bitmap's configuration (xram_data_ptr),
        lda     #<(XR_CFG + 10) ; between frames
        sta     RIA_ADDR1
        lda     #0              ; self-modified: g_fv, that address, low
g_fv = * - 1
        sta     RIA_RW1
        lda     #0              ; and high (g_fvh)
g_fvh = * - 1
        sta     RIA_RW1
        stz     g_flip
:       lda     ev_state+EV_KEYBOARD
        lsr     a               ; C: KEYBOARD on (or stopped)
        bcc     @pads
        lda     #<XR_KEYBOARD
        sta     RIA_ADDR1
        ldx     #0              ; dv_copy's key map
        lda     RIA_RW1         ; byte 0: its four low bits are no key
        ora     #$0F            ; (no key down, the locks): always set,
        bra     @kin            ; so they never go down
@key:   lda     RIA_RW1
@kin:   cmp     dv_copy,x
        beq     :+              ; (the rare case, out of the loop)
        jsr     dv_chg
:       inx
        cpx     #DV_GP
        bne     @key
        lda     #IRQ_KEYBOARD
        jsr     dv_end
@pads:  lda     ev_state+EV_GAMEPAD
        lsr     a               ; C: GAMEPAD on (or stopped)
        bcc     @tab
        ldx     #DV_GP
        lda     #<XR_GAMEPAD    ; each gamepad's first 4 bytes: the d-pad,
@pad:   sta     RIA_ADDR1       ; the sticks' bits, BTN0 and BTN1, masked
        ldy     #0              ; to the buttons (gp_mask)
@pb:    lda     RIA_RW1
        and     gp_mask,y
        cmp     dv_copy,x
        beq     :+
        jsr     dv_chg
:       inx
        iny
        cpy     #4
        bne     @pb
        lda     RIA_ADDR1       ; (C=1: the next gamepad, 10 on)
        adc     #10-4-1
        cpx     #DV_TB
        bne     @pad
        lda     #IRQ_GAMEPAD
        jsr     dv_end
@tab:   lda     ev_state+EV_TABLET
        lsr     a               ; C: TABLET on (or stopped)
        bcc     @snd
        lda     #<(XR_TABLET + 2)
        sta     RIA_ADDR1
        ldx     #DV_TB
@wp:    lda     RIA_RW1         ; the wheel, then the pan: any move
        cmp     dv_copy,x
        beq     :+
        sta     dv_copy,x
        sec                     ; (dv_up not 0)
        ror     dv_up
:       inx
        cpx     #DV_TB + 2
        bne     @wp
        lda     #4              ; then each contact's flags, 4 apart,
        sta     RIA_STEP1       ; the buttons only (a touch is the
@con:   lda     RIA_RW1         ; left): no hover
        and     #$1F
        cmp     dv_copy,x
        beq     :+
        jsr     dv_chg
:       inx
        cpx     #DV_END
        bne     @con
        lda     #1              ; (SND_TICK's step)
        sta     RIA_STEP1
        lda     #IRQ_TABLET
        jsr     dv_end
@snd:   lda     #0              ; self-modified: snd_on. The sound
snd_on = * - 1                  ; code's frame (snd.s)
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
.assert DV_GP = 32, error, "the tick: the key map's copy first, 32 bytes"

; dv_chg — the tick's: A, a device's byte, is not its copy, dv_copy,X:
; the bits that went down, (new | old) ^ old, go into dv_up, and A into
; the copy. X and Y kept.
dv_chg: pha
        ora     dv_copy,x
        eor     dv_copy,x
        tsb     dv_up
        pla
        sta     dv_copy,x
        rts

; dv_end — the tick's, after a device, A its IRQ_ bit: something went
; down (dv_up) sets the bit, unless this tick only made the copy
; (dv_prime: the device just went on). dv_up is cleared. X kept.
dv_end: trb     dv_prime        ; Z=0: primed, only the copy
        bne     :+
        ldy     #0              ; self-modified: dv_up
dv_up = * - 1
        beq     :+
        tsb     irq_flags
:       stz     dv_up
        rts

; The gamepad bytes that trap (ria.rst, Gamepads): the d-pad's four
; directions, no stick, every BTN0 button, and BTN1's seven (L2 and R2
; included).
gp_mask:
        .byte   $0F, $00, $FF, $7F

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
        ldx     #EV_N-1         ; TABLET down to PLAY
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
; again (tm_start), and VSYNC's; a device's next tick only copies it, if
; it was off, so a key or a button held then is not one that went down.
; PLAY's has nothing to start: an IRQ_PLAY the tick set stays, so a
; trap that came due is not lost. Y kept.
ev_start:
        cpy     #EV_VSYNC
        jeq     vs_start
        bcs     @dev
        tya                     ; EV_PLAY (0)
        beq     @rts
        phy
        jsr     tm_start
        ply
        rts
@dev:   lda     ev_state,y
        lsr     a               ; C: on already: the copy is current
        bcs     @rts
        lda     dv_bit-EV_KEYBOARD,y
        trb     irq_flags       ; what it did before is forgotten
        tsb     dv_prime
@rts:   rts
.assert EV_PLAY < EV_TIMER .and EV_TIMER < EV_VSYNC .and EV_VSYNC < EV_KEYBOARD, error, "ev_start: the events' order"
dv_bit: .byte   IRQ_KEYBOARD, IRQ_GAMEPAD, IRQ_TABLET
.assert EV_GAMEPAD = EV_KEYBOARD + 1 .and EV_TABLET = EV_KEYBOARD + 2 .and EV_N = EV_TABLET + 1, error, "dv_bit: the devices' events in order, last"

; ----------------------------------------------------------------------------
; ON VSYNC[(n)] GOSUB line (ON, flow2.s, with TXTPTR at the $FF): the
; subroutine every n frames, n 1 to 32767, 1 when none is given; 0 or
; negative is Illegal function call. A line of
; 0 is no subroutine, and a missing line is Undefined line number, with
; nothing changed, as ON TIMER's. The count starts again; on, off or
; stopped stays as it was.
; ON PLAY(n) GOSUB line the same, but n must be given (none is a Syntax
; error), and anything outside 1 to 32767 is Illegal function call
; (basic-g.rst, ON PLAY). n goes to pl_n, which is just under vs_n
; (ram.s), so both are pl_n,x with X the event. Nothing is counted
; here: the sound's tick compares the music left with n.
; ON KEYBOARD GOSUB line, ON GAMEPAD and ON TABLET: one trap for the
; whole device, no n (no per-key traps). On, off or stopped stays as it
; was. With "(" after the device, it is the device's function, which
; starts ON's expression (ON KEYBOARD(n)+1 GOTO ...).
; ----------------------------------------------------------------------------
; ON_VSYNC is entered with A the function token after ON: any other but
; VSYNC, PLAY, KEYBOARD, GAMEPAD and TABLET starts an expression
; (flow2.s ON_EXPR).
ON_VSYNC:
        ldx     #EV_PLAY
        cmp     #TOKEN_PLAY
        beq     :+
        sec                     ; VSYNC to TABLET: the event, in the
        sbc     #TOKEN_VSYNC    ; tokens' order
        cmp     #EV_N-EV_VSYNC
        bcs     @to_ON_EXPR
        adc     #EV_VSYNC
        tax
        cpx     #EV_KEYBOARD    ; a device with "(" after it is a
        bcc     :+              ; function: ON's expression
        ldy     #1
@sp:    iny
        jsr     txt_pk          ; (X, Y kept)
        cmp     #' '
        beq     @sp
        cmp     #'('
        bne     @past_ON_EXPR
@to_ON_EXPR:
        jmp     ON_EXPR
@past_ON_EXPR:
:       phx                     ; the event
        jsr     CHRGET          ; the function's token
        jsr     CHRGET          ; "(" or GOSUB (CHRGET keeps X)
        cpx     #EV_KEYBOARD
        bcs     @dev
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
@dev:   jsr     ev_gosub        ; a device: its line only
        plx
        sta     ev_lo,x
        tya
        sta     ev_hi,x
        rts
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
.assert TOKEN_KEYBOARD = TOKEN_VSYNC + EV_KEYBOARD - EV_VSYNC .and TOKEN_GAMEPAD = TOKEN_VSYNC + EV_GAMEPAD - EV_VSYNC .and TOKEN_TABLET = TOKEN_VSYNC + EV_TABLET - EV_VSYNC, error, "ON_VSYNC: VSYNC to TABLET, tokens in the events' order"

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

; ev_gosub — "GOSUB line" at TXTPTR (ON TIMER, ON VSYNC and the rest):
; A, Y = the line's address less 1, as ev_lo and ev_hi keep it; Y 0 for
; line 0, no subroutine. A missing line is Undefined line number.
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
; KEYBOARD(n): true (-1) while HID key n is down (ria.rst, Keyboard), n 0
; to 255; KEYBOARD(0) is the RIA's "no key down" bit, 1 to 3 the lock
; lights. UNARY jumps to each with A the character after the name.
; ----------------------------------------------------------------------------
VSYNC_FN:
        ldy     RIA_VSYNC
        jmp     SNGFLT

KEYBOARD_FN:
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
; GAMEPAD(p, o): byte o, 0 to 9, of player p's record, p 1 to 4 (ria.rst,
; Gamepads): o 4 to 7, the sticks, -128 to 127; the rest 0 to 255.
; ----------------------------------------------------------------------------
GAMEPAD_FN:
        jsr     CHKOPN
        jsr     GETBYT          ; X = p
        dex
        cpx     #4
        bcs     dv_fc
        lda     gp_at,x         ; its record's place
        pha
        jsr     COMBYTE         ; X = o, and FAC_LAST
        cpx     #10
        bcs     dv_fc           ; (the error drops the place pushed)
        jsr     CHKCLS          ; (X kept)
        pla
        clc
        adc     FAC_LAST
        sta     RIA_ADDR0
        lda     #>XR_GAMEPAD
        sta     RIA_ADDR0+1
        ldy     RIA_RW0
        lda     #0
        cpx     #4
        bcc     :+
        cpx     #8
        bcc     sx_int          ; a stick: signed
:       jmp     GIVINT

; sx_int — the signed byte Y as an integer (VT_INT).
sx_int: lda     #0
        cpy     #$80
        bcc     :+
        dec     a
:       jmp     GIVINT

dv_fc:  jmp     IQERR

gp_at:  .byte   <XR_GAMEPAD, <XR_GAMEPAD+10, <XR_GAMEPAD+20, <XR_GAMEPAD+30

; ----------------------------------------------------------------------------
; TABLET(c, o), c 0 to 7, a contact (0: the mouse or pen; ria.rst,
; Tablet): o 0, its flags, 0 to 255, from a copy of its 4 bytes made
; now (tb_snap); o 1 and 2, x and y, 0 to 4095, from the copy that
; TABLET(c, 0) made last (whatever c: read without it, they are
; whatever the copy holds).
; TABLET(-1) the cursor and TABLET(-2) the status, as the program last
; set them (TABLET(-1)=v, tb_set; the arrow and SHARED after CLEARC);
; TABLET(-3) the wheel's and TABLET(-4) the pan's change since the last
; read of them, -128 to 127 (CLEARC starts them: tb_init).
; ----------------------------------------------------------------------------
TABLET_FN:
        jsr     CHKOPN
        jsr     FRMNUMT
        jsr     AYINT           ; c: -32768 to 32767, else Overflow
        ldx     FAC_LAST
        lda     FAC_LAST-1
        bmi     @neg
        bne     dv_fc
        cpx     #8
        bcs     dv_fc
        phx                     ; c
        jsr     COMBYTE         ; X = o
        cpx     #3
        bcs     dv_fc
        jsr     CHKCLS          ; (X kept)
        pla
        dex
        bmi     @flags
        lda     tb_rec+3        ; yx_hi
        dex
        bpl     @y
        and     #$0F            ; x: yx_hi's low 4 bits, x_lo
        ldy     tb_rec+2
        jmp     GIVINT
@y:     lsr     a               ; y: yx_hi's high 4 bits, y_lo
        lsr     a
        lsr     a
        lsr     a
        ldy     tb_rec+1
        jmp     GIVINT
@flags: asl     a               ; contact c's 4 bytes, from 4 + 4c
        asl     a
        adc     #<(XR_TABLET+4)
        jsr     tb_snap
        ldy     tb_rec
        jmp     SNGFLT
@neg:   inc     a               ; -1 to -4: X $FF to $FC
        bne     dv_fc
        cpx     #$FC
        bcc     dv_fc
        jsr     CHKCLS          ; (X kept)
        txa
        eor     #$FF            ; the tablet's byte: 0 cursor, 1
        tax                     ; status, 2 wheel, 3 pan
        cpx     #2
        bcs     @wh
        ldy     tb_v,x          ; the cursor, the status
        jmp     SNGFLT
@wh:    txa
        tay
        jsr     tb_at           ; (X kept)
        lda     RIA_RW0         ; the counter now, less the last
        pha
        sec
        sbc     tb_v,x
        tay
        pla
        sta     tb_v,x
        jmp     sx_int

; tb_snap — contact A's 4 bytes (A its XRAM address, low) into tb_rec,
; whole: the RIA may write them while they are read, so they are read
; again, and a third time when the two differ (the RIA writes at most
; once a millisecond: ria.rst, Tablet).
tb_snap:
        ldx     #>XR_TABLET
        stx     RIA_ADDR0+1
        sta     RIA_ADDR0
        ldx     #1
        stx     RIA_STEP0
        jsr     @rd
        jsr     @rd             ; Z=1: as the first
        beq     @rts
@rd:    ldy     #0              ; Y: the bytes that differ
        ldx     #<-4
@b:     lda     RIA_RW0
        cmp     tb_rec-$FC,x
        beq     :+
        iny
        sta     tb_rec-$FC,x
:       inx
        bne     @b
        lda     RIA_ADDR0       ; back to the first
        sec
        sbc     #4
        sta     RIA_ADDR0
        tya
@rts:   rts

; ----------------------------------------------------------------------------
; TABLET(-1)=v, TABLET(-2)=v: the program's cursor and status, 0 to
; 255, set now (MIDSTMT, events.s TIMER_STMT, with TXTPTR at the "(").
; Any other n is Illegal function call: the rest can't be set.
; ----------------------------------------------------------------------------
tb_set:
        jsr     PARCHK
        jsr     CHKNUM
        jsr     AYINT
        ldx     FAC_LAST
        inc     FAC_LAST-1      ; -1 or -2: $FF, $FF or $FE
        bne     @fc
        cpx     #$FE
        bcs     :+
@fc:    jmp     IQERR
:       phx
        jsr     CHKEQ
        jsr     GETBYT          ; X = v
        pla
        eor     #$FF
        tay
        txa
        sta     tb_v,y
                                ; on into tb_prog
; tb_prog — the program's cursor and status into the tablet: before a
; line typed at the prompt runs (program.s), and when the program sets
; them. tb_edit — the arrow and SHARED, for the prompt's line editor
; (program.s L2351), whatever the program set. tb_put — cursor A and
; status X into the tablet.
tb_prog:
        lda     tb_v
        ldx     tb_v+1
        bra     tb_put
tb_edit:
        lda     #1              ; the arrow, and SHARED
        tax
tb_put: ldy     #0
        jsr     tb_at
        sta     RIA_RW0
        stx     RIA_RW0
        rts

; tb_at — portal 0 at the tablet's byte Y, a step of 1. A, X kept.
tb_at:  pha
        tya
        clc
        adc     #<XR_TABLET
        sta     RIA_ADDR0
        lda     #>XR_TABLET
        sta     RIA_ADDR0+1
        lda     #1
        sta     RIA_STEP0
        pla
        rts

; tb_init — CLEARC's (events.s ev_init): the program's cursor and status
; are the arrow and SHARED again, and the wheel's and the pan's counters
; now are where TABLET(-3) and TABLET(-4) count from.
tb_init:
        ldy     #2
        jsr     tb_at
        lda     RIA_RW0
        sta     tb_v+2
        lda     RIA_RW0
        sta     tb_v+3
        lda     #1
        sta     tb_v
        sta     tb_v+1
        bra     tb_edit

; ----------------------------------------------------------------------------
; dv_map — the RIA's device Y (0 keyboard, 1 mouse, 2 gamepads, 3
; tablet) at XRAM X (low) and A (high), or none with $FFFF (xreg
; $0:0:0Y, ria.rst; api.rst XREG: the device, the channel and the
; register, then the value, high byte first). A refusal is ignored. Y
; kept. xr_ch0 — the same past the device, which is pushed already:
; register 0 of channel 0 = A (high), X (low) (gfx.s g_off's).
; g_shut — before a dialect switch (dialect.s): no tick, and no device
; mapped, so the next dialect finds the RIA as a program starts with it.
; ----------------------------------------------------------------------------
g_shut:
        stz     RIA_IRQ         ; no interrupt enabled
        sei
        ldy     #3              ; the tablet down to the keyboard (and
:       lda     #$FF            ; the mouse, never mapped)
        tax
        jsr     dv_map
        dey
        bpl     :-
        rts
dv_map:
        stz     RIA_XSTACK      ; the RIA
        stz     RIA_XSTACK      ; channel 0
        sty     RIA_XSTACK      ; the device
        bra     xr_val
xr_ch0: stz     RIA_XSTACK      ; channel 0
        stz     RIA_XSTACK      ; register 0
xr_val: sta     RIA_XSTACK
        stx     RIA_XSTACK
        lda     #RIA_OP_XREG
        jmp     o6_call
