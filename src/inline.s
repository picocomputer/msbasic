.segment "CODE"

INLIN:
        ldx #$00
@loop:
        jsr GETLN
        cmp #$03                  ; Ctrl-C sentinel from CHRIN's
        beq @cancel               ; @sigint — see input.s for the
                                  ; cmp/bne/sec/jmp CONTROL_C_TYPED
                                  ; that turns A=$03 into "?BREAK IN"
        cmp #$0D                  ; CR terminates the line
        beq @done
        cpx #LINE_MAX             ; at most LINE_MAX characters (the line
        bcs @loop                 ; editor and LOAD give no more): any
        sta INBUF,x               ; more, up to the CR, are dropped
        inx
        bra @loop
@done:                            ; A = $0D
        lda #$00
        bra @term                 ; signal "normal exit" via A=0
@cancel:                          ; A = 3 already: "cancel"
        ldx #$00                  ; throw away anything accumulated
@term:
        stz INBUF,x         ; null-terminate (X=0 if @cancel,
                                  ; accumulated count if @done)
        ldx #<(INBUF-1)
        ldy #>(INBUF-1)
        rts                       ; X/Y = INBUF-1, A = signal

; GETLN is indirected through getln_vec so LOAD can hook it: when LOAD is
; active, the vector points at lsav_load_chrin which reads from the file
; instead of con:. The vector is initialized to CHRIN in init_io.
GETLN:
        jmp (getln_vec)
