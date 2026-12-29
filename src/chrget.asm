; CHRGET — 25-byte self-modifying zp char-fetcher.
;
; Self-modifying: bytes 8-9 of the routine are the absolute
; operand of `lda $0200`. Stores into TXTPTR rewrite that operand
; before the lda runs; $0200 (INBUF1, page 0's frame) is where it
; starts, as TXTPG starts at 0 (init.asm).
;
; TXTPTR is a RAM address: the cursor in the frame that holds its page
; of the 64 KB, whose number is TXTPG (text.asm). When the cursor runs off
; its page (1 time in 256), chr_page brings in the next page and points
; TXTPTR+1 at its frame. X and Y are kept, as ever.

.segment CHRCODE
CHRGET:
        inc     TXTPTR
        bne     :+
        jsr     chr_page        ; on to the next page (text.asm)
:
CHRGOT:                        ; re-entry that re-tests the current char
        lda     TXTPTR: $0200  ; the lda's absolute operand (the cursor)
CHRGOT2:                       ; re-entry when A is already loaded
        cmp     #$3A
        bcs     :+
        cmp     #$20
        beq     CHRGET
        sec
        sbc     #$30
        sec
        sbc     #$D0
:
        rts

.assert * - CHRGET == 25, "CHRGET length error"
