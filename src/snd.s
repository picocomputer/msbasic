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
; chip and the instruments; the tick's call does nothing; PLAY and SFX
; are Illegal function call; INSTRUMENT works whole; PLAY(n) is 0. The
; parts' settings (octave, length, tempo and the rest) come with the
; code that reads them.

; The statements, X their place here (sound.s PLAY_STMT, SFX_STMT,
; INSTR_STMT): jumped to with TXTPTR at what follows the word.
SND_STMTS:      .addr   IQERR   ; PLAY
                .addr   IQERR   ; SFX
                .addr   sn_instr ; INSTRUMENT
SND_PLAY        = 0
SND_SFX         = 2
SND_INSTR       = 4
SND_PLAYN       := ZERO_FAC     ; PLAY(n), n in FAC (float.s PLAY_FN)

; SND_TICK — the tick's, each frame while the sound is read (tick.s),
; with portal 1 kept and its STEP 1.
SND_TICK:
        rts

; SND_INIT — snd_need's (sound.s), once this code is read: the standard
; instruments, ROM:dialect-gm, read into XRAM at XR_GM (its load address;
; system.inc SYS_MODE_XRAM); C=1 when it can't be read, RIA_ERRNO says
; why. Then the sound's Ctrl-C (IRQ_SNDC, which the tick sets on every
; Ctrl-C) forgotten, so one from before cuts nothing. The OPL2's page in
; XRAM zeroed, then the chip mapped there. Mapping resets it (rp6502
; opl.c opl_map), but XRAM keeps the last program's bytes; zeroed while
; not mapped, those writes reach no chip. Then WSE ($01 bit 5, so the WF
; writes are kept: opl.md 7.1), and the standard instruments and "OPL"
; settings (sn_std). C=0.
SND_INIT:
        lda     #'m'            ; ROM:dialect-gm
        sta     RIA_XSTACK
        lda     #'g'
        sta     RIA_XSTACK
        lda     #SYS_MODE_XRAM
        jsr     SYS_LOAD
        bcs     sn_rts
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
; DVB, VI; bit 5 rhythm, RM; 4-0 the drums' keys), kept in sn_bd, and
; written with interrupts off, as the engine writes $BD too. First the
; RM check (sn_rmck): Illegal function call, with nothing changed, when
; RM would change while there is sound on channels 6, 7 or 8.
sn_bdw:
        jsr     sn_rmck
        sei
        sta     sn_bd
        ldx     #$BD
        jsr     sn_reg
        cli
        rts

; sn_rmck — RM's check, A the new $BD. A stub that always passes, until
; the drums (stage 7) give it something to check. A, X, Y kept.
sn_rmck:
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
        sta     sn_cnt
        stz     sn_pos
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

sn_fc:  jmp     IQERR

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

; sn_fetch — A = the settings string's next character, spaces passed
; over, a lower case letter its capital; Z=1 (A = 0) at its end. Its
; text at INDEX, sn_cnt bytes, sn_pos read. Y changed.
sn_fetch:
        ldy     sn_pos
        cpy     sn_cnt
        beq     @end
        inc     sn_pos
        jsr     idx_rd          ; (string.s)
        cmp     #' '
        beq     sn_fetch
        cmp     #96             ; (Z=0)
        bcc     @rts
        sbc     #32
@rts:   rts
@end:   lda     #0
        rts

; sn_dig — C=0: A was a digit, and is its value now; C=1: it wasn't,
; and is kept, Z from it.
sn_dig: eor     #'0'
        cmp     #10
        bcc     :+
        eor     #'0'
:       rts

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
; "H", 9-13); $FF none. The engine (to come) loads an instrument at a
; strike when its entry isn't the one it wants, and INSTRUMENT's marks
; set it to $FF. sn_bd: $BD as written.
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
sn_cnt:         .res    1       ; the settings string's length
sn_pos:         .res    1       ; and the bytes read
sn_h:           .res    2       ; a setting's name
sn_v:           .res    1       ; its number
sn_m:           .res    1       ; its largest, then its mask
sn_t:           .res    1
sn_c:           .res    1       ; the character after a setting
.popseg
