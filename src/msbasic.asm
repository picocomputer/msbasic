; Picocomputer BASIC: where everything is in memory, and when.
; sources-shared.asm lists the source files that are in BASIC once, and
; sources-dialect.asm those of each dialect, with the ROM's assets.

.segment LOADER, type=rom, end=$FF00            ; the loader: always there

.overlay boot, type=rom                         ; picks a dialect, which replaces it
.segment BOOT, end=LOADER.start
.end

; ---- extended RAM, the same in both dialects
.include "xram.asm"

; ---- in it: the standard instruments
.overlay instruments, in=xr_gm                  ; the sound reads them when it starts
.segment GM
.end

.include "sources-shared.asm"

.for d in (5, 4)
.overlay dialect{d}, loaded=dialect, is=d
DIALECT = d

; ---- $0000 to $08FF: the variables, the line buffers, the pager's tables;
; and the cold variables at the top of the interpreter (BUFFERS, bss)
.include "ram.asm"

; ---- at the end of zero page. The stack is at $0100.
.region  zpcode, at=$E7, max=$0100              ; CHRGET
.overlay chrget, in=zpcode                      ; start-up copies it there
.segment CHRCODE
.end

; ---- from $0900 up to the interpreter: the pager's frames. What follows
; borrows them while it is loaded.
.region  frames, at=$0900, end=main.start

; ---- at the bottom of the frames: a graphics mode, after any mode's variables
.overlay gvars, in=frames, loaded=g_mode        ; there while any mode is
.segment GVARS, type=bss
.end
.for n in range(1, 13)
.overlay mode{n}, in=frames, after=gvars, loaded=g_mode, is=n   ; SCREEN n reads it
.segment DRAW
.segment MODEVARS, type=bss
.end overlay mode{n}
.end for n

; ---- under the sound: the cold statements, a group at a time, in the
; whole pages that the largest of them needs
.region  groups, in=frames, end=sound.start, align=256
ov_groups = ("chaining", "program", "renumber", "disk", "directory")
.for n, g in enumerate(ov_groups, 1)
.overlay {g}, in=groups, public=(), loaded=ov_on, is=n
.segment OV
.end overlay {g}
.end for n, g

; ---- under the interpreter: the sound, once the start-up code has run
.overlay sound, in=frames, end=main.start, loaded=snd_in ; the first PLAY, SFX or INSTRUMENT reads it
.segment SOUNDCODE
.segment SOUNDVARS, type=bss
.end
.overlay startup, in=frames, end=main.start, with=main   ; runs once
.segment INIT
.segment INITPARTS
.end

; ---- up to the loader: the interpreter
.region  main, end=LOADER.start, holds=(HEADER, VECTORS, CODE, EXTRA, KEYWORDS, BUFFERS)

; ---- in extended RAM: BASIC's tables, and the groups' bytes after them
.overlay tables, in=xr_tab, loaded=dialect, is=d
.segment XMSG
.segment XERR
.segment MATHTABLES
.segment GROUPBYTES
.end

.include "sources-dialect.asm"
.end overlay dialect{d}
.end for d
