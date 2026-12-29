.segment CODE

; ----------------------------------------------------------------------------
; CALLED BY "NEXT" AND "FOR" TO SCAN THROUGH
; THE STACK FOR A FRAME WITH THE SAME VARIABLE.
;
; (FORPNT) = ADDRESS OF VARIABLE IF "FOR" OR "NEXT",
;    $FFXX FROM wh_find
;
;    RETURNS .NE. IF VARIABLE NOT FOUND,
;    (X) = STACK PNTR AFTER SKIPPING ALL FRAMES
;
;    .EQ. IF FOUND
;    (X) = STACK PNTR OF FRAME FOUND
; FLAG: found (Z=1) always comes with C=1, from the CMP that matched;
; flow1.asm's dialect 4 FOR adds that 1 in its ADC #(BYTES_PER_FRAME-3).
; Not found: Z=0 and A = the token of the frame it stopped at (RETURN
; tests it for GOSUB, flow2.asm POP). It passes WHILE frames, as
; GW-BASIC's FNDFOR (GWMAIN.ASM 306-321): NEXT and RETURN drop them.
; It also finds a WHILE frame whose WEND's place is TXTPTR, for WHILE
; and WEND (wh_find, flow1.asm; GW-BASIC's FNDWND), with Z=1, C=1 as
; above. FLAG: NEXT, RETURN and FOR never find one so:
; their TXTPTR is past a NEXT, a name or a RETURN, or (FOR) at the end
; of the start value's expression, never where the CHRGET after a WEND
; token leaves it (a WEND token ends an expression with TXTPTR at the
; token itself). So FOR, which takes a found frame as a FOR one (dialect
; 4's ADC #(BYTES_PER_FRAME-3); dialect 5's walk from gtf_look, on from
; gtf_pass), only ever finds a FOR frame.
; wh_find sets FORPNT+1 to $FF, as RETURN does, so no FOR frame matches
; there.
; At the stack's top (X = STACK_TOP) the walk ends, not found, with A =
; $FF, no frame's token: the byte there, $0200, may be anything
; (defines.asm).
; ----------------------------------------------------------------------------
GTFORPNT:
        tsx
        inx
        inx
        inx
        inx
gtf_look:
        cpx     #STACK_TOP      ; past the last frame: none
        beq     gtf_top
        lda     STACK+1,x
        cmp     #TOKEN_FOR
        bne     gtf_while
        lda     FORPNT+1
        bne     @var
        lda     STACK+FR_VAR,x  ; NEXT with no name: any FOR frame
        sta     FORPNT
        lda     STACK+FR_VAR+1,x
        sta     FORPNT+1
@var:   cmp     STACK+FR_VAR+1,x
        bne     gtf_pass
        lda     FORPNT
        cmp     STACK+FR_VAR,x
        beq     gtf_rts
gtf_pass:
        txa
        clc
        adc     #BYTES_PER_FRAME
gtf_add:
        tax
        bne     gtf_look
gtf_rts:
        rts
gtf_top:
        txa                     ; ($FF: Z=0)
        rts
gtf_while:
        cmp     #TOKEN_WHILE
        bne     gtf_rts         ; Z=0, A the token: not found
        lda     STACK+WH_WEND,x ; wh_find's WHILE frame? (see above)
        cmp     TXTPTR          ; (a 64 KB place: TXTPTR's low byte,
        bne     :+              ; TXTPG)
        lda     STACK+WH_WEND+1,x
        cmp     TXTPG
        beq     gtf_rts         ; Z=1, C=1: found
:       txa
        clc
        adc     #WH_FRAME
        bra     gtf_add

; ----------------------------------------------------------------------------
; CHKMEM words, full — Out of memory (a jump to full) unless the stack has
; room for that many words and SPACE_FOR_GOSUB bytes over. X changed; C=1.
; ----------------------------------------------------------------------------
.macro CHKMEM words, full=MEMERR
        tsx
        cpx     #2*(words) + SPACE_FOR_GOSUB + 2
        jcc     full
.end

