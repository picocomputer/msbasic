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
; CACHE_FRAMES: the most RAM frames the pager may use (paging.s); 0 is
; all the free RAM. A small number is for testing the paging under
; pressure. At least 4: three may be pinned, and one must be free.
.ifndef CACHE_FRAMES
CACHE_FRAMES = 0
.endif
.assert CACHE_FRAMES = 0 .or CACHE_FRAMES >= 4, error, "CACHE_FRAMES: 0, or at least 4"
; PAGER_TEST 1 adds the statement PGT, which drives the pager for the
; cases in tests/pager (src/pgtest.s). A test build only.
.ifndef PAGER_TEST
PAGER_TEST = 0
.endif

; --- 6502 STACK ---
; The stack start can not be changed
STACK               := $0100
; The top can be reserved
STACK_TOP           := $FF
; Headroom CHKMEM keeps above each operation's 2*N reservation so
; the deepest non-re-gated sub-tree fits before the next gate fires.
; Audited deepest chain: FRMEVL -> ^ -> LOG -> POLYNOMIAL_ODD ->
; SERMAIN -> FMULT -> LOAD_ARG_FROM_YA, 24 bytes from gate; FRMEVL's
; 2*N=2 covers the first two, so S>=22 suffices. The maths functions'
; g_ layer (mathfn.s) keeps that depth: LOGX -> g_polyodd -> g_sermain
; -> g_lda, which jumps to LOAD_ARG_FROM_YA; in the D builds a double's
; dload_arg -> dload pushes one byte more (25). Plus a handful for
; when we forget to check this with a future change.
SPACE_FOR_GOSUB     := $20

; A FOR frame on the stack (flow1.s), as STACK+FR_x,X with X the stack
; pointer below it; the FOR token is at STACK+1,X. Dialect 5 keeps where
; the NEXT that matches the FOR is (GW-BASIC's FOR entry: the text
; pointer of the NEXT, NEXT86.ASM 16-30), so only that NEXT runs it.
FR_VAR              := 2                ; the variable's address, low first
FR_STEP             := 4                ; STEP, unpacked
FR_SIGN             := 4 + BYTES_FP     ; its sign: 1, $FF, or 0 (dialect
                                        ; 5: 2, so STEP 0 never ends)
FR_LIMIT            := 5 + BYTES_FP     ; TO, packed
FR_LINE             := 5 + 2*BYTES_FP   ; the FOR's line, low first
FR_TEXT             := 7 + 2*BYTES_FP   ; the FOR statement's end, high first
.if DIALECT = 5
FR_NEXT             := 9 + 2*BYTES_FP   ; the NEXT's place, low first
BYTES_PER_FRAME     := 10 + 2*BYTES_FP
.else
BYTES_PER_FRAME     := 8 + 2*BYTES_FP
.endif
; A WHILE frame (flow1.s), both dialects: GW-BASIC's (FIVEO.ASM 47-55), the
; condition's place on top (WHILE pushes it as it puts TXTPTR back), as
; STACK+WH_x,X with the WHILE token at STACK+1,X. A place is TXTPTR as
; the CHRGET after the token leaves it. Every stack walker passes WHILE
; frames and stops at a GOSUB one, as GW-BASIC's FNDFOR (GTFORPNT,
; memory.s; FOR's own-frame search and wh_find, flow1.s).
WH_COND             := 2                ; the condition's place, low first
WH_WEND             := 4                ; the WEND's place, low first
WH_LINE             := 6                ; the WHILE's line, low first
WH_FRAME            := 7

; Event trapping (events.s): an event's state bits, GW-BASIC's (T_ON,
; T_STOP, T_REQ, BIMISC.ASM 344-350); the events, each an index into
; the table (EV_N of them); and the token of a GOSUB frame an event's
; trap made, EV_FRAME plus the index. It is no FOR, WHILE or GOSUB token
; (each $80 up), so every stack walker stops at it as at a GOSUB frame.
; Nor is it what a walk past the stack's top reads, the byte at $0200
; (INBUF1, ram.s): 0, INPUT's ",", or argv's first offset, an even number.
EV_ON               := $01
EV_STOP             := $02
EV_REQ              := $04
EV_TIMER            := 0
EV_N                := 1
EV_FRAME            := $01

; out_fd while PRINT # or WRITE # writes into a random file's record
; buffer (file.s), not an OS file descriptor.
RB_FD               := $FF

; FIN's modes (X on entry, kept in fin_mode, float.s): where the number
; is read decides the few things that differ.
FM_VAL              := $80  ; VAL: a tab or line feed before the number
                            ; is a blank too, and a number ended by byte
                            ; 28, 29 or 31 is 0
FM_ODD              := $40  ; for an integer variable: a single is rounded
                            ; to odd, so the variable's own rounding then
                            ; works on what was typed (rounding once)
.if DOUBLES
FM_DBL              := $10  ; a number with no "!" is a double (VAL, and
                            ; a double variable's READ and INPUT), as
                            ; GW-BASIC's FIN reads them
FM_SNG              := $08  ; for a single variable: a single, whatever
                            ; was typed, so it is rounded once
.else
FM_DBL              := 0
FM_SNG              := 0
.endif

; CR/LF are universal ASCII
CR                  := 13
LF                  := 10

; Numbers in a program line are kept in binary, as GW-BASIC keeps them
; (GW-BASIC's KRUNCH and its codes, GWMAIN.ASM 1243-1350, 1728-1746): a
; code byte, then the number's bytes, low byte first. A line number
; where one follows GOTO, GOSUB, THEN and the like is LINCON and 2 bytes
; (0 to 65529); a constant is an integer (0 to 9 a code alone, 10 to 255
; INT1CON and a byte, 256 to 32767 INTCON and 2 bytes), a single (SNGCON
; and its 4 bytes, packed as a variable holds it), or &H or &O (HEXCON
; or OCTCON and 2 bytes). The bytes after a code can be anything, 0, ":"
; and '"' too, so whatever walks the text steps over them (cn_skip,
; program.s). The cruncher turns every other byte below 32 into a space,
; as GW-BASIC's does (NOTRS5), so a code byte
; is found nowhere else in a program, outside strings and remarks.
; A LINCON that a jump has used becomes PTRCON and 2 bytes in place
; (GW-BASIC's PTRCON, GWMAIN.ASM 1732; misc1.s lc_put): the 64 KB
; address of the byte before its line, so the next jump needs no search.
; Before the text moves or its numbers change, every PTRCON goes back to
; LINCON (program.s ptr_off). LIST shows the line's number.
OCTCON              := $0B
HEXCON              := $0C
PTRCON              := $0D
LINCON              := $0E
INT1CON             := $0F
DIGCON              := $11      ; $11 to $1A: 0 to 9
INTCON              := $1C
SNGCON              := $1D
DBLCON              := $1F      ; the D builds: a double, its 8 bytes
.if DIALECT = 5
; Dialect 5: every name in a line (a variable, an array, an FN name) is
; NAMPFX, then its bucket byte, then its characters as typed, upper case
; (decisions "Hash stored in the program text", "Names in program text:
; prefix, bucket, name"): `10 A=1` holds $10, 1, "A", the = token, $12.
; The bucket byte's bits 0-4 are the name's bucket in the variable table
; (var.s): the sum of its characters, suffix left out, AND $1F; bits 5-7
; are spare, written 0, and every reader masks them off. Only the
; cruncher (program.s) works a bucket out; nothing does while a program
; runs. The byte may be anything from 0 to $1F, so whatever walks the
; text steps over it: NAMPFX lies between OCTCON and CON_LAST, and its
; cn_size is 1 (program.s cn_skip). NAMPFX is above LINCON (flow2.s's
; IF clause counts on it) and is no line end, colon or quote.
NAMPFX              := $10
NAMLEN              := 40       ; a name's most characters (GW-BASIC's)
.endif
.if DOUBLES
CON_LAST            := DBLCON   ; the last code
.else
CON_LAST            := SNGCON
.endif

; Floating point and var size in bytes. A number is 4 bytes: an
; exponent byte and a 24-bit mantissa whose top bit holds the sign
; when stored (Microsoft's 6-digit format, upstream CONFIG_SMALL).
; The D builds add doubles, 8 bytes: the same exponent byte and a 56-bit
; mantissa (GW-BASIC's double, 16 digits), laid out the same way, so a
; double's first 4 bytes are the single it starts with. Unpacked in FAC
; and ARG, the 4 bytes more follow FAC+3 and ARG+3 (ram.s).
BYTES_FP            := 4
BYTES_DBL           := 8
.if DOUBLES
BYTES_VAL           := BYTES_DBL    ; the most a value takes
.else
BYTES_VAL           := BYTES_FP
.endif
.if DIALECT = 4
BYTES_PER_VARIABLE  := 8            ; a simple variable: its name, its
                                    ; value and 2 spare bytes; a double's
                                    ; is 16 (2 + 8 + 6), on a multiple of
                                    ; 16 (var.s), so none crosses a page
FN_ENTRY            := BYTES_VAL + 3 ; an FN parameter on the stack (misc2.s)
.else
FN_ENTRY            := BYTES_VAL + 4 ; an FN parameter on the stack (misc2.s):
                                    ; a link, the name's place, its key
VAR_HEADS           := 64           ; the 32 bucket heads at VARTAB (var.s)
.endif
.if DIALECT = 5
VAR_H               := VAR_HEADS    ; the bytes before the first simple
.else                               ; variable, from VARTAB
VAR_H               := 0
.endif

; The types. VALTYP holds an expression's: $FF a string, 0 a single,
; VT_DBL a double (the D builds), VT_INT an integer (decision "Integers
; stay integers in expressions"): its 16 bits in FAC_LAST-1 (high) and
; FAC_LAST, as AYINT leaves them. Only the formula evaluator's inside,
; FRMTYP and the places that take an integer see VT_INT: FRMEVL makes it
; a single (FRCFLT) before it returns (eval.s). PTRGET leaves a
; variable's type in VALTYP ($FF a string) and VALTYP+1: $80 an integer,
; VN_DBL a double, 0 a single. Dialect 4: a name's bytes show its type
; (var.s): an integer has bit 7 set in both, a string in the second, a
; double VN_DBL in the first. Dialect 5: an entry's key does (var.s).
VT_DBL              := $40
VT_INT              := $20
VN_DBL              := $20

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

; SP_LOCKS: how many string pages temporaries may lock at once (gc.s). A
; locked page takes no new string after its temporary, so the temporary
; dies with no slide; one made when every lock is taken is not locked,
; and its death may slide. Any number from 1 will do.
.ifndef SP_LOCKS
SP_LOCKS            = 4
.endif
