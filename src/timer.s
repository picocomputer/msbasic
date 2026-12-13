; TIMER (decisions "TIMER design", "TIMER clocks restart on RUN only"),
; both dialects, every build. Always a single, a whole number.
;
;   TIMER       seconds since midnight, local time, as GW-BASIC's. The
;               OS gives whole seconds only (RIA_OP_TIME_GET), so there
;               is no fraction.
;   TIMER(x)    x = .001, .01, .1 or 1: the 6502's run time in that unit
;               (RIA_ATTR_CLK_RUN_MS, _CS, _DS, _S) less its value when
;               RUN last started a program (RUN, RUN n, RUN "file": not
;               CLEAR, NEW, LOAD or a typed line); 0 to 2^31-1, as the
;               OS clocks wrap at 31 bits. Any other x is Illegal function
;               call.
;
; timer_base (zeropage.s, in BUFFERS) holds the four clocks' values at
; RUN: byte k of clock c at timer_base+4*k+c. COLD_START clears it, and
; so does WARM_START (header.s: a reset starts the OS run clocks again),
; so before any RUN a clock counts from the 6502's start. No OS call runs
; on an interrupt: these run only as BASIC evaluates or RUNs.

.segment "CODE"

.assert RIA_ATTR_CLK_RUN_MS & 3 = 0, error, "clk_get: the clocks start at a multiple of 4"
.assert RIA_ATTR_CLK_RUN_CS = RIA_ATTR_CLK_RUN_MS + 1, error, "clk_get: ms, cs, ds, s in order"
.assert RIA_ATTR_CLK_RUN_DS = RIA_ATTR_CLK_RUN_MS + 2, error, "clk_get: ms, cs, ds, s in order"
.assert RIA_ATTR_CLK_RUN_S = RIA_ATTR_CLK_RUN_MS + 3, error, "clk_get: ms, cs, ds, s in order"

; TIMER_FN — UNARY jumps here (from INSTR on, a function reads its own
; arguments) with A = the character after the name.
TIMER_FN:
        cmp     #'('
        beq     timer_arg
                                ; else on into timer_now

; timer_now — bare TIMER: TIME_GET leaves the time on the XSTACK and
; LOCALTIME turns it into a struct tm there (api.rst, "Chaining API
; Calls"), its int16 fields from the top: tm_sec, tm_min, tm_hour, ...
; Then tm_sec + 60*tm_min + 3600*tm_hour. A call that fails is an OS
; error, as a file's (tm_get).
timer_now:
        jsr     tm_get
        lda     RIA_XSTACK      ; tm_sec
        sta     fs_num
        stz     fs_num+1
        stz     fs_num+2
        lda     RIA_XSTACK      ; (each field's high byte is 0)
        ldx     RIA_XSTACK      ; tm_min
        lda     RIA_XSTACK
        lda     RIA_XSTACK      ; tm_hour
        ria_zxstack             ; the rest of the struct dropped
        pha
        lda     #60
        ldy     #0
        jsr     tm_add
        plx
        lda     #<3600
        ldy     #>3600
        jsr     tm_add
        stz     fs_num+3        ; (tm_add's K)
        jmp     float_pos

; tm_get — TIME_GET, then LOCALTIME: the local time's struct tm on the
; XSTACK, its int16 fields from the top (api.rst, "Chaining API Calls";
; LOCALTIME). A call that fails is an OS error, through the one table.
; Y kept.
tm_get:
        lda     #RIA_OP_TIME_GET
        jsr     o6_call
        bmi     tm_err          ; N: RIA_SPIN's LDX, -1 on failure
        lda     #RIA_OP_LOCALTIME
; tm_call — OS call A; one that fails is an OS error. Y kept.
tm_call:
        jsr     o6_call
        bmi     tm_err
        rts
tm_err: jmp     os_error

; tm_add — fs_num (3 bytes) += K * X, K = A (low) and Y (high), kept in
; fs_num+3 and +4. X 0 to 127.
tm_add:
        sta     fs_num+3
        sty     fs_num+4
@next:  dex
        bmi     @rts
        clc
        lda     fs_num
        adc     fs_num+3
        sta     fs_num
        lda     fs_num+1
        adc     fs_num+4
        sta     fs_num+1
        bcc     @next
        inc     fs_num+2
        bra     @next
@rts:   rts

; timer_arg — TIMER(x).
timer_arg:
        jsr     PARCHK
        jsr     CHKNUM
        jsr     FRCFLT          ; TIMER(X%): as a single
.if DOUBLES
        jsr     FRCSNG          ; TIMER(X#): the nearest single
.endif
        ldy     #3              ; the clock: 3 s, 2 ds, 1 cs, 0 ms
@unit:  phy
        tya
        asl     a
        asl     a               ; C=0: Y < 4
        adc     #<timer_units
        ldy     #>timer_units
        bcc     :+
        iny
:       jsr     FCOMP           ; A = 0: x is this clock's unit
        ply
        tax                     ; Z: FCOMP's A (PLY set it from Y)
        beq     @clock
        dey
        bpl     @unit
        jmp     IQERR
@clock: jsr     clk_get         ; now less the value at RUN
        sec
        sbc     timer_base,y
        sta     fs_num          ; fs_num as LOF has it (file.s float_pos;
        txa                     ; FILES's, idle in an expression)
        sbc     timer_base+4,y
        sta     fs_num+1
        lda     RIA_SREG
        sbc     timer_base+8,y
        sta     fs_num+2
        lda     RIA_SREG+1
        sbc     timer_base+12,y
        and     #$7F            ; the clocks wrap at 31 bits
        sta     fs_num+3
        jmp     float_pos

; Each clock's unit, a packed single, in clock order.
timer_units:
        .byte   $77,$03,$12,$6F ; .001
        .byte   $7A,$23,$D7,$0A ; .01
        .byte   $7D,$4C,$CC,$CD ; .1
        .byte   $81,$00,$00,$00 ; 1

; clk_get — A, X (low 16 bits) and RIA_SREG (high) = clock Y now (0 ms,
; 1 cs, 2 ds, 3 s). Y kept (o6_call). The OS can't fail it: the
; attribute is valid, so N (RIA_SPIN's LDX) is only the value's bit 15
; and no caller reads it.
clk_get:
        tya
        ora     #RIA_ATTR_CLK_RUN_MS
        sta     RIA_A
        lda     #RIA_OP_ATTR_GET
        jmp     o6_call

; timer_run — RUN (flow2.s): each clock's value now, so TIMER(x) counts
; from 0; then CLEARC, which RUN goes on into as before.
timer_run:
        ldy     #3
@clk:   jsr     clk_get
        sta     timer_base,y
        txa
        sta     timer_base+4,y
        lda     RIA_SREG
        sta     timer_base+8,y
        lda     RIA_SREG+1
        sta     timer_base+12,y
        dey
        bpl     @clk
        jmp     CLEARC
