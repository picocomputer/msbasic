.segment "EXTRA"

;---------------------------------------------
; ria_zxstack — synchronous xstack drain.
; RIA_OP_ZXSTACK is $00 and the op fires on the write to RIA_OP
; with no SPIN, so this is a single 65C02 stz. Macro keeps the
; intent named at every call site without paying the jsr/rts
; cost a real subroutine would.
.macro ria_zxstack
        stz     RIA_OP
.endmacro

; ------------------------------------------------------------
; ria_open
;   In:  A = O_* flags. Filename bytes already pushed to RIA_XSTACK
;        in reverse order; trailing 0 short-stacks for free.
;   Out: A/X = SPIN return (kernel fd / hi byte).
;        C clear on success, C set on failure (rc<0). N and Z are
;        CPX's: every caller tests only C.
;   Side effect: consumes the pushed filename either way.
; ------------------------------------------------------------
ria_open:
        sta     RIA_A
        lda     #RIA_OP_OPEN
        jsr     o6_call
        cpx     #$80                  ; C = X's sign: rc<0
        rts

; ------------------------------------------------------------
; ria_close
;   In:  A = kernel fd.
;   Out: A/X = SPIN return (X<0 on failure).
;   tty:/con: are no-ops in the OS so closing them is harmless.
; ------------------------------------------------------------
ria_close:
        sta     RIA_A
        lda     #RIA_OP_CLOSE
; o6_call — start the RIA operation A and wait for it. Out: RIA_SPIN's
;   A and X; RIA_SPIN ends with LDX, so N and Z are X's (the high byte):
;   callers' BMI after it test that. Y kept.
o6_call:
        sta     RIA_OP
        jmp     RIA_SPIN              ; tail-call

; ------------------------------------------------------------
; ria_push_string
;   Evaluate the next BASIC expression as a string and push its
;   bytes onto RIA_XSTACK in reverse order. Trailing 0 comes
;   from short-stacking past the bottom. An empty string pushes
;   nothing: the OS judges the name. Type mismatch on a number.
;   Its temporary stays: the caller frees it (string.s fr_late)
;   after its OS call. Trashes A/X/Y.
; ------------------------------------------------------------
ria_push_string:
        jsr     FRMSTK                 ; A=length, INDEX=ptr to bytes
; ria_push_name — the same for a string already evaluated: A = length,
; INDEX = its bytes (a 64 KB address). Both its pages are looked up
; before the first push (string.s str_map): a lookup between the pushes
; and the OS call could miss, and the pager's own calls use the XSTACK.
; ria_push_ram — the same for A bytes at INDEX in plain RAM (a borrowed
; frame, file.s FILES, KILL and NAME): no lookup, no pin.
ria_push_name:
        tay
        beq     rp_rts
        jsr     str_map
        jsr     rp_loop
        jmp     str_unpin
ria_push_ram:
        tay
        beq     rp_rts
        jsr     str_ram
rp_loop:
        dey
        jsr     str_byte
        sta     RIA_XSTACK
        tya
        bne     rp_loop
rp_rts: rts

; ------------------------------------------------------------
; ria_caps_set — set the line editor's RIA_ATTR_RLN_CAPS to X:
; 0 takes letters as typed, 1 makes them upper case.
; ------------------------------------------------------------
ria_caps_set:
        lda #RIA_ATTR_RLN_CAPS
; ria_attr_set — set RIA attribute A to X (0-255).
ria_attr_set:
        stx RIA_XSTACK            ; the upper bytes short-stack to 0
        sta RIA_A
        lda #RIA_OP_ATTR_SET
        bra o6_call
