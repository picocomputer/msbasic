; The system area: what the boot code, the loader and every dialect
; share. The one fixed address is the loader's entry, SYS_LOAD, a JMP in
; the last 3 bytes of RAM. The loader's code sits directly below it; a
; dialect, with all of its buffers, ends where the loader starts. RAM ends
; at $FEFF.
;
;   LOADER.start-$FEFC  the loader (src/loader.asm)
;   $FEFD-$FEFF         JMP to the loader: SYS_LOAD
;
; BASIC's own dialects are placed by the loader's labels (msbasic.asm). A
; dialect that is built by itself, and started with -d<label>, has no
; labels of the loader: it calls SYS_LOAD at $FEFD and ends at $FE37 or
; below. loader.asm checks that both still hold.

; Calling SYS_LOAD: push the dialect's label, such as "4", onto the
; XSTACK, its last character first; A = the mode (SYS_MODE_*), X = the
; open program file's fd for SYS_MODE_LOAD and SYS_MODE_RUN (any byte for
; the others), Y = the terminal's cursor row, from 0, for CSRLIN (0 from
; the boot code); then JSR SYS_LOAD. The loader opens ROM:dialect-<label>.
;
; SYS_MODE_TRIAL only tries the open: the loader closes the asset again and
; returns, C=0 when it opened, C=1 when not. A dialect switch tries first,
; and closes its own files only once the trial has worked.
;
; SYS_MODE_ASSET reads an asset as a real load does, to the address in its
; first 2 bytes, but leaves the reset vector alone and returns: C=0 when
; it was read, C=1 when it did not open, with RIA_ERRNO saying why. Y is
; kept. A dialect's SCREEN reads a mode's drawing code so (src/gfx.asm),
; from ROM:dialect-<label><letter>.
;
; SYS_MODE_XRAM is an asset load into XRAM: the first 2 bytes are an XRAM
; address, and the rest is read there in one READ_XRAM, with no copy
; through RAM. It returns as SYS_MODE_ASSET does. The sound reads its
; instruments so, from ROM:dialect-gm (src/gm.asm). These three are the
; only calls that return.
;
; Any other mode is a real load: the loader reads the asset's first 2
; bytes, the load address, into the reset vector ($FFFC), reads the image
; to it and jumps there, as a reset would, with A = the mode, X = the
; fd and Y = the row. A real load that fails, at the open or at a read,
; prints "?" and exits with code 1, as does an asset load that fails at a
; read once the asset is open (an asset from the ROM is trusted). The
; loader uses no zero page.

; dialect: the dialect that is in memory, 5 or 4; 0 while there is none.
; The boot code clears it. Whoever starts a dialect stores its number
; before the load, so it is true from the dialect's first instruction: the
; boot code, and a dialect that switches (dialect.asm). Only a debugger
; reads it (msbasic.asm, loaded=). It is a byte of the pager's tables that
; no frame uses (ram.asm FR2PG).
.in SENTINEL
dialect:        .bss 1
.end

SYS_LABEL_MAX   = 15                ; the longest label a dialect line names

SYS_MODE_BOOT   = 0                 ; started by the boot code: read argv
SYS_MODE_NEW    = 1                 ; NEW DIALECT: start empty
SYS_MODE_LOAD   = 2                 ; continue LOAD from the fd in X
SYS_MODE_RUN    = 3                 ; continue LOAD from the fd in X, then RUN
SYS_MODE_TRIAL  = 4                 ; only try to open it
SYS_MODE_ASSET  = $80               ; read it and return (bit 7: loader.asm)
SYS_MODE_XRAM   = $C0               ; the same into XRAM (bit 6: loader.asm)
