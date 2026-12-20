; The sound's places in XRAM, shared by the dialects (defines.s) and the
; instruments' asset (gm.s).
;
; XR_OPL: the OPL2's 256 registers, mapped at a page start (xreg
; $0:1:01, ria.rst), so a register's address is its number.
; XR_MQ: the music's queues, channel n's at the page XR_MQ + n x 256:
; 32 entries of 8 bytes (snd.s sn_qput). The drums' queue follows as a
; tenth, 32 entries of 16 bytes in two pages: an entry's first 8 bytes
; at XR_MQ + 9 pages, its last 8 at the same place a page on. Then the
; effects' (SFX) the same, effect channel n's at XR_MQ + 11 + n pages and
; their drums' at XR_MQ + 20 and 21: 22 pages in all.
; XR_INS: the instruments as INSTRUMENT changes them, the working copy.
; XR_GM: the standard instruments, as ROM:dialect-gm reads them (its load
; address); INSTRUMENT n alone copies from here.
; Each copy is GM_SIZE bytes: 128 instruments of GM_INS bytes, the
; modulator's 20, 40, 60, 80 and E0 registers, the carrier's, then C0;
; then the drums, B as an instrument and S, M, C and H of GM_OP bytes,
; one operator's five. XR_DRM: the page of the working copy's drums.
XR_OPL              := $9700
XR_MQ               := $9800
XR_INS              := $AE00
XR_GM               := $B400
GM_INS              := 11
GM_OP               := 5
GM_SIZE             := 128 * GM_INS + GM_INS + 4 * GM_OP
XR_DRM              := (XR_INS + 128 * GM_INS) & $FF00
; XR_SV: PLAY's settings as they were before the statement, for a
; Ctrl-C to put back (snd.s ps_strs, sn_brk): the tempo and ON PLAY's
; arm in the 3 bytes below it, then SV_N bytes, in one page.
XR_SV               := $B9A4
.assert XR_GM + GM_SIZE <= XR_SV - 3, error, "XR_SV: after the standard instruments"
.assert <XR_OPL = 0, error, "XR_OPL: the OPL2 at a page start"
.assert <XR_MQ = 0 .and XR_OPL + 256 <= XR_MQ .and XR_MQ + 22 * 256 <= XR_INS, error, "XR_MQ: the music's and the effects' queues, a page each, the drums' two"
.assert XR_INS + GM_SIZE + GM_INS - GM_OP <= XR_DRM + 256, error, "XR_DRM: the drums (and 6 bytes past H) in one page"
.assert XR_INS + GM_SIZE <= XR_GM, error, "XR_INS: the working copy runs into the standard one"
