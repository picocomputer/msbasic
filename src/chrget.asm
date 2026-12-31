; CHRGET — the next character of the program, in zero page.
;
; Self-modifying: TXTPTR is the operand of its lda. It starts at $0200
; (INBUF1, page 0's frame), as TXTPG starts at 0 (init.asm).
;
; TXTPTR is a RAM address: the cursor in the frame that holds its page
; of the 64 KB, whose number is TXTPG (text.asm). When the cursor runs off
; its page (1 time in 256), chr_page brings in the next page and points
; TXTPTR+1 at its frame. X and Y are kept, as ever.

.in chrget.CHRCODE
CHRGET:
        inc     TXTPTR
        bne     :+
        jsr     chr_page        ; on to the next page (text.asm)
:
CHRGOT:                        ; re-entry that re-tests the current char
        lda     TXTPTR: $0200  ; the lda's absolute operand (the cursor)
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
.end
