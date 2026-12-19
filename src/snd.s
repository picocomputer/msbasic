; The sound code: the asset dialect-<label>z, which the first PLAY, SFX
; or INSTRUMENT reads into the page cache's top frames (basic-g.rst
; Sound; sound.s snd_need). Not in the image: msbasic.s puts it in a
; segment of its own, which the link writes to a file of its own after
; its load address (dialect.cfg SHZ, SFZ), and runs so that its code and
; then its variables (SVZ, in no file) end exactly at HEADER
; (tools/link_dialect.py __SND_START__). Its variables are what the
; frames held: SND_INIT sets each one it needs.
;
; The resident code calls it by its labels: SND_INIT, SND_DROP,
; SND_TICK, SND_PLAYN and the statements' table, SND_STMTS. It is linked
; with the image, so no jump table is needed. So far: SND_INIT sets the
; chip, the instruments and the music's settings; PLAY reads its parts
; into the channels' queues, the drum part (@D) into the drums' queue,
; SFX its effect's into the effect queues of the channels it takes, and
; the tick's call (the engine) plays them; INSTRUMENT works whole;
; PLAY(n) counts the music left, and the engine finds ON PLAY's trap due
; (en_trap).

; The statements, X their place here (sound.s PLAY_STMT, SFX_STMT,
; INSTR_STMT): jumped to with TXTPTR at what follows the word.
SND_STMTS:      .addr   sn_play ; PLAY
                .addr   sn_sfx  ; SFX
                .addr   sn_instr ; INSTRUMENT
SND_PLAY        = 0
SND_SFX         = 2
SND_INSTR       = 4
; The channels (the variables, below): SN_CH, the music's, 0-8 and the
; drums, 9; FX_0 up, the effects' the same; SN_ST in all. A channel X's
; queue is at the page XR_MQ + X, and an effect's one more, past the
; music drums' second page (sound.inc).
SN_CH           = 10
FX_0            = SN_CH
SN_ST           = FX_0 + SN_CH

; SND_INIT — snd_need's (sound.s), once this code is read: the standard
; instruments, ROM:dialect-gm, read into XRAM at XR_GM (its load address;
; system.inc SYS_MODE_XRAM); C=1 when it can't be read, RIA_ERRNO says
; why. Then the sound's Ctrl-C (IRQ_SNDC, which the tick sets on every
; Ctrl-C) forgotten, so one from before cuts nothing. The OPL2's page in
; XRAM zeroed, then the chip mapped there. Mapping resets it (rp6502
; opl.c opl_map), but XRAM keeps the last program's bytes; zeroed while
; not mapped, those writes reach no chip. Then WSE ($01 bit 5, so the WF
; writes are kept: opl.md 7.1); the queues empty, no effect playing,
; the music's settings and SFX's MB the defaults; and the standard
; instruments and "OPL" settings (sn_std). C=0.
sn_rts0: rts
SND_INIT:
        lda     #'m'            ; ROM:dialect-gm
        sta     RIA_XSTACK
        lda     #'g'
        sta     RIA_XSTACK
        lda     #SYS_MODE_XRAM
        jsr     SYS_LOAD
        bcs     sn_rts0
        lda     #IRQ_SNDC
        trb     irq_flags
        stz     RIA_ADDR0       ; portal 0, as PEEK's (poke.s)
        lda     #>XR_OPL
        sta     RIA_ADDR0+1
        ldx     #1
        stx     RIA_STEP0
        dex
:       stz     RIA_RW0
        dex
        bne     :-
        lda     #>XR_OPL
        ldx     #<XR_OPL
        jsr     sn_map
        lda     #$20            ; WSE
        ldx     #$01
        jsr     sn_reg
        ldx     #SN_ZERO        ; the queues empty, the music's MF, the
:       stz     sn_qw-1,x       ; clocks at 0, nothing keyed, no effect,
        dex                     ; the engine idle
        bne     :-
        inc     fx_mb           ; SFX's MB (basic-g.rst, SFX)
        lda     #<(16 * 120)    ; T120
        sta     sn_t16
        lda     #>(16 * 120)
        sta     sn_t16+1
        dec     sn_pc           ; no part's block in pt_blk ($FF)
        jsr     pt_def          ; the settings the defaults, the drum
                                ; part's too (ps_fx 0: the music's)
        jsr     en_rst          ; the music's end, every place: the clock
        ldy     #PT_N * SN_CH - 1 ; every part's settings the defaults
        ldx     #PT_N - 1
@f:     lda     #SN_CH
        sta     en_t
:       lda     pt_blk,x
        sta     pt_sv,y
        dey
        dec     en_t
        bne     :-
        dex
        bpl     @f
                                ; on into sn_std

; sn_std — every instrument and drum as it started, and the "OPL"
; settings (INSTRUMENT alone; basic-g.rst, INSTRUMENT): $BD = $C0, RM 0,
; VI 1 and TR 1 (opl.md 7.1: bit 7 DAM, bit 6 DVB, bit 5 rhythm), and
; the working copy (XR_INS) from the standard one (XR_GM), whole pages,
; portal 0 to portal 1. Portal 1 is the main line's here, as the tick
; keeps it round its own use (tick.s).
; The copy and the marks (every channel's and drum's loaded instrument
; forgotten, sn_ld) are made with interrupts off, so the engine never
; loads an instrument half old and half new: about 20,000 cycles, under
; 3 ms at 8 MHz. The "OPL" settings first, so a refused RM change (sn_bdw)
; changes nothing.
sn_std:
        lda     #$C0
        jsr     sn_bdw
        sei
        stz     RIA_ADDR0
        lda     #>XR_GM
        sta     RIA_ADDR0+1
        stz     RIA_ADDR1
        lda     #>XR_INS
        sta     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP0
        sta     RIA_STEP1
        ldx     #GM_PAGES
        ldy     #0
:       lda     RIA_RW0
        sta     RIA_RW1
        iny
        bne     :-
        dex
        bne     :-
        ldx     #SN_LDN - 1     ; every load forgotten
        lda     #$FF
:       sta     sn_ld,x
        dex
        bpl     :-
        cli
        clc                     ; (SND_INIT's)
sn_rts: rts
GM_PAGES        = (GM_SIZE + 255) / 256
.assert <XR_GM = 0 .and <XR_INS = 0 .and XR_INS + GM_PAGES * 256 <= XR_GM, error, "sn_std: the copies in whole pages"

; SND_DROP — snd_drop's (sound.s): the OPL2 unmapped, which resets the
; chip (rp6502 opl.c opl_map) and so cuts every note at once, whatever
; its release. Its page in XRAM keeps what was written to it.
; sn_map — the OPL2 mapped at XRAM X (low) and A (high), or unmapped
; with $FFFF: xreg $0:1:01 (ria.rst, OPL; api.rst XREG: the device, the
; channel and the register, then the value, high byte first). A refusal
; is ignored: there is none for a page in XRAM.
SND_DROP:
        lda     #$FF
        tax
sn_map:
        ldy     #1
        stz     RIA_XSTACK      ; the RIA
        sty     RIA_XSTACK      ; channel 1
        sty     RIA_XSTACK      ; OPL
        sta     RIA_XSTACK
        stx     RIA_XSTACK
        lda     #RIA_OP_XREG
        jmp     o6_call         ; (extra.s)

; sn_reg — the OPL2's register X = A, through portal 0. Y kept.
sn_reg:
        stx     RIA_ADDR0
        ldx     #>XR_OPL
        stx     RIA_ADDR0+1
        sta     RIA_RW0
        rts

; sn_bdw — the "OPL" settings: $BD = A (opl.md 7.1: bit 7 DAM, TR; bit 6
; DVB, VI; bit 5 rhythm, RM; 4-0 the drums' keys), kept in sn_bd with no
; keys, and written with interrupts off, as the engine writes $BD too,
; with the drums keyed now (ch_b0+9, or an effect's, ch_b0+FX_0+9) kept
; keyed. First the RM check
; (sn_rmck): Illegal function call, with nothing changed, when RM would
; change while there is sound on channels 6, 7 or 8.
sn_bdw:
        jsr     sn_rmck
        sei
        sta     sn_bd
        lda     ch_b0+9
        ora     ch_b0+FX_0+9
        and     #$1F
        ora     sn_bd
        ldx     #$BD
        jsr     sn_reg
        cli
        rts

; ----------------------------------------------------------------------------
; sn_instr — INSTRUMENT [n [,settings]] and INSTRUMENT name [,settings]
; (basic-g.rst, INSTRUMENT). The target: n, instrument 0 to 127; "B",
; "S", "M", "C" or "H", a drum, 128 to 132 here (sn_n); or "OPL", the
; synthesizer's settings. Alone (no comma): the target as it started,
; from the standard copy (XR_GM; "OPL": $C0); INSTRUMENT alone: all of
; them (sn_std). With settings: its bytes in the working copy (XR_INS)
; read into sn_buf, the settings string changed there whole, then
; written back (sn_put); any error is Illegal function call with
; nothing changed. A setting is a name and a number (sn_tab); spaces
; are passed over anywhere and a lower case letter is the capital, as in
; DRAW's strings. Anything else is Illegal function call.
; ----------------------------------------------------------------------------
sn_instr:
        jsr     CHRGOT
        beq     sn_std          ; INSTRUMENT alone
        jsr     FRMEVL
        bit     VALTYP
        bmi     @name
        jsr     FITINT          ; (array.s) C=1: out of range
        bcs     @fc
        lda     FAC_LAST-1
        bne     @fc             ; negative, or 256 up
        lda     FAC_LAST
        bpl     @tgt            ; (128 to 255 below)
@fc:    jmp     IQERR
@name:  jsr     FREFAK          ; (string.s) A: its length, INDEX: its text
        tax
        ldy     #0
        jsr     idx_rd          ; its first character (X, Y kept)
        dex
        bne     @opl
        ldy     #4              ; one letter: a drum's
:       cmp     sn_drums,y
        beq     @drum
        dey
        bpl     :-
        bra     @fc
@opl:   cpx     #2              ; "OPL"
        bne     @fc
        ldy     #2
:       jsr     idx_rd
        cmp     sn_opls,y
        bne     @fc
        dey
        bpl     :-
        jsr     fr_late         ; (string.s)
        lda     #SN_OPL
        sta     sn_tg
        bra     @rest
@drum:  jsr     fr_late
        tya
        ora     #128
; The target n, 0 to 132: its kind (sn_tg), its length (sn_len) and its
; place in a copy (sn_off): 11 bytes each up to "S", then 5.
@tgt:   sta     sn_n
        ldx     #SN_TWO
        ldy     #GM_INS
        cmp     #129
        bcc     :+
        ldx     #SN_ONE
        ldy     #GM_OP
:       stx     sn_tg
        sty     sn_len
        ldx     #0
        txa
        tay
@off:   cpx     sn_n
        beq     @offd
        clc
        adc     #GM_OP
        bcc     :+
        iny
:       cpx     #129
        bcs     :+
        adc     #GM_INS - GM_OP ; (C=0)
        bcc     :+
        iny
:       inx
        bra     @off
@offd:  sta     sn_off
        sty     sn_off+1
@rest:  jsr     CHRGOT
        bne     @set
        bit     sn_tg           ; alone: as it started
        bpl     :+
        lda     #$C0
        jmp     sn_bdw
:       lda     #>XR_GM
        jsr     sn_get
        bra     sn_put
@set:   jsr     CHKCOM
        jsr     FRMSTK          ; (string.s) A: its length, INDEX: its text
        jsr     sn_sset         ; read by sn_fetch, as PLAY's strings
        lda     sn_bd           ; "OPL"'s one byte
        sta     sn_buf
        ldy     #0              ; its table
        bit     sn_tg
        bmi     :+
        lda     #>XR_INS        ; the others' bytes
        jsr     sn_get
        ldy     #sn_itab - sn_tab
:       sty     sn_ty
        lda     sn_tg           ; no operator picked yet, but for a drum of
        dec     a               ; one: its only one
        beq     :+
        lda     #$FF
:       sta     sn_opb
        jsr     sn_fetch
:       beq     @done           ; A: the next character, Z: the end
        jsr     sn_one
        bra     :-
@done:  jsr     fr_late
        bit     sn_tg
        bpl     sn_put
        lda     sn_buf
        jmp     sn_bdw

; sn_get — sn_len bytes from the copy at XRAM page A, at sn_off, into
; sn_buf. sn_put — sn_buf into the working copy, and the target marked
; where a channel or the drums have it loaded (sn_ld: $FF, none), with
; interrupts off, so the engine reloads it at its next strike and never
; loads it half written. sn_adr — portal 0 at page A plus sn_off, STEP
; 1; X = 0.
sn_put: sei
        lda     #>XR_INS
        jsr     sn_adr
:       lda     sn_buf,x
        sta     RIA_RW0
        inx
        cpx     sn_len
        bne     :-
        ldx     #SN_LDN - 1
:       lda     sn_ld,x
        eor     sn_n
        bne     :+
        dec     a
        sta     sn_ld,x
:       dex
        bpl     :--
        cli
        rts
sn_get: jsr     sn_adr
:       lda     RIA_RW0
        sta     sn_buf,x
        inx
        cpx     sn_len
        bne     :-
        rts
sn_adr: clc
        adc     sn_off+1
        sta     RIA_ADDR0+1
        lda     sn_off
        sta     RIA_ADDR0
        lda     #1
        sta     RIA_STEP0
        ldx     #0
        rts

; sn_rmck — RM's check, A the new $BD: when its RM (bit 5) is not
; sn_bd's, channels 6, 7 and 8 and the drums must have nothing waiting
; (sn_qw, sn_qr), nothing keyed (ch_b0 bit 5) and no effect (fx_g),
; else Illegal function call. A change forgets what channels 6-8 and the drums have loaded
; (sn_ld $FF): each wrote the same operators (opl.md 5). A kept; Y
; changed.
sn_rmck:
        pha
        eor     sn_bd
        and     #$20
        beq     @ok
        ldy     #3
:       lda     ch_b0+6,y
        and     #$20
        bne     sn_fc
        lda     sn_qw+6,y
        cmp     sn_qr+6,y
        bne     sn_fc
        lda     fx_g+FX_0+6,y
        bne     sn_fc
        dey
        bpl     :-
        ldy     #SN_LDN - 7
        lda     #$FF
:       sta     sn_ld+6,y
        dey
        bpl     :-
@ok:    pla
        rts

sn_fc:  jmp     IQERR
; sn_dnum — a number's digits, the first's value in A (sn_dig): its
; value, up to 255, in sn_v; then A the character after them, Z=1 (A =
; 0) at the end. Over 255 is Illegal function call.
sn_dnum:
        stz     sn_v
@dig:   pha
        lda     sn_v            ; times 10, plus the digit, up to 255
        cmp     #26
        bcs     sn_fc
        asl     a
        asl     a
        adc     sn_v
        asl     a
        sta     sn_v
        pla
        adc     sn_v
        bcs     sn_fc
        sta     sn_v
        jsr     sn_fetch
        jsr     sn_dig
        bcc     @dig
        rts

; sn_fetchz — sn_fetch, Illegal function call at the end.
sn_fetchz:
        jsr     sn_fetch
        beq     sn_fc
        rts


; sn_one — one setting into sn_buf, A its first character: its name,
; its number, then the character after them in A, Z=1 at the end.
sn_one: stz     sn_h            ; the name, 5 bits a letter (sn_tab)
        stz     sn_h+1
@let:   jsr     ISLETC          ; (var.s) C=1: a letter
        bcc     @num
        and     #31
        ldx     #5
:       asl     sn_h
        rol     sn_h+1
        bcs     sn_fc            ; a fourth letter
        dex
        bne     :-
        ora     sn_h
        sta     sn_h
        jsr     sn_fetch
        bne     @let
@num:   jsr     sn_dig          ; its number: one digit at least
        bcs     sn_fc
        jsr     sn_dnum
        sta     sn_c            ; the next character
        ldy     sn_ty
@lk:    lda     sn_tab,y
        beq     sn_fc            ; not in the table
        cmp     sn_h
        bne     :+
        lda     sn_tab+1,y
        cmp     sn_h+1
        beq     @found
:       iny
        iny
        iny
        iny
        bra     @lk
@found: lda     sn_tab+2,y      ; its largest number
        cmp     sn_v
        bcc     @fc
        sta     sn_m
        ldx     sn_opb
        lda     sn_tab+3,y
        bmi     @op             ; an operator's: X its first byte
        lda     sn_tg           ; OP, FB and ADD: not for a drum of one
        cmp     #SN_ONE         ; operator
        beq     @fc
        ldx     #0
        lda     sn_m
        cmp     #2
        bne     @op
        lda     sn_v            ; OP: 1 or 2, its first byte 0 or 5
        beq     @fc
        lsr     a
        lda     #GM_OP
        bcc     :+
        txa
:       sta     sn_opb
        bra     @next
@fc:    jmp     IQERR
@op:    txa
        bmi     @fc            ; no OP yet
        sta     sn_t
        lda     sn_tab+3,y
        pha
        lsr     a
        lsr     a
        lsr     a
        and     #15
        clc
        adc     sn_t
        tax                     ; X: its byte in sn_buf
        pla
        and     #7
        tay                     ; Y: its first bit
        lda     sn_v
:       dey
        bmi     :+
        asl     a
        asl     sn_m
        bra     :-
:       sta     sn_t            ; the number and its mask, in place
        lda     sn_m
        eor     #$FF
        and     sn_buf,x
        ora     sn_t
        sta     sn_buf,x
@next:  lda     sn_c
        rts

; sn_sset — the string to read: A bytes at INDEX (a 64 KB address).
; sn_fetch — A = its next character, spaces passed over, a lower case
; letter its capital; Z=1 (A = 0) at its end. As DRAW's (gset.s
; mc_fetch): INSTRUMENT's settings and PLAY's strings. sn_fetchz — the
; same, Illegal function call at the end. sn_back — the character read
; (A) goes back; none when A = 0, the end. Y and INDEX changed; C kept
; by sn_back.
sn_sset:
        sta     pt_len
        lda     INDEX
        sta     pt_ptr
        lda     INDEX+1
        sta     pt_ptr+1
        rts
sn_fetch:
        lda     pt_len
        beq     @rts
        dec     pt_len
        lda     pt_ptr
        sta     INDEX
        lda     pt_ptr+1
        sta     INDEX+1
        inc     pt_ptr
        bne     :+
        inc     pt_ptr+1
:       ldy     #0
        jsr     idx_rd          ; (string.s)
        cmp     #' '
        beq     sn_fetch
        cmp     #96             ; (Z=0)
        bcc     @rts
        sbc     #32
@rts:   rts
sn_back:
        tay
        beq     @rts
        inc     pt_len
        lda     pt_ptr
        bne     :+
        dec     pt_ptr+1
:       dec     pt_ptr
@rts:   rts

; sn_num — a number, if one comes next: digits, or =name; (sn_name, a
; numeric variable's value as an integer): C=0, A its value, 0 to 255
; (more, or negative, is Illegal function call). None: C=1, and the
; character goes back. sn_nmax — one that must come, under X; Z from it.
sn_num: jsr     sn_fetch
        cmp     #'='
        beq     @var
        jsr     sn_dig
        bcs     sn_back         ; none (C=1 kept)
        jsr     sn_dnum
        jsr     sn_back
        lda     sn_v
        clc
        rts
@var:   jsr     sn_name
        jsr     CHKNUM          ; (eval.s)
        jsr     AYINT           ; (array.s)
        lda     FAC_LAST-1
        bne     sn_fc0
        lda     FAC_LAST
        clc
        rts
sn_nmax:
        stx     sn_m
        jsr     sn_num
        bcs     sn_fc0
        cmp     sn_m
        bcs     sn_fc0
        tay
        rts

sn_fc0: jmp     IQERR


; sn_dig — C=0: A was a digit, and is its value now; C=1: it wasn't,
; and is kept, Z from it.
sn_dig: eor     #'0'
        cmp     #10
        bcc     :+
        eor     #'0'
:       rts

; ----------------------------------------------------------------------------
; sn_play — PLAY string [,string]..., PLAY 0 (basic-g.rst, PLAY). Each
; string is a part, the first on channel 0, the next on 1, up to 9.
; Each is read a command at a time, as DRAW's (gset.s mc_go): its
; letter, then what it takes. A number n is digits or =name; (sn_num).
; Each note and rest becomes an 8-byte entry (pt_e) in its channel's
; music queue (sn_qput), which the engine (SND_TICK) plays; @n, V and
; @V only change what the part's next entries carry; T is an entry of
; its own, of no length (sn_T). The parts are
; read together, a command at a time from the part furthest behind (the
; least pq; the first of those level), so a wait for room in one queue
; never holds up another that is behind it (choice 20). The strings are
; all evaluated first, and their texts taken only then: evaluating one
; may move another's text (gc.s), but not its descriptor's place. The
; PLAY starts where the music queued so far ends (sn_mend), or at the
; clock when that is past: then nothing is left to play, and every
; channel starts again from the clock (en_rtp: a T at the end of the
; music the engine has not reached yet is taken first). A part behind that start
; is padded with rests up to it (sn_pad), so the parts start together.
; With MF it then waits for the music to end; with MB, when it queued
; anything, it arms ON PLAY (sn_arm). Each part's settings
; (pt_blk) carry on to the next PLAY. Any error is Illegal function
; call, and what was queued before it stays. X name; runs that string,
; then goes on, 2 deep at most in each part (choice 19: deeper is Out
; of memory). A string whose first command is @D is the drum part
; (dr_cmd), part 9 here whatever its place, its queue the drums'; it
; must be the last string, and rhythm mode on, and then 6 melodic
; parts at most.
; ----------------------------------------------------------------------------
sn_play:
        stz     ps_fx           ; the music's MF, MB and drum settings
        stz     fx_dry
        jsr     ps_strs
        bcc     @rd
        lda     #$80            ; PLAY 0: the music cut, and ON PLAY back
        jsr     sn_qclr         ; to waiting for the next PLAY: not armed,
        lda     #0              ; and a trap waiting forgotten
        jmp     sn_arm
@rd:    stz     ps_q
        sei                     ; where it starts (ps_st)
        jsr     sn_left
        bcs     :+
        jsr     en_rtp          ; none left: all from the clock
:       ldx     #3
:       lda     sn_mend,x
        sta     ps_st,x
        dex
        bpl     :-
        cli
@lp:    ldy     #$FF            ; the part furthest behind (pq), the first
        ldx     #0              ; of those level
@pk:    lda     ps_act,x
        beq     @pn
        tya
        bmi     @pt
        lda     pq0,x
        cmp     pq0,y
        lda     pq1,x
        sbc     pq1,y
        lda     pq2,x
        sbc     pq2,y
        lda     pq3,x
        sbc     pq3,y
        bpl     @pn
@pt:    txa
        tay
@pn:    inx
        cpx     #SN_CH
        bne     @pk
        tya
        bmi     @done           ; none left to read
        tax
        jsr     pt_go
        jsr     sn_pad          ; behind the PLAY's start: a rest first
        bcc     @lp
        jsr     sn_fetch
        beq     @end
        jsr     sn_cmd
        bra     @lp
@end:   jsr     pt_ret          ; a string's end: back to the one its X was
        bcc     @lp             ; in; or the part's end, where drums
        lda     dr_pend         ; written after the drum part's last
        jne     IQERR           ; number are an error
        ldx     sn_pc
        stz     ps_act,x
        bra     @lp
@done:  jsr     ps_free
        lda     sn_mb
        beq     @w
        lda     ps_q            ; MB, and music queued: ON PLAY armed
        bne     sn_arm
        rts
@w:     jsr     sn_brk          ; MF: till the music ends
        sei
        jsr     sn_left
        cli
        bcs     @w
        rts

; ps_get — string X's text (its descriptor ps_dl, ps_dh) to be read by
; sn_fetch: pt_ptr, pt_len. X kept.
ps_get: phx
        lda     ps_dl,x
        ldy     ps_dh,x
        jsr     dsc_get         ; (string.s) A: the length, X, Y: the text
        sta     pt_len
        stx     pt_ptr
        sty     pt_ptr+1
        plx
        rts

; sn_arm — ON PLAY (basic-g.rst, ON PLAY; plan 1.9) armed, A not 0 (an
; MB PLAY that queued music), or back to waiting for the next PLAY, A 0
; (PLAY 0); either way a trap of it that came due and waits to run is
; forgotten (IRQ_PLAY, its EV_REQ), so a PLAY run again by CONT doesn't
; queue its phrase twice (choice 26). With interrupts off, as the tick
; reads pl_arm and sets IRQ_PLAY (en_trap). A changed.
sn_arm: sei
        sta     pl_arm
        lda     #IRQ_PLAY
        trb     irq_flags
        lda     #EV_REQ
        trb     ev_state+EV_PLAY
        cli
        rts

; pt_go — part X's block into pt_blk (sn_pc), the block there put back
; in its place in pt_sv first; X = $FF, only that. pt_swap — part Y's
; block and pt_blk swapped: none when Y is no part, $FF or an effect's
; channel (SFX's sn_pc, FX_0 up), whose block has no place. X, Y
; changed.
pt_go:  cpx     sn_pc
        beq     pt_rts
        ldy     sn_pc
        stx     sn_pc
        jsr     pt_swap
        ldy     sn_pc
pt_swap:
        cpy     #SN_CH
        bcs     pt_rts
        ldx     #0
:       lda     pt_sv,y
        pha
        lda     pt_blk,x
        sta     pt_sv,y
        pla
        sta     pt_blk,x
        tya
        clc
        adc     #SN_CH
        tay
        inx
        cpx     #PT_N
        bne     :-
pt_rts: rts

; ps_free — PLAY's and SFX's temporaries freed, the last first, as
; fr_late and gc.s expect.
ps_free:
        ldx     ps_n
@fr:    dex
        bmi     pt_rts
        lda     ps_dl,x
        sta     fr_dsc
        lda     ps_dh,x
        sta     fr_dsc+1
        jsr     fr_late         ; (string.s; X kept)
        bra     @fr

; pt_ret — the string read has ended: when it came from an X command,
; back to the one the X was in, C=0; else the part's end, C=1. X changed.
pt_ret: ldx     pt_xd
        sec
        beq     pt_rts
        dex
        stx     pt_xd
        lda     pt_xpl,x
        sta     pt_ptr
        lda     pt_xph,x
        sta     pt_ptr+1
        lda     pt_xln,x
        sta     pt_len
        clc
        rts

; sn_pad — the part being read (sn_pc) is behind the PLAY's start
; (ps_st): C=0, and a rest queued towards it, as long as an entry holds
; (2^24 - 1 units) at most, so a long gap takes several (choice 35).
; Else C=1.
sn_pad: ldx     sn_pc
        sec
        lda     ps_st
        sbc     pq0,x
        sta     pt_e+2
        lda     ps_st+1
        sbc     pq1,x
        sta     pt_e+3
        lda     ps_st+2
        sbc     pq2,x
        sta     pt_e+4
        lda     ps_st+3
        sbc     pq3,x
        bmi     @no             ; level with it, or past it
        bne     @big
        ora     pt_e+2
        ora     pt_e+3
        ora     pt_e+4
        bne     @r
@no:    sec
        rts
@big:   lda     #$FF
        sta     pt_e+2
        sta     pt_e+3
        sta     pt_e+4
@r:     stz     pt_e            ; a rest, untied, no T
        stz     pt_e+1
        stz     pt_e+5
        stz     pt_e+6
        stz     pt_e+7
        jsr     sn_qput
        clc
        rts

; ps_strs — PLAY's and SFX's start, TXTPTR at what follows the word:
; C=1 for the number 0 (any other is Illegal function call). Else C=0,
; each string evaluated and its descriptor kept (ps_dl, ps_dh, ps_n):
; its text is taken once all are evaluated, as a later one may move an
; earlier one's (gc.s: the descriptor is put right). The part block in
; pt_blk put back (pt_go), and every setting a PLAY or SFX can change
; kept (sv_blk, sv_t, sv_arm), as it is before the statement, for a
; Ctrl-C to put back (sn_brk). Then each string's part found and checked
; (basic-g.rst, PLAY): the string n the part n, or one whose first
; command is @D the drum part, 9, which must be the last string, with
; rhythm mode on; and with rhythm mode on, 6 melodic parts at most. Each
; part's place there (SV_*: its start, or past its @D, no X), and
; ps_act for each its part + FX_0 (SFX's channel to check it with), 0
; for the others; no drums written (dr_pend).
ps_strs:
        jsr     FRMEVL
        bit     VALTYP
        bmi     @str
        lda     FAC             ; 0: no other number
        bne     @fc
        sec
        rts
@str:   ldx     #0
@ev:    lda     FAC_LAST-1
        sta     ps_dl,x
        lda     FAC_LAST
        sta     ps_dh,x
        inx
        stx     ps_n
        jsr     CHRGOT
        cmp     #','
        bne     @got
        cpx     #9              ; 9 strings at most
        bcs     @fc
        jsr     CHRGET
        jsr     FRMEVL
        jsr     CHKSTR          ; (eval.s)
        ldx     ps_n
        bra     @ev
@got:   ldx     #$FF            ; the last part's block put back (pt_go),
        jsr     pt_go           ; so pt_blk's place is free to look with
        ldx     #SN_CH - 1      ; no part read, but those of the strings
:       stz     ps_act,x
        dex
        bpl     :-
        stz     dr_pend         ; no drums written
        stz     dr_accp
        stz     dr_last
        stz     pt_bad
        ldx     ps_n            ; each string, the last first: its part's
@tx:    dex                     ; place its start, or past its @D, no X
        bmi     @txd
        jsr     ps_get
        jsr     sn_fetch
        cmp     #'@'
        bne     @mel
        jsr     sn_fetch
        cmp     #'D'
        bne     @mel
        ldy     #9              ; the drum part: the last string, with RM
        inx
        cpx     ps_n
        bne     @fc
        dex
        lda     #$20
        bit     sn_bd
        bne     @put
@fc:    jmp     IQERR
@mel:   jsr     ps_get          ; from its start again
        txa
        tay
        lda     #$20            ; with RM, 6 melodic parts at most
        bit     sn_bd
        beq     @put
        cpx     #6
        bcs     @fc
@put:   tya
        clc
        adc     #FX_0
        sta     ps_act,y
        lda     #0
        sta     SV_XD,y
        lda     pt_ptr
        sta     SV_PTRL,y
        lda     pt_ptr+1
        sta     SV_PTRH,y
        lda     pt_len
        sta     SV_LEN,y
        bra     @tx
@txd:   ldx     #SV_N - 1       ; the settings kept, for a Ctrl-C (sn_brk)
:       lda     sn_mb,x
        sta     sv_blk,x
        dex
        bpl     :-
        sei                     ; (the tick changes the tempo)
        lda     sn_t16
        sta     sv_t
        lda     sn_t16+1
        sta     sv_t+1
        cli
        lda     pl_arm
        sta     sv_arm
        clc
        rts

; pt_def — the part being read (pt_blk) given the defaults (basic-g.rst,
; PLAY and SFX): instrument 0, MN, no tie, octave 4, L4, V8 (@V
; 71), no X; and the drum part's own, @A 12 and the pitches (dr_std), in
; ps_fx's set, the music's or the effects'.
pt_def: ldx     #PT_DN - 1
:       lda     pt_dft,x
        sta     pt_blk,x
        dex
        bpl     :-
        stz     pt_xd
        ldy     ps_fx
        ldx     #0
:       lda     dr_std,x
        sta     dr_a,y
        iny
        inx
        cpx     #7
        bne     :-
        rts
pt_dft:         .byte   0, 0, 0, 4, 4, 8 * 8 + 7
PT_DN           = * - pt_dft
.assert pt_atv - pt_blk = PT_DN - 1, error, "pt_dft: pt_blk's settings"

; ----------------------------------------------------------------------------
; sn_sfx — SFX string [,string]..., SFX 0 (basic-g.rst, SFX). The strings
; are one effect, its parts found and checked as PLAY's (ps_strs), each
; read from the defaults (pt_def, the drum part's too, in the effects'
; set: ps_fx 8). They are read twice. First only to check them (fx_dry):
; any error, and a string of more than 32 entries (sn_qput), is Illegal
; function call before anything sounds; and its MF or MB (fx_mb, which
; carries on to the next SFX) is known. Then each part takes a channel
; (fx_take): with none to take, MB plays nothing, and MF waits. Then
; each is read again into its channel's effect queue, which it can't
; fill, and only then does the effect start, every part at once
; (interrupts off): a clock of its own (ck_rec, from 0 at T120), the
; music's notes on its channels let go. With MF it then waits till the
; effect has ended. SFX 0: every effect cut.
; ----------------------------------------------------------------------------
sn_sfx: lda     #8              ; the effects' MF, MB and drum settings
        sta     ps_fx
        jsr     ps_strs
        bcc     @str
        lda     #$40            ; SFX 0
        jmp     sn_qclr
@str:   lda     #$80            ; read first only to check
@rd:    sta     fx_dry
        ldx     #9              ; each part: its channel's queue (sn_pc);
@pt:    lda     ps_act,x        ; checking, part + FX_0, so the drums'
        beq     @nx             ; is the effect drums'
        sta     sn_pc
        stx     sx_p
        lda     SV_PTRL,x
        sta     pt_ptr
        lda     SV_PTRH,x
        sta     pt_ptr+1
        lda     SV_LEN,x
        sta     pt_len
        jsr     pt_def
        stz     sx_n
@cm:    jsr     sn_fetch
        beq     @e
        jsr     sn_cmd
        bra     @cm
@e:     jsr     pt_ret
        bcc     @cm
        lda     dr_pend         ; drums written after the last number
        jne     IQERR
        ldx     sx_p
@nx:    dex
        bpl     @pt
        lda     fx_dry
        beq     @go
@tk:    jsr     fx_take         ; the channels: MB, or else wait
        bcc     @tkn
        lda     fx_mb
        bne     @fr
        jsr     sn_brk
        bra     @tk
@tkn:   lda     #0              ; read again, into them
        bra     @rd
@go:    sei                     ; a clock: a record not counting, from 0,
        ldx     #0              ; T120
:       txa
        clc
        adc     #7
        tax
        lda     ck_rec+6,x
        bne     :-
        stx     sx_sl
        stz     ck_rec,x
        stz     ck_rec+1,x
        stz     ck_rec+2,x
        stz     ck_rec+3,x
        lda     #<(16 * 120)
        sta     ck_rec+4,x
        lda     #>(16 * 120)
        sta     ck_rec+5,x
        ldx     #9              ; each part's channel: on that clock, at
@on:    lda     ps_act,x        ; its 0, counted in the record; the music's
        beq     @onx            ; note there let go
        phx
        tax
        jsr     en_ub           ; in use
        lda     sx_sl
        sta     fx_g,x
        tay
        lda     ck_rec+6,y
        inc     a
        sta     ck_rec+6,y
        stz     ch_e0,x
        stz     ch_e1,x
        stz     ch_e2,x
        stz     ch_e3,x
        txa
        sec
        sbc     #FX_0
        sta     en_p
        tax
        jsr     en_koff
        plx
@onx:   dex
        bpl     @on
        sec
        ror     en_run
        cli
        jsr     ps_free
        lda     fx_mb
        bne     @rts
@mf:    jsr     sn_brk          ; MF: till the effect ends
        ldy     sx_sl
        lda     ck_rec+6,y
        bne     @mf
@rts:   rts
@fr:    jmp     ps_free

; fx_take — a channel for each part of the effect (ps_act not 0): the
; drum part (9) the drums', FX_0 + 9; the others, the first first, the
; highest free from 8 down, or from 5 with RM, whose channels 6-8 are the
; drums' (basic-g.rst, SFX). C=0, and each part's channel (FX_0 up) in
; ps_act; C=1 when there are too few. Free: no effect plays there (fx_g
; 0); the engine only ever frees one, so none is lost till the effect
; starts.
fx_take:
        ldy     #FX_0 + 8
        lda     #$20
        bit     sn_bd
        beq     :+
        ldy     #FX_0 + 5
:       ldx     #0
@p:     lda     ps_act,x
        beq     @n
        cpx     #9              ; the drums: theirs only
        bne     @f
        ldy     #FX_0 + 9
@f:     cpy     #FX_0
        bcc     @no
        lda     fx_g,y
        beq     @ok
        cpx     #9
        beq     @no
        dey
        bra     @f
@ok:    tya
        sta     ps_act,x
        dey
@n:     inx
        cpx     #10
        bne     @p
        clc
        rts
@no:    sec
        rts

; sn_cmd — one command, A its letter. In the drum part, dr_cmd's. A to
; G: a note (sn_lt); the others from sn_ctab; ";" is passed over.
; xs_dr — Z=1 when X is the drums' (9, or an effect's, FX_0 + 9). A, X,
; Y kept.
xs_dr:  cpx     #9
        beq     :+
        cpx     #FX_0 + 9
:       rts
sn_cmd: ldx     sn_pc
        jsr     xs_dr
        jeq     dr_cmd
        cmp     #'A'
        bcc     sn_cmdt
        cmp     #'G' + 1
        bcc     sn_lt
sn_cmdt:
        ldx     #SN_NC - 1
:       cmp     sn_ctab,x
        beq     @go
        dex
        bpl     :-
        bra     sn_fc1
@go:    txa
        asl     a
        tax
        jmp     (sn_cjt,x)
sn_fc1: jmp     IQERR
sn_ctab:        .byte   ";NOLRPTVMX@<>&"
SN_NC           = * - sn_ctab
sn_cjt:         .addr   sn_rts2, sn_N, sn_O, sn_L, sn_R, sn_R, sn_T, sn_V
                .addr   sn_M, sn_X, sn_at, sn_dn, sn_up, sn_amp

; sn_lt — A to G (A its letter, C=0): the note in the octave (pt_oct,
; whose C is 12 x (octave + 1), N's numbers), then # or + (sharp) or -
; (flat) in pt_acc; C-, B#, E# and F- marked in pt_bad, an error unless
; cents take their place (sn_tail); then a length (0 or none: L's);
; then sn_tail.
sn_lt:  sbc     #'A' - 1        ; (C=0: A - 'A')
        tax
        lda     sn_semi,x
        pha                     ; bit 7: no sharp; bit 6: no flat
        and     #$0F
        clc
        ldx     pt_oct
:       adc     #12             ; (C=0)
        dex
        bpl     :-
        sta     pt_nt
        stz     pt_acc
        jsr     sn_fetch
        plx
        cmp     #'-'
        beq     @fl
        cmp     #'#'
        beq     @sh
        cmp     #'+'
        bne     @nb
@sh:    inc     pt_acc
        txa
        bra     @ck
@fl:    dec     pt_acc
        txa
        asl     a
@ck:    and     #$80            ; C-, B#, E#, F-: unless cents follow
        sta     pt_bad
        bra     @len
@nb:    jsr     sn_back
@len:   jsr     sn_num          ; its length: 1 to 64; 0 or none, L's
        bcs     @l
        cmp     #65
        bcs     sn_fc2
        tax
        bne     sn_tail
@l:     lda     pt_l
        bra     sn_tail
sn_semi:        .byte   9, 11 | $80, 0 | $40, 2, 4 | $80, 5 | $40, 7

; sn_N — N n: note n, 0 to 127, at L's length; N0 is a rest.
sn_N:   ldx     #128
        jsr     sn_nmax
        sta     pt_nt
        stz     pt_acc
        lda     pt_l
        bra     sn_tail

; sn_R — R n and P n: a rest of length n, 1 to 64; none, L's; 0, none.
; No cents after it (pt_bad $40): the + or - would be a command not in
; the table (basic-g.rst, PLAY).
sn_fc2: jmp     IQERR
sn_R:   jsr     sn_num
        bcc     :+
        lda     pt_l
:       cmp     #65
        bcs     sn_fc2
        tax
        bne     :+
        rts
:       ldy     #$40            ; (A: the length)
        sty     pt_bad
        stz     pt_nt
                                ; on into sn_tail

; sn_tail — a note (pt_nt, 0 a rest; pt_acc) of length 1/A: its
; length in music units, 230,400 to a whole note (choice 10), in pt_e+2
; to pt_e+4, rounded down; then any dots, each adding half, rounded
; down (choice 11), past 2^24 - 1 an error (choice 12); then any cents,
; + or - and 1 to 99, which take the accidental's place; then the
; entry, queued.
sn_tail:
        sta     sn_t
        lda     #<230400
        sta     pt_e+2
        lda     #>230400
        sta     pt_e+3
        lda     #^230400
        sta     pt_e+4
        lda     #0              ; 230,400 / A
        ldx     #24
@dv:    asl     pt_e+2
        rol     pt_e+3
        rol     pt_e+4
        rol     a
        cmp     sn_t
        bcc     :+
        sbc     sn_t
        inc     pt_e+2
:       dex
        bne     @dv
@dot:   jsr     sn_fetch
        cmp     #'.'
        bne     @ct
        lda     pt_e+4          ; half again
        lsr     a
        pha
        lda     pt_e+3
        ror     a
        pha
        lda     pt_e+2
        ror     a
        clc                     ; (the bit dropped: rounded down)
        adc     pt_e+2
        sta     pt_e+2
        pla
        adc     pt_e+3
        sta     pt_e+3
        pla
        adc     pt_e+4
        sta     pt_e+4
        bcs     @fc             ; too many dots
        bra     @dot
@fc:    jmp     IQERR
@ct:    ldx     pt_bad          ; C-, B#, E#, F- ($80), kept till the
        stz     pt_bad          ; cents; R or P ($40): none may follow
        stz     pt_cn           ; cents
        cmp     #'+'
        beq     @c
        cmp     #'-'
        bne     @nc
@c:     cpx     #$40
        beq     @fc
        pha
        ldx     #100
        jsr     sn_nmax
        beq     @fc
        sta     pt_cn
        stz     pt_acc          ; in the accidental's place
        pla
        cmp     #'+'
        beq     @ent
        dec     pt_acc          ; c flat: the note below, 100 - c sharp
        lda     #100
        sec
        sbc     pt_cn
        sta     pt_cn
        bra     @ent
@nc:    jsr     sn_back
        txa                     ; no cents: C-, B#, E#, F- are errors
        bmi     @fc
@ent:   ldx     sn_pc           ; the drum part's: dr_ent
        jsr     xs_dr
        beq     dr_ent
        lda     pt_ins          ; the entry: instrument, tied
        ora     pt_tie
        sta     pt_e+5
        lda     #127            ; TL to add: (127 - @V) / 2 (choice 16),
        sec                     ; and MN, ML or MS
        sbc     pt_atv
        lsr     a
        ora     pt_art
        sta     pt_e+6
        stz     pt_e+7          ; no T (sn_T's entry has one)
        lda     pt_nt
        beq     @rest
        jsr     sn_pitch
        lda     pt_atv          ; @V 0 to 7 strikes nothing (choice 17)
        cmp     #8
        bcs     @q
@rest:  stz     pt_e
        stz     pt_e+1
@q:     stz     pt_tie
        bra     sn_qput

; dr_ent — the drum part's entry (sn_tail's: its length in pt_e+2 to
; pt_e+4), 16 bytes (sn_qput): 0, the drums struck ($BD's key bits: B
; $10, S 8, M 4, C 2, H 1), none for a rest; 1, those of them accented;
; 2-4, the length; 5 and 6, the TL to add to the drums not accented (V)
; and to those accented (@A), (127 - @V) / 2 as in the other parts, 6
; with $40, ML, so they are let go at the step's end (en_pit); 7, 0, no
; T (sn_T's entry has one);
; 8-13, A0 and B0 with no key for channels 6, 7 and 8 (@BD, @SH, @MC).
; A number (pt_nt not 0) strikes the drums written since the last one,
; but those whose attenuation is V0 or @A0: they are silent (choice 17).
; R (pt_nt 0) is a rest, and the drums written stay to the next number.
; @A and the pitches from ps_fx's set, the music's or the effects'.
dr_ent: ldy     ps_fx
        lda     pt_nt
        beq     @r
        lda     pt_atv          ; V0: the accented only
        cmp     #8
        bcs     :+
        lda     dr_accp
        eor     #$FF
        trb     dr_pend
:       lda     dr_a,y          ; @A0: the others only
        cmp     #$40 + 60
        bcc     :+
        lda     dr_accp
        trb     dr_pend
:       lda     dr_pend
        stz     dr_pend
        stz     dr_last
        tax
        and     dr_accp
        stz     dr_accp
        bra     :+
@r:     tax                     ; (A = 0)
:       sta     pt_e+1
        stx     pt_e
        lda     #127
        sec
        sbc     pt_atv
        lsr     a
        sta     pt_e+5
        lda     dr_a,y
        sta     pt_e+6
        stz     pt_e+7
        ldx     #0
:       lda     dr_pit,y
        sta     pt_e+8,x
        iny
        inx
        cpx     #6
        bne     :-
                                ; on into sn_qput

; sn_qput — the entry (pt_e) into the queue of the part being read
; (sn_pc: channel X; XR_MQ + X pages, 32 entries of 8 bytes, the entry n
; at n x 8; the drums, X 9 or FX_0 + 9, 16 bytes, the last 8 a page on;
; an effect's channel, FX_0 up, its effect queue): sn_qw counts the
; entries written, and only here; sn_qr those the engine has read, and
; only there (and in en_rst and en_cut, with interrupts off). Full while
; they are 32 apart: it waits. Ctrl-C is looked at before each entry and
; in the wait (sn_brk), and once more with interrupts off, before the
; entry is counted (a cut the tick made between would miss it). With
; interrupts off, the entry counted; for the
; music, the channel's place (pq0 to pq3) moved past it, and the music's
; end (sn_mend) with it when it is the latest; and the engine woken
; (en_run). SFX's first reading (fx_dry) writes nothing: it counts the
; string's entries (sx_n), and a 33rd is Illegal function call.
sn_qput:
        ldx     sn_pc
        bit     fx_dry
        bpl     @w
        inc     sx_n
        lda     sx_n
        cmp     #33
        bcs     :+
        rts
:       jmp     IQERR
@w:     jsr     sn_brk
        lda     sn_qw,x
        sec
        sbc     sn_qr,x
        cmp     #32
        bcs     @w
        lda     #1
        sta     RIA_STEP0
        ldy     #0
@h:     lda     sn_qw,x
        asl     a
        asl     a
        asl     a
        sta     RIA_ADDR0       ; portal 0, as PEEK's (poke.s)
        txa
        cmp     #FX_0           ; (C=1: an effect's, a page more)
        adc     #>XR_MQ
        sta     RIA_ADDR0+1
        tya                     ; the drums' last 8 bytes: a page on
        beq     :+
        inc     RIA_ADDR0+1
:       lda     pt_e,y
        sta     RIA_RW0
        iny
        tya
        and     #7
        bne     :-
        jsr     xs_dr
        bne     :+
        cpy     #16
        bcc     @h
:       sei                     ; a Ctrl-C since the look: the tick may
        bit     irq_flags       ; have cut already, so this entry goes
        bvs     @w              ; uncounted, and sn_brk breaks
        inc     sn_qw,x
        jsr     en_ub           ; the channel in use
        cpx     #FX_0           ; an effect's: no places
        bcs     @run
        clc
        lda     pq0,x
        adc     pt_e+2
        sta     pq0,x
        lda     pq1,x
        adc     pt_e+3
        sta     pq1,x
        lda     pq2,x
        adc     pt_e+4
        sta     pq2,x
        bcc     :+
        inc     pq3,x
:       lda     sn_mend         ; the latest
        cmp     pq0,x
        lda     sn_mend+1
        sbc     pq1,x
        lda     sn_mend+2
        sbc     pq2,x
        lda     sn_mend+3
        sbc     pq3,x
        bpl     @run            ; (not the latest)
        lda     pq0,x
        sta     sn_mend
        lda     pq1,x
        sta     sn_mend+1
        lda     pq2,x
        sta     sn_mend+2
        lda     pq3,x
        sta     sn_mend+3
@run:   sec
        ror     en_run          ; (bit 7: not 0)
        sec
        ror     ps_q            ; (this PLAY queued music)
        cli
sn_rts2: rts

; sn_brk — as wr_wait (console.s): TIMER's count kept up; then a Ctrl-C
; (BASIC's, sig_get) is a Break at the statement's start, so CONT runs
; it again. Before it, the music and the effects cut, as the tick cuts
; them at its next frame (IRQ_SNDC), since an entry put in after that
; would play; and every setting put back as it was before the statement
; (ps_strs: the parts' and the drum part's, MF or MB, the tempo, ON
; PLAY's arm), so CONT runs it as it ran the first time, and without
; CONT nothing of it is left (owner's decision, batch 3). No part's
; block in pt_blk then (sn_pc $FF). A, X, Y kept when there was none.
; sn_qclr — PLAY 0 and SFX 0: what A says cut (en_cut), with interrupts
; off, as the engine runs in the tick. A, X, Y changed.
sn_brk: jsr     tm_wait         ; (events.s)
        jsr     sig_get         ; V: a Ctrl-C, now forgotten (tick.s)
        bvs     :+
        rts
:       sei
        lda     #$C0
        jsr     en_cut
        ldx     #SV_N - 1
:       lda     sv_blk,x
        sta     sn_mb,x
        dex
        bpl     :-
        stx     sn_pc           ; ($FF)
        lda     sv_t
        sta     sn_t16
        lda     sv_t+1
        sta     sn_t16+1
        stz     en_pv           ; (en_trap's n x 16 x T: at that T)
        lda     sv_arm
        sta     pl_arm
        cli
        jsr     break_io        ; (console.s)
        jmp     CONTROL_C_TYPED ; (flow1.s)
sn_qclr:
        sei
        jsr     en_cut
        cli
        rts

; sn_left — en_d = the music left: its end (sn_mend) less the clock
; (sn_clk), 32 bits, a signed difference; C=1 when more than 0. With
; interrupts off: the main line's calls SEI first. X changed.
sn_left:
        ldx     #$FC
        sec
:       lda     sn_mend-$FC,x
        sbc     sn_clk-$FC,x
        sta     en_d-$FC,x
        inx
        bne     :-
        tax                     ; N: past
        bmi     @no
        ora     en_d
        ora     en_d+1
        ora     en_d+2
        cmp     #1              ; C=1: not 0
        rts
@no:    clc
        rts

; sn_pitch — the note pt_nt + pt_acc and pt_cn cents sharp (0 to 99):
; B0's value ($20, the key, + block x 4 + F-number bits 8-9) in pt_e,
; A0's (F-number bits 0-7) in pt_e+1. The F-number (opl.md 2: the
; chip's frequency is F x 49,716 / 2^(20 - block)) from sn_ftab, G to
; the next G in a block from G0 (N19) up, and a straight line between
; two semitones for the cents, rounded; below G0, block 0 and the
; F-number halved for each octave. Past 1023 (F# and the cents of a
; block under 7), the next block and half. Above N114 + 82 cents, the
; chip's top (F 1023 in block 7), Illegal function call.
sn_pitch:
        lda     pt_nt
        clc
        adc     pt_acc
        cmp     #114
        bcc     :+
        bne     sn_fc3
        ldx     pt_cn
        cpx     #83
        bcs     sn_fc3
:       adc     #5              ; (C=0) octaves of G0 - 24, so the
        ldx     #$FD            ; block is the count less 2
        sec
:       inx
        sbc     #12
        bcs     :-
        adc     #12             ; (C=0) the semitone over G
        asl     a
        tay
        lda     sn_ftab,y       ; F, high byte first in pt_e
        sta     pt_e+1
        lda     sn_ftab+1,y
        sta     pt_e
        lda     sn_ftab+2,y     ; the step to the next semitone
        sec
        sbc     sn_ftab,y
        sta     sn_t
        lda     #50             ; + step x cents / 100, rounded
        ldy     pt_cn
        beq     @sh
@ct:    clc
        adc     sn_t
        cmp     #100
        bcc     :+
        sbc     #100
        inc     pt_e+1
        bne     :+
        inc     pt_e
:       dey
        bne     @ct
@sh:    txa                     ; under G0: halved, in block 0
        bpl     @hi
        lsr     pt_e
        ror     pt_e+1
        inx
        bra     @sh
@hi:    lda     pt_e            ; past 1023: the next block
        cmp     #4
        bcc     :+
        lsr     pt_e
        ror     pt_e+1
        inx
:       txa
        asl     a
        asl     a
        ora     pt_e
        ora     #$20            ; the key
        sta     pt_e
        rts
sn_fc3: jmp     IQERR
; F-numbers from G0 (24.5 Hz) to G1, block 0: 440 x 2^((n - 69) / 12) x
; 2^20 / 49,716, rounded (opl.md 0, 2).
sn_ftab:        .word   517, 547, 580, 615, 651, 690, 731, 774, 820
                .word   869, 921, 975, 1033

; The commands with a number.
sn_O:   ldx     #9              ; O n: the octave, 0 to 8
        jsr     sn_nmax
        sta     pt_oct
        rts
sn_L:   ldx     #65             ; L n: the length, 1 to 64
        jsr     sn_nmax
        beq     sn_fc3
        sta     pt_l
        rts
; sn_T — T n: the tempo, 32 to 255, from this point in the music on, for
; every part (basic-g.rst, PLAY: "at the point in the music where it
; comes"; the owner's decision, in place of choice 14's T carried by
; the part's next note): an entry of its own, of no length, in the part's queue
; (a melodic part's or the drums', the music's or an effect's), which
; the engine takes when the music reaches it (en_take: its clock's
; tempo), and passes over. Byte 7 the T, 0-4 0 (a rest, no drums
; struck, no length), 5 the tie (an & before it carries over it to the
; next note: en_strike never sees this entry, and SND_TICK's key-off
; looks at byte 5 of the entry after a note). It takes a place in the
; queue (an SFX string's 32, sn_qput), but is no music for ON PLAY's
; arm (ps_q kept).
sn_T:   jsr     sn_num
        bcs     sn_fc3
        cmp     #32
        bcc     sn_fc3
        sta     pt_e+7
        ldx     #6
:       stz     pt_e,x
        dex
        bpl     :-
        lda     pt_tie
        sta     pt_e+5
        lda     ps_q
        pha
        jsr     sn_qput
        pla
        sta     ps_q
        rts
sn_V:   ldx     #16             ; V n: @V 8n + 7
        jsr     sn_nmax
        asl     a
        asl     a
        asl     a
        ora     #7
        bra     :+
sn_at:  jsr     sn_fetch        ; @V n, 0 to 127; @n, the instrument
        ldx     #128
        cmp     #'V'
        bne     @ins
        jsr     sn_nmax
:       sta     pt_atv
        rts
@ins:   jsr     sn_back
        jsr     sn_nmax
        sta     pt_ins
        rts
sn_dn:  lda     pt_oct          ; < and >: an octave down, up, to 0 and 8
        beq     :+
        dec     pt_oct
:       rts
sn_up:  lda     pt_oct
        cmp     #8
        bcs     :-
        inc     pt_oct
        rts
sn_amp: lda     #$80            ; &: the next note tied to this
        sta     pt_tie
        rts

; dr_cmd — one command of the drum part (basic-g.rst, PLAY: the drum
; part's commands), A its letter. B, S, M, C, H: a drum written, to be
; struck at the next number (dr_pend), and the last one written (dr_last)
; for !, which accents it (dr_accp). A number, digits or =name;, 1 to
; 64: a step of that length (dr_ent), dots after it as after a note. @:
; dr_at. R, T, V, X and ";" as in the other parts (sn_cmd's); anything
; else is Illegal function call.
dr_cmd: ldx     #4
:       cmp     sn_drums,x
        beq     @dr
        dex
        bpl     :-
        cmp     #'!'
        beq     @ac
        cmp     #'@'
        beq     dr_at
        jsr     sn_back         ; (A is not 0)
        jsr     sn_num
        bcc     @n
        jsr     sn_fetch
        ldx     #DR_NC - 1
:       cmp     dr_ok,x
        jeq     sn_cmdt
        dex
        bpl     :-
@fc:    jmp     IQERR
@dr:    lda     dr_bit,x
        sta     dr_last
        tsb     dr_pend
        rts
@ac:    lda     dr_last
        beq     @fc
        tsb     dr_accp
        rts
@n:     cmp     #65
        bcs     @fc
        tax
        beq     @fc
        ldy     #$40            ; no cents after it, as after R
        sty     pt_bad
        sty     pt_nt           ; not a rest
        jmp     sn_tail
dr_ok:          .byte   ";RTVX"
DR_NC           = * - dr_ok
; The drums' $BD key bits, B to H (opl.md 5.1).
dr_bit:         .byte   $10, $08, $04, $02, $01

; dr_at — @A n, the accented drums' attenuation, 0 to 15 (as V n: @V
; 8n + 7, so TL + 60 - 4n; in dr_a with $40, ML, as dr_ent's byte 6); @BD n, @SH n, @MC n, the pitch of channel 6, 7 or 8,
; note n as N's, 0 to 127 (and no higher than N114, as N: sn_pitch).
; dr_pset — note A's A0 and B0 (with no key) into dr_pit at Y (0, 2, 4:
; channel 6, 7, 8, plus ps_fx), for the drum part's next entries. Each in
; ps_fx's set.
dr_at:  jsr     sn_fetch
        cmp     #'A'
        beq     @a
        ldx     #2
:       cmp     sn_drums,x      ; B, S, M (X kept by sn_fetch)
        beq     @p
        dex
        bpl     :-
@fc:    jmp     IQERR
@a:     ldx     #16             ; @A n: TL + 60 - 4n, as V n's, with ML
        jsr     sn_nmax
        asl     a
        asl     a
        eor     #$FF            ; (C=0)
        adc     #$40 + 60 + 1
        ldy     ps_fx
        sta     dr_a,y
        rts
@p:     jsr     sn_fetch
        cmp     dr_p2,x         ; then D, H, C
        bne     @fc
        txa
        asl     a               ; (C=0)
        adc     ps_fx
        pha
        ldx     #128
        jsr     sn_nmax
        ply
dr_pset:
        sta     pt_nt
        stz     pt_acc
        stz     pt_cn
        phy
        jsr     sn_pitch
        ply
        lda     pt_e+1
        sta     dr_pit,y
        lda     pt_e
        and     #$1F
        sta     dr_pit+1,y
        rts
dr_p2:          .byte   "DHC"

; sn_M — MN, ML, MS (pt_art: $00, $40, $80); MF, MB (sn_mb, in an SFX
; fx_mb: 0, 1).
sn_M:   jsr     sn_fetch
        ldx     #4
:       cmp     sn_mtab,x
        beq     :+
        dex
        bpl     :-
        bra     sn_fc4
:       txa
        cpx     #3
        bcs     @fb
        ror     a               ; (C=0) X x $40
        ror     a
        ror     a
        sta     pt_art
        rts
@fb:    sbc     #3
        ldy     ps_fx
        sta     sn_mb,y
        ora     ps_fx
        bne     :+
        stz     pl_arm          ; the music's MF: ON PLAY not armed (choice 25)
:       rts
sn_mtab:        .byte   "NLSFB"

; sn_X — X name;: that string read now, then the rest of this one.
sn_X:   jsr     sn_name
        jsr     FRESTK          ; (string.s) A: its length, INDEX: its text
        ldx     pt_xd
        cpx     #2
        bcs     sn_om
        pha
        lda     pt_ptr
        sta     pt_xpl,x
        lda     pt_ptr+1
        sta     pt_xph,x
        lda     pt_len
        sta     pt_xln,x
        inc     pt_xd
        pla
        jmp     sn_sset
sn_om:  jmp     MEMERR
sn_fc4: jmp     IQERR

; sn_name — name; in the string, as DRAW's (gset.s mc_name, which is in
; a mode's code, so not here): a letter, then anything to the ";" (80
; characters at most), put in INBUF (idle while a statement runs) and
; read there as an expression (FRMEVL): its value in FAC, TXTPTR as it
; was. Dialect 5 puts each name in as its cruncher does (program.s:
; NAMPFX, its bucket, its letters). Untokenized, the text can only be a
; name, with subscripts (names, numbers, parentheses), as GW-BASIC's
; SCNVAR (MACLNG.ASM) reads one: a byte of 128 up, which FRMEVL would
; take for a word (an operator, a function: a string built), is Illegal
; function call. Nothing it reads makes a string, but an array it makes
; (auto-DIM: array.s, region.s rg_room) may merge the string pages, which
; moves the texts PLAY is reading (pt_ptr, SV_PTRL, pt_xpl): then it is
; Out of memory (a merge that gives pages up raises sp_lo; one that
; gives none is Out of memory already).
sn_name:
        jsr     sn_fetchz
        jsr     ISLETC          ; (var.s)
        bcc     sn_fc4
        ldx     #0
.if DIALECT = 5
        stz     sn_ng           ; bit 7: in a name
.endif
@cp:    tay                     ; a word's byte: none
        bmi     sn_fc4
        cmp     #';'
        beq     @end
.if DIALECT = 5
        jsr     is_namech       ; (var.s)
        bcs     :+
        stz     sn_ng
        bra     @put
:       bit     sn_ng
        bmi     @in
        jsr     ISLETC
        bcc     @put            ; a digit outside a name
        dec     sn_ng
        pha
        lda     #NAMPFX
        sta     INBUF,x
        inx
        stx     sn_nb           ; (its bucket's place)
        stz     INBUF,x
        inx
        pla
@in:    sta     INBUF,x
        inx
        ldy     sn_nb           ; the bucket: the letters' sum's low 5
        clc                     ; bits
        adc     INBUF,y
        and     #$1F
        sta     INBUF,y
        bra     @nx
.endif
@put:   sta     INBUF,x
        inx
@nx:    cpx     #80
        bcs     sn_fc4
        phx
        jsr     sn_fetchz
        plx
        bra     @cp
@end:   stz     INBUF,x
        lda     TXTPTR
        pha
        lda     TXTPG
        pha
        ldx     #0
        jsr     inbuf_set       ; (program.s)
        lda     sp_lo           ; (gc.s)
        pha
        jsr     FRMEVL
        pla
        cmp     sp_lo
        bne     sn_om
        jsr     CHRGOT
        jne     SYNERR
        ply
        pla
        jmp     txt_set         ; (text.s)

; ----------------------------------------------------------------------------
; SND_TICK — the engine: the tick's, each frame while the sound is read
; (tick.s), with interrupts off, portal 1 kept and its STEP 1, and
; irq_t the frames since the last tick. It plays the music's queues
; (sn_qput's entries) on the OPL2 (XR_OPL, through portal 1: a register
; is its address there).
;
; The music clock (sn_clk) counts music units, 230,400 to a whole note;
; it moves 16 x T a frame (sn_t16), so a quarter note at T lasts
; 3,600 / T frames, with no division and no remainder (plan 1.8). It
; moves only while music is left (sn_mend past it), after the channels
; are served: so a note started in a frame is heard from that frame.
; Each channel keeps where its entry ends (ch_e0 to ch_e3, 32 bits) and,
; for a note, where it is keyed off (ch_o0 to ch_o3): 7/8 of it for MN,
; all of it for ML, 3/4 for MS. Positions are absolute and compared by
; their signed difference with the clock, so the clock may wrap and the
; timing never drifts. A frame, for each channel: at the key-off point
; the note is keyed off, unless the next entry is tied to it (&); once
; its entry has ended, the next is taken. One that ends before the
; clock is passed over (its tempo kept), so only one note starts in a
; frame, and the rest are not heard (basic-g.rst, Sound). The rest of a
; note sounding when T changes simply passes faster or slower.
;
; The drums are channel 9 here, played as the others: an entry of
; theirs strikes its drums (dr_strike), and its key-off point is its
; end, where they are let go ($BD's keys cleared: en_koff), so at the
; next number they are struck again (opl.md 7.5: the key-off is applied
; a chip sample before the key-on, so they retrigger).
;
; The effects (SFX) are played the same way, by channels FX_0 + 0-8 and
; FX_0 + 9, their drums: each its own queue (XR_MQ + its pages) and
; places, on the chip channel FX_0 less (en_p). Each effect has its own
; clock and tempo, a record in ck_rec as the music's (record 0), and
; each of its channels the record's place (fx_g; 0 while it plays none).
; While an effect has a channel, the music's part there is not struck,
; but its entries are taken in time as ever, so it comes back at its
; next note once the effect ends (basic-g.rst, SFX). An effect's channel
; whose last entry has ended is given back (fx_g 0, its record's count
; one less). Its instrument and drum loads are the chip's, so shared
; with the music's (sn_ld): each reloads what the other changed.
;
; Ctrl-C (IRQ_SNDC, which the tick sets on every one) cuts the music and
; the effects (en_cut), and leaves ON PLAY armed, so its trap comes due.
; en_run is 0 when nothing is left to do: no queue holds an entry, no
; note is keyed, no music is left and no effect plays; then a frame
; costs only these few checks and ON PLAY's (en_trap, every frame,
; last). sn_qput and SFX set it.
;
; Only the channels in use are played: a bit each in en_use (channel X
; its bit X + 4, en_um), set with interrupts off where a channel gains
; work: sn_qput's entry, and SFX's start of an effect on it (en_ub). A
; channel not in use is passed over, as playing it would change
; nothing: a music channel with an empty queue and no note keyed (its
; clock is the music's, which moves on below all the same; an entry
; that ends, a rest, needs no frame of its own), or an effect's channel
; given back (fx_g 0). The bit is cleared here, when a channel played
; is found so; never elsewhere, so a cut (en_cut, en_rst) leaves the
; bits of what it emptied set till the engine next plays them.
;
; Its stack: at most 2 JSR levels under its own (en_strike, then en_w,
; or en_tlw, which pushes one byte): 7 bytes with the tick's JSR, 16
; under SP in all with the tick's 9 (tick.s); measured with the VIA's
; T2 and a filled stack (sound batch 3, stage 9). Its cycles, measured
; so again with the in-use bits (its JSR counted): 40 a frame with
; nothing to play (en_run 0); about 430 with music left but no channel
; in use (a rest: the effects' clock records looked at, the music left
; worked out, its clock moved, ON PLAY's check); about 190 more for each
; channel holding a note, and up to about 100 more for walking the
; bits, so about 710 a frame with one part, 2,370 with nine; a note
; start about 1,000 more, and about 400 more again when it loads its
; instrument (tick.s has the totals).
; ----------------------------------------------------------------------------
SND_TICK:
        lda     #IRQ_SNDC       ; Ctrl-C: the music and the effects cut
        trb     irq_flags
        beq     :+
        lda     #$C0
        jsr     en_cut
:       lda     en_run
        bne     :+
        jmp     en_trap
:       stz     en_any
        ldy     #2              ; the channels in use (en_use), from 19
        jmp     @by             ; down (below)
@ch:    stx     en_s            ; channel X: its chip channel (en_p), its
        txa                     ; clock (en_ckx: the music's, or its
        ldy     #0              ; effect's; none, an effect's channel that
        cpx     #FX_0           ; plays none: not in use)
        bcc     @mu
        sbc     #FX_0           ; (C=1)
        ldy     fx_g,x
        beq     @clr
@mu:    sta     en_p
        sty     en_ckx
        lda     ch_b0,x         ; a note keyed: its key-off point
        and     #$20
        beq     @ent
        lda     #ch_o0 - ch_e0
        jsr     en_past
        bmi     @ent
        lda     sn_qr,x         ; but not when the next entry is tied to
        cmp     sn_qw,x         ; it (byte 5, bit 7)
        beq     @off
        asl     a
        asl     a
        asl     a
        ora     #5
        jsr     en_atl
        lda     RIA_RW1
        bmi     @ent
@off:   jsr     en_koff
@ent:   lda     #0              ; its entry ended: the next
        jsr     en_past
        bmi     @any
        lda     sn_qr,x
        cmp     sn_qw,x
        beq     @end            ; none
        jsr     en_take
        lda     #0
        jsr     en_past
        bpl     @ent            ; over already: passed over
        cpx     #FX_0           ; the music's, under an effect: not struck
        bcs     @st
        lda     fx_g+FX_0,x
        bne     @any
@st:    jsr     en_strike
@any:   lda     sn_qw,x         ; anything left on it: an entry, a
        eor     sn_qr,x         ; note keyed
        bne     @use
        lda     ch_b0,x
        and     #$20
        bne     @use
        cpx     #FX_0           ; none: a music channel is no longer in
        bcc     @clr            ; use; an effect's once it is given back
        lda     fx_g,x
        bne     @nb
@clr:   lda     en_um,x         ; its bit cleared
        eor     #$FF
        ldy     en_y
        and     en_use,y
        sta     en_use,y
        bra     @nb
@end:   cpx     #FX_0           ; an effect's channel, ended: given back
        bcc     @any
        ldy     fx_g,x
        lda     ck_rec+6,y
        dec     a
        sta     ck_rec+6,y
        stz     fx_g,x
        bra     @any
@use:   tsb     en_any
@nb:    dex                     ; the next in the byte, if any is left
        lda     en_m
        bne     @bt
        ldy     en_y
@nby:   dey
        bmi     @clk
@by:    lda     en_use,y        ; byte Y holds 8Y - 4 to 8Y + 3, the
        beq     @nby            ; highest in bit 7
        sta     en_m
        sty     en_y
        tya
        asl     a
        asl     a
        asl     a
        ora     #3
        tax
@bt:    asl     en_m
        bcc     @nb
        jmp     @ch
@clk:   ldx     #7 * SN_CH      ; each effect playing: its clock moves
@ck:    lda     ck_rec+6,x
        beq     :+
        tsb     en_any
        jsr     en_adv
:       txa
        sec
        sbc     #7
        tax
        bne     @ck
        jsr     sn_left         ; music left: its clock moves
        bcc     @idle
        ldx     #0
        jsr     en_adv
        bra     en_trap
@idle:  lda     en_any
        bne     en_trap
        stz     en_run
                                ; on into en_trap
.assert SN_ST + 4 <= 24, error, "en_use: the channels' bits in 3 bytes"

; en_trap — ON PLAY's check (basic-g.rst, ON PLAY; plan 1.9), each frame
; after the clock moved: while it is armed (pl_arm: an MB PLAY queued
; music since the trap last came due, or PLAY 0, or MF), PLAY is on or
; stopped, and an ON PLAY(n) gave n, its trap comes due once the music
; left (sn_left) is under n frames, n x 16 x T music units: disarmed,
; and IRQ_PLAY set for ev_latch (tick.s). n x 16 x T (en_pp) is worked
; out again only when n or T changes: en_pv 0 (SND_INIT, en_take's T),
; or pl_n not en_pn. It is a level, not an edge: PLAY ON after PLAY OFF
; finds it due at once when the music left is already under n.
en_trap:
        lda     pl_arm
        beq     @rts
        lda     ev_state+EV_PLAY
        lsr     a               ; C: on (or stopped)
        bcc     @rts
        lda     pl_n
        ldy     pl_n+1
        bne     :+
        tax
        beq     @rts            ; no ON PLAY(n): n 0
:       bit     en_pv
        bpl     @mul
        cmp     en_pn
        bne     @mul
        cpy     en_pn+1
        bne     @mul
@cmp:   jsr     sn_left         ; none left: due
        bcc     @due
        lda     en_d
        cmp     en_pp
        lda     en_d+1
        sbc     en_pp+1
        lda     en_d+2
        sbc     en_pp+2
        lda     en_d+3
        sbc     en_pp+3
        bcs     @rts          ; n frames or more left
@due:   stz     pl_arm
        lda     #IRQ_PLAY
        tsb     irq_flags
@rts:   rts
@mul:   sta     en_pn           ; n x 16 x T: n in the low half, shifted
        sta     en_pp           ; out as the product comes in at the top
        sty     en_pn+1
        sty     en_pp+1
        stz     en_pp+2
        stz     en_pp+3
        ldy     #16
@ml:    lda     en_pp
        lsr     a
        bcc     @sh
        clc
        lda     en_pp+2
        adc     sn_t16
        sta     en_pp+2
        lda     en_pp+3
        adc     sn_t16+1
        sta     en_pp+3
@sh:    ror     en_pp+3
        ror     en_pp+2
        ror     en_pp+1
        ror     en_pp
        dey
        bne     @ml
        sec
        ror     en_pv
        bra     @cmp

; en_past — N=0 when its clock (en_ckx) has reached channel X's
; position A: 0, where its entry ends; ch_o0 - ch_e0, its key-off point.
; X kept.
; en_adv — clock X (ck_rec + X: 0 the music's, 7 up an effect's) moved
; on by its tempo x 16 for each frame since the last tick (irq_t, 1 or
; more). X kept.
en_past:
        stx     en_t
        clc
        adc     en_t
        tay
        ldx     en_ckx
        lda     ck_rec,x
        cmp     ch_e0,y
        lda     ck_rec+1,x
        sbc     ch_e1,y
        lda     ck_rec+2,x
        sbc     ch_e2,y
        lda     ck_rec+3,x
        ldx     en_t
        sbc     ch_e3,y
        rts
en_adv: ldy     irq_t
@a:     clc
        lda     ck_rec,x
        adc     ck_rec+4,x
        sta     ck_rec,x
        lda     ck_rec+1,x
        adc     ck_rec+5,x
        sta     ck_rec+1,x
        bcc     :+
        inc     ck_rec+2,x
        bne     :+
        inc     ck_rec+3,x
:       dey
        bne     @a
        rts

; en_take — channel X's next entry (its count, sn_qr) into en_e, the
; drums' 16 bytes from their two pages, and counted read; its tempo, if
; it has one (sn_T's entry: T x 16, in its clock's record: the music's
; sn_t16, or its effect's, so every part of either takes it from here
; on); its end, its length on from the last (sn_T's: none, so it is
; passed over). X kept.
; en_at — portal 1 at channel X's entry A; en_atl at its byte A x 8 +
; n, A that. X, Y kept.
en_take:
        ldy     #0
@h:     lda     sn_qr,x
        jsr     en_at
        tya                     ; the drums' last 8: a page on
        beq     :+
        inc     RIA_ADDR1+1
:       lda     RIA_RW1
        sta     en_e,y
        iny
        tya
        and     #7
        bne     :-
        jsr     xs_dr
        bne     :+
        cpy     #16
        bcc     @h
:       inc     sn_qr,x
        lda     en_e+7
        beq     :+
        jsr     en_tp
:       clc
        lda     ch_e0,x
        adc     en_e+2
        sta     ch_e0,x
        lda     ch_e1,x
        adc     en_e+3
        sta     ch_e1,x
        lda     ch_e2,x
        adc     en_e+4
        sta     ch_e2,x
        bcc     :+
        inc     ch_e3,x
:       rts
; en_tp — clock en_ckx's tempo T x 16, A = T (not 0); en_trap's n x 16
; x T to be worked out again (en_pv). Y changed; X kept.
en_tp:  stz     en_pv
        stz     en_h
        ldy     #4
:       asl     a
        rol     en_h
        dey
        bne     :-
        ldy     en_ckx
        sta     ck_rec+4,y
        lda     en_h
        sta     ck_rec+5,y
        rts

; en_ub — channel X in use: its bit in en_use set (en_um: X + 4 of the
; 24 bits, low byte first), so the engine plays it each frame till it
; has nothing to do. Interrupts off. X kept; A, Y changed.
en_ub:  txa
        clc
        adc     #4
        lsr     a
        lsr     a
        lsr     a
        tay
        lda     en_um,x
        ora     en_use,y
        sta     en_use,y
        rts
en_um:
.repeat SN_ST, q
                .byte   1 << ((q + 4) .mod 8)
.endrepeat

en_at:  asl     a
        asl     a
        asl     a
en_atl: sta     RIA_ADDR1
        txa
        cmp     #FX_0           ; (C=1: an effect's, a page more)
        adc     #>XR_MQ
        sta     RIA_ADDR1+1
        rts

; en_pit — en_strike's end, before it to be in reach: the pitch, A0
; then B0 with the key (chip channel en_p); then the key-off point.
en_pit: lda     en_p            ; the pitch: A0, then B0 with the key
        ora     #$A0
        tay
        lda     en_e+1
        jsr     en_w
        lda     en_p
        ora     #$B0
        tay
        lda     en_e
        sta     ch_b0,x
        jsr     en_w
en_kop: ldy     #2              ; its key-off point
:       lda     en_e+2,y
        sta     en_f,y
        dey
        bpl     :-
        ldy     #3              ; MN: an eighth off
        bit     en_e+6
        bvc     :+
        stz     en_f            ; ML: none
        stz     en_f+1
        stz     en_f+2
:       bpl     :+
        dey                     ; MS: a quarter
:       lsr     en_f+2
        ror     en_f+1
        ror     en_f
        dey
        bne     :-
        sec
        lda     ch_e0,x
        sbc     en_f
        sta     ch_o0,x
        lda     ch_e1,x
        sbc     en_f+1
        sta     ch_o1,x
        lda     ch_e2,x
        sbc     en_f+2
        sta     ch_o2,x
        lda     ch_e3,x
        sbc     #0
        sta     ch_o3,x
en_rts3: rts

; en_strike — channel X starts its entry (en_e). A note tied to a note
; still keyed: its new pitch only, A0 then B0 with the key, so no new
; attack (opl.md 7.5: only a key-off then a key-on retriggers). Else
; the note keyed off (en_koff), then a rest is done. A note: its
; instrument's 11 bytes from the working copy (XR_INS, sn_std), written
; to the channel's registers when it is not the one loaded (sn_ld: $FF
; after INSTRUMENT changed it, or a cut); the carrier's TL plus the
; entry's (its @V), at most 63, and the modulator's too when the
; instrument adds them (ADD: C0 bit 0); A0; B0 with the key. Then its
; key-off point: the end less 1/8 of its length (MN), less 0 (ML) or
; 1/4 (MS). X (the channel's) kept; the chip channel is en_p's.
en_strike:
        lda     en_e+5          ; tied, to a keyed note
        bpl     @new
        lda     ch_b0,x
        and     #$20
        bne     en_pit
@new:   jsr     en_koff
        lda     en_e            ; (B0 0: a rest; the drums: none struck)
        beq     en_rts3
        jsr     xs_dr
        jeq     dr_strike
        ldy     en_p
        lda     en_op,y         ; its operators
        sta     en_ob
        lda     en_e+5
        and     #$7F
        jsr     en_ins          ; its bytes
        lda     en_e+5
        and     #$7F
        ldy     en_p
        cmp     sn_ld,y
        beq     @tl
        sta     sn_ld,y         ; loaded: the operators' ten
        ldy     #9
        jsr     en_ld
        lda     en_p            ; and C0
        ora     #$C0
        tay
        lda     en_ib+10
        jsr     en_w
@tl:    lda     en_e+6          ; the carrier's TL (byte 6), then the
        and     #$3F            ; modulator's (byte 1) when added
        sta     en_t
        ldy     #6
        jsr     en_tlw
        lda     en_ib+10
        lsr     a               ; C: ADD
        bcc     @nx
        ldy     #1
        jsr     en_tlw
@nx:    jmp     en_pit

; en_ld — en_ib's bytes Y down to 0 written to their registers (en_rb)
; at the operators en_ob (a channel's modulator offset, opl.md 0). X
; kept.
en_ld:  lda     en_rb,y
        clc
        adc     en_ob
        sta     RIA_ADDR1
        lda     #>XR_OPL
        sta     RIA_ADDR1+1
        lda     en_ib,y
        sta     RIA_RW1
        dey
        bpl     en_ld
        rts

; en_tlw — en_ib's byte Y (1, the modulator's KSL and TL; 6, the
; carrier's) with en_t added to its TL, at most 63, written to its
; register: $40 + en_ob, + 3 for the carrier. X kept.
en_tlw: lda     en_ib,y
        and     #$3F
        clc
        adc     en_t
        cmp     #64
        bcc     :+
        lda     #63
:       eor     en_ib,y         ; (KSL kept)
        and     #$3F
        eor     en_ib,y
        pha
        tya
        lsr     a
        clc
        adc     en_ob
        ora     #$40
        tay
        pla
        jmp     en_w

; dr_strike — en_strike's for the drums (X 9, or FX_0 + 9), an entry with drums
; struck (dr_ent): each one struck, B to H, its bytes read from the
; working copy (XR_DRM); written to its operators when it is not the one
; loaded (sn_ld + 9 + d: 128 + d, INSTRUMENT's number for it; $FF after
; a change or a cut): B as an instrument on channel 6, its C0 too; S,
; M, C and H to one operator each (opl.md 0, 5: H channel 7's
; modulator, S its carrier; M channel 8's modulator, C its carrier). Its
; level heard, the carrier's TL (B's byte 6, the others' byte 1), plus
; V's (byte 5) or, accented, @A's (byte 6); B's modulator is never heard
; in rhythm mode (opl.md 5.3). Then the three channels' pitches, A0 and
; B0 with no key (their keys are $BD's, opl.md 5.1), and $BD with the
; drums' keys; then the key-off point, the end (en_kop: byte 6 has ML).
; X kept.
dr_strike:
        lda     #4
        sta     en_h            ; the drum, H (4) down to B (0)
@d:     ldx     en_h
        lda     en_e
        and     dr_bit,x
        beq     @nx
        lda     dr_op,x         ; its operators
        sta     en_ob
        lda     dr_ofs,x        ; its bytes
        sta     RIA_ADDR1
        lda     #>XR_DRM
        sta     RIA_ADDR1+1
        jsr     en_rdi
        txa
        ora     #128
        cmp     sn_ld+9,x
        beq     @tl
        sta     sn_ld+9,x       ; loaded: its operator's 5, or B's 10 and C6
        ldy     #4
        txa
        bne     :+
        lda     en_ib+10
        ldy     #$C6
        jsr     en_w
        ldy     #9
:       jsr     en_ld
@tl:    ldy     #5              ; V's, or accented, @A's
        lda     en_e+1
        and     dr_bit,x
        beq     :+
        iny
:       lda     en_e,y
        and     #$3F
        sta     en_t
        ldy     #1
        txa
        bne     :+
        ldy     #6
:       jsr     en_tlw
@nx:    dec     en_h
        bpl     @d
        ldx     #5              ; the pitches
:       ldy     dr_pr,x
        lda     en_e+8,x
        jsr     en_w
        dex
        bpl     :-
        ldx     en_s
        lda     en_e            ; the keys
        ora     #$20
        sta     ch_b0,x
        and     #$1F
        ora     sn_bd
        ldy     #$BD
        jsr     en_w
        jmp     en_kop
; Each drum, B to H: its bytes' place in XR_DRM, its operator's offset
; (B: its modulator's, as channel 6's).
dr_ofs:         .byte   <(XR_INS + 128 * GM_INS), <(XR_INS + 129 * GM_INS)
                .byte   <(XR_INS + 129 * GM_INS + GM_OP)
                .byte   <(XR_INS + 129 * GM_INS + 2 * GM_OP)
                .byte   <(XR_INS + 129 * GM_INS + 3 * GM_OP)
dr_op:          .byte   $10, $14, $12, $15, $11
dr_pr:          .byte   $A6, $B6, $A7, $B7, $A8, $B8
; The drum part's defaults: @A 12 (its TL to add, 12, with ML: dr_a);
; @BD 35, the kick's note; @SH 52, the open hi-hat's; @MC 42 (F#2), the
; tom's: A0 and B0 as sn_pitch makes them (tests/g/snddrum). The cymbal
; shares channels 7 and 8 with the hi-hat and the tom (opl.md 5.2), and
; takes their pitches as they are.
dr_std:         .byte   $40 + 12, $8B, $06, $65, $0B, $CF, $07

; en_ins — instrument A's 11 bytes from the working copy, XR_INS + A x
; 11, A 0 to 127, into en_ib; en_rdi — those at portal 1. X kept.
en_ins: stz     en_h
        sta     en_t
        asl     a               ; x 2 (C=0)
        asl     a               ; x 4
        rol     en_h
        adc     en_t            ; x 5 (C=0: en_h's bit 7 was 0)
        bcc     :+
        inc     en_h
:       asl     a               ; x 10
        rol     en_h
        adc     en_t            ; x 11 (C=0 again)
        sta     RIA_ADDR1
        lda     en_h
        adc     #>XR_INS
        sta     RIA_ADDR1+1
en_rdi: ldy     #0
:       lda     RIA_RW1
        sta     en_ib,y
        iny
        cpy     #GM_INS
        bne     :-
        rts

; en_koff — channel X's note keyed off, when it is keyed: B0 (chip
; channel en_p) with the key clear; the drums (en_p 9), $BD with no
; keys, so all are let go. en_w — the OPL2's register Y = A, through
; portal 1. X kept.
en_koff:
        lda     en_p
        ora     #$B0
        tay
        lda     ch_b0,x
        and     #$20
        beq     en_rts2
        eor     ch_b0,x
        sta     ch_b0,x
        cpy     #$B9
        bne     en_w
        stz     ch_b0,x
        ldy     #$BD
        lda     sn_bd
en_w:   sty     RIA_ADDR1
        ldy     #>XR_OPL
        sty     RIA_ADDR1+1
        sta     RIA_RW1
en_rts2: rts

; en_rst — no music left to play: the music's queues emptied (sn_qr),
; and every music channel's places (ch_e0, pq0) and the music's end at
; the clock, so the next PLAY starts there. Interrupts off: the tick's,
; or the main line SEIs first.
; en_cut — A: what is cut, $80 the music (PLAY 0), $40 the effects (SFX
; 0), $C0 both (Ctrl-C). Each chip channel that it owns (an effect when
; one has it, fx_g; with RM, channels 6-8 the drums') cut at once,
; whatever its release: release rate 15 on both operators, and B0 0, the
; key off; the drums let go ($BD with no keys). So every instrument and
; drum is to load again (sn_ld $FF). The music: en_rst. The effects:
; their queues emptied, each channel given back, no record counting.
en_cut: sta     en_h
        ldx     #SN_LDN - 1
        lda     #$FF
:       sta     sn_ld,x
        dex
        bpl     :-
        ldx     #9
@c:     txa                     ; its owner: an effect, when it has one;
        tay                     ; with RM, channels 6-8 the drums' (9)
        cpx     #6
        bcc     @o
        lda     #$20
        bit     sn_bd
        beq     @o
        ldy     #9
@o:     lda     fx_g+FX_0,y
        cmp     #1
        lda     #$80
        bcc     :+
        lsr     a
:       and     en_h
        beq     @n
        ldy     #$BD            ; the drums let go
        lda     sn_bd
        cpx     #9
        beq     @k
        lda     en_op,x         ; RR 15 (SL 15): $80 + op, both
        ora     #$80
        tay
        lda     #$FF
        jsr     en_w
        lda     en_op,x
        ora     #$80
        clc
        adc     #3
        tay
        lda     #$FF
        jsr     en_w
        txa                     ; the key off
        ora     #$B0
        tay
        lda     #0
@k:     jsr     en_w
        stz     ch_b0,x
        stz     ch_b0+FX_0,x
@n:     dex
        bpl     @c
        bit     en_h
        bvc     @mu
        ldx     #FX_0 + 9       ; the effects': emptied, given back
:       lda     sn_qw,x
        sta     sn_qr,x
        stz     fx_g,x
        dex
        cpx     #FX_0
        bcs     :-
        ldx     #7 * SN_CH
:       stz     ck_rec+6,x
        txa
        sec
        sbc     #7
        tax
        bne     :-
@mu:    bit     en_h
        bmi     en_rst
        rts
; en_rtp — PLAY's en_rst: no music is left, but a T at the music's end
; (sn_T's entry, of no length) is reached by the engine only at its next
; frame, and en_rst would drop it. So each entry not taken is taken
; here as the engine would take it (en_take: a T among them sets the
; tempo; the channels from 9 down, each in its order), and the PLAY
; starts at once, at that tempo; a Ctrl-C puts it back (sv_t), as if
; the engine had taken it before the PLAY began. Portal 1 is the
; engine's for this: the main line sets it at each use.
en_rtp: stz     en_ckx          ; (the music's clock)
        lda     #1
        sta     RIA_STEP1
        ldx     #SN_CH - 1
@q:     lda     sn_qr,x
        cmp     sn_qw,x
        beq     @n
        jsr     en_take         ; (X kept; its places: en_rst's, below)
        bra     @q
@n:     dex
        bpl     @q
        lda     sn_t16
        sta     sv_t
        lda     sn_t16+1
        sta     sv_t+1
                                ; on into en_rst
en_rst: ldx     #SN_CH - 1
:       lda     sn_qw,x
        sta     sn_qr,x
        lda     sn_clk
        sta     ch_e0,x
        sta     pq0,x
        lda     sn_clk+1
        sta     ch_e1,x
        sta     pq1,x
        lda     sn_clk+2
        sta     ch_e2,x
        sta     pq2,x
        lda     sn_clk+3
        sta     ch_e3,x
        sta     pq3,x
        dex
        bpl     :-
        ldx     #3
:       lda     sn_clk,x
        sta     sn_mend,x
        dex
        bpl     :-
        rts

; The operators' registers, from a channel's modulator offset (opl.md 0:
; the modulator's slot offset; the carrier's is 3 more): 20, 40, 60, 80,
; E0 of each, in the instrument's order (sound.inc).
en_op:          .byte   0, 1, 2, 8, 9, 10, 16, 17, 18
en_rb:          .byte   $20, $40, $60, $80, $E0, $23, $43, $63, $83, $E3

; ----------------------------------------------------------------------------
; SND_PLAYN — PLAY(n) (float.s PLAY_FN; n in FAC, a dummy): the frames
; of music left, (sn_mend - sn_clk) / (16 x T), rounded up, at the tempo
; now (plan 1.8); 0 when none is left, and in MF. Into fs_num, as
; TIMER's (file.s float_fs).
; ----------------------------------------------------------------------------
SND_PLAYN:
        lda     sn_mb
        beq     @z
        sei
        jsr     sn_left
        lda     sn_t16
        sta     en_dv
        lda     sn_t16+1
        sta     en_dv+1
        ldx     #3
:       lda     en_d,x
        sta     fs_num,x
        dex
        bpl     :-
        cli
        bcc     @z
        stz     en_r
        stz     en_r+1
        ldx     #32
@d:     asl     fs_num
        rol     fs_num+1
        rol     fs_num+2
        rol     fs_num+3
        rol     en_r
        rol     en_r+1
        lda     en_r
        sec
        sbc     en_dv
        tay
        lda     en_r+1
        sbc     en_dv+1
        bcc     :+
        sta     en_r+1
        sty     en_r
        inc     fs_num
:       dex
        bne     @d
        lda     en_r            ; rounded up
        ora     en_r+1
        beq     :+
        inc     fs_num
        bne     :+
        inc     fs_num+1
        bne     :+
        inc     fs_num+2
:       jmp     float_fs        ; (file.s)
@z:     jmp     ZERO_FAC


sn_drums:       .byte   "BSMCH"
sn_opls:        .byte   "OPL"

; The settings: a name (its letters' low 5 bits, packed 5 bits a letter
; from the first, so no two names and no name of more than 3 letters
; meet; never 0 in the low byte, which ends a table), its largest number,
; then where it goes: bit 7 set, an operator's, bits 6-3 its byte among
; the operator's 5 (the registers 20, 40, 60, 80, E0); clear, the
; instrument's, bits 6-3 its byte in sn_buf (10: C0; "OPL": 0, $BD).
; Bits 2-0: its first bit. OP (largest 2) picks the operator. Bits from
; opl.md 7.1 and opl.c (20: AM 7, VIB 6, EGT 5, KSR 4, MULT 3-0).
.macro sn_set nm, mx, op, by, bt
  .if .strlen(nm) = 2
        .word   ((.strat(nm, 0) & 31) << 5) | (.strat(nm, 1) & 31)
  .else
        .word   ((.strat(nm, 0) & 31) << 10) | ((.strat(nm, 1) & 31) << 5) | (.strat(nm, 2) & 31)
  .endif
        .byte   mx, (op << 7) | (by << 3) | bt
.endmacro
sn_tab:                         ; "OPL"
        sn_set  "RM", 1, 0, 0, 5
        sn_set  "VI", 1, 0, 0, 6
        sn_set  "TR", 1, 0, 0, 7
        .byte   0
sn_itab:                        ; the instruments and the drums
        sn_set  "OP", 2, 0, 0, 0
        sn_set  "FB", 7, 0, 10, 1
        sn_set  "ADD", 1, 0, 10, 0
        sn_set  "AR", 15, 1, 2, 4
        sn_set  "DR", 15, 1, 2, 0
        sn_set  "SL", 15, 1, 3, 4
        sn_set  "RR", 15, 1, 3, 0
        sn_set  "SUS", 1, 1, 0, 5
        sn_set  "TL", 63, 1, 1, 0
        sn_set  "ML", 15, 1, 0, 0
        sn_set  "WF", 3, 1, 4, 0
        sn_set  "KSL", 3, 1, 1, 6
        sn_set  "KSR", 1, 1, 0, 4
        sn_set  "AM", 1, 1, 0, 7
        sn_set  "VIB", 1, 1, 0, 6
        .byte   0
.assert * - sn_tab <= 256, error, "sn_tab: one page of Y"
SN_TWO          = 0             ; sn_tg: an instrument, or "B"
SN_ONE          = 1             ; a drum of one operator
SN_OPL          = $80           ; "OPL" (bit 7)

; The variables, in the frames but in no file (SVZ): set before use.
; sn_ld: what each channel (0-8) has loaded, then each drum ("B" to
; "H", 9-13: 128 to 132 when loaded); $FF none. The engine loads an
; instrument or a drum at a strike when it isn't the one loaded, and
; INSTRUMENT's marks set it to $FF. sn_bd: $BD as the "OPL" settings
; have it, with no drum keyed.
.pushseg
.segment "SVZ"
SN_LDN          = 14
sn_ld:          .res    SN_LDN
sn_bd:          .res    1
sn_buf:         .res    GM_INS  ; INSTRUMENT's: the target's bytes
sn_n:           .res    1       ; the target, 0 to 132
sn_tg:          .res    1       ; its kind: SN_TWO, SN_ONE, SN_OPL
sn_len:         .res    1       ; its bytes: GM_INS or GM_OP
sn_off:         .res    2       ; its place in a copy
sn_ty:          .res    1       ; its table's start in sn_tab
sn_opb:         .res    1       ; the operator's first byte; $FF none
sn_h:           .res    2       ; a setting's name
sn_v:           .res    1       ; its number
sn_m:           .res    1       ; its largest, then its mask
sn_t:           .res    1
sn_c:           .res    1       ; the character after a setting
; The music (sn_play) and the effects (sn_sfx): each channel's queue
; (XR_MQ): the entries written (the main line's) and read (the
; engine's); B0 as written last (bit 5: keyed). SN_CH: the music's
; channels 0-8 and the drums, 9, each with a queue and its places, and a
; part each (the drum part, 9); the drums' ch_b0 is $20 and the keys
; struck while they are keyed, else 0. FX_0 up: the effects' channels,
; the same again. Then ps_fx, which a statement reads the settings by: 0
; PLAY, 8 SFX. Then the engine's (SND_TICK): en_run, en_use. Then the
; part being read (sn_pc; $FF none; in an SFX its channel). Then each effect
; channel's clock (fx_g: its record's place in ck_rec, 0 none), and the
; clocks, 32 bits, low byte first: ck_rec's records of 7 bytes, the
; clock, its tempo x 16, and for an effect the channels that play it (0:
; free); the music's first, sn_clk and sn_t16. Then the music's MF 0, MB
; 1 and the drum part's own settings (dr_a, dr_pit), and the effects'
; the same, 8 on (fx_mb). All zeroed by SND_INIT up to SN_ZERO; the
; settings it sets (pt_def), and the places (sn_mend, ch_e0 to ch_e3,
; pq0 to pq3) are the clock's (en_rst).
sn_qw:          .res    SN_ST
sn_qr:          .res    SN_ST
ch_b0:          .res    SN_ST
ps_fx:          .res    1
fx_dry:         .res    1       ; bit 7: SFX's first reading (sn_qput)
en_run:         .res    1       ; 0: nothing to do
en_use:         .res    3       ; the channels in use (en_ub)
en_pv:          .res    1       ; bit 7: en_pp is n x 16 x T (en_trap)
sn_pc:          .res    1       ; the part whose block is pt_blk; $FF none
fx_gv:          .res    SN_CH
fx_g            = fx_gv - FX_0
ck_rec:         .res    7 * (SN_CH + 1)
sn_clk          = ck_rec
sn_t16          = ck_rec + 4
.assert 7 * SN_CH < 128, error, "ck_rec: its places in reach of X"
; The part being read (pt_blk, PT_N bytes): its settings, which carry on
; to the next PLAY, then its place in its strings. Its place in pt_sv
; (the part sn_pc's) means nothing meanwhile (pt_go).
pt_blk:
pt_ins:         .res    1       ; @n
pt_art:         .res    1       ; MN $00, ML $40, MS $80
pt_tie:         .res    1       ; $80: an & since the last entry
pt_oct:         .res    1       ; O
pt_l:           .res    1       ; L
pt_atv:         .res    1       ; @V (V n is 8n + 7)
; Its place: the string read (sn_fetch), and the strings its X commands
; came from (pt_xd deep).
pt_ptr:         .res    2
pt_len:         .res    1
pt_xd:          .res    1
pt_xpl:         .res    2
pt_xph:         .res    2
pt_xln:         .res    2
PT_N            = * - pt_blk
sn_mb:          .res    1
dr_a:           .res    1
dr_pit:         .res    6
fx_mb:          .res    1
                .res    7
.assert fx_mb - sn_mb = 8, error, "ps_fx: the effects' set 8 on"
SN_ZERO         = * - sn_qw
.assert SN_ZERO <= 255, error, "SND_INIT: the zeroed variables in reach of X"
; Every part's block (pt_blk's) kept as PT_N planes of SN_CH: the
; setting n of part p at pt_sv + n x SN_CH + p. Its first PT_DN planes,
; the settings, follow the MF, MB and drum settings, so ps_strs keeps
; them all, and the tempo and ON PLAY's arm, in one copy (sv_blk, SV_N
; bytes), which a Ctrl-C puts back (sn_brk).
pt_sv:          .res    PT_N * SN_CH
SV_N            = pt_sv + PT_DN * SN_CH - sn_mb
.assert SV_N <= 128, error, "ps_strs, sn_brk: the copy in reach of BPL"
sv_blk:         .res    SV_N
sv_t:           .res    2
sv_arm:         .res    1
SV_PTRL         = pt_sv + (pt_ptr - pt_blk) * SN_CH
SV_PTRH         = SV_PTRL + SN_CH
SV_LEN          = pt_sv + (pt_len - pt_blk) * SN_CH
SV_XD           = pt_sv + (pt_xd - pt_blk) * SN_CH
.assert PT_N * SN_CH <= 256, error, "pt_swap: the planes in one page of Y"
; The places, 32 bits as four planes (ch_e0 is each one's low byte,
; ...): where the music queued ends (sn_mend: the latest of pq0 to pq3),
; and each channel's, the effects' too (SN_ST), by its clock: where its
; entry ends and, for a note, where it is keyed off (the engine's); each
; music channel's (SN_CH), where its queued music ends (pq0 to pq3:
; sn_qput's).
sn_mend:        .res    4
ch_e0:          .res    SN_ST
ch_e1:          .res    SN_ST
ch_e2:          .res    SN_ST
ch_e3:          .res    SN_ST
ch_o0:          .res    SN_ST
ch_o1:          .res    SN_ST
ch_o2:          .res    SN_ST
ch_o3:          .res    SN_ST
pq0:            .res    SN_CH
pq1:            .res    SN_CH
pq2:            .res    SN_CH
pq3:            .res    SN_CH
.assert ch_o0 - ch_e0 = 4 * SN_ST .and ch_e1 - ch_e0 = SN_ST .and ch_o1 - ch_e1 = 4 * SN_ST, error, "en_past: the planes"
; The engine's own: the entry being started, its instrument's bytes,
; its length's fraction; the music left (sn_left); any channel busy.
en_e:           .res    16
en_ib:          .res    GM_INS
en_f:           .res    3
en_d:           .res    4
en_t:           .res    1
en_h:           .res    1
en_ob:          .res    1       ; the operators being written (en_ld, en_tlw)
en_any:         .res    1
en_s:           .res    1       ; the channel being played (SND_TICK)
en_m:           .res    1       ; its byte of en_use, the bits not yet seen
en_y:           .res    1       ; that byte's place
en_p:           .res    1       ; its chip channel, 0-8; 9 the drums
en_ckx:         .res    1       ; its clock's place in ck_rec
; ON PLAY's (en_trap): n as last seen, and n x 16 x T, low byte first.
en_pn:          .res    2
en_pp:          .res    4
; PLAY(n)'s (the main line's): the divisor and the remainder.
en_dv:          .res    2
en_r:           .res    2
; PLAY's strings: how many (ps_n), each one's descriptor (ps_dl, ps_dh),
; and which are still being read (ps_act, not 0; in an SFX, their
; channels); where the PLAY starts (ps_st: the music's end when it
; began, or the clock).
ps_n:           .res    1
ps_q:           .res    1       ; bit 7: this PLAY queued music
ps_dl:          .res    9
ps_dh:          .res    9
ps_act:         .res    SN_CH
ps_st:          .res    4
; The entry being made (sn_tail, sn_qput), and a note's parts.
pt_e:           .res    16
pt_nt:          .res    1       ; its number (N's), 0 a rest
pt_acc:         .res    1       ; sharp 1, flat $FF
pt_bad:         .res    1       ; $80: C-, B#, E# or F- (sn_lt); $40 R, P
pt_cn:          .res    1       ; cents sharp, 0 to 99
; The drum part's settings, its own (no other part has them), the
; music's and the effects' (dr_a, above, by ps_fx): @A as its TL to add,
; with $40 (dr_at); @BD, @SH, @MC as A0 and B0 (no key) for channels 6,
; 7, 8 (dr_pset). Its V is its pt_atv. Then the step being written
; (dr_cmd): the drums written (their $BD bits), those accented, the last
; one.
dr_pend:        .res    1
dr_accp:        .res    1
dr_last:        .res    1
; SFX's: the part being read, its entries (sn_qput), its clock's place.
sx_p:           .res    1
sx_n:           .res    1
sx_sl:          .res    1
.if DIALECT = 5
sn_ng:          .res    1       ; sn_name's
sn_nb:          .res    1
.endif
.popseg
