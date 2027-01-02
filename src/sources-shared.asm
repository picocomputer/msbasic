; Picocomputer BASIC: the sources that are in it once, and their assets
; (msbasic.asm). Each dialect's own are in sources-dialect.asm.
; An .inc file is shared: it is assembled in more than one place, or holds
; constants.
.include "rp6asm.inc"
.include "fcntl.inc"
.include "system.inc"

; An asset that the loader reads to the address in its first two bytes.
.macro loads name, what
.asset f"dialect-{name}"
        .word   what
        .byte   bytes(what)
.end
.end

; What the banner says: a release has its number here, any other build
; the time it was made.
import time as clock
.weak
BASIC_VERSION = clock.strftime("%b %d %Y %H:%M:%S %Z")
.end

; The loader, and the boot code, which starts a dialect with it.
.include "loader.asm"
.include "boot.asm"

; The standard instruments, in extended RAM (xram.asm is in msbasic.asm,
; at its place in memory).
.include "gm.asm"
        loads "gm", instruments
