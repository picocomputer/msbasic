.debuginfo +
.macpack longbranch

; --- cc65 library includes ---
.include "rp6502.inc"
.include "fcntl.inc"
.include "system.inc"

; --- our application code ---
.include "defines.s"
.include "macros.s"
.include "chrget.s"
.include "ram.s"
.include "header.s"
.include "extra.s"
.include "console.s"
.include "pager.s"
.include "tabcomp.s"
.include "token.s"
.include "error.s"
.include "paging.s"
.include "text.s"
.include "gc.s"
.include "namecross.s"
; New code goes low in CODE: the image is placed by its top, so code
; added here moves none of the busy code above it (header.s).
; Where code sits is chosen for speed: a taken branch that crosses a
; 256-byte page costs a cycle, so any code moved or resized moves the
; busy loops above it. The layout was last chosen in batch M by counting,
; from profiles of the speed tests, the taken branches that cross a page
; in each build, and checked with the speed tests; when code changes,
; measure again.
.include "clock.s"
.include "overlay.s"
.include "chain.s"
.include "timer.s"
.include "memory.s"
.include "program.s"
.include "flow1.s"
.include "typed.s"
.include "loadsave.s"
.include "dialect.s"
.include "file.s"
.include "flow2.s"
.include "misc1.s"
.include "print.s"
.include "screen.s"
.include "input.s"
.include "eval.s"
.include "var.s"
.include "array.s"
.include "region.s"
.include "misc2.s"
.include "string.s"
.include "poke.s"
.include "float.s"
.include "fp.s"
.include "numout.s"
.include "rnd.s"
.include "events.s"
.include "tick.s"
.include "gfx.s"
.include "sound.s"
; Settled, cold code, after the busy code for speed: placed here, it
; moves the busy code to where fewer of its taken branches cross a page.
.include "inputs.s"
.include "message.s"
.include "using.s"
.if PAGER_TEST
.include "pgtest.s"
.endif
.if SCRATCH_CHECK
.include "scheck.s"
.endif
.include "init.s"
; Each mode's drawing code (gset.s): one source, assembled for each mode,
; 1 to 12, into a segment of its own, which the link writes to a file of
; its own (dialect.cfg) after its load address (GHA up), for the ROM's
; asset dialect-<label><letter>, and which runs at GS_JT after its
; variables (GVA up), which are in no file. GS_RUN_<letter>: what it runs
; in from GS_BASE, its variables before it and after it (gset.s GB).
.segment "GVA"
        .res    GS_VARS
.segment "GSA"
.scope gsa
MODE = 1
.include "gset.s"
.endscope
.segment "GHA"
        .word   gsa::gs_start
GS_RUN_A = GS_VARS + gsa::gs_end - gsa::gs_start + .sizeof(gsa::GB)
.export GS_RUN_A
.assert gsa::gs_start = GS_JT, lderror, "mode 1's code does not run at GS_JT"
.segment "GVB"
        .res    GS_VARS
.segment "GSB"
.scope gsb
MODE = 2
.include "gset.s"
.endscope
.segment "GHB"
        .word   gsb::gs_start
GS_RUN_B = GS_VARS + gsb::gs_end - gsb::gs_start + .sizeof(gsb::GB)
.export GS_RUN_B
.assert gsb::gs_start = GS_JT, lderror, "mode 2's code does not run at GS_JT"
.segment "GVC"
        .res    GS_VARS
.segment "GSC"
.scope gsc
MODE = 3
.include "gset.s"
.endscope
.segment "GHC"
        .word   gsc::gs_start
GS_RUN_C = GS_VARS + gsc::gs_end - gsc::gs_start + .sizeof(gsc::GB)
.export GS_RUN_C
.assert gsc::gs_start = GS_JT, lderror, "mode 3's code does not run at GS_JT"
.segment "GVD"
        .res    GS_VARS
.segment "GSD"
.scope gsd
MODE = 4
.include "gset.s"
.endscope
.segment "GHD"
        .word   gsd::gs_start
GS_RUN_D = GS_VARS + gsd::gs_end - gsd::gs_start + .sizeof(gsd::GB)
.export GS_RUN_D
.assert gsd::gs_start = GS_JT, lderror, "mode 4's code does not run at GS_JT"
.segment "GVE"
        .res    GS_VARS
.segment "GSE"
.scope gse
MODE = 5
.include "gset.s"
.endscope
.segment "GHE"
        .word   gse::gs_start
GS_RUN_E = GS_VARS + gse::gs_end - gse::gs_start + .sizeof(gse::GB)
.export GS_RUN_E
.assert gse::gs_start = GS_JT, lderror, "mode 5's code does not run at GS_JT"
.segment "GVF"
        .res    GS_VARS
.segment "GSF"
.scope gsf
MODE = 6
.include "gset.s"
.endscope
.segment "GHF"
        .word   gsf::gs_start
GS_RUN_F = GS_VARS + gsf::gs_end - gsf::gs_start + .sizeof(gsf::GB)
.export GS_RUN_F
.assert gsf::gs_start = GS_JT, lderror, "mode 6's code does not run at GS_JT"
.segment "GVG"
        .res    GS_VARS
.segment "GSG"
.scope gsg
MODE = 7
.include "gset.s"
.endscope
.segment "GHG"
        .word   gsg::gs_start
GS_RUN_G = GS_VARS + gsg::gs_end - gsg::gs_start + .sizeof(gsg::GB)
.export GS_RUN_G
.assert gsg::gs_start = GS_JT, lderror, "mode 7's code does not run at GS_JT"
.segment "GVH"
        .res    GS_VARS
.segment "GSH"
.scope gsh
MODE = 8
.include "gset.s"
.endscope
.segment "GHH"
        .word   gsh::gs_start
GS_RUN_H = GS_VARS + gsh::gs_end - gsh::gs_start + .sizeof(gsh::GB)
.export GS_RUN_H
.assert gsh::gs_start = GS_JT, lderror, "mode 8's code does not run at GS_JT"
.segment "GVI"
        .res    GS_VARS
.segment "GSI"
.scope gsi
MODE = 9
.include "gset.s"
.endscope
.segment "GHI"
        .word   gsi::gs_start
GS_RUN_I = GS_VARS + gsi::gs_end - gsi::gs_start + .sizeof(gsi::GB)
.export GS_RUN_I
.assert gsi::gs_start = GS_JT, lderror, "mode 9's code does not run at GS_JT"
.segment "GVJ"
        .res    GS_VARS
.segment "GSJ"
.scope gsj
MODE = 10
.include "gset.s"
.endscope
.segment "GHJ"
        .word   gsj::gs_start
GS_RUN_J = GS_VARS + gsj::gs_end - gsj::gs_start + .sizeof(gsj::GB)
.export GS_RUN_J
.assert gsj::gs_start = GS_JT, lderror, "mode 10's code does not run at GS_JT"
.segment "GVK"
        .res    GS_VARS
.segment "GSK"
.scope gsk
MODE = 11
.include "gset.s"
.endscope
.segment "GHK"
        .word   gsk::gs_start
GS_RUN_K = GS_VARS + gsk::gs_end - gsk::gs_start + .sizeof(gsk::GB)
.export GS_RUN_K
.assert gsk::gs_start = GS_JT, lderror, "mode 11's code does not run at GS_JT"
.segment "GVL"
        .res    GS_VARS
.segment "GSL"
.scope gsl
MODE = 12
.include "gset.s"
.endscope
.segment "GHL"
        .word   gsl::gs_start
GS_RUN_L = GS_VARS + gsl::gs_end - gsl::gs_start + .sizeof(gsl::GB)
.export GS_RUN_L
.assert gsl::gs_start = GS_JT, lderror, "mode 12's code does not run at GS_JT"

; The sound code (snd.s): a segment of its own, SSZ, which the link
; writes to a file of its own (dialect.cfg) after its load address
; (SHZ), for the ROM's asset dialect-<label>z, and runs from
; __SND_START__, then its variables (SVZ), which are in no file. The link
; places it so that it ends exactly at HEADER (tools/link_dialect.py).
; SND_RUN: what it runs in, its code and its variables. snd.s puts its
; variables in SVZ itself, between sn_vars and sn_vend.
.segment "SVZ"
sn_vars:
.segment "SSZ"
sn_start:
.include "snd.s"
sn_end:
.segment "SVZ"
sn_vend:
.segment "SHZ"
        .word   sn_start
SND_RUN = sn_end - sn_start + sn_vend - sn_vars
.export SND_RUN

; BASIC's tables in XRAM (dialect.cfg XRY: message.s, error.s,
; fpconst.s), then the overlays (overlay.s), go to %O.y, the ROM's asset
; dialect-<label>y, their XRAM load address first; INIT reads it
; (init.s).
.import __XMSG_LOAD__, __OVE_LOAD__, __OVE_SIZE__
.segment "XHDR"
        .word   __XMSG_LOAD__
.assert __XMSG_LOAD__ = XR_TAB, lderror, "dialect.cfg XRY: at XR_TAB (defines.s)"
.assert __OVE_LOAD__ + __OVE_SIZE__ <= XR_GAMEPAD, lderror, "dialect.cfg XRY: the overlays, the last, end under the devices' page (defines.s)"

; SCREEN's table (gfx.s), resident: each mode's pages and flags (gset.s
; MFLAGS, bits 0-2, 6, 7), and in bits 3-5 its frames past GS_FR0, the
; fewest of any mode's.
GS_FR_A = (GS_RUN_A + 255) / 256
GS_FR_B = (GS_RUN_B + 255) / 256
GS_FR_C = (GS_RUN_C + 255) / 256
GS_FR_D = (GS_RUN_D + 255) / 256
GS_FR_E = (GS_RUN_E + 255) / 256
GS_FR_F = (GS_RUN_F + 255) / 256
GS_FR_G = (GS_RUN_G + 255) / 256
GS_FR_H = (GS_RUN_H + 255) / 256
GS_FR_I = (GS_RUN_I + 255) / 256
GS_FR_J = (GS_RUN_J + 255) / 256
GS_FR_K = (GS_RUN_K + 255) / 256
GS_FR_L = (GS_RUN_L + 255) / 256
GS_FR0 = .min(.min(.min(GS_FR_A, GS_FR_B), .min(GS_FR_C, GS_FR_D)), .min(.min(.min(GS_FR_E, GS_FR_F), .min(GS_FR_G, GS_FR_H)), .min(.min(GS_FR_I, GS_FR_J), .min(GS_FR_K, GS_FR_L))))
.macro g_mt sc, fr
        .assert fr - GS_FR0 < 8, error, "g_mtab: a mode's frames past GS_FR0 in 3 bits"
        .assert sc::MFLAGS & $38 = 0, error, "g_mtab: bits 3-5 are the frames'"
        .byte   sc::MFLAGS | ((fr - GS_FR0) << 3)
.endmacro
.segment "HEADER"
g_mtab:
        g_mt    gsa, GS_FR_A
        g_mt    gsb, GS_FR_B
        g_mt    gsc, GS_FR_C
        g_mt    gsd, GS_FR_D
        g_mt    gse, GS_FR_E
        g_mt    gsf, GS_FR_F
        g_mt    gsg, GS_FR_G
        g_mt    gsh, GS_FR_H
        g_mt    gsi, GS_FR_I
        g_mt    gsj, GS_FR_J
        g_mt    gsk, GS_FR_K
        g_mt    gsl, GS_FR_L
