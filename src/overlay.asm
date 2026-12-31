; Overlays: cold statements whose code lives in XRAM and runs in one
; window of RAM. Each group of statements is an overlay of its own
; (groupA to groupE), in the asset dialect-<label>y after BASIC's tables
; (INIT reads it all into XRAM), to run in the region groups: the window
; (msbasic.asm), whole pages, as many as the largest group needs, which
; end at the sound code's first page.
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
; the overlay: err_clean (every error), to_prompt (every Break and every way
; back to Ok from a program but an error, list_stop's too) and lsav_go
; (LOAD, MERGE and CHAIN's lines). chn_ret, DELETE (to RESTART) and
; AUTO (to main_loop) give them back themselves, just before their last
; JMP. A missed exit only keeps them lent until the next ov_give.
; Groups now: groupA, CHAIN (chain.asm, with var_pack: region.asm) and DELETE
; (typed.asm); groupB, LOAD, RUN "file", SAVE, LIST, MERGE, chn_ret, the end
; of CHAIN's file, and AUTO (the code in loadsave.asm, program.asm,
; typed.asm, dialect.asm and chain.asm);
; groupC, RENUM; groupD, NAME, CHDIR, MKDIR,
; RMDIR, KILL (file.asm), BLOAD and BSAVE (loadsave.asm); groupE, FILES.
; A helper two groups use is copied into each: fsdir.inc (groupD,
; groupE), listrange.inc (list_scan: groupB, and DELETE's in groupA),
; linenum.inc (LINSPC: groupA, groupB, groupC), autonum.inc (AUTO's and
; RENUM's numbers: groupB, groupC), and
; inline where one caller needs it: list_stop and prog_stop (RENUM's,
; typed.asm), lsav_ropen and lsav_fopen (CHAIN's, chain.asm), lsav_fopen
; and lsav_close (BLOAD's), pager_arm (the macro PAGER_ARM, macros.asm:
; LIST's and FILES's). Each group's names are its own.
; The entries of groupA, groupB and groupD are at the end of this file,
; which comes before the rest of their code (sources-dialect.asm), so each
; is the first of its group's code.


; Each statement and its group. OV_<name>, its number, is its place here:
; its row in ov_sg, and (times 2) its place in its group's table (below).
ov_statements = [
    ("CHAIN", "A"), ("DELETE", "A"),
    ("LOAD", "B"), ("RUNFILE", "B"), ("SAVE", "B"), ("LIST", "B"),
    ("MERGE", "B"), ("CHNRET", "B"), ("AUTO", "B"),
    ("RENUM", "C"),
    ("NAME", "D"), ("CHDIR", "D"), ("MKDIR", "D"), ("RMDIR", "D"),
    ("KILL", "D"), ("BLOAD", "D"), ("BSAVE", "D"),
    ("FILES", "E"),
]
.for number, (name, group) in enumerate(ov_statements)
OV_{name} = number
.end

; The window's frames: OV_LO up to OV_END, not OV_END itself, which is
; the sound code's first page.
OV_LO   = >groups.start
OV_END  = >groups.end
; FR2PG's top half ($0580-$05FF) is VARIABLES (ram.asm): no frame at $80 up.
.assert OV_END <= $80, "overlay.asm: the window must lie under $8000"
.if PAGER_TEST
; The pager tests' sandboxes use frames 64-71 (PGT 0): a window there
; would lend the sandbox's frames.
.assert OV_LO >= 72, "overlay.asm: the window must lie above the pager tests' sandbox frames"
.end
.if CACHE_FRAMES
.assert FR_FIRST + CACHE_FRAMES <= OV_LO, "overlay.asm: a capped cache must lie under the window"
.end

; The copy always fills the window, so what comes after a group in XRAM
; is copied too, and never used.

; ------------------------------------------------------------
; The stubs: the statements' names in the token table (RUNFILE: RUN's
; file, flow2.asm; chn_ret: INLIN's at the end of CHAIN's file, inline.asm).
; Each skips the next one's LDX with $2C (BIT abs: it reads $nnA2, RAM).
; ------------------------------------------------------------
.segment CODE
CHAIN:  ldx     #OV_CHAIN               ; (chain.asm)
        .byte   $2C
DELETE: ldx     #OV_DELETE              ; (typed.asm)
        .byte   $2C
AUTO:   ldx     #OV_AUTO                ; (typed.asm)
        .byte   $2C
BLOAD:  ldx     #OV_BLOAD               ; (loadsave.asm)
        .byte   $2C
BSAVE:  ldx     #OV_BSAVE
        .byte   $2C
LOAD:   ldx     #OV_LOAD                ; (loadsave.asm)
        .byte   $2C
RUNFILE:
        ldx     #OV_RUNFILE
        .byte   $2C
SAVE:   ldx     #OV_SAVE
        .byte   $2C
LIST:   ldx     #OV_LIST                ; (program.asm)
        .byte   $2C
MERGE:  ldx     #OV_MERGE               ; (typed.asm)
        .byte   $2C
chn_ret:
        ldx     #OV_CHNRET              ; (chain.asm)
        .byte   $2C
NAME:   ldx     #OV_NAME                ; (file.asm)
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
RENUM:  ldx     #OV_RENUM               ; (typed.asm)

; ------------------------------------------------------------
; ov_run — statement X (its row in ov_sg) from its group: take the
; window, copy the group in and call it; then the frames go back.
; ------------------------------------------------------------
ov_run:
        phx
        ldy     ov_sg,x                 ; its group, 1 to 5: first, every
        sty     ov_on                   ; way out gives back
        ldx     #OV_LO
        lda     #OV_END
        jsr     fr_empty                ; (paging.asm) X = OV_END
        lda     #1                      ; each frame lent
:       dex
        sta     FR2PG,x
        cpx     #OV_LO
        bne     :-
        ldy     TXTPG                   ; CHRGET's page, back in a frame
        jsr     txt_pg
        ldx     ov_on                   ; its group's address
        lda     ov_gl-1,x
        sta     RIA_ADDR1
        lda     ov_gh-1,x
        sta     RIA_ADDR1+1
        lda     #1
        sta     RIA_STEP1
        lda     #OV_LO
        sta     @st+2
        ldy     #0
        ldx     #OV_END - OV_LO         ; the pages
@cp:    lda     RIA_RW1
@st:    sta     groups.start,y                ; (its page: set above, then on)
        iny
        bne     @cp
        inc     @st+2
        dex
        bne     @cp
        pla
        asl     a
        tax
        jsr     groups.start
; ov_give — the window's frames back to the cache, empty, if they are
; lent (ov_on); else nothing. Touches no page, so it may run while
; overlay code is still on its way out. A, X and C changed.
ov_give:
        lda     ov_on: #$00             ; self-modified: ov_on, the group
                                        ; in the window, 1 to 5; not 0: the
                                        ; window's frames are lent
        beq     @rts
        stz     ov_on
        ldx     #OV_LO
:       stz     FR2PG,x
        inx
        cpx     #OV_END
        bne     :-
@rts:   rts

; Each statement's group, by its number: 1 to 5.
ov_sg:
.for name, group in ov_statements
        .byte   1 + "ABCDE".index(group)
.end
; Each group's place in XRAM, low bytes then high, and its code, which
; INIT reads into it.
ov_gl:
.for g in "ABCDE"
        .byte   <ov{g}_copy
.in tables.GROUPBYTES
ov{g}_copy: .byte group{g}
.end in
.end for g
ov_gh:
.for g in "ABCDE"
        .byte   >ov{g}_copy
.end

; ------------------------------------------------------------
; The entries of the groups with more than one statement, each at the
; window's start (the first of its group's code: this file comes before
; the rest of it, sources-dialect.asm): A, Z and C as CHRGET left them (ov_run
; changed them; CHRGOT gives them again: LIST's list_scan and DELETE's
; dl_range read C or Z), X the statement's number times 2. RUN "file"
; and chn_ret don't read them. A single statement's group (groupC, groupE)
; starts with its own CHRGOT.
; ------------------------------------------------------------
.overlay groupA
.segment OV
ov_go:  jsr     CHRGOT
.assert ov_go == groups.start, "overlay.asm: groupA's entry must be the first of its code"
        jmp     (ov_tab - 2 * OV_CHAIN,x)
ov_tab:
        .word   ov_chain, ov_delete     ; (chain.asm, typed.asm)
.assert * - ov_tab == 2 * (OV_DELETE - OV_CHAIN + 1), "overlay.asm: groupA's table is by statement number"

.end
.overlay groupB
.segment OV
ov_go:  jsr     CHRGOT
.assert ov_go == groups.start, "overlay.asm: groupB's entry must be the first of its code"
        jmp     (ov_tab - 2 * OV_LOAD,x)
ov_tab:
        .word   ov_load, ov_runfile, ov_save, ov_list, ov_merge, ov_chnret
        .word   ov_auto
.assert * - ov_tab == 2 * (OV_AUTO - OV_LOAD + 1), "overlay.asm: groupB's table is by statement number"

.end
.overlay groupD
.segment OV
ov_go:  jsr     CHRGOT
.assert ov_go == groups.start, "overlay.asm: groupD's entry must be the first of its code"
        jmp     (ov_tab - 2 * OV_NAME,x)
ov_tab:
        .word   ov_name, ov_chdir, ov_mkdir, ov_rmdir
        .word   ov_kill, ov_bload, ov_bsave  ; (file.asm; loadsave.asm)
.assert * - ov_tab == 2 * (OV_BSAVE - OV_NAME + 1), "overlay.asm: groupD's table is by statement number"
.end
