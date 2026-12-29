; ----------------------------------------------------------------------------
; scheck.asm — the scratch run's check (ram.asm, THE SCRATCH RUN), in the
; test build made with BASIC_SCRATCH_CHECK (preset rp6asm/TestZeroPage)
; only. The windows are marked in the source with scr_take, scr_drop
; and the rest (macros.asm), which call in here.
;
; scr_own has a byte for each byte of the run: the id (SC_, macros.asm)
; of who holds it, 0 nobody. A take of a byte another id holds is a
; stop: a line on the terminal,
;       ?Scratch tt/hh at aa
; tt who wanted it, hh who holds it, aa the byte's address, all in hex,
; and then the statement ends with error 21, Unprintable error. So a
; case run under this build fails on any two that meet.
;
; scr_dep counts each id's takes that are not dropped yet, so a routine
; that takes may call another that takes the same (the arithmetic's,
; all over): the bytes are let go, and filled with junk, only when the
; first of them drops. One id is used for one set of rows, or for
; routines that never run inside each other.
;
; Junk goes in wherever the rules say the bytes are dead: in a window's
; bytes when it ends (scr_drop), in the whole run at NEWSTT, at the
; prompt, after an error or a Break and at a start (scr_all), and at
; FRMEVL's start and end (scr_ev): X, TEMP2, M and L, or inside
; mr_name's only what its FIN, fp_whole and arithmetic write, M+0 to
; +8, +10, +11 and L. A value read after that shows as a wrong answer
; in a case. The junk is a new byte each time, from SCRATCH_JUNK; with
; SCRATCH_JUNK 0 none is put in (it goes to sck_no), and all else runs
; in the same time: for telling a case that fails by the junk from one
; that fails because this build is slower.
;
; The tick is checked too (irq_ck): the run is copied as it starts and
; compared as it ends, and a byte that differs is a stop at the next
; scr_all (NEWSTT, the prompt, an error),
;       ?Scratch FF/hh at aa
; FF the tick, hh who held the byte then, aa its address.
;
; Everything here keeps A, X, Y and the flags, and uses no zero page.
; The tick calls none of it.
; ----------------------------------------------------------------------------
.if SCRATCH_CHECK
.segment CODE

scr_own:        .res    SCR_LEN         ; who holds each byte; 0: nobody
scr_dep:        .res    SC_IDS          ; each id's takes not dropped
sck_sv:         .res    SCR_LEN         ; scr_hide's: the holders put by
scr_seen:       .res    SC_IDS          ; not 0: the id has taken, since
                                        ; the start (for a case to PEEK)
sck_mr:         .byte   0               ; not 0: in mr_name's FRMEVL
sck_jb:         .byte   SCRATCH_JUNK    ; the junk last used
sck_arg:        .res    8               ; the call's id, rows, and each
                                        ; row's first byte and count
sck_len:        .byte   0               ; sck_arg's bytes
sck_n:          .byte   0               ; a row's bytes left
sck_k:          .byte   0               ; bit 7: the row keeps its values
sck_any:        .byte   0               ; not 0: a byte is held, or a count
                                        ; is not 0 (scr_al has work)
sck_ic:         .res    SCR_LEN         ; irq_ck's: the run as the tick began
sck_ia:         .byte   0               ; its A
sck_ix:         .byte   0               ; not 0: the tick changed the run's
                                        ; byte sck_ix - 1
.if SCRATCH_JUNK == 0
sck_no:         .res    SCR_LEN
sck_fill        = sck_no
.else
sck_fill        = scr_run               ; where the junk goes
.end

; sck_in — the bytes after the caller's JSR to sck_arg, its return address
; moved past them. The caller has pushed P, A, X and Y, in that order.
sck_in:
        cld
        tsx
        lda     STACK+7,x
        sta     sck_rd+1
        lda     STACK+8,x
        sta     sck_rd+2
        ldy     #2
        jsr     sck_rd                  ; the rows: 2 bytes each
        asl     a
        inc     a
        inc     a
        sta     sck_len
        ldy     #0
:       iny
        jsr     sck_rd
        sta     sck_arg-1,y
        cpy     sck_len
        bne     :-
        clc
        lda     STACK+7,x
        adc     sck_len
        sta     STACK+7,x
        bcc     :+
        inc     STACK+8,x
:       rts
sck_rd:  lda     $FFFF,y                 ; self-modified: the JSR's last byte
        rts

; sck_junk — A = a new junk byte.
sck_junk:
        lda     sck_jb
        clc
        adc     #$53
        sta     sck_jb
        rts

; scr_tk, scr_hd — scr_take's and scr_hold's.
scr_tk: php
        pha
        phx
        phy
        jsr     sck_in
        jsr     sck_mark
        ldx     sck_arg
        inc     scr_dep,x
sck_out: ply
        plx
        pla
        plp
        rts
scr_hd: php
        pha
        phx
        phy
        jsr     sck_in
        jsr     sck_mark
        jmp     sck_out
sck_mark:
        sty     sck_any                 ; (not 0: sck_in's)
        ldx     sck_arg
        lda     #1
        sta     scr_seen,x
        ldy     #2
@row:   ldx     sck_arg,y
        lda     sck_arg+1,y
        and     #$7F
        sta     sck_n
@byte:  lda     scr_own,x
        beq     :+
        cmp     sck_arg
        beq     :+
        jmp     sck_stop
:       lda     sck_arg
        sta     scr_own,x
        inx
        dec     sck_n
        bne     @byte
        iny
        iny
        cpy     sck_len
        bne     @row
        rts

; scr_dr — scr_drop's. A drop whose window an unwind has ended already
; (scr_all, scr_kill) finds no byte its own and does nothing.
scr_dr: php
        pha
        phx
        phy
        jsr     sck_in
        ldx     sck_arg
        lda     scr_dep,x
        beq     :+
        dec     scr_dep,x
        beq     :+
        jmp     sck_out                 ; an inner one
:       ldy     #2
@row:   ldx     sck_arg,y
        lda     sck_arg+1,y
        sta     sck_k
        and     #$7F
        sta     sck_n
@byte:  lda     scr_own,x
        cmp     sck_arg
        bne     :+
        stz     scr_own,x
        bit     sck_k
        bmi     :+
        jsr     sck_junk
        sta     sck_fill,x
:       inx
        dec     sck_n
        bne     @byte
        iny
        iny
        cpy     sck_len
        bne     @row
        jmp     sck_out

; scr_sw — scr_sweep's.
scr_sw: php
        pha
        phx
        phy
        jsr     sck_in
        ldy     #2
@row:   ldx     sck_arg,y
        lda     sck_arg+1,y
        sta     sck_n
@byte:  lda     scr_own,x
        bne     sck_stop
        jsr     sck_junk
        sta     sck_fill,x
        inx
        dec     sck_n
        bne     @byte
        iny
        iny
        cpy     sck_len
        bne     @row
        jmp     sck_out

; sck_stop — two meet at byte X of the run: sck_arg wanted it, A holds it.
sck_stop:
        sta     sck_n
        stx     sck_k
        jsr     scr_al
        lda     out_fd
        pha
        tty_fd  lda
        sta     out_fd
        ldx     #0
:       lda     sck_msg,x
        beq     :+
        jsr     chrout_raw              ; (console.asm: A, X and Y kept)
        inx
        bra     :-
:       lda     sck_arg
        jsr     sck_hex
        lda     #'/'
        jsr     chrout_raw
        lda     sck_n
        jsr     sck_hex
        ldx     #sck_at-sck_msg
:       lda     sck_msg,x
        beq     :+
        jsr     chrout_raw
        inx
        bra     :-
:       lda     sck_k
        clc
        adc     #scr_run
        jsr     sck_hex
        lda     #$0D
        jsr     chrout_raw
        lda     #$0A
        jsr     chrout_raw
        pla
        sta     out_fd
        ldx     #ERR_UNPRINT
        jmp     ERROR
sck_msg: .byte   $0D, $0A, "?Scratch ", 0
sck_at:  .byte   " at ", 0
sck_hex: pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     @dig
        pla
        and     #$0F
@dig:   cmp     #10
        bcc     :+
        adc     #'A'-'0'-10-1           ; (C=1)
:       adc     #'0'
        jmp     chrout_raw

; scr_al — scr_all's: nobody holds anything, and junk in the whole run.
scr_al: php
        pha
        phx
        cld
        ldx     sck_ix                  ; the tick wrote a byte of the run
        beq     :+
        stz     sck_ix
        dex
        lda     #$FF
        sta     sck_arg
        lda     scr_own,x
        jmp     sck_stop
:
        jsr     sck_junk                ; (one byte for all: it runs at
        ldx     #SCR_LEN-1              ; every statement)
:       sta     sck_fill,x
        dex
        bpl     :-
        stz     sck_mr
        lda     sck_any
        beq     @done
        ldx     #SCR_LEN-1
:       stz     scr_own,x
        dex
        bpl     :-
        ldx     #SC_IDS-1
:       stz     scr_dep,x
        dex
        bpl     :-
        stz     sck_any
@done:  plx
        pla
        plp
        rts

; irq_ck — the interrupt's vector in this build (init.asm): the tick
; (tick.asm irq, and the sound's SND_TICK and SND_CUT under it) must leave
; the run as it found it. The run is copied, irq runs with a return of
; its own on the stack, so its RTI comes back here with interrupts
; still off, and the run is compared: the first byte that differs, from
; the top, is kept in sck_ix for scr_al. A, X, Y and P as irq left them.
irq_ck: sta     sck_ia
        phx
        ldx     #SCR_LEN-1
:       lda     scr_run,x
        sta     sck_ic,x
        dex
        bpl     :-
        plx
        lda     #>@back
        pha
        lda     #<@back
        pha
        php                             ; (I is set, D clear: an interrupt)
        lda     sck_ia
        jmp     irq
@back:  pha
        phx
        ldx     #SCR_LEN-1
:       lda     scr_run,x
        cmp     sck_ic,x
        bne     @bad
        dex
        bpl     :-
        bra     @ok
@bad:   inx
        stx     sck_ix
@ok:    plx
        pla
        rti

; scr_kl — scr_kill's: the rows' holders let go of them, their counts 0.
; No junk: the code that goes on may read what it has there.
scr_kl: php
        pha
        phx
        phy
        jsr     sck_in
        ldy     #2
@row:   ldx     sck_arg,y
        lda     sck_arg+1,y
        sta     sck_n
@byte:  lda     scr_own,x
        beq     :+
        stz     scr_own,x
        phx
        tax
        stz     scr_dep,x
        plx
:       inx
        dec     sck_n
        bne     @byte
        iny
        iny
        cpy     sck_len
        bne     @row
        jmp     sck_out

; scr_hi, scr_sh — scr_hide's and scr_show's: a row's holders to sck_sv
; and the row nobody's; and back.
scr_hi: php
        pha
        phx
        phy
        jsr     sck_in
        ldx     sck_arg+2
        ldy     sck_arg+3
:       lda     scr_own,x
        sta     sck_sv,x
        stz     scr_own,x
        inx
        dey
        bne     :-
        jmp     sck_out
scr_sh: php
        pha
        phx
        phy
        jsr     sck_in
        ldx     sck_arg+2
        ldy     sck_arg+3
:       lda     sck_sv,x
        sta     scr_own,x
        inx
        dey
        bne     :-
        jmp     sck_out

; scr_ev — scr_evl's, at FRMEVL's start and end (eval.asm FRMTYP): what an
; expression may write is dead there, so nobody may hold it, and junk
; goes in. A full one: X, TEMP2, M and L. Inside mr_name's (sck_mr): what
; a name, its subscripts and numbers write: M+0 to +8, +10, +11, +15,
; +16 (FIN's fin_mode and INDX) and L.
scr_ev: php
        pha
        lda     sck_mr
        bne     @mr
        pla
        plp
        scr_sweep SC_EV, TEMP3, 11, TEMP2, 24
        rts
@mr:    pla
        plp
        scr_sweep SC_MR, fp_u, 9, fp_u+10, 2, fp_fl, 8
        rts
.assert fp_fl+2 == fp_stk, "scr_ev: fp_fl, fp_sg and L in a row"
.assert TEMP2+24 == scr_end, "scr_ev: TEMP2, M and L in a row"
.end
