; ============================================================
; fsdir.inc — the directory statements' shared helpers: FILES's group
; (OVE) and the other directory statements' (OVD) each assemble their
; own copy of this file, inside their own .scope (file.s), so each
; overlay holds what it needs and no group calls another
; (OVERLAY-PLAN). A fix here reaches both copies; resident code can't
; name these labels (they are scoped), and tools/link_dialect.py checks
; that nothing outside a group refers to its labels. Branches stay
; inside the copy: a target outside (resident code) is reached with a
; JMP or JSR.
; ============================================================

o5_fs_end:                              ; FILES and KILL: none is "File
        jsr     dir_close               ; not found"
        jsr     fs_give
        bit     fs_spec                 ; the spec's temporary, read for
        bpl     :+                      ; the last time
        jsr     fs_drop
:
        lda     fs_found
        beq     fs_notfound
o5_fs_rts:
        rts

fs_badname:
        ldx     #ERR_BADNAME
        .byte   $2C                     ; BIT abs: skips the next LDX (it
fs_notfound:                            ; reads $35A2, RAM)
        ldx     #ERR_NOTFOUND
        jmp     ERROR

; fs_eval_end — fs_eval for a name that ends the statement, checked
; before any OS call, as OPEN checks it.
fs_eval_end:
        jsr     fs_eval
        jmp     CHKEND

; fs_borrow — a frame borrowed from the cache into fs_fr+X. X kept; A
; = the frame, Y changed.
fs_borrow:
        phx
        jsr     pg_borrow
        plx
        sta     fs_fr,x
        rts

; fs_skip — X+1 bytes off the XSTACK: A = the last. X = $FF; Y kept.
fs_skip:
:       lda     RIA_XSTACK
        dex
        bpl     :-
        rts

; fs_page — INDEX = the start of borrowed frame A (0 to 2: fs_fr). A
; and X changed.
fs_page:
        tax
        lda     fs_fr,x
        sta     INDEX+1
        stz     INDEX
        rts

; ria_push_ram — push A bytes at INDEX in plain RAM (a borrowed frame)
; onto RIA_XSTACK in reverse order, as extra.s's ria_push_name does for
; a string: no lookup, no pin. A, X and Y changed. None pushes nothing
; (o5_fs_rts, above: in reach in each copy).
ria_push_ram:
        tay
        beq     o5_fs_rts
        jsr     str_ram                 ; (string.s)
        jmp     rp_loop                 ; (extra.s)

; ------------------------------------------------------------
; fs_setup — for FILES and a KILL with a pattern: frame A borrowed, the
; spec taken (if fs_spec bit 7 is set: else none) and copied to it.
; fs_found = 0.
; ------------------------------------------------------------
fs_setup:
        stz     fs_found
        stz     fs_len
        bit     fs_spec
        bpl     :+
        jsr     fs_take
:       ldx     #0
        jsr     fs_borrow
; fs_copy — the fs_len bytes at INDEX (a 64 KB address: the spec) to
; frame A, then a 0. fs_dlen = its directory part's length (up to its
; last "/", "\" or ":"); fs_pat = the pattern after it, or fs_all when
; there is none.
fs_copy:
        scr_hold SC_FILES, st_u, 4, fs_pat, 2
        jsr     fs_path
        ldy     #0
        sty     fs_dlen
@copy:  cpy     fs_len
        beq     @end
        jsr     idx_rd                  ; (string.s: the spec may cross a
        sta     (STRNG1),y              ; page)
        iny
        cmp     #'/'
        beq     @dir
        cmp     #'\'
        beq     @dir
        cmp     #':'
        bne     @copy
@dir:   sty     fs_dlen                 ; the directory part so far
        bra     @copy
@end:   lda     #0                      ; (Y: 255 at most)
        sta     (STRNG1),y
        lda     STRNG1+1
        ldx     fs_dlen
        cpy     fs_dlen
        bne     :+
        lda     #>fs_all                ; no pattern: every name
        ldx     #<fs_all
:       stx     fs_pat
        sta     fs_pat+1
        rts
fs_all: .byte   "*", 0

; fs_path — STRNG1 = the spec, frame A.
fs_path:
        stz     STRNG1
        lda     fs_fr
        sta     STRNG1+1
        rts

; fs_pushdir — push the directory part for an OS call.
fs_pushdir:
        jsr     fs_path
        ldy     fs_dlen
        beq     @done
:       dey
        lda     (STRNG1),y
        sta     RIA_XSTACK
        tya
        bne     :-
@done:  rts

; fs_opendir — open the directory part (none: the current directory).
fs_opendir:
        jsr     fs_pushdir
        ldx     #RIA_OP_OPENDIR
        jsr     os_do
        sta     dir_fd
        rts

; fs_readdir — the next entry that matches: C=0, its name at INDEX
; (frame B), fs_nlen, fs_attr and its size in fs_num's low 4 bytes. C=1
; at the end. X = the name's length when C=0 (fs_match: not 0).
; Ctrl-C is a Break. An entry the OS cannot read (ENOENT or
; EACCES) is skipped, as the OS goes on to the next one.
fs_readdir:
        jsr     ISCNTC
        lda     dir_fd
        ldx     #RIA_OP_READDIR
        jsr     o6_callx                ; (extra.s)
        bpl     fs_rd_got
        lda     RIA_ERRNO
        cmp     #1                      ; ENOENT
        beq     fs_readdir
        cmp     #3                      ; EACCES
        beq     fs_readdir
        jmp     os_error
fs_rd_got:
        scr_hold SC_FSNUM, fs_num, 5
        ldx     #<-4                    ; fsize, to fs_num (fs_entry)
:       lda     RIA_XSTACK
        sta     z:fs_num+4,x            ; (zero page: it wraps)
        inx
        bne     :-
        ldx     #8                      ; fdate, ftime, crdate, crtime,
        jsr     fs_skip                 ; then fattrib
        sta     fs_attr
        ldx     #12                     ; altname
        jsr     fs_skip
        lda     #1                      ; the name, to frame B
        jsr     fs_page
        jsr     fs_name
        sty     fs_nlen
        sec                             ; (SEC keeps Z: fs_name's)
        beq     @rts                    ; an empty name: the end
        lda     fs_attr
        and     #FA_HIDSYS
        bne     fs_readdir
        jsr     fs_match
        bcs     fs_readdir
@rts:   rts

; fs_name — the XSTACK's text to INDEX, up to its 0 (copied too; past
; the data the XSTACK reads 0), and the rest dropped: A = Y = its
; length, Z from it.
fs_name:
        ldy     #0
:       lda     RIA_XSTACK
        sta     (INDEX),y
        beq     :+
        iny
        bne     :-
:       ria_zxstack
        tya
        rts

; fs_match — C=0 when the name at INDEX (0 at its end) matches the
; pattern at fs_pat: "*" any run, "?" any one character, letters in
; either case, "." like any other; at the end of the name, the pattern
; may still have "*"s.
fs_match:
        ldy     #0                      ; Y: the pattern, X: the name
        ldx     #0
        stz     fs_star                 ; no "*" seen
@loop:  phy
        txa
        tay
        lda     (INDEX),y
        ply
        cmp     #0
        beq     @end
        jsr     dialect_upper
        sta     fs_ch
        lda     (fs_pat),y
        cmp     #'*'
        bne     :+
        iny                             ; try it matching nothing first
        sty     fs_star                 ; (the place after it: not 0)
        stx     fs_starn
        bra     @loop
:       cmp     #'?'
        beq     @one
        jsr     dialect_upper
        cmp     fs_ch                   ; (not 0: the pattern's end is no
        bne     @back                   ; match)
@one:   iny
        inx
        bra     @loop
@back:  ldy     fs_star                 ; the last "*" takes one more
        beq     @no
        inc     fs_starn
        ldx     fs_starn
        bra     @loop
@end:   lda     (fs_pat),y              ; the name is done
        cmp     #'*'
        bne     :+
        iny
        bra     @end
:       cmp     #1                      ; C=0 when at the pattern's end
        rts
@no:    sec
        rts
