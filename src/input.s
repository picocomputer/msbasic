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
; with Overflow at the assignment, a side effect of its second pass). An
; &H or &O reply over 16 bits prints "Overflow" and asks again even when
; ON ERROR is set, as GW-BASIC 3.23 has it. A bad &H or &O constant
; (&H1G, &O9) is ?Redo from start, as CONERR. As GW-BASIC 3.23 reads a
; reply: e and d are exponents as E and D are (1e3, 2d2), and a % or !
; after a number with no exponent is stepped over (12% is 12, so 40000%
; for A% is Overflow), but not after one (1E2% asks again). An
; unquoted string item runs to a "," or the end: a ":" is part of it, as
; GW-BASIC's FLGINP has it. READ keeps the errors and its ":" rule.
; Ctrl-C is a Break. INPUT # reads files with its own reader (file.s).

.segment "CODE"

; ----------------------------------------------------------------------------
; o6_to_reply — from the variable list to the reply (or DATA): TXPSV =
; TXTPTR, TXTPTR = INPTR. o6_to_list — back: INPTR = TXTPTR, TXTPTR =
; TXPSV. INPTR and TXPSV are 64 KB places (TXTPTR's low byte, TXTPG; the
; reply is in INBUF, page 0), put back by txt_set. Both end with CHRGOT
; (its A and flags: Z=1 at the end). X kept (inp_check keeps the kind in
; X); Y changed (the second pass's X and Y were INPTR here once, but
; every path after sets them before use: FIN, DATAN, CHKCOM and STRLT2's
; caller load their own).
; ----------------------------------------------------------------------------
o6_to_reply:
        lda     TXTPTR
        sta     TXPSV
        lda     TXTPG
        sta     TXPSV+1
        lda     INPTR
        ldy     INPTR+1
        jsr     txt_set
        jmp     CHRGOT
o6_to_list:
        lda     TXTPTR
        sta     INPTR
        lda     TXTPG
        sta     INPTR+1
        lda     TXPSV
        ldy     TXPSV+1
        jsr     txt_set
        jmp     CHRGOT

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
        lda     #ERRREENTRY-msgs
        jsr     msg_out
        lda     SAVTXT              ; the INPUT statement again
        ldy     SAVTXT+1
        jmp     txt_set

; ----------------------------------------------------------------------------
; "INPUT" STATEMENT. INPUT # is the file form (file.s).
; ----------------------------------------------------------------------------
INPUT:
        cmp     #'#'
        jeq     INPUT_FILE
        lsr     Z14
        ; INPUT [;]["prompt"{;|,}] vars, in both dialects (BASIC-80 5.0,
        ; GW-BASIC's INPUT and QTINP): a ";" first leaves the cursor
        ; after the reply when Enter is pressed (lin_semi, as LINE INPUT;);
        ; a prompt and ";" are followed by "? ", a prompt and "," by
        ; nothing. ?Redo from start runs the statement again, so the
        ; prompt comes again in the same form.
        stz     lin_semi
        cmp     #';'
        bne     :+
        dec     lin_semi
        jsr     CHRGET
:       ldx     #$FF                    ; "? " after the prompt
        cmp     #$22
        bne     L2A9E
        jsr     STRTXT              ; FLAG: C=1 from the cmp (eval.s's
                                    ; STRTXT skips the quote with it)
        jsr     CHRGOT
        ldx     #0
        cmp     #','
        beq     :+
        dex
        cmp     #';'
        bne     SYNERR4
:       phx
        jsr     CHRGET
        jsr     STRPRT
        plx
L2A9E:
        lda     #$2C
        sta     INBUF1
        txa
        beq     :+
        jsr     OUTQUES             ; '?'
        jsr     OUTSP
:       lda     POSX
        pha
        jsr     inlin_nl            ; file.s; Z=1 when A = $03
        ; INLIN signals cancel via A=$03 (CHRIN's @sigint).
        ; Bail through upstream's CONTROL_C_TYPED with C=1 so L2701's
        ; `bcc L270E` falls through to PRINT_ERROR_LINNUM — prints
        ; "?BREAK IN <line>" before landing at RESTART. The whole
        ; INLIN chain has already RTS'd back here, so END4's pla;pla
        ; just pops the EXECUTE_STATEMENT frame (the POSX pushed above
        ; goes first).
        bne     @no_cancel          ; Z from inlin_nl's cmp #$03
        pla
        sec
        jmp     CONTROL_C_TYPED
@no_cancel:
        pla                         ; INPUT;: the cursor stayed after
        bit     lin_semi            ; the reply
        bpl     :+
        ldx     #$FF
@len:   inx
        inc     a
        ldy     INBUF,x
        bne     @len
        dec     a
        sta     POSX
:       jsr     inp_check
        ldx     #<INBUF1                ; the reply: INBUF-1's 64 KB place
        ldy     #PG_INBUF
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
; 40000X is only ?Redo from start.
; TXTPTR is at the variable list, the reply in INBUF after its ",".
; ----------------------------------------------------------------------------
inp_check:
        lda     TXTPTR                  ; kept in the operands at @last:
        sta     @start                  ; its 64 KB place
        lda     TXTPG
        sta     @starth
        lda     #<INBUF1                ; the reply, after its ",": INBUF-1,
        sta     INPTR                   ; a 64 KB place in page 0
        lda     #PG_INBUF
        sta     INPTR+1
@var:   jsr     CHRGOT                  ; the variable: its kind, then
.if DIALECT = 5
        cmp     #NAMPFX                 ; past it (PTRGET's own reader,
        bne     @to_syn                 ; var.s)
        jsr     name_scan               ; X: its type, 0 to 3
        pha
        lda     inp_fm,x
        tax
        pla
        bra     @paren
.else
        jsr     ISLETC                  ; past it
        bcc     @to_syn
        and     #$1F                    ; Y: the first letter, for the
        tay                             ; DEF table
:       jsr     NUMGET                  ; a space ends the name, as in
        bcc     :-                      ; PTRGET
        jsr     ISLETC
        bcs     :-
        ; The kind, from the suffix, else (a second time through, Y=0
        ; marking it) from the DEF table's '$', '%', '#' or 0; Y, the
        ; first letter (1 to 26), is not needed after.
@type:  ldx     #$FF                    ; X: $FF a string, else FIN's mode:
        cmp     #'$'                    ; FM_ODD an integer, FM_DBL a
        beq     @got                    ; double, FM_SNG a single
        ldx     #FM_ODD
        cmp     #'%'
        beq     @got
.if DOUBLES
        ldx     #FM_DBL
        cmp     #'#'
        beq     @got
.endif
        ldx     #FM_SNG                 ; also for none, in the second time
        cmp     #'!'
        beq     @got
        tya
        beq     @def
        lda     DEFTBL-1,y              ; no suffix after all
        ldy     #0
        bra     @type
@got:   tya
        beq     @def                    ; from the DEF table
        jsr     CHRGET                  ; past the suffix
        bra     @paren
@def:   jsr     CHRGOT
.endif
@paren: cmp     #'('
        beq     :+
        cmp     #'['            ; brackets as subscripts (PTRGET)
        bne     @vdone
:
        ldy     #1                      ; depth
@p:     jsr     CHRGET
        cmp     #0
        bne     @past_syn
@to_syn: jmp     @syn
@past_syn:
        cmp     #'"'
        bne     @popen
@pq:    jsr     CHRGET                  ; a string in a subscript
        cmp     #0
        beq     @to_syn
        cmp     #'"'
        bne     @pq
        bra     @p
@popen: phy                             ; over a number's bytes
        pha
        ldy     #0
        jsr     cn_skip
        jsr     ADDON
        pla
        ply
        cmp     #'('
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
        jsr     o6_to_reply             ; the reply's next item
        beq     @redo                   ; too few items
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
        ldx     @kind                   ; checks keep stack headroom
        jsr     FIN
.if !DOUBLES
        ; FLAG: FITINT below reads VALTYP (VT_INT: FAC an integer). The S
        ; builds' FIN leaves VALTYP as it was (the D builds' sets it), so
        ; an X%=5 or a comparison before this INPUT would let 40000 for
        ; B% pass the range check and stop with Overflow at the
        ; assignment. (A STROUT in between, ?Redo from start or TRON's
        ; [n], used to set $FF and hide this; it takes no string now.)
        stz     VALTYP                  ; FIN made a single
.endif
        jsr     CHRGOT                 ; a bad number (12%, 40000X) asks
        beq     :+                      ; again before the range check,
        cmp     #','                    ; so with no Overflow, as
        bne     @redo                   ; PC-BASIC's INPUT
:       bit     @kind                   ; an integer out of range: the
        bvc     @ok                     ; same, before anything is assigned
        .assert FM_ODD = $40, error, "inp_check: bit tests FM_ODD as V"
        jsr     ROUND_FAC
        jsr     FITINT
        jcs     OVERFLOW
@ok:    stz     input_fin_sp
        bra     @next
@after: beq     @next                   ; the item must end the reply
        cmp     #','                    ; or come before a ","
        bne     @redo
@next:  jsr     o6_to_list              ; the next variable
        beq     @last
        cmp     #','
        bne     @syn
        jsr     CHRGET
        jmp     @var
@last:  ldx     INPTR                   ; too many items (INPTR is in
        lda     INBUF1,x                ; INBUF, page 0: frame >INBUF1)
        bne     @redo
        lda     #$00                    ; self-modified: the list's start
@start = * - 1
        ldy     #$00
@starth = * - 1
        jmp     txt_set
@redo:  stz     input_fin_sp
        pla                             ; RESPERR returns to NEWSTT
        pla
        jmp     RESPERR
@syn:   jmp     SYNERR
@kind:  .byte   0
.if DIALECT = 5
inp_fm: .byte   FM_SNG, FM_DBL, FM_ODD, $FF     ; by name_scan's type
.endif

; ----------------------------------------------------------------------------
; "READ" STATEMENT
; ----------------------------------------------------------------------------
READ:
        ldx     DATPTR
        ldy     DATPTR+1
        lda     #$98                ; READ
        .byte   $2C                 ; BIT abs — skip next 2 bytes
                                    ; (it reads zero page $A9, the lda's
                                    ; bytes; its N, V and Z are not read:
                                    ; PROCESS_INPUT_LIST sets them anew)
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
        jsr     PTRFOR              ; file.s
        jsr     o6_to_reply         ; the end of this DATA: READ goes
        beq     FINDATA             ; on to the next (INPUT never ends
                                    ; early: inp_check saw to that)

; ----------------------------------------------------------------------------
INSTART:
        jsr     CHRGET
        bit     VALTYP
        bpl     L2B34
        sta     CHARAC
        cmp     #$22                ; Flags: a quote leaves C=1 (CMP
        beq     L2B1D               ; equal): the ADC below steps past it
        lda     #$3A                ; ':' as terminator
        ldx     INPUTFLG            ; INPUT: a ":" is part of the string,
        bne     :+                  ; as GW-BASIC's FLGINP has it
        lda     #','
:       sta     CHARAC
        lda     #$2C                ; ',' as terminator
        clc
L2B1D:
        sta     ENDCHR
        lda     TXTPTR              ; its 64 KB address (STRLT2)
        ldy     TXTPG
        adc     #$00                ; C=1 from INSTART's CMP #$22: past
        bcc     L2B28               ; the quote; C=0 (CLC): not
        iny
L2B28:
        jsr     STRLT2
        jsr     POINT
        jsr     PUTSTR
        bra     INPUT_MORE

; ----------------------------------------------------------------------------
L2B34:
        ; An empty field is 0 (FIN of nothing). A still holds
        ; CHRGET's char and C its "C=0 iff digit" signal, which FIN
        ; needs. For INPUT, inp_check has read this item already, with
        ; a too-big number and an integer out of range asking again, so
        ; neither happens here. READ keeps the errors. The number is read
        ; as the variable takes it (var_fin, float.s, which keeps A and
        ; the flags for FIN).
        jsr     var_fin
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
        jsr     o6_to_list
        beq     INPDONE
        jsr     CHKCOM
        bra     PROCESS_INPUT_ITEM

; ----------------------------------------------------------------------------
; DATAN is a scan (text.s): it goes on in SCN, across pages.
FINDATA:
        jsr     DATAN               ; A: the byte it stopped at (0 or ":")
        SCN_INY
        tax
        bne     L2B7C
        ldx     #ERR_NODATA
        SCN_INY
        lda     (SCN),y
        beq     GERR
        SCN_INY
        lda     (SCN),y
        sta     Z8C
        SCN_INY
        lda     (SCN),y
        SCN_INY
        sta     Z8C+1
L2B7C:
        lda     (SCN),y             ; the statement's first word, past
        cmp     #' '                ; any spaces (GW-BASIC's DATLOP reads
        bne     :+                  ; it with CHRGTR, GWMAIN.ASM 3025):
        SCN_INY                     ; 10 A=1: DATA 5 and an indented
        bra     L2B7C               ; 20   DATA 6 are found
:       tax
        jsr     scn_go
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
; ERRREENTRY is in message.s.
