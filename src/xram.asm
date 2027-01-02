; What BASIC keeps in extended RAM, from $0000 up: the same in both
; dialects.
PIC_SIZE        = 38400
; The prompt's history (tabcomp.asm): HIST_N lines, a page each, the first
; character at the page's end and the rest down from it, to a 0.
HIST_N              = 32
; The instruments (gm.asm, snd.asm): 128 of GM_INS bytes, the modulator's 20,
; 40, 60, 80 and E0 registers, the carrier's, then C0; then the drums, B as
; an instrument and S, M, C and H of GM_OP bytes, one operator's five.
GM_INS               = 11
GM_OP                = 5
GM_SIZE              = 128 * GM_INS + GM_INS + 4 * GM_OP

; ---- the screen
.segment PICTURE, at=$0000, in=XRAM
XR_PIC:         uint8 * PIC_SIZE        ; $0000  the picture, in every mode

; ---- the programs' own: from here to XR_TAB, but for the history
XR_FREE:
.segment HISTORY, at=$A000, in=XRAM
XR_HIST:        uint8 * (HIST_N * 256)  ; $A000  the lines typed before, a page each

; ---- BASIC's tables
.region xr_tab, at=$C400, max=$DB00, in=XRAM    ; $C400  from a file: messages, numbers, overlays

; ---- the devices, all in one page for the tick (tick.asm)
.segment GAMEPADS, at=$DB00, in=XRAM
XR_GAMEPAD:     uint8 * (4 * 10)        ; $DB00  four gamepads
.segment KEYS, at=$DB40, in=XRAM        ; KEYBOARD(n) ORs a key's byte into the address
XR_KEYBOARD:    uint8 * 32              ; $DB40  a bit for each key
.segment TABLET, at=KEYS + sizeof(KEYS), in=XRAM
XR_TABLET:      uint8 * (4 + 8 * 4)     ; $DB60  the tablet, and its 8 contacts
.segment PALETTE, at=$DBAC, in=XRAM
XR_PAL:         uint16 * 16             ; $DBAC  16 colours
.segment PICCONFIG, at=PALETTE + sizeof(PALETTE), in=XRAM
XR_CFG:         uint8 * 14              ; $DBCC  the picture's mode 3 configuration

; ---- the pager
.segment PAGESLOTS, at=$DC00, in=XRAM
XR_SLOT:        uint8 * 256             ; $DC00  the slot of each page in basic.tmp

; ---- the sound, each at the start of a page (snd.asm)
.region xr_gm, at=$DD00, size=6 * 256, in=XRAM  ; $DD00  the standard instruments, from a file
.segment VOICES, at=xr_gm + sizeof(xr_gm), in=XRAM
XR_INS:         uint8 * (6 * 256)       ; $E300  the instruments as INSTRUMENT changes them
.segment QUEUES, at=VOICES + sizeof(VOICES), in=XRAM
XR_MQ:          uint8 * (22 * 256)      ; $E900  PLAY's queues: 9 channels, then 2 pages of
                                        ;        drums; then the same for SFX
.segment OPL2, at=QUEUES + sizeof(QUEUES), in=XRAM
XR_OPL:         uint8 * 256             ; $FF00  the OPL2's registers

XR_TAB          = xr_tab
XR_GM           = xr_gm
XR_SV           = XR_GM + $5A4          ; PLAY's settings, for a Ctrl-C to put back: in
                                        ; the room after the standard instruments
XR_DRM          = (XR_INS + 128 * GM_INS) & $FF00       ; the page with XR_INS's drums
.assert XR_GM + GM_SIZE <= XR_SV - 3, "XR_SV: after the standard instruments"
.assert XR_INS + GM_SIZE + GM_INS - GM_OP <= XR_DRM + 256, "XR_DRM: the drums (and 6 bytes past H) in one page"
.assert XR_CFG + 14 <= XR_GAMEPAD + 256, "the devices are all in one page"
.assert XR_KEYBOARD % 32 == 0, "XR_KEYBOARD: at a multiple of its size"
.assert XR_HIST % (HIST_N * 256) == 0, "XR_HIST: at a multiple of its size"
.assert XR_TAB % 256 == 0 and XR_GM % 256 == 0 and XR_OPL == $FF00, "the tables, the sound: at the start of a page"
