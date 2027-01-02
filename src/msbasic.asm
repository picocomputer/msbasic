; Picocomputer BASIC: where everything is in memory, and when.
; sources-shared.asm lists the source files that are in BASIC once, and
; sources-dialect.asm those of each dialect, with the ROM's assets.

; --- the build switches, which CMakeLists.txt sets ---
.weak
; CACHE_FRAMES: the most RAM frames the pager may use (paging.asm); 0 is
; all the free RAM. A small number is for testing the paging under
; pressure (tests/tests.cmake lowcache). At least 4: three may be pinned,
; and one must be free.
CACHE_FRAMES = 0
; PAGER_TEST 1 adds the statement PGT, which drives the pager for the
; cases in tests/pager (src/pgtest.asm). A test build only
; (tests/tests.cmake pager).
PAGER_TEST = 0
; SCRATCH_CHECK 1 adds the scratch run's check (ram.asm; src/scheck.asm):
; who holds each of its bytes, a stop when two meet, and junk wherever
; the bytes are dead. SCRATCH_JUNK seeds the junk. A test build only
; (tests/tests.cmake zeropage).
SCRATCH_CHECK = 0
SCRATCH_JUNK = $A5
.end

.segment LOADER, init=rom, end=$FF00            ; the loader: always there

.overlay boot, init=rom                         ; picks a dialect, which replaces it
.segment BOOT, end=LOADER
.end
reset = boot.reset                              ; the program starts there

; ---- extended RAM, the same in both dialects
.include "xram.asm"

; ---- in it: the standard instruments
.overlay instruments, in=xr_gm                  ; the sound reads them when it starts
.segment GM
.end

.include "sources-shared.asm"

.for d in (5, 4)
.overlay dialect{d}, sentinel=dialect, is=d
DIALECT = d

; ---- $0000 to $08FF: the variables, the line buffers, the pager's tables;
; and the cold variables at the top of the interpreter (BUFFERS)
.include "ram.asm"

; ---- at the end of zero page. The stack is at $0100.
.overlay chrget, at=$E7, max=$0100              ; CHRGET: start-up copies it there
.segment CHRCODE
.end

; ---- from $0900 up to the interpreter: the pager's frames. What follows
; borrows them while it is loaded.
.region  frames, at=$0900, end=main

; ---- at the bottom of the frames: a graphics mode, after any mode's variables
.overlay gvars, in=frames, sentinel=g_mode        ; there while any mode is
.segment GVARS, init=none
.end
.for n in range(1, 13)
.overlay mode{n}, in=frames, at=gvars + sizeof(gvars), sentinel=g_mode, is=n    ; SCREEN n reads it
.segment DRAW
.segment MODEVARS, init=none
.end overlay mode{n}
.end for n

; ---- under the sound: the cold statements, a group at a time, in the
; whole pages that the largest of them needs
.region  groups, in=frames, end=sound & $FF00, align=256
ov_groups = ("chaining", "program", "renumber", "disk", "directory")
.for n, g in enumerate(ov_groups, 1)
.overlay {g}, in=groups, public=(), sentinel=ov_on, is=n
.segment OV
.end overlay {g}
.end for n, g

; ---- under the interpreter: the sound, once the start-up code has run
.overlay sound, in=frames, end=main, sentinel=snd_in ; the first PLAY, SFX or INSTRUMENT reads it
.segment SOUNDCODE
.segment SOUNDVARS, init=none
.end
.overlay startup, in=frames, end=main             ; runs once
.segment INIT
.segment INITPARTS
.end

; ---- up to the loader: the interpreter
.region  main, end=LOADER, holds=(HEADER, VECTORS, CODE, EXTRA, KEYWORDS, BUFFERS)

; ---- in extended RAM: BASIC's tables, and the groups' bytes after them
.overlay tables, in=xr_tab, sentinel=dialect, is=d
.segment XMSG
.segment XERR
.segment MATHTABLES
.segment GROUPBYTES
.end

.include "sources-dialect.asm"
.end overlay dialect{d}
.end for d
