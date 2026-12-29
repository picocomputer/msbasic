.segment CODE

; ----------------------------------------------------------------------------
; DATE$ and TIME$, the local time, both dialects (batch M), as
; GW-BASIC's functions (GWSTS.ASM 1864-2195, the MS-DOS version):
; DATE$ is "mm-dd-yyyy" and TIME$ "hh:mm:ss" (DATEF, TIMEF), from
; TIME_GET and LOCALTIME. They are not statements: DATE$= and TIME$=
; are Syntax errors, as any function token that starts one (events.asm
; TIMER_STMT).
; ----------------------------------------------------------------------------
; TIME_FN, DATE_FN — UNARY jumps here (no argument, as TIMER alone).
; The local time's struct tm (tm_get) and the format on top of it go to
; STRFTIME (api.rst, "Chaining API Calls"), whose %m %d %Y and %T are
; numbers, padded with zeros, in every locale: the text is its result.
TIME_FN:
        ldx     #clk_ft-clk_fmts
        .byte   $2C            ; BIT abs: skips the LDX ($xxA2: RAM)
DATE_FN:
        ldx     #clk_fd-clk_fmts
        phx
        jsr     tm_get
        plx
:       lda     clk_fmts,x      ; the format, its 0 first (on top of
        sta     RIA_XSTACK      ; the struct it needs it), its last
        dex                     ; letter next, down to the 0 before it
        lda     clk_fmts,x
        bne     :-
        lda     #RIA_OP_STRFTIME
        jsr     tm_call         ; A = the length (8 or 10)
        ldy     #0              ; the text, off the XSTACK into FOUTBUF
        tax                     ; (plain RAM) before anything is looked
        beq     :++             ; up: a lookup may use the XSTACK
:       lda     RIA_XSTACK
        sta     FOUTBUF,y
        iny
        dex
        bne     :-
:       txa                     ; its 0 after it; then a new string, as
        sta     FOUTBUF,y       ; STR$'s (string.asm)
        jmp     LD353
clk_fmts:       .byte   0, "%T"
clk_ft:         .byte   0, "%m-%d-%Y"
clk_fd:         .byte   0
