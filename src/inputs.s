.segment "CODE"

; ------------------------------------------------------------
; INPUT$(n[,[#]f]), both dialects, as GW-BASIC's FIXINP (DSKCOM.ASM
; 768-865): n characters, 1 to 254 (the longest string, gc.s), from file f (its end is "Input past
; end"), or from the keyboard as typed: no echo, no line editing, each
; one waited for (A$=INPUT$(1) is the "press any key"). GW-BASIC reads
; INPUT$ as the INPUT token and a "$" (GWEVAL.ASM 741-744), and so do
; both dialects: FRM_ELEMENT comes here at INPUT, TXTPTR at it. Checked
; in GW-BASIC's order: n (Illegal function call past 255), the file
; (Bad file number; Bad file mode for output), the ")", and then n = 0
; (Illegal function call). Ctrl-C while a key is waited for is a Break
; at the statement's start (wr_wait), so CONT runs it again; what was
; read is lost, as in GW-BASIC. f_cur is kept round it, as GW-BASIC
; keeps PTRFIL (PRINT #2,INPUT$(3,#1)). f_cur 0, which no file has, is
; the keyboard here.
; ------------------------------------------------------------
INPUTS_FN:
        lda     f_cur
        pha
        jsr     CHRGET
        lda     #'$'
        jsr     SYNCHR
        jsr     CHKOPN
        jsr     GETBYT          ; X = n; A and the flags: CHRGOT's
        cpx     #255            ; (254 at most)
        beq     @to_IQERR
        phx
        stz     f_cur           ; the keyboard
        cmp     #','
        bne     @close
        jsr     CHRGET
        jsr     fnum_open       ; [#]f, open
        lda     #FM_OUTPUT
        jsr     fmode_not       ; X kept
        stx     f_cur
@close: jsr     CHKCLS
        pla                     ; n
        bne     @past_IQERR
@to_IQERR:
        jmp     IQERR
@past_IQERR:
        jsr     STRSPA          ; FAC: the new string, A long, made a
        jsr     PUTNEW          ; temporary at once: a Break or an error
        ldy     #0              ; on the way frees it (gc.s tmp_drop)
@next:  phy
        lda     f_cur
        beq     @key
        jsr     fget_req        ; one byte as any file is read (its wait,
        ply                     ; Ctrl-C, the look-ahead, the end), then
        jsr     @byte           ; as many more as there are, in one read
        cpy     FAC             ; (INPUT$(1,#f) needs no more)
        beq     @done
        ldx     f_cur
        lda     f_mode,x
        cmp     #FM_RANDOM      ; (a record: from its buffer)
        beq     @more
        phy                     ; DEST = the string, looked up before the
        ldx     LASTPT          ; bytes are on the XSTACK
        lda     1,x
        sta     DEST
        lda     2,x
        jsr     pg_w
        sta     DEST+1
        pla                     ; how many it needs
        pha
        eor     #$FF
        sec
        adc     FAC
        sta     RIA_XSTACK      ; (the high byte short-stacks to 0)
        lda     #RIA_OP_READ_XSTACK
        jsr     o5_fdop
        jmi     os_error
        tax
        ply
:       dex
        cpx     #$FF
        beq     @more
        lda     RIA_XSTACK
        sta     (DEST),y
        iny
        bra     :-
@key:   jsr     wr_wait         ; Ctrl-C: a Break (A, X, Y kept if not)
        lda     tty_fd
        jsr     o6_read1        ; Z=1: a key
        bne     @key
        lda     RIA_XSTACK
        cmp     #$03            ; the byte TTY: gives for a Ctrl-C: a
        bne     @put            ; Break once the latch shows it, else
        jsr     wr_wait         ; it is a character like any other
@put:   ply                     ; (PLY keeps A)
        jsr     @byte
@more:  cpy     FAC
        bne     @next
@done:  pla
        sta     f_cur
        rts
@byte:  ldx     LASTPT          ; A to its place: the slot's address
        inx                     ; (string.s: a 64 KB address, after the
        jsr     wr64            ; byte is off the XSTACK)
        iny
        rts
