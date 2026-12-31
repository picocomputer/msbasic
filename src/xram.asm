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
.xram

; ---- the screen
XR_PIC:         .bss PIC_SIZE           ; $0000  the picture, in every mode

; ---- the programs' own: from here to XR_TAB, but for the history
XR_FREE:
        * = $A000
XR_HIST:        .bss HIST_N * 256       ; $A000  the lines typed before, a page each

; ---- BASIC's tables
        * = $C400
XR_TAB:         .bss max(dialect5.tables.size, dialect4.tables.size)
                                        ; $C400  from a file: messages, numbers, overlays

; ---- the devices, all in one page for the tick (tick.asm)
        * = $DB00
XR_GAMEPAD:     .bss 4 * 10             ; $DB00  four gamepads
        .align 32                       ; KEYBOARD(n) ORs a key's byte into the address
XR_KEYBOARD:    .bss 32                 ; $DB40  a bit for each key
XR_TABLET:      .bss 4 + 8 * 4          ; $DB60  the tablet, and its 8 contacts
        * = $DBAC
XR_PAL:         .bss 16 * 2             ; $DBAC  16 colours
XR_CFG:         .bss 14                 ; $DBCC  the picture's mode 3 configuration

; ---- the pager
        .align 256
XR_SLOT:        .bss 256                ; $DC00  the slot of each page in basic.tmp

; ---- the sound, each at the start of a page (snd.asm)
XR_GM:          .bss 6 * 256            ; $DD00  the standard instruments, from a file
XR_INS:         .bss 6 * 256            ; $E300  the instruments as INSTRUMENT changes them
XR_MQ:          .bss 22 * 256           ; $E900  PLAY's queues: 9 channels, then 2 pages of
                                        ;        drums; then the same for SFX
XR_OPL:         .bss 256                ; $FF00  the OPL2's registers
.end

XR_SV           = XR_GM + $5A4          ; PLAY's settings, for a Ctrl-C to put back: in
                                        ; the room after the standard instruments
XR_DRM          = (XR_INS + 128 * GM_INS) & $FF00       ; the page with XR_INS's drums
.assert XR_GM + GM_SIZE <= XR_SV - 3, "XR_SV: after the standard instruments"
.assert XR_INS + GM_SIZE + GM_INS - GM_OP <= XR_DRM + 256, "XR_DRM: the drums (and 6 bytes past H) in one page"
.assert XR_CFG + 14 <= XR_GAMEPAD + 256, "the devices are all in one page"
.assert XR_HIST % (HIST_N * 256) == 0, "XR_HIST: at a multiple of its size"
.assert XR_TAB % 256 == 0 and XR_GM % 256 == 0 and XR_OPL == $FF00, "the tables, the sound: at the start of a page"
