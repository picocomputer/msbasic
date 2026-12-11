; Upstream collapsed Ctrl-C and blank Enter into a single silent
; `clc; jmp CONTROL_C_TYPED` because most variants can't distinguish
; the two at the I/O layer. The RIA's SIGINT sidechannel can: INLIN
; returns A=$03 from CHRIN's @sigint for Ctrl-C, which we
; route through CONTROL_C_TYPED with C=1 so PRINT_ERROR_LINNUM
; prints "?BREAK IN <line>" before RESTART.
;
; An empty reply: dialect 4 goes on to the next statement with the
; variables left as they were, as the Altair 4.0 manual says ("a
; carriage return in response to an INPUT statement will cause execution
; to continue with the values of the variables in the variable list
; unchanged"); the same for an empty reply to "??". Dialect 5 reads it
; as GW-BASIC does: an empty item, 0 or "". An empty item inside a
; reply ("1," or ",") is 0 or "" in both, as READ has it.
;
; A bad reply never stops the program; INPUT asks again, as GW-BASIC
; does. A numeric reply too big for a float, like 1E39, prints
; "Overflow" (dialect 4: OVERFLOW), then "?Redo from start", as
; GW-BASIC's CKOVER does (see L2B34 and OVERFLOW), or is trapped when
; ON ERROR is set. An integer variable's reply outside its range (40000
; or -32769 for A%) is the same, in both dialects (owner decision). A bad &H or &O constant (&H1G, &O9) is ?Redo from
; start, as CONERR. READ keeps the errors. Ctrl-C is a Break. INPUT #
; reads files with its own reader (file.s).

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
        lda     #$2C
        sta     INBUF1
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
.if DIALECT = 4
        lda     INBUF         ; an empty reply: on to the next
        jeq     DATA                    ; statement, nothing assigned
.endif
.if DIALECT = 5
        jsr     inp_check
        ldx     #<(INBUF-1)
        ldy     #>(INBUF-1)
.endif
        jmp     L2ABE

.if DIALECT = 5
; ----------------------------------------------------------------------------
; inp_check — GW-BASIC's first pass of INPUT (GWMAIN.ASM, VARLOP): before
; anything is assigned, check that the reply has one item of the right
; kind for every variable, and no more. Subscripts are skipped, not
; worked out. Otherwise ?Redo from start: too few items, too many, or a
; bad number, and nothing has been assigned. The checks are the ones the
; second pass (PROCESS_INPUT_LIST) makes, so it can't fail on them;
; that includes an integer variable's range (40000 for A%), which asks
; again with Overflow as 1E39 does.
; TXTPTR is at the variable list, the reply in INBUF after its ",".
; ----------------------------------------------------------------------------
inp_check:
        lda     TXTPTR
        sta     @start
        lda     TXTPTR+1
        sta     @start+1
        lda     #<(INBUF-1)
        sta     INPTR
        lda     #>(INBUF-1)
        sta     INPTR+1
@var:   jsr     CHRGOT                  ; the variable: its kind, then
        jsr     ISLETC                  ; past it
        jcc     @syn
        and     #$1F                    ; Y: the first letter, for the
        tay                             ; DEF table
:       jsr     CHRGET
        bcc     :-
        jsr     ISLETC
        bcs     :-
        ldx     #$FF                    ; X: $FF a string, $40 an
        cmp     #'$'                    ; integer, 0 another number
        beq     @suffix
        ldx     #$40
        cmp     #'%'
        beq     @suffix
        ldx     #0
        cmp     #'!'
        beq     @suffix
        lda     DEFTBL-1,y              ; no suffix after all
        cmp     #'$'
        bne     :+
        dex
:       cmp     #'%'
        bne     :+
        ldx     #$40
:       jsr     CHRGOT
        bra     @paren
@suffix:
        jsr     CHRGET
@paren: cmp     #'('
        beq     :+
        cmp     #'['            ; brackets as subscripts (PTRGET)
        bne     @vdone
:
        ldy     #1                      ; depth
@p:     jsr     CHRGET
        cmp     #0
        jeq     @syn
        cmp     #'"'
        bne     @popen
@pq:    jsr     CHRGET                  ; a string in a subscript
        cmp     #0
        jeq     @syn
        cmp     #'"'
        bne     @pq
        bra     @p
@popen: cmp     #LINCON                 ; over a line number's 2 bytes
        bne     :+
        phy                             ; (ERL=100 in a subscript)
        ldy     #2
        jsr     ADDON
        ply
        bra     @p
:       cmp     #'('
        beq     :+
        cmp     #'['
        bne     :++
:       iny
        bra     @p
:       cmp     #')'
        beq     :+
        cmp     #']'
        bne     @p
:
        dey
        bne     @p
        jsr     CHRGET
@vdone: stx     @kind
        lda     TXTPTR                  ; the reply's next item
        sta     TXPSV
        lda     TXTPTR+1
        sta     TXPSV+1
        lda     INPTR
        sta     TXTPTR
        lda     INPTR+1
        sta     TXTPTR+1
        jsr     CHRGOT
        jeq     @redo                   ; too few items
        jsr     CHRGET                  ; past the ","
        bit     @kind
        bpl     @num
        cmp     #'"'
        bne     @unq
@q:     jsr     CHRGET                  ; to the closing quote
        cmp     #0
        beq     @after
        cmp     #'"'
        bne     @q
        jsr     CHRGET
        bra     @after
@unq:   cmp     #0                      ; to a "," or the end
        beq     @after
        cmp     #','
        beq     @after
        jsr     CHRGET
        bra     @unq
@num:   tsx                             ; an overflow asks again, as at
        inx                             ; L2B34 (A and C are kept for
        inx                             ; FIN)
        stx     input_fin_sp
        jsr     FIN
        bit     @kind                   ; an integer out of range: the
        bvc     :+                      ; same (see L2B34)
        jsr     ROUND_FAC
        jsr     FITINT
        jcs     OVERFLOW
:       stz     input_fin_sp
        jsr     CHRGOT
@after: beq     :+                      ; the item must end the reply
        cmp     #','                    ; or come before a ","
        jne     @redo
:       lda     TXTPTR
        sta     INPTR
        lda     TXTPTR+1
        sta     INPTR+1
        lda     TXPSV                   ; the next variable
        sta     TXTPTR
        lda     TXPSV+1
        sta     TXTPTR+1
        jsr     CHRGOT
        beq     @last
        cmp     #','
        jne     @syn
        jsr     CHRGET
        jmp     @var
@last:  lda     (INPTR)                 ; too many items
        jne     @redo
        lda     @start
        sta     TXTPTR
        lda     @start+1
        sta     TXTPTR+1
        rts
@redo:  pla                             ; RESPERR returns to NEWSTT
        pla
        jmp     RESPERR
@syn:   jmp     SYNERR
@start: .word   0
@kind:  .byte   0
.endif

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
.if DIALECT = 4
        cmp     #$03                ; Ctrl-C: Break, as at the first "?"
        bne     :+
        sec
        jmp     CONTROL_C_TYPED
:       lda     INBUF     ; an empty reply: the rest of the
        bne     :+                  ; variables are left as they were
        lda     TXPSV
        sta     TXTPTR
        lda     TXPSV+1
        sta     TXTPTR+1
        jmp     DATA
:       ldx     #<(INBUF-1)
        ldy     #>(INBUF-1)
.endif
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
.if DIALECT = 5
        ldx     INPUTFLG            ; INPUT: a ":" is part of the string,
        bne     :+                  ; as GW-BASIC's FLGINP has it
        lda     #','
:
.endif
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
        ; An empty field is 0, as in READ (FIN of nothing). A still
        ; holds CHRGET's char and C its "C=0 iff digit" signal, which
        ; FIN needs: tsx and stx leave them alone.
        ; A reply too big for a float, like 1E39, makes FIN jump to
        ; OVERFLOW, and a bad &H or &O constant to fin_amp's @bad. For
        ; INPUT, leave our SP in input_fin_sp so they unwind to RESPERR
        ; and ask again, as GW-BASIC's CKOVER and CONERR do. READ keeps
        ; the errors. SP is never 0 here, since the GOSUB and FOR checks
        ; keep stack headroom.
        ; An integer variable's reply out of range (40000) is checked
        ; while still armed: it goes to OVERFLOW too, before it is
        ; assigned, so INPUT asks again as for 1E39 (owner decision;
        ; GW-BASIC stops with Overflow at the assignment, a side effect
        ; of its second pass). READ keeps the error.
        ldx     INPUTFLG
        bne     @fin
        tsx
        stx     input_fin_sp
@fin:
        jsr     FIN
        lda     input_fin_sp
        beq     @let
        bit     VALTYP+1
        bpl     @let
        jsr     ROUND_FAC       ; as LET2
        jsr     FITINT
        jcs     OVERFLOW
        stz     input_fin_sp
        jsr     LETINT
        bra     INPUT_MORE
@let:   stz     input_fin_sp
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
        lda     (TXTPTR),y          ; the statement's first word, past
        cmp     #' '                ; any spaces (GW-BASIC's DATLOP reads
        bne     :+                  ; it with CHRGTR, GWMAIN.ASM 3025):
        iny                         ; 10 A=1: DATA 5 and an indented
        bra     L2B7C               ; 20   DATA 6 are found
:       tax
        jsr     ADDON
        cpx     #TOKEN_DATA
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
.if DIALECT = 4
        lda     (INPTR)             ; 65C02 zp-indirect
        beq     L2BA1
        lda     #<ERREXTRA
        ldy     #>ERREXTRA
        jmp     STROUT
.endif
L2BA1:                              ; dialect 5: inp_check has seen to it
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
ERRREENTRY:
        .byte   "?Redo from start"
        .byte   $0D,$0A,$00
.endif
