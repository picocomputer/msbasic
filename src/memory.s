; generic stack and memory management code
; this code is identical across all versions of
; BASIC

.segment "CODE"

; ----------------------------------------------------------------------------
; CALLED BY "NEXT" AND "FOR" TO SCAN THROUGH
; THE STACK FOR A FRAME WITH THE SAME VARIABLE.
;
; (FORPNT) = ADDRESS OF VARIABLE IF "FOR" OR "NEXT"
;    = $XXFF IF CALLED FROM "RETURN"
;    <<< BUG: SHOULD BE $FFXX >>>
;
;    RETURNS .NE. IF VARIABLE NOT FOUND,
;    (X) = STACK PNTR AFTER SKIPPING ALL FRAMES
;
;    .EQ. IF FOUND
;    (X) = STACK PNTR OF FRAME FOUND
; FLAG: found (Z=1) always comes with C=1, from the CMP that matched;
; flow1.s's dialect 4 FOR adds that 1 in its ADC #(BYTES_PER_FRAME-3).
; Not found: Z=0 and A = the token of the frame it stopped at (RETURN
; tests it for GOSUB, flow2.s POP). It passes WHILE frames, as
; GW-BASIC's FNDFOR (GWMAIN.ASM 306-321): NEXT and RETURN drop them.
; It also finds a WHILE frame whose WEND's place is TXTPTR, for WHILE
; and WEND (wh_find, flow1.s; GW-BASIC's FNDWND), with Z=1, C=1 as
; above. FLAG: NEXT, RETURN and FOR never find one so:
; their TXTPTR is past a NEXT, a name or a RETURN, or (FOR) at the end
; of the start value's expression, never where the CHRGET after a WEND
; token leaves it (a WEND token ends an expression with TXTPTR at the
; token itself). So FOR, which takes a found frame as a FOR one (dialect
; 4's ADC #(BYTES_PER_FRAME-3); dialect 5's walk from L2279, on from
; L229A), only ever finds a FOR frame.
; wh_find sets FORPNT+1 to $FF, as RETURN does, so no FOR frame matches
; there.
; At the stack's top (X = STACK_TOP) the walk ends, not found, with A =
; $FF, no frame's token: the byte there, $0200, is in_len or the like
; (defines.s), and a typed line of a FOR, WHILE or GOSUB token's length
; would read as that frame.
; ----------------------------------------------------------------------------
GTFORPNT:
        tsx
        inx
        inx
        inx
        inx
L2279:
        cpx     #STACK_TOP      ; past the last frame: none
        beq     gtf_top
        lda     STACK+1,x
        cmp     #TOKEN_FOR
        bne     gtf_while
        lda     FORPNT+1
        bne     L228E
        lda     STACK+2,x
        sta     FORPNT
        lda     STACK+3,x
        sta     FORPNT+1
L228E:
        cmp     STACK+3,x
        bne     L229A
        lda     FORPNT
        cmp     STACK+2,x
        beq     L22A1
L229A:
        txa
        clc
        adc     #BYTES_PER_FRAME
gtf_add:
        tax
        bne     L2279
L22A1:
        rts
gtf_top:
        txa                     ; ($FF: Z=0)
        rts
gtf_while:
        cmp     #TOKEN_WHILE
        bne     L22A1           ; Z=0, A the token: not found
        lda     STACK+WH_WEND,x ; wh_find's WHILE frame? (see above)
        cmp     TXTPTR          ; (a 64 KB place: TXTPTR's low byte,
        bne     :+              ; TXTPG)
        lda     STACK+WH_WEND+1,x
        cmp     TXTPG
        beq     L22A1           ; Z=1, C=1: found
:       txa
        clc
        adc     #WH_FRAME
        bra     gtf_add

; ----------------------------------------------------------------------------
; CHECK IF ENOUGH ROOM LEFT ON STACK
; FOR "FOR", "GOSUB", OR EXPRESSION EVALUATION
; ----------------------------------------------------------------------------
CHKMEM:
        asl     a
        adc     #SPACE_FOR_GOSUB
        bcs     MEMERR
        sta     INDEX
        tsx
        cpx     INDEX
        bcc     MEMERR
        rts

