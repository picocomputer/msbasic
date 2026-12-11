; Dialect loader. The boot ROM installs it at SYS_PAGE, where it stays for
; as long as BASIC runs; every dialect calls it there to switch to another.
; See system.inc for the entry points and the hand-off block.
;
; A dialect asset, ROM:dialect-<label>.bin, is a 2-byte load address, low
; byte first, then the image. The loader reads the image to that address
; and jumps to it. The image must end at or below SYS_IMAGE_TOP.
;
; It uses no zero page and no RAM outside the system page, so a failed
; attempt returns to a dialect that is exactly as it was.

.segment "LOADER"

        jmp     load                    ; SYS_LOAD
        jmp     probe                   ; SYS_PROBE

; ------------------------------------------------------------
; probe: C=0 when ROM:dialect-<label>.bin opens. Changes nothing.
; ------------------------------------------------------------
probe:
        jsr     open_asset
        bcs     @ret
        jsr     close_a
        clc
@ret:   rts

; ------------------------------------------------------------
; load: open, read the header, then read the image over whatever is
; there and jump to it. Returns C=1 only before anything is written.
; ------------------------------------------------------------
load:
        jsr     open_asset
        bcc     :+
        rts
:       sta     fd
        lda     #2                      ; count = 2, one byte: fits signed
        sta     RIA_XSTACK
        lda     fd
        sta     RIA_A
        lda     #RIA_OP_READ_XSTACK
        jsr     call
        cmp     #2
        bne     @bad                    ; short or failed (A=$FF) read
        lda     RIA_XSTACK
        sta     @store+1
        sta     start
        lda     RIA_XSTACK
        sta     @store+2
        sta     start+1
        cmp     #>SYS_IMAGE_TOP
        bcs     @bad                    ; would start in the system page
        cmp     #$02
        bcs     @good                   ; not in zero page or stack
@bad:   stz     RIA_OP                  ; drop anything left on the XSTACK
        lda     fd
        jsr     close_a
        sec
        rts
@good:
        ; Past here the running dialect is overwritten: no way back.
        ldy     #$FF
@label: iny                             ; copy the label, upper case
        jsr     getc
        sta     SYS_LABEL,y
        beq     @copied
        cmp     #'a'
        bcc     @label
        cmp     #'z'+1
        bcs     @label
        and     #$DF
        sta     SYS_LABEL,y
        bra     @label
@copied:
        ldx     #$FF
        txs
@chunk: lda     #$00                    ; count = 255, high byte first
        sta     RIA_XSTACK
        lda     #$FF
        sta     RIA_XSTACK
        lda     fd
        sta     RIA_A
        lda     #RIA_OP_READ_XSTACK
        jsr     call
        bmi     fatal
        tay
        beq     @eof
@byte:  lda     @store+2                ; below SYS_IMAGE_TOP?
        cmp     #>SYS_IMAGE_TOP
        bcc     @below
        bne     fatal                   ; image runs into the system page
        lda     @store+1
        cmp     #<SYS_IMAGE_TOP
        bcs     fatal
@below: lda     RIA_XSTACK
@store:  sta     $FFFF
        inc     @store+1
        bne     :+
        inc     @store+2
:       dey
        bne     @byte
        bra     @chunk
@eof:   lda     fd
        jsr     close_a
        jmp     (start)

; Part of the image is in memory and the rest is not: nothing can run.
fatal:
        stz     RIA_OP
        lda     #'?'
        sta     RIA_XSTACK
        lda     #1                      ; stdout
        sta     RIA_A
        lda     #RIA_OP_WRITE_XSTACK
        jsr     call
        lda     #1
        sta     RIA_A
        lda     #RIA_OP_EXIT
        sta     RIA_OP
:       bra     :-

; ------------------------------------------------------------
; open_asset: A/X = label. Opens ROM:dialect-<label>.bin read-only.
; C=0, A=fd on success. C=1 on failure, or for a label that is empty or
; longer than SYS_LABEL_MAX.
; ------------------------------------------------------------
open_asset:
        sta     getc+1
        stx     getc+2
        ldy     #$FF
@len:   iny
        cpy     #SYS_LABEL_MAX+1
        bcs     @fail
        jsr     getc
        bne     @len
        tya
        beq     @fail
        ldx     #suffix_len-1           ; the path goes on from its end
@suf:   lda     suffix,x
        sta     RIA_XSTACK
        dex
        bpl     @suf
@lab:   dey
        jsr     getc
        sta     RIA_XSTACK
        tya
        bne     @lab
        ldx     #prefix_len-1
@pre:   lda     prefix,x
        sta     RIA_XSTACK
        dex
        bpl     @pre
        lda     #O_RDONLY
        sta     RIA_A
        lda     #RIA_OP_OPEN
        jsr     call
        bmi     @fail
        clc
        rts
@fail:  sec
        rts

getc:   lda     $FFFF,y                 ; operand set by open_asset
        rts

close_a:
        sta     RIA_A
        lda     #RIA_OP_CLOSE
call:   sta     RIA_OP                  ; start an API call and wait for it
        jmp     RIA_SPIN

prefix: .byte   "ROM:dialect-"
prefix_len = * - prefix
suffix: .byte   ".bin"
suffix_len = * - suffix

fd:     .byte   0
start:  .word   0

        .assert * <= SYS_MODE, error, "loader runs into the hand-off block"
