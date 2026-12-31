; Picocomputer BASIC: where everything is in memory, and when.
; sources.asm, at the end, lists the source files and the ROM's assets.

.segment LOADER, end=$FF00                      ; the loader: always there

.overlay boot, with=LOADER                      ; picks a dialect, which replaces it
.segment BOOT, end=LOADER.start
.end

.for d in (5, 4)
.overlay dialect{d}, loaded=(dialect, d)
DIALECT = d

; ---- from $0000 up. The stack is at $0100.
.segment ZEROPAGE, at=$0000, max=$E7, bss       ; the variables
.region  zpcode,   at=$E7,   max=$0100          ; CHRGET
.segment LINEBUFS, at=$0200, size=$0200, bss    ; the line buffers
.segment PAGETAB1, at=$0400, size=$0104, bss    ; the pager's tables; variables fill
.segment GAPBSS,   at=$0504, size=$0005, bss    ;   the entries that no frame uses
.segment PAGETAB2, at=$0509, size=$0077, bss
.segment LOWBSS,   at=$0580, size=$0080, bss
.segment PAGETAB3, at=$0600, size=$0300, bss
.region  frames,   at=$0900, end=main.start     ; the pager's frames; what follows
                                                ;   borrows them while it is loaded
.region  main, end=LOADER.start, holds=(HEADER, VECTORS, CODE, EXTRA, KEYWORDS, BUFFERS)
.segment BUFFERS, bss

; ---- in zero page
.overlay chrget, in=zpcode                      ; start-up copies it there
.segment CHRCODE
.end

; ---- under the interpreter: the start-up code, and later the sound's
.overlay startup, in=frames, end=main.start, with=main   ; runs once
.segment INIT
.segment INITFD
.end

.overlay sound, in=frames, end=main.start, loaded=snd_in ; the first PLAY reads it
.segment SSZ
.segment SVZ, bss
.end

; ---- under the sound: the cold statements, a group at a time, in the
; whole pages that the largest of them needs
GROUPS = ((sound.start & $FF00) - max(groupA.size, groupB.size, groupC.size, groupD.size, groupE.size)) & $FF00
.for n, g in enumerate("ABCDE", 1)
.overlay group{g}, in=frames, at=GROUPS, public=(), loaded=(ov_on, n)
.segment OV
.end
.end

; ---- at the bottom of the frames: a graphics mode, after any mode's variables
.overlay gvars, in=frames, loaded=g_mode        ; there while any mode is
.segment GVARS, size=GS_VARS, bss
.end
.for n, m in enumerate("ABCDEFGHIJKL", 1)
.overlay mode{m}, in=frames, after=gvars, loaded=(g_mode, n)   ; SCREEN reads one
MODE = n
.segment DRAW
.segment GW, bss
.end
.end

; ---- in extended RAM: BASIC's tables, and the groups' bytes after them
.overlay tables, in=XR_TAB
.segment XMSG
.segment XERR
.segment FPX
.segment XOV
.end

.end
.end

; ---- in extended RAM, for both dialects: the standard instruments
.overlay instruments, in=XR_GM                  ; the sound reads them when it starts
.segment GM
.end

.include "sources.asm"
