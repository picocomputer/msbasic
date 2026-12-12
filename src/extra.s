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
;   Trashes A/X/Y.
; ------------------------------------------------------------
ria_push_string:
        jsr     FRMEVL
        jsr     CHKSTR
        jsr     FREFAC                 ; A=length, INDEX=ptr to bytes
; ria_push_name — the same for a string already evaluated: A = length,
; INDEX = its bytes.
ria_push_name:
        tay
        beq     @rts
@push_loop:
        dey
        lda     (INDEX),y
        sta     RIA_XSTACK
        tya
        bne     @push_loop
@rts:   rts

; ------------------------------------------------------------
; LINPRTNS — like upstream LINPRT but skips the leading
; sign-position space FOUT normally emits. Used by LIST/SAVE
; (listings start at column 0) and the cold-boot banner. Same
; logic as LINPRT in float.s, but enters FOUT at FOUT1 with Y=0
; (the STR$-style entry that drops the sign char).
; ------------------------------------------------------------
LINPRTNS:
        sta     FAC+1
        stx     FAC+2
        ldx     #$90
        sec
        jsr     FLOAT2
        ldy     #$00
        jsr     FOUT1
        jmp     STROUT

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
