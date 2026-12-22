; Overlays: cold statements whose code lives in XRAM and runs in one
; window of RAM (OVERLAY-PLAN). Each group of statements is a segment of
; its own (dialect.cfg OVA to OVE), which the link puts in the asset
; dialect-<label>y after BASIC's tables (INIT reads it all into XRAM),
; to run at __OV_START__: the window, which ends exactly where the sound
; code starts (__OV_TOP__; tools/link_dialect.py sets both in its second
; link, the window as big as the largest group).
;
; A statement in a group keeps its name in the token table, as a stub:
; LDX with its number here (the next stub's LDX skipped with $2C, BIT
; abs) into ov_run, which takes the window's frames from the page cache
; (emptied, then lent, as pg_borrow lends one: the clock, read-ahead and
; sp_merge pass a lent frame by), brings CHRGET's page back if it was
; there, copies the group in through portal 1 (the tick saves and
; restores portal 1), and calls it with X = the statement's number
; times 2. The group's entry gives back A, Z and C with CHRGOT. Its own
; RTS comes back here, and the frames go back to the cache (ov_give).
; The other ways out give them back at points that never return into
; the overlay: err_clean (every error), L2701 (every Break and every way
; back to Ok from a program but an error, list_stop's too) and lsav_go
; (LOAD, MERGE and CHAIN's lines). chn_ret, DELETE (to RESTART) and
; AUTO (to L2351) give them back themselves, just before their last
; JMP. A missed exit only keeps them lent until the next ov_give.
; Groups now: OVA, CHAIN (chain.s, with var_pack: region.s) and DELETE
; (typed.s); OVB, LOAD, RUN "file", SAVE, LIST, MERGE, chn_ret, the end
; of CHAIN's file, and AUTO (the code in loadsave.s, program.s,
; typed.s, dialect.s and chain.s) and the console's PALETTE (screen.s);
; OVC, RENUM; OVD, NAME, CHDIR, MKDIR,
; RMDIR, KILL (file.s), BLOAD and BSAVE (loadsave.s); OVE, FILES.
; A helper two groups use is copied into each: fsdir.inc (OVD, OVE),
; lscan.inc (list_scan: OVB, and DELETE's in OVA), linspc.inc (LINSPC:
; OVA, OVB, OVC), o4arg.inc (AUTO's and RENUM's numbers: OVB, OVC), and
; inline where one caller needs it: list_stop and prog_stop (RENUM's,
; typed.s), lsav_ropen and lsav_fopen (CHAIN's, chain.s), lsav_fopen
; and lsav_close (BLOAD's), pager_arm (the macro PAGER_ARM, macros.s:
; LIST's and FILES's). A copy in OVB keeps the name; the others are
; scoped (ova::, ovc::).
; The entries of OVA, OVB and OVD are at the end of this file, which
; comes before the rest of their code (msbasic.s), so each is the first
; of its group's code.

.import __OV_START__, __OV_TOP__
.import __OVA_LOAD__, __OVA_SIZE__
.import __OVB_LOAD__, __OVB_SIZE__
.import __OVC_LOAD__, __OVC_SIZE__
.import __OVD_LOAD__, __OVD_SIZE__
.import __OVE_LOAD__, __OVE_SIZE__

; The statements' numbers: each one's row in ov_sg, and (times 2) its
; place in its group's table (file.s OVD; OVB's below).
OV_RENUM        = 0                     ; OVC
OV_NAME         = 1                     ; OVD
OV_CHDIR        = 2
OV_MKDIR        = 3
OV_RMDIR        = 4
OV_KILL         = 5
OV_BLOAD        = 6
OV_BSAVE        = 7
OV_FILES        = 8                     ; OVE
OV_CHAIN        = 9                     ; OVA
OV_DELETE       = 10
OV_LOAD         = 11                    ; OVB
OV_RUNFILE      = 12
OV_SAVE         = 13
OV_LIST         = 14
OV_MERGE        = 15
OV_CHNRET       = 16
OV_AUTO         = 17
OV_PALETTE      = 18                    ; (on the console: gfx.s g_con)
OV_COUNT        = 19

; The window's frames: OV_LO up to OV_END, not OV_END itself. Its last
; may be the sound code's first page: lent too, whether or not the sound
; is read (a LOAD inside an overlay can drop the sound and give that
; page back to the cache under the overlay's code).
OV_LO   = >__OV_START__
OV_END  = >(__OV_TOP__ + 255)
; FR2PG's top half ($0580-$05FF) is LOWBSS (ram.s): no frame at $80 up.
.assert OV_END <= $80, lderror, "overlay.s: the window must lie under $8000"
.if PAGER_TEST
; The pager tests' sandboxes use frames 64-71 (PGT 0): a window there
; would lend the sandbox's frames.
.assert OV_LO >= 72, lderror, "overlay.s: the window must lie above the pager tests' sandbox frames"
.endif
.if CACHE_FRAMES
.assert FR_FIRST + CACHE_FRAMES <= OV_LO, lderror, "overlay.s: a capped cache must lie under the window"
.endif

; Each group's row in ov_gt: its XRAM address; then, for the copy, the
; window's address less Y's first value, Y's first value (so that Y
; wraps to 0 at each page's end and at the group's end) and the pages it
; covers.
.macro OV_ROW load, size
        .word   load
        .word   __OV_START__ - <(0 - size)
        .byte   <(0 - size)
        .byte   >(size + 255)
.endmacro
OV_ROWLEN = 6

; ------------------------------------------------------------
; The stubs: the statements' names in the token table (RUNFILE: RUN's
; file, flow2.s; chn_ret: INLIN's at the end of CHAIN's file, inline.s).
; Each skips the next one's LDX with $2C (BIT abs: it reads $0nA2, RAM).
; ------------------------------------------------------------
CHAIN:  ldx     #OV_CHAIN               ; (chain.s)
        .byte   $2C
DELETE: ldx     #OV_DELETE              ; (typed.s)
        .byte   $2C
AUTO:   ldx     #OV_AUTO                ; (typed.s)
        .byte   $2C
BLOAD:  ldx     #OV_BLOAD               ; (loadsave.s)
        .byte   $2C
BSAVE:  ldx     #OV_BSAVE
        .byte   $2C
LOAD:   ldx     #OV_LOAD                ; (loadsave.s)
        .byte   $2C
RUNFILE:
        ldx     #OV_RUNFILE
        .byte   $2C
SAVE:   ldx     #OV_SAVE
        .byte   $2C
LIST:   ldx     #OV_LIST                ; (program.s)
        .byte   $2C
MERGE:  ldx     #OV_MERGE               ; (typed.s)
        .byte   $2C
chn_ret:
        ldx     #OV_CHNRET              ; (chain.s)
        .byte   $2C
NAME:   ldx     #OV_NAME                ; (file.s)
        .byte   $2C
CHDIR:  ldx     #OV_CHDIR
        .byte   $2C
MKDIR:  ldx     #OV_MKDIR
        .byte   $2C
RMDIR:  ldx     #OV_RMDIR
        .byte   $2C
KILL:   ldx     #OV_KILL
        .byte   $2C
FILES:  ldx     #OV_FILES
        .byte   $2C
ov_pal: ldx     #OV_PALETTE             ; (gfx.s)
        .byte   $2C
RENUM:  ldx     #OV_RENUM               ; (typed.s)

; ------------------------------------------------------------
; ov_run — statement X (its row in ov_sg) from its group: take the
; window, copy the group in and call it; then the frames go back.
; ------------------------------------------------------------
ov_run:
        phx
        inc     ov_on                   ; first: every way out gives back
        ldx     #OV_LO
        lda     #OV_END
        jsr     fr_empty                ; (paging.s) X = OV_END
        lda     #1                      ; each frame lent
:       dex
        sta     FR2PG,x
        cpx     #OV_LO
        bne     :-
        ldy     TXTPG                   ; CHRGET's page, back in a frame
        jsr     txt_pg
        ply
        phy
        ldx     ov_sg,y                 ; the group's row
        lda     ov_gt,x
        sta     RIA_ADDR1
        lda     ov_gt+1,x
        sta     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        lda     ov_gt+2,x
        sta     @st+1
        lda     ov_gt+3,x
        sta     @st+2
        ldy     ov_gt+4,x
        lda     ov_gt+5,x
        tax
@cp:    lda     RIA_RW1
@st:    sta     $FFFF,y                 ; (set above, then a page at a time)
        iny
        bne     @cp
        inc     @st+2
        dex
        bne     @cp
        pla
        asl     a
        tax
        jsr     __OV_START__
; ov_give — the window's frames back to the cache, empty, if they are
; lent (ov_on); else nothing. Touches no page, so it may run while
; overlay code is still on its way out. A, X and C changed.
ov_give:
        lda     ov_on
        beq     @rts
        stz     ov_on
        ldx     #OV_LO
:       stz     FR2PG,x
        inx
        cpx     #OV_END
        bne     :-
@rts:   rts

; Each statement's group (its row's offset in ov_gt), by its number.
ov_sg:  .byte   0 * OV_ROWLEN           ; RENUM: OVC
        .byte   1 * OV_ROWLEN           ; NAME to BSAVE: OVD
        .byte   1 * OV_ROWLEN
        .byte   1 * OV_ROWLEN
        .byte   1 * OV_ROWLEN
        .byte   1 * OV_ROWLEN
        .byte   1 * OV_ROWLEN
        .byte   1 * OV_ROWLEN
        .byte   2 * OV_ROWLEN           ; FILES: OVE
        .byte   3 * OV_ROWLEN           ; CHAIN and DELETE: OVA
        .byte   3 * OV_ROWLEN
        .byte   4 * OV_ROWLEN           ; LOAD to AUTO: OVB
        .byte   4 * OV_ROWLEN
        .byte   4 * OV_ROWLEN
        .byte   4 * OV_ROWLEN
        .byte   4 * OV_ROWLEN
        .byte   4 * OV_ROWLEN
        .byte   4 * OV_ROWLEN
        .byte   4 * OV_ROWLEN
.assert * - ov_sg = OV_COUNT, error, "overlay.s: ov_sg is by statement number"
ov_gt:  OV_ROW  __OVC_LOAD__, __OVC_SIZE__
        OV_ROW  __OVD_LOAD__, __OVD_SIZE__
        OV_ROW  __OVE_LOAD__, __OVE_SIZE__
        OV_ROW  __OVA_LOAD__, __OVA_SIZE__
        OV_ROW  __OVB_LOAD__, __OVB_SIZE__

; ------------------------------------------------------------
; The entries of the groups with more than one statement, each at the
; window's start (the first of its group's code: this file comes before
; the rest of it, msbasic.s): A, Z and C as CHRGET left them (ov_run
; changed them; CHRGOT gives them again: LIST's list_scan and DELETE's
; dl_range read C or Z), X the statement's number times 2. RUN "file"
; and chn_ret don't read them. A single statement's group (OVC, OVE)
; starts with its own CHRGOT.
; ------------------------------------------------------------
.segment "OVA"
ova_go: jsr     CHRGOT
.assert ova_go = __OV_START__, lderror, "overlay.s: OVA's entry must be the first of its code"
        jmp     (ova_tab - 2 * OV_CHAIN,x)
ova_tab:
        .word   ov_chain, ov_delete     ; (chain.s, typed.s)
.assert * - ova_tab = 2 * (OV_DELETE - OV_CHAIN + 1), error, "overlay.s: OVA's table is by statement number"

.segment "OVB"
ovb_go: jsr     CHRGOT
.assert ovb_go = __OV_START__, lderror, "overlay.s: OVB's entry must be the first of its code"
        jmp     (ovb_tab - 2 * OV_LOAD,x)
ovb_tab:
        .word   ov_load, ov_runfile, ov_save, ov_list, ov_merge, ov_chnret
        .word   ov_auto, ov_palst
.assert * - ovb_tab = 2 * (OV_PALETTE - OV_LOAD + 1), error, "overlay.s: OVB's table is by statement number"

.segment "OVD"
ovd_go: jsr     CHRGOT
.assert ovd_go = __OV_START__, lderror, "overlay.s: OVD's entry must be the first of its code"
        jmp     (ovd_tab - 2 * OV_NAME,x)
ovd_tab:
        .word   ovd::ov_name, ovd::ov_chdir, ovd::ov_mkdir, ovd::ov_rmdir
        .word   ovd::ov_kill, ov_bload, ov_bsave ; (file.s; loadsave.s)
.assert * - ovd_tab = 2 * (OV_BSAVE - OV_NAME + 1), error, "overlay.s: OVD's table is by statement number"
.segment "CODE"
