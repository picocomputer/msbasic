; Dialect loader. The boot ROM installs it at the top of RAM, where it
; stays for as long as BASIC runs: its code from SYS_LOADER up, and its
; entry, a JMP, at SYS_LOAD. Every dialect calls it there to switch to
; another. See system.inc for how to call it.
;
; A dialect asset, ROM:dialect-<label>.bin, is a 2-byte load address, low
; byte first, then the image. The loader reads the image to that address
; and jumps to it. The image must end at or below SYS_LOADER.
;
; It uses no RAM outside its own and the stack, and no zero page at all,
; so a failed attempt returns to a dialect that is exactly as it was.

.segment "LOADER"

; The ROM puts this segment at LOADER_FILE (basic.FC80, CMakeLists.txt),
; so it starts with the room from there up to SYS_LOADER.
LOADER_FILE = $FC80
        .res    SYS_LOADER - LOADER_FILE

; ------------------------------------------------------------
; load: open, read the header, then read the image over whatever is
; there and jump to it. Returns C=1 only before anything is written.
; A/X = the label's pointer; the caller pushed the mode, then the fd.
; ------------------------------------------------------------
load:
        .assert * = SYS_LOADER, error, "the loader must start at SYS_LOADER"
        sta     getc+1                  ; the label's pointer
        stx     getc+2
        ; Open ROM:dialect-<label>.bin read-only. C=1 on failure, or for a
        ; label that is empty or longer than SYS_LABEL_MAX.
        ldy     #$FF
@len:   iny
        cpy     #SYS_LABEL_MAX+1
        bcs     @fail
        jsr     getc
        bne     @len
        tya
        beq     @fail
        ; The path goes on the XSTACK last byte first: path, from its end,
        ; with the label (Y bytes) where path has its 0.
        ldx     #path_len-1
        bra     @path
@lab:   dey                             ; the label, from its end; Y = 0
        jsr     getc                    ; after it, and on to @next
        sta     RIA_XSTACK
        tya
        bne     @lab
@next:  dex
        bmi     @open
@path:  lda     path,x
        beq     @lab                    ; the label's place
        sta     RIA_XSTACK
        bra     @next
@open:  lda     #O_RDONLY
        sta     RIA_A
        lda     #RIA_OP_OPEN
        jsr     call
        bpl     :+                      ; N: RIA_SPIN's (its LDX): failed
@fail:  sec
        rts
:       sta     fd
        lda     #2                      ; count = 2, one byte: fits signed
        jsr     read
        cmp     #2
        bne     @bad                    ; short or failed (A=$FF) read
        lda     RIA_XSTACK
        sta     @store+1
        sta     @start+1
        lda     RIA_XSTACK
        sta     @store+2
        sta     @start+2
        cmp     #>SYS_LOADER
        bcs     @bad                    ; would start in the loader
        cmp     #$02
        bcs     @good                   ; not in zero page or stack
@bad:   stz     RIA_OP                  ; drop anything left on the XSTACK
        lda     fd
        jsr     close_a
        sec
        rts
@good:
        ; Past here the running dialect is overwritten: no way back. Above
        ; the JSR's return address are the fd, then the mode, which are kept
        ; on the new stack; the image is not in the stack page.
        tsx
        ldy     $0103,x                 ; the fd
        lda     $0104,x                 ; the mode
        ldx     #$FF
        txs
        pha
        phy
@chunk: stz     RIA_XSTACK              ; count = 255, high byte first
        lda     #$FF
        jsr     read
        bmi     fatal                   ; N: RIA_SPIN's (its LDX)
        tay
        beq     @eof
@byte:  lda     @store+2                ; below SYS_LOADER?
        cmp     #>SYS_LOADER
        bcc     @below
        bne     fatal                   ; image runs into the loader
        lda     @store+1
        cmp     #<SYS_LOADER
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
        plx                             ; the fd
        pla                             ; the mode
@start: jmp     $FFFF                   ; operand set from the header

; Part of the image is in memory and the rest is not: nothing can run.
fatal:
        stz     RIA_OP
        lda     #'?'
        sta     RIA_XSTACK
        lda     #1                      ; stdout
        ldx     #RIA_OP_WRITE_XSTACK
        jsr     callx
        lda     #1
        sta     RIA_A
        stz     RIA_X                   ; (X is the code's high byte)
        lda     #RIA_OP_EXIT
        sta     RIA_OP
:       bra     :-

getc:   lda     $FFFF,y                 ; operand set by load
        rts

; read: read from fd onto the XSTACK; A = the count's low byte, pushed
; last. Returns as RIA_SPIN: A = the bytes read, N from its LDX.
read:   sta     RIA_XSTACK
        lda     fd
        ldx     #RIA_OP_READ_XSTACK
        bra     callx

close_a:
        ldx     #RIA_OP_CLOSE
callx:  sta     RIA_A
        txa
call:   sta     RIA_OP                  ; start an API call and wait for it
        jmp     RIA_SPIN

path:   .byte   "ROM:dialect-", 0, ".bin"  ; 0: the label goes there
path_len = * - path

fd:     .byte   0

        .assert * = SYS_LOAD, error, "the loader must end where SYS_LOAD starts: move SYS_LOADER (system.inc)"
        jmp     load                    ; SYS_LOAD
