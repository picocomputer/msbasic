; System page: fixed addresses shared by the boot ROM, the loader and every
; dialect image. Nothing here may move without rebuilding every dialect,
; including custom ones, so keep it small and stable.
;
;   $FC80-$FDBF  loader code (src/loader.s), installed by the boot ROM
;   $FDC0-$FDDD  hand-off block, read by a dialect when it starts
;   $FDDE-$FDFF  dialect-owned buffers (LFTAB, FOUTBUF, INBUF1)
;   $FE00-$FEFF  INBUF, the line input buffer
;
; A dialect image loads below $FC80 and must end at or before it.

SYS_PAGE        = $FC80

; Loader entry points. Both take A/X = pointer to a dialect label, a
; NUL-terminated string of at most SYS_LABEL_MAX characters, such as "4S".
; SYS_LOAD opens ROM:dialect-<label>.bin and starts it. It returns with
; C=1 only when the image could not be opened or its header is bad, before
; anything is overwritten. A failure after that prints "?" and exits.
; SYS_PROBE returns C=0 when the asset opens, C=1 when it does not, and
; changes nothing.
SYS_LOAD        = SYS_PAGE + 0
SYS_PROBE       = SYS_PAGE + 3

SYS_IMAGE_TOP   = SYS_PAGE          ; an image must end at or below this

; Hand-off block.
SYS_MODE        = $FDC0             ; why the dialect was started
SYS_FD          = $FDC1             ; program file fd for the LOAD modes
SYS_LABEL       = $FDC2             ; label of the running dialect, upper case
SYS_LABEL_MAX   = 15                ; + NUL = 16 bytes, $FDC2-$FDD1

SYS_MODE_BOOT   = 0                 ; started by the boot ROM: read argv
SYS_MODE_NEW    = 1                 ; NEW DIALECT: start empty
SYS_MODE_LOAD   = 2                 ; continue LOAD from SYS_FD
SYS_MODE_RUN    = 3                 ; continue LOAD from SYS_FD, then RUN
