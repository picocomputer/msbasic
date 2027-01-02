.segment EXTRA

;---------------------------------------------
; ria_zxstack — empty the XSTACK: operation 0, which needs no wait.
.macro ria_zxstack
        stz     RIA_OP
.end

; ria_set_attr — set RIA attribute A to X (0-255).
ria_set_attr:
        stx     RIA_XSTACK            ; the upper bytes short-stack to 0
        ldx     #ria_attr_set.op
        .byte   $2C                   ; BIT abs: skips the LDX
; ria_get_attr — A, X and RIA_SREG = RIA attribute A.
ria_get_attr:
        ldx     #ria_attr_get.op
        .byte   $2C                   ; BIT abs: skips the LDX
; ------------------------------------------------------------
; ria_close
;   In:  A = kernel fd.
;   Out: A/X = SPIN return (X<0 on failure).
;   tty:/con: are no-ops in the OS so closing them is harmless.
; ------------------------------------------------------------
ria_close:
        ldx     #close_file.op
; ria_callx — the RIA operation X, with RIA_A = A. Out: as ria_call.
ria_callx:
        sta     RIA_A
        txa
; ria_call — start the RIA operation A and wait for it. Out: RIA_SPIN's
;   A and X; RIA_SPIN ends with LDX, so N and Z are X's (the high byte):
;   callers' BMI after it test that. Y kept.
ria_call:
        sta     RIA_OP
        jmp     RIA_SPIN              ; tail-call

; ------------------------------------------------------------
; ria_push_name — push A bytes at INDEX (a 64 KB address, a string's
; text) onto RIA_XSTACK in reverse order. The trailing 0 comes from
; short-stacking past the bottom. None pushes nothing: the OS judges the
; name. Both its pages are looked up before the first push (string.asm
; str_map): a lookup between the pushes and the RIA operation could miss, and
; the pager's own calls use the XSTACK.
; A, X and Y changed. rp_loop — push Y bytes (not 0) that str_map or
; str_ram set up: the directory statements (file.asm) come here for text
; in plain RAM.
; ------------------------------------------------------------
ria_push_name:
        tay
        beq     rp_rts
        jsr     str_map
        jsr     rp_loop
        jmp     str_unpin
rp_loop:
        dey
        jsr     str_byte
        sta     RIA_XSTACK
        tya
        bne     rp_loop
rp_rts: rts
