; The sound's places in XRAM, shared by the dialects (defines.s) and the
; instruments' asset (gm.s). Provisional, as the page says (basic-g.rst
; Sound): the final map comes once everything is built.
;
; XR_OPL: the OPL2's 256 registers, mapped at a page start (xreg
; $0:1:01, ria.rst), so a register's address is its number.
; XR_INS: the instruments as INSTRUMENT changes them, the working copy.
; XR_GM: the standard instruments, as ROM:dialect-gm reads them (its load
; address); INSTRUMENT n alone copies from here.
; Each copy is GM_SIZE bytes: 128 instruments of GM_INS bytes, the
; modulator's 20, 40, 60, 80 and E0 registers, the carrier's, then C0;
; then the drums, B as an instrument and S, M, C and H of GM_OP bytes,
; one operator's five.
XR_OPL              := $9700
XR_INS              := $AE00
XR_GM               := $B400
GM_INS              := 11
GM_OP               := 5
GM_SIZE             := 128 * GM_INS + GM_INS + 4 * GM_OP
.assert <XR_OPL = 0, error, "XR_OPL: the OPL2 at a page start"
.assert XR_INS + GM_SIZE <= XR_GM, error, "XR_INS: the working copy runs into the standard one"
