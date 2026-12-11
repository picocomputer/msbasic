; Upstream collapsed Ctrl-C and blank Enter into a single silent
; `clc; jmp CONTROL_C_TYPED` because most variants can't distinguish
; the two at the I/O layer. The RIA's SIGINT sidechannel can: INLIN
; returns A=$03 from CHRIN's @sigint for Ctrl-C, which we
; route through CONTROL_C_TYPED with C=1 so PRINT_ERROR_LINNUM
; prints "?BREAK IN <line>" before RESTART.
;
; Behavior change: a blank Enter at the INPUT prompt no longer silently
; breaks the program back to OK. For a numeric variable it prints
; "?REDO FROM START" and re-runs the INPUT statement (same as a
; malformed numeric response); for a string variable it assigns ""
; and continues.
;
; A numeric reply too big for a float, like 1E39, also prints
; "?REDO FROM START" instead of stopping with an overflow error (see
; L2B34 and OVERFLOW); dialect 5 prints "Overflow" first, as GW-BASIC
; does, or traps it when ON ERROR is set. READ keeps the overflow.
; INPUT # reads files with its own reader (file.s).

.segment "CODE"

; ----------------------------------------------------------------------------
; INPUT CONVERSION ERROR: illegal char in numeric field. INPUT asks
; again (?REDO FROM START). READ gives a syntax error in the DATA line,
; as GW-BASIC's DATSNE does: ERL is the DATA line.
; ----------------------------------------------------------------------------
INPUTERR:
        lda     INPUTFLG
        beq     RESPERR             ; INPUT path
        lda     Z8C                 ; READ path
        ldy     Z8C+1
        sta     CURLIN
        sty     CURLIN+1
SYNERR4:
        jmp     SYNERR

RESPERR:
        lda     #<ERRREENTRY
        ldy     #>ERRREENTRY
        jsr     STROUT
        lda     SAVTXT              ; the INPUT statement again
        ldy     SAVTXT+1
        sta     TXTPTR
        sty     TXTPTR+1
        rts

; ----------------------------------------------------------------------------
; "INPUT" STATEMENT. INPUT # is the file form (file.s).
; ----------------------------------------------------------------------------
INPUT:
        cmp     #'#'
        jeq     INPUT_FILE
        lsr     Z14
        cmp     #$22
        bne     L2A9E
        jsr     STRTXT
        lda     #$3B
        jsr     SYNCHR
        jsr     STRPRT
L2A9E:
        jsr     ERRDIR
        lda     #$2C
        sta     __INBUF1_START__
LCAF8:
        jsr     NXIN
        ; INLIN signals cancel via A=$03 (CHRIN's @sigint).
        ; Check before any other lda clobbers A. Bail through
        ; upstream's CONTROL_C_TYPED with C=1 so L2701's `bcc L270E`
        ; falls through to PRINT_ERROR_LINNUM — prints "?BREAK IN
        ; <line>" before landing at RESTART. The whole INLIN→NXIN
        ; chain has already RTS'd back here, so END4's pla;pla just
        ; pops the EXECUTE_STATEMENT frame.
        cmp     #$03
        bne     @no_cancel
        sec
        jmp     CONTROL_C_TYPED
@no_cancel:
        ; An empty reply goes on too: PTRGET picks the numeric or
        ; string path; L2B34 handles ?REDO for numeric, STRLT2 builds
        ; "" for string.
        jmp     L2ABE

NXIN:
        jsr     OUTQUES             ; '?'
        jsr     OUTSP
        jmp     INLIN

; ----------------------------------------------------------------------------
; "READ" STATEMENT
; ----------------------------------------------------------------------------
READ:
        ldx     DATPTR
        ldy     DATPTR+1
        lda     #$98                ; READ
        .byte   $2C                 ; BIT abs — skip next 2 bytes
L2ABE:
        lda     #$00                ; INPUT (also the empty-line entry)

; ----------------------------------------------------------------------------
; PROCESS INPUT LIST
;   (Y,X) = address of input data string
;   (A)   = INPUTFLG: $00 INPUT, $98 READ
; ----------------------------------------------------------------------------
PROCESS_INPUT_LIST:
        sta     INPUTFLG
        stx     INPTR
        sty     INPTR+1
PROCESS_INPUT_ITEM:
        jsr     PTRGET
        sta     FORPNT
        sty     FORPNT+1
        lda     TXTPTR
        ldy     TXTPTR+1
        sta     TXPSV
        sty     TXPSV+1
        ldx     INPTR
        ldy     INPTR+1
        stx     TXTPTR
        sty     TXTPTR+1
        jsr     CHRGOT
        bne     INSTART
        bit     INPUTFLG
        jmi     FINDATA             ; READ
        jsr     OUTQUES             ; '?' reprompt for next INPUT var
        jsr     NXIN
        stx     TXTPTR
        sty     TXTPTR+1

; ----------------------------------------------------------------------------
INSTART:
        jsr     CHRGET
        bit     VALTYP
        bpl     L2B34
        sta     CHARAC
        cmp     #$22
        beq     L2B1D
        lda     #$3A                ; ':' as terminator
        sta     CHARAC
        lda     #$2C                ; ',' as terminator
        clc
L2B1D:
        sta     ENDCHR
        lda     TXTPTR
        ldy     TXTPTR+1
        adc     #$00
        bcc     L2B28
        iny
L2B28:
        jsr     STRLT2
        jsr     POINT
        jsr     PUTSTR
        jmp     INPUT_MORE

; ----------------------------------------------------------------------------
L2B34:
        ; Empty field on the INPUT path → ?REDO FROM START rather
        ; than FIN-of-empty-as-0. READ ($98) keeps the legacy
        ; behavior: DATA items have their own conventions. A still
        ; holds CHRGET's char (BIT preserves A);
        ; tax and ldx set N/Z but leave A and C alone, so FIN still
        ; sees the CHRGET-set "C=0 iff digit" signal it requires.
        tax
        bne     @do_fin
        ldx     INPUTFLG
        bne     @do_fin
        jmp     RESPERR
@do_fin:
        ; A reply too big for a float, like 1E39, makes FIN jump to
        ; OVERFLOW. For INPUT, leave our SP in input_fin_sp so OVERFLOW
        ; unwinds to RESPERR and asks again, the same as any other bad
        ; number, instead of stopping the program. READ keeps ?OVERFLOW
        ; ldx, tsx and stx leave A
        ; and C for FIN. SP is never 0 here, since the GOSUB and FOR
        ; checks keep stack headroom.
        ldx     INPUTFLG
        bne     @fin
        tsx
        stx     input_fin_sp
@fin:
        jsr     FIN
        stz     input_fin_sp
        lda     VALTYP+1
        jsr     LET2

; ----------------------------------------------------------------------------
INPUT_MORE:
        jsr     CHRGOT
        beq     L2B48
        cmp     #$2C
        beq     L2B48
        jmp     INPUTERR
L2B48:
        lda     TXTPTR
        ldy     TXTPTR+1
        sta     INPTR
        sty     INPTR+1
        lda     TXPSV
        ldy     TXPSV+1
        sta     TXTPTR
        sty     TXTPTR+1
        jsr     CHRGOT
        beq     INPDONE
        jsr     CHKCOM
        jmp     PROCESS_INPUT_ITEM

; ----------------------------------------------------------------------------
FINDATA:
        jsr     DATAN
        iny
        tax
        bne     L2B7C
        ldx     #ERR_NODATA
        iny
        lda     (TXTPTR),y
        beq     GERR
        iny
        lda     (TXTPTR),y
        sta     Z8C
        iny
        lda     (TXTPTR),y
        iny
        sta     Z8C+1
L2B7C:
        lda     (TXTPTR),y
        tax
        jsr     ADDON
        cpx     #$83
        bne     FINDATA
        jmp     INSTART

; ---NO MORE INPUT REQUESTED------
INPDONE:
        lda     INPTR
        ldy     INPTR+1
        ldx     INPUTFLG
        bpl     L2B94               ; INPUT
        jmp     SETDA               ; READ
L2B94:
        lda     (INPTR)             ; 65C02 zp-indirect
        beq     L2BA1
        lda     #<ERREXTRA
        ldy     #>ERREXTRA
        jmp     STROUT
L2BA1:
        rts

; ----------------------------------------------------------------------------
.if DIALECT = 4
ERREXTRA:
        .byte   "?EXTRA IGNORED"
        .byte   $0D,$0A,$00
ERRREENTRY:
        .byte   "?REDO FROM START"
        .byte   $0D,$0A,$00
.else
ERREXTRA:
        .byte   "?Extra ignored"
        .byte   $0D,$0A,$00
ERRREENTRY:
        .byte   "?Redo from start"
        .byte   $0D,$0A,$00
.endif
