; Upstream collapsed Ctrl-C and blank Enter into a single silent
; `clc; jmp CONTROL_C_TYPED` because most variants can't distinguish
; the two at the I/O layer. The RIA's SIGINT sidechannel can: INLIN
; returns A=$03 from CHRIN's @sigint for Ctrl-C, which we
; route through CONTROL_C_TYPED with C=1 so PRINT_ERROR_LINNUM
; prints "?BREAK IN <line>" before RESTART.
;
; Keyboard INPUT is GW-BASIC's in both dialects (owner decision): two
; passes, as GWMAIN.ASM 2759-2866. The first (inp_check) checks the whole
; reply against the variable list and assigns nothing; the second
; (PROCESS_INPUT_LIST, shared with READ) assigns. Only the messages
; differ (dialect 4: ?REDO FROM START, OVERFLOW), and the integer
; conversion, which is FITINT's (array.s): dialect 4 floors, dialect 5
; rounds.
;
; An empty reply is one empty item, 0 or "" for the first variable, as
; GW-BASIC's NUMINS (FIN of nothing) and STRLT2 have it; an empty item
; inside a reply ("1," or ",") is 0 or "" too, as READ has it. So for
; INPUT A,B: Enter and "1" are too few items (?Redo from start), "1," is
; 1 and 0, "," is 0 and 0.
;
; A bad reply never stops the program, and nothing of it is assigned:
; too few items, too many, a bad number, or text after a quoted string
; is ?Redo from start. A numeric reply too big for a float, like 1E39,
; prints "Overflow" (dialect 4: OVERFLOW), then ?Redo from start, as
; GW-BASIC's CKOVER does (see inp_check and OVERFLOW), or is trapped
; when ON ERROR is set. An integer variable's reply outside its range
; (40000 or -32769 for A%) is the same (owner decision; GW-BASIC stops
; with Overflow at the assignment, a side effect of its second pass). A
; bad &H or &O constant (&H1G, &O9) is ?Redo from start, as CONERR. An
; unquoted string item runs to a "," or the end: a ":" is part of it, as
; GW-BASIC's FLGINP has it. READ keeps the errors and its ":" rule.
; Ctrl-C is a Break. INPUT # reads files with its own reader (file.s).

.segment "CODE"

; ----------------------------------------------------------------------------
; READ CONVERSION ERROR: an item that doesn't end at a "," or the end of
; the DATA, like 1X for a number. A syntax error in the DATA line, as
; GW-BASIC's DATSNE does: ERL is the DATA line. INPUT never comes here:
; inp_check has asked again for such a reply (RESPERR) before the second
; pass.
; ----------------------------------------------------------------------------
INPUTERR:
        lda     Z8C
        ldy     Z8C+1
        sta     CURLIN
        sty     CURLIN+1
SYNERR4:
        jmp     SYNERR

; RESPERR: ?Redo from start, and the INPUT statement again.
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
        jsr     inp_check
        ldx     #<(INBUF-1)
        ldy     #>(INBUF-1)
        jmp     L2ABE

; ----------------------------------------------------------------------------
; inp_check — GW-BASIC's first pass of INPUT (GWMAIN.ASM, VARLOP): before
; anything is assigned, check that the reply has one item of the right
; kind for every variable, and no more. Subscripts are skipped, not
; worked out. Otherwise ?Redo from start: too few items, too many, or a
; bad number, and nothing has been assigned. The checks are the ones the
; second pass (PROCESS_INPUT_LIST) makes, so it can't fail on them;
; that includes an integer variable's range (40000 for A%), which asks
; again with Overflow as 1E39 does (FITINT: dialect 4 floors, dialect 5
; rounds, as the assignment will); a bad number is found first, so
; 40000% or 40000X is only ?Redo from start, as PC-BASIC has it. A % after
; a number, which program text and DATA step over, is a bad number here
; (12%), as PC-BASIC's INPUT has it: FIN leaves the % while input_fin_sp
; is set.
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
@num:   tsx                             ; FIN's overflow (1E39) and a bad
        inx                             ; &H or &O unwind to RESPERR (A
        inx                             ; and C are kept for FIN). SP is
        stx     input_fin_sp            ; never 0: the GOSUB and FOR
        jsr     FIN                     ; checks keep stack headroom
        jsr     CHRGOT                  ; a bad number (12%, 40000X) asks
        beq     :+                      ; again before the range check,
        cmp     #','                    ; so with no Overflow, as
        bne     @redo                   ; PC-BASIC's INPUT
:       bit     @kind                   ; an integer out of range: the
        bvc     @ok                     ; same, before anything is assigned
        jsr     ROUND_FAC
        jsr     FITINT
        jcs     OVERFLOW
@ok:    stz     input_fin_sp
        bra     @next
@after: beq     @next                   ; the item must end the reply
        cmp     #','                    ; or come before a ","
        jne     @redo
@next:  lda     TXTPTR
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
@redo:  stz     input_fin_sp
        pla                             ; RESPERR returns to NEWSTT
        pla
        jmp     RESPERR
@syn:   jmp     SYNERR
@start: .word   0
@kind:  .byte   0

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
        lda     #$00                ; INPUT: the second pass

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
        jsr     CHRGOT              ; the end of this DATA: READ goes
        jeq     FINDATA             ; on to the next (INPUT never ends
                                    ; early: inp_check saw to that)

; ----------------------------------------------------------------------------
INSTART:
        jsr     CHRGET
        bit     VALTYP
        bpl     L2B34
        sta     CHARAC
        cmp     #$22
        beq     L2B1D
        lda     #$3A                ; ':' as terminator
        ldx     INPUTFLG            ; INPUT: a ":" is part of the string,
        bne     :+                  ; as GW-BASIC's FLGINP has it
        lda     #','
:       sta     CHARAC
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
        ; An empty field is 0 (FIN of nothing). A still holds
        ; CHRGET's char and C its "C=0 iff digit" signal, which FIN
        ; needs. For INPUT, inp_check has read this item already, with
        ; a too-big number and an integer out of range asking again, so
        ; neither happens here. READ keeps the errors.
        jsr     FIN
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
L2B94:                              ; INPUT: inp_check has seen that
        rts                         ; nothing is left over

; ----------------------------------------------------------------------------
.if DIALECT = 4
ERRREENTRY:
        .byte   "?REDO FROM START"
        .byte   $0D,$0A,$00
.else
ERRREENTRY:
        .byte   "?Redo from start"
        .byte   $0D,$0A,$00
.endif
