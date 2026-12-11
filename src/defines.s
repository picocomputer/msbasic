; --- linker config imports and validation ---
.import __TXTTAB_START__

; --- dialect build switches (CMake passes them; see CMakeLists.txt) ---
; DIALECT 4: Altair Disk BASIC 4.x behaviour. DIALECT 5: BASIC-80 5.0
; behaviour with GW-BASIC features. DOUBLES 1 adds double precision.
.ifndef DIALECT
DIALECT = 4
.endif
.ifndef DOUBLES
DOUBLES = 0
.endif
.assert DIALECT = 4 || DIALECT = 5, error, "DIALECT must be 4 or 5"
.assert DOUBLES = 0 || DOUBLES = 1, error, "DOUBLES must be 0 or 1"
.import __LFTAB_START__, __LFTAB_SIZE__
.assert __LFTAB_SIZE__ <= 256, error, "LFTAB size must fit in X (<=256)"
.import __FOUTBUF_START__, __FOUTBUF_SIZE__
.assert __FOUTBUF_SIZE__ = $11, error, "FOUTBUF size must be 17 bytes"
.import __INBUF1_START__, __INBUF1_SIZE__
.assert __INBUF1_SIZE__ = 1, error, "INBUF1 must be 1 byte"
.import __INBUF_START__, __INBUF_SIZE__
.assert __INBUF_SIZE__ = $100, error, "INBUF size must be a full page"
.assert (__INBUF_START__ & $FF) = 0, error, "INBUF must be page-aligned"
.assert __INBUF1_START__ + 1 = __INBUF_START__, error, "INBUF1 must be immediately before INBUF"

; --- 6502 STACK ---
; The stack start can not be changed
STACK               := $0100
; The top can be reserved
STACK_TOP           := $FF
; Headroom CHKMEM keeps above each operation's 2*N reservation so
; the deepest non-re-gated sub-tree fits before the next gate fires.
; Audited deepest chain: FRMEVL -> ^ -> LOG -> POLYNOMIAL_ODD ->
; SERMAIN -> FMULT -> LOAD_ARG_FROM_YA, 24 bytes from gate; FRMEVL's
; 2*N=2 covers the first two, so S>=22 suffices. Plus a handful for
; when we forget to check this with a future change.
SPACE_FOR_GOSUB     := $20

; CR/LF are universal ASCII
CR                  := 13
LF                  := 10

; A line number in a program line, where one follows GOTO, GOSUB, THEN
; and the like, is kept as this byte and the number's 2 bytes, low byte
; first (GW-BASIC's LINCON, GWMAIN.ASM 1243-1290). The 2 bytes can be
; anything, 0, ":" and '"' too, so whatever walks the text steps over
; all 3. The main loop drops the byte from a typed line, so it is found
; nowhere else in a program.
LINCON              := $0E

; Floating point and var size in bytes. A number is 4 bytes: an
; exponent byte and a 24-bit mantissa whose top bit holds the sign
; when stored (Microsoft's 6-digit format, upstream CONFIG_SMALL).
BYTES_FP            := 4
BYTES_PER_VARIABLE  := BYTES_FP + 2

; String temporaries: the descriptors a formula holds while it runs.
; A function that ignores its string argument, such as POS("A"), never
; frees its temporary, in the 6502 source (POS, misc2.s) and in GW-BASIC
; (POS, GIOSCN.ASM 276-280; only STKINI and END reset TEMPPT, BIMISC.ASM
; 292 and 585), so a loop of them ends in String formula too complex
; once they are all used. Dialect 4: 3, as the Microsoft 6502 source
; (TEMPST .res 9); dialect 5: 10, as GW-BASIC (NUMTMP=10, OEM.H 307).
.if DIALECT = 5
NUMTMP              := 10
.else
NUMTMP              := 3
.endif
