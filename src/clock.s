.segment "CODE"

; ----------------------------------------------------------------------------
; DATE$ and TIME$, read and set, local time, both dialects (decision
; "Time"; batch M), as GW-BASIC's (GWSTS.ASM 1864-2195, the MS-DOS
; version). DATE$ is "mm-dd-yyyy" and TIME$ "hh:mm:ss" (DATEF, TIMEF),
; from TIME_GET and LOCALTIME. DATE$=s$ and TIME$=s$ (MIDSTMT, string.s,
; sends them here) read s$ as PRSDAT and PRSTIM do: an empty one is
; Illegal function call, and so is anything they refuse.
;   DATE$: m, "/" or "-", d, "/" or "-", y, and nothing more (owner,
;     2026-12-13: GW-BASIC takes anything after y). A number is one
;     digit or more; m and d past 255 are wrong. A year below
;     100 is 19yy from 78, else 20yy; 100 to 1977 or past 2099 is wrong.
;     Then the date must be a real one, 1980 or later, as MS-DOS's set
;     date call checks it under GW-BASIC (GW-BASIC 3.23 refuses 1978 and
;     1979 there; DOSBox's lets 4-31 through, MS-DOS does not).
;   TIME$: h, then each of ":" or "." and m, s and hundredths, as far as
;     s$ goes (TIME$="12" is 12:00:00); a separator must have a number
;     after it, and nothing may follow the last number (owner,
;     2026-12-13: GW-BASIC takes anything after the hundredths, which are
;     not used). h below 24, m and s below 60, hundredths below 100.
; The rest of the local time is kept: LOCALTIME's struct tm with the new
; date or time, tm_isdst -1 (not known), goes through MKTIME to
; TIME_SET. A call that fails is an OS error, through the one table:
; api.rst says TIME_SET fails with EACCES where the clock can't be set
; (Path/File Access Error).
; ----------------------------------------------------------------------------
; TIME_FN, DATE_FN — UNARY jumps here (no argument, as TIMER alone).
; The local time's struct tm (tm_get) and the format on top of it go to
; STRFTIME (api.rst, "Chaining API Calls"), whose %m %d %Y and %T are
; numbers, padded with zeros, in every locale: the text is its result.
TIME_FN:
        ldx     #clk_ft-clk_fmts
        .byte   $2C            ; BIT abs: skips the LDX ($xxA2: RAM)
DATE_FN:
        ldx     #clk_fd-clk_fmts
        phx
        jsr     tm_get
        plx
:       lda     clk_fmts,x      ; the format, its 0 first (on top of
        sta     RIA_XSTACK      ; the struct it needs it), its last
        dex                     ; letter next, down to the 0 before it
        lda     clk_fmts,x
        bne     :-
        lda     #RIA_OP_STRFTIME
        jsr     tm_call         ; A = the length (8 or 10)
        pha                     ; the text, off the XSTACK into FOUTBUF
        tax                     ; (plain RAM) before anything is looked
        beq     :++             ; up: a lookup may use the XSTACK
        ldy     #0
:       lda     RIA_XSTACK
        sta     FOUTBUF,y
        iny
        dex
        bne     :-
:       lda     #<FOUTBUF
        sta     INDEX
        lda     #>FOUTBUF
        sta     INDEX+1
        pla
        jsr     STRSPA          ; FAC: the new string, that long
        ldx     #$80            ; (string.s: from plain RAM)
        jsr     str_copy
        jmp     PUTNEW
clk_fmts:       .byte   0, "%T"
clk_ft:         .byte   0, "%m-%d-%Y"
clk_fd:         .byte   0

; clk_num — the number of the digits at INDEX+Y (a 64 KB address,
; string.s idx_rd), up to clk_len: clk_acc
; and A its low byte; Y past them. No digit, or past 65535 while it is
; multiplied by 10: Illegal function call (the digit added after that
; wraps, as GW-BASIC's GNUM16 adds it). X kept.
clk_num:
        phx
        ldx     #0              ; the digits taken
        stz     clk_acc
        stz     clk_acc+1
@d:     cpy     clk_len
        bcs     @rts
        jsr     idx_rd
        sec
        sbc     #'0'
        cmp     #10
        bcs     @rts
        pha                     ; the digit
        lda     clk_acc+1
        pha
        lda     clk_acc
        asl     clk_acc         ; * 4
        rol     clk_acc+1
        bcs     clk_iq          ; (ERROR drops what is pushed)
        asl     clk_acc
        rol     clk_acc+1
        bcs     clk_iq
        adc     clk_acc         ; + itself (C=0)
        sta     clk_acc
        pla
        adc     clk_acc+1
        sta     clk_acc+1
        bcs     clk_iq
        asl     clk_acc         ; * 2
        rol     clk_acc+1
        bcs     clk_iq
        pla
        adc     clk_acc         ; + the digit (C=0)
        sta     clk_acc
        bcc     :+
        inc     clk_acc+1
:       iny
        inx
        bra     @d
@rts:   txa
        beq     clk_iq          ; no digit (ERROR drops what is pushed)
        plx
        lda     clk_acc
        rts
; clk_num8 — clk_num, past 255 Illegal function call. A = it; X kept.
clk_num8:
        jsr     clk_num
        lda     clk_acc+1
        bne     clk_iq
        lda     clk_acc
        rts
clk_iq: jmp     IQERR
; clk_dsep — a date's "/" or "-" must come next; Y past it.
clk_dsep:
        cpy     clk_len
        bcs     clk_iq
        jsr     idx_rd
        iny
        cmp     #'/'
        beq     clk_rts
        cmp     #'-'
        bne     clk_iq
clk_rts:
        rts
; clk_tsep — a time's ":" or "." must come next (not at the end); Y past
; it.
clk_tsep:
        jsr     idx_rd
        iny
        cmp     #':'
        beq     clk_rts
        cmp     #'.'
        bne     clk_iq
        rts

; clk_stmt — MIDSTMT (string.s), through TIMER_STMT (events.s), for a
; function token that starts a statement, A = the token: DATE$= and
; TIME$=, else Syntax error.
clk_stmt:
        cmp     #TOKEN_DATE
        beq     :+
        cmp     #TOKEN_TIME
        jne     SYNERR
:       pha
        jsr     CHRGET          ; past the $FF
        jsr     CHRGET          ; and the token
        jsr     CHKEQ
        jsr     FRMSTK          ; A = the length, INDEX = the text (freed
        sta     clk_len         ; once read: clk_set)
        tax
        beq     clk_iq          ; empty (ERROR drops what is pushed)
        ldy     #0
        pla
        cmp     #TOKEN_TIME
        beq     @time
        jsr     clk_num8        ; DATE$: the month
        sta     clk_v+1
        jsr     clk_dsep
        jsr     clk_num8        ; the day
        sta     clk_v
        jsr     clk_dsep
        jsr     clk_num         ; the year, which must end it
        cpy     clk_len
        bne     @iq
        ldx     clk_acc+1
        bne     @full
        cmp     #100
        bcs     @full
        cmp     #78             ; yy: 19yy from 78, else 20yy
        bcs     :+
        adc     #100            ; (C=0)
:       clc
        adc     #<1900
        sta     clk_acc
        lda     #>1900
        adc     #0
        sta     clk_acc+1
@full:  lda     clk_acc         ; 1980 to 2099: X = the year - 1980
        sec
        sbc     #<1980
        tax
        lda     clk_acc+1
        sbc     #>1980
        bne     @iq             ; (below 1980: $FF)
        cpx     #120
        bcs     @iq
        txa
        adc     #80             ; tm_year, the year - 1900 (C=0)
        sta     clk_v+2
        ldy     clk_v+1         ; tm_mon, the month - 1: 0 to 11
        dey
        sty     clk_v+1
        cpy     #12
        bcs     @iq
        lda     clk_v           ; the day: 1 to the month's last
        beq     @iq
        cmp     clk_dim,y
        bcs     @iq
        cmp     #29             ; 29 February: a leap year's (every
        bne     @ok             ; fourth from 1980 to 2099)
        cpy     #1
        bne     @ok
        txa
        and     #3
        bne     @iq
@ok:    ldy     #6              ; tm_mday, tm_mon, tm_year
        bra     clk_set
@iq:    jmp     IQERR
@time:  ldx     #3              ; TIME$: the hours, minutes, seconds
@tl:    jsr     clk_num8        ; and hundredths, each below its limit,
        cmp     clk_lim,x       ; to clk_v+2 down to clk_v-1 (clk_hund)
        bcs     @iq
        sta     clk_v-1,x
        dex
        bmi     @tend
        cpy     clk_len         ; the end: the rest are 0
        bcs     @zero
        jsr     clk_tsep
        bra     @tl
@zero:  stz     clk_v-1,x
        dex
        bpl     @zero
@tend:  cpy     clk_len         ; nothing may follow
        bne     @iq
@tdone: ldy     #0              ; tm_sec, tm_min, tm_hour
; clk_set — the local time now with clk_v's three values in the struct
; tm's fields from Y (0: tm_sec on, 6: tm_mday on), tm_isdst -1, set.
; The text's temporary is freed first (string.s fr_late).
clk_set:
        jsr     fr_late
        phy
        jsr     tm_get
        ldx     #0
:       lda     RIA_XSTACK
        sta     clk_tm,x
        inx
        cpx     #18
        bne     :-
        ply
        ldx     #0
:       lda     clk_v,x
        sta     clk_tm,y
        lda     #0
        sta     clk_tm+1,y
        iny
        iny
        inx
        cpx     #3
        bne     :-
        lda     #$FF            ; tm_isdst: not known
        sta     clk_tm+16
        sta     clk_tm+17
        ldx     #17             ; the struct back, its last byte first
:       lda     clk_tm,x
        sta     RIA_XSTACK
        dex
        bpl     :-
        lda     #RIA_OP_MKTIME  ; the seconds, left on the XSTACK for
        jsr     tm_call         ; TIME_SET ("Chaining API Calls")
        lda     #RIA_OP_TIME_SET
        jmp     tm_call

; Each month's days + 1 (February's in a leap year); TIME$'s limits.
clk_dim:        .byte   32, 30, 32, 31, 32, 31, 32, 32, 31, 32, 31, 32
clk_lim:        .byte   100, 60, 60, 24 ; hundredths, seconds, minutes, hours
.assert clk_v-1 = clk_hund, error, "clk_stmt: the hundredths at clk_v-1"
