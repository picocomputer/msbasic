; The dialect's buffers, at the top of its image, up to the loader at
; SYS_LOADER (system.inc). BUFFERS is the last segment of the image and
; holds no data, so it takes no room in the asset: the loader stops
; reading where the code ends. (KBUF, a typed line crunched, lies over
; the start-up code instead: see header.s.)

.segment "BUFFERS"

LFTAB:  .res    16                      ; per file number, its OS fd (file.s)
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
