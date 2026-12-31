; The boot code: what the ROM starts. It picks the dialect from the
; arguments, the last -d<label> (or -D<label>), else 5, and starts it with
; the loader (loader.asm). The dialect, which is read over this code, reads
; the rest of the arguments itself.

.overlay boot
.segment BOOT

ARGV_BUF = $0300                        ; 512 bytes, free at boot
ptr      = $00                          ; zero page is free at boot
tp       = $02
label    = $04                          ; the label
length   = $06                          ; its length


reset:
        stz     dialect                 ; no dialect is in (system.inc)
        ldx     #$FF
        txs
        cld

        lda     #argv.op
        sta     RIA_OP
        jsr     RIA_SPIN
        ldy     #$00
:       lda     RIA_XSTACK              ; past the data the XSTACK reads 0
        sta     ARGV_BUF,y
        iny
        bne     :-
:       lda     RIA_XSTACK
        sta     ARGV_BUF+256,y
        iny
        bne     :-

        lda     #<default_label
        sta     label
        lda     #>default_label
        sta     label+1
        lda     #<(ARGV_BUF+2)          ; argv[1] on; the table can pass
        sta     tp                      ; 256 bytes, so walk it with a
        lda     #>(ARGV_BUF+2)          ; pointer
        sta     tp+1
@arg:   lda     (tp)
        sta     ptr
        ldy     #1
        lda     (tp),y
        sta     ptr+1
        ora     ptr
        beq     @go
        clc
        lda     ptr
        adc     #<ARGV_BUF
        sta     ptr
        lda     ptr+1
        adc     #>ARGV_BUF
        sta     ptr+1
        lda     (ptr)
        cmp     #'-'
        bne     @next
        lda     (ptr),y                 ; Y = 1
        ora     #$20                    ; -d or -D
        cmp     #'d'
        bne     @next
        clc
        lda     ptr
        adc     #2
        sta     label
        lda     ptr+1
        adc     #0
        sta     label+1
@next:  clc
        lda     tp
        adc     #2
        sta     tp
        bcc     @arg
        inc     tp+1
        lda     tp+1
        cmp     #>(ARGV_BUF+512)
        bcc     @arg

@go:    ldy     #0                      ; the label's length
:       lda     (label),y
        beq     :+
        iny
        bne     :-
        bra     @unable                 ; 256 or more: no such label
:       sty     length
        lda     #SYS_MODE_TRIAL         ; can it be loaded?
        jsr     @call
        bcs     @unable
        lda     (label)                 ; its number: that dialect is in
        eor     #'0'                    ; from here on (system.inc dialect)
        sta     dialect
        stz     dialect5.g_mode         ; and no graphics mode: a debugger
        stz     dialect4.g_mode         ; reads that too (msbasic.asm, loaded=)
        lda     #SYS_MODE_BOOT          ; no return
; @call: the label onto the XSTACK, last character first, then the
; loader with mode A, and Y = 0: CSRLIN's row (system.inc).
@call:  pha
        ldy     length
:       tya
        beq     :+
        dey
        lda     (label),y
        sta     RIA_XSTACK
        bra     :-
:       pla
        jmp     SYS_LOAD
@unable:
        ldx     #0
@msg:   lda     unable,x
        beq     @name
        jsr     putc
        inx
        bra     @msg
@name:  ldy     #0
:       lda     (label),y
        beq     @end
        jsr     putc
        iny
        bne     :-
@end:   lda     #$0A
        jsr     putc
        lda     #1
        sta     RIA_A
        stz     RIA_X                   ; (X is the code's high byte)
        lda     #ria_exit.op
        sta     RIA_OP
:       bra     :-

; Write A to stdout. Keeps X and Y.
putc:
        phx                             ; RIA_SPIN loads A and X
        sta     RIA_XSTACK
        lda     #STDOUT
        sta     RIA_A
        lda     #write_xstack.op
        sta     RIA_OP
        jsr     RIA_SPIN
        plx
        rts

default_label:
        .byte   "5", 0
unable: .byte   "Unable to load dialect ", 0
.end
