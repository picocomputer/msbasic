; The system area: what the boot ROM, the loader and every dialect image
; share. The one fixed address is the loader's entry, SYS_LOAD, a JMP in
; the last 3 bytes of RAM. The loader's code sits directly below it, from
; SYS_LOADER up; a dialect image, with all of its buffers, ends at or
; below SYS_LOADER. RAM ends at $FEFF.
;
;   SYS_LOADER-$FEFC  loader code (src/loader.s), installed by the boot ROM
;   $FEFD-$FEFF       JMP to the loader: SYS_LOAD
;
; SYS_LOADER is where the loader starts, so it moves down when the loader
; grows. Every image is linked against it (tools/link_dialect.py reads it
; from the image's objects), so a custom dialect must be rebuilt when it
; changes. loader.s checks that the loader ends exactly at SYS_LOAD.

SYS_LOAD        = $FEFD
SYS_LOADER      = $FDE3

; Calling SYS_LOAD: A = why the dialect is started (SYS_MODE_*), X = the
; open program file's fd for SYS_MODE_LOAD and SYS_MODE_RUN, Y = the zero
; page address of a pointer to the dialect's label, a NUL-terminated
; string of 1 to SYS_LABEL_MAX characters, such as "4S". The loader opens
; ROM:dialect-<label>.bin, reads the image to the address in its first 2
; bytes and jumps there with A and X as they were given. It returns, with
; C=1, only when the asset can't be opened or its header is bad, before
; anything is overwritten. A failure after that prints "?" and exits.
SYS_LABEL_MAX   = 15

SYS_MODE_BOOT   = 0                 ; started by the boot ROM: read argv
SYS_MODE_NEW    = 1                 ; NEW DIALECT: start empty
SYS_MODE_LOAD   = 2                 ; continue LOAD from the fd in X
SYS_MODE_RUN    = 3                 ; continue LOAD from the fd in X, then RUN
