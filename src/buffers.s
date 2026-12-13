; The dialect's buffers, at the top of its image, up to the loader at
; SYS_LOADER (system.inc). BUFFERS is the last segment of the image and
; holds no data, so it takes no room in the asset: the loader stops
; reading where the code ends. (KBUF, a typed line crunched, lies over
; the start-up code instead: see header.s.)

.segment "BUFFERS"

; num_u — the number union (zeropage.s, "Unions in BUFFERS"): FIN's
; digits fin_b (float.s), numout's big number in its first NO_BIG bytes
; (numout.s), the maths functions' numbers g_sv to M_B (mathfn.s), and
; PRINT USING's number above NO_BIG (using.s).
NUM_U_LEN = .max(BIGLEN, .max(MATH_LEN, PU_END))
num_u:  .res    NUM_U_LEN
.assert NUM_U_LEN = BIGLEN, warning, "num_u: something is now longer than fin_b"
.assert PU_END - NO_BIG <= NUM_U_LEN - NO_BIG, error, "num_u: PRINT USING's number"
.assert pu_sign >= fin_b + NO_BIG, error, "num_u: PRINT USING's number over numout's"

LFTAB:  .res    15                      ; per file number 1 to 15, its OS fd
                                        ; (file.s f_fd, F_MAX)
FOUTBUF:                                ; a number's text (numout.s): PRINT's,
.if DOUBLES                             ; STR$'s and LIST's; in the D builds
        .res    52                      ; LIST's single of 8 or 9 digits is
.else                                   ; plain (.000...00123456789!)
        .res    17
.endif
INBUF1: .res    1                       ; the "," INPUT puts before a reply
INBUF:  .res    256                     ; a line from the console or a file

.assert INBUF + 256 <= SYS_LOADER, error, "the image runs into the loader"

; tools/link_dialect.py reads this to link the image to end here.
.export SYS_LOADER
