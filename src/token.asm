; The keywords and their tokens (macros.asm has the layout and the
; rules). Token numbers live only in memory: SAVE writes text, so each
; build numbers its own. The tokenizer takes the first name that
; matches, so a keyword comes before any shorter keyword that begins it
; (kw_order checks).
; Size: compressing the keyword names (and error.asm's texts) is a
; candidate for a few hundred bytes in a future pass; not done:
; it makes the code much harder to keep.

; Statements: one-byte tokens with an address, $80 up.
        keyword_rts "END", END
        keyword_rts "FOR", FOR, TOKEN_FOR       ; also marks a FOR frame
        keyword_rts "NEXT", NEXT, TOKEN_NEXT
        keyword_rts "DATA", DATA, TOKEN_DATA
        keyword_rts "INPUT", INPUT, TOKEN_INPUT
        keyword_rts "DIM", DIM
        keyword_rts "READ", READ
        keyword_rts "LET", LET
        keyword_rts "GOTO", GOTO, TOKEN_GOTO
        keyword_rts "RUN", RUN, TOKEN_RUN
        keyword_rts "IF", IF, TOKEN_IF
        keyword_rts "RESTORE", RESTORE, TOKEN_RESTORE
        keyword_rts "GOSUB", GOSUB, TOKEN_GOSUB
        keyword_rts "RETURN", POP, TOKEN_RETURN
        keyword_rts "REM", REM, TOKEN_REM
        keyword_rts "STOP", STOP, TOKEN_STOP
        keyword_rts "ON", ON, TOKEN_ON
        keyword_rts "LOAD", LOAD
        keyword_rts "SAVE", SAVE
        keyword_rts "DEFINT", DEFINT
        keyword_rts "DEFSNG", DEFSNG
        keyword_rts "DEFSTR", DEFSTR
        keyword_rts "DEFDBL", DEFDBL
        keyword_rts "DEF", DEF
        keyword_rts "PRINT", PRINT, TOKEN_PRINT
        keyword_rts "LIST", LIST, TOKEN_LIST
        keyword_rts "CLEAR", CLEAR
        keyword_rts "OPEN", OPEN, TOKEN_OPEN
        keyword_rts "CLOSE", CLOSE
        keyword_rts "GET", GET
        keyword_rts "NEW", NEW
        keyword_rts "ERROR", ERRSTMT, TOKEN_ERROR
        keyword_rts "RESUME", RESUME, TOKEN_RESUME
        ; Files (see file.asm).
        keyword_rts "LINE", LINE
        keyword_rts "RESET", RESET
        keyword_rts "WRITE", WRITE
        keyword_rts "FIELD", FIELD, TOKEN_FIELD
        keyword_rts "LSET", LSET
        keyword_rts "RSET", RSET
        keyword_rts "PUT", PUT
        keyword_rts "KILL", KILL
        keyword_rts "NAME", NAME, TOKEN_NAME
        keyword_rts "FILES", FILES
        keyword_rts "CHDIR", CHDIR
        keyword_rts "MKDIR", MKDIR
        keyword_rts "RMDIR", RMDIR
        ; ELSE and ' are stored with a hidden ":" before them, as GW-
        ; BASIC's cruncher does, so each ends the statement before it;
        ; LIST leaves the ":" out. The rest of a line after ' is copied
        ; as it was typed, as after REM.
        keyword_rts "ELSE", REM, TOKEN_ELSE
        keyword_rts "'", REM, TOKEN_SQUOTE
        keyword_rts "TRON", TRON
        keyword_rts "TROFF", TROFF
        keyword_rts "SWAP", SWAP
        keyword_rts "ERASE", ERASE
        ; Program commands (typed.asm): statements, in a program too, as
        ; GW-BASIC 3.23 has them.
        keyword_rts "RENUM", RENUM, TOKEN_RENUM
        keyword_rts "DELETE", DELETE, TOKEN_DELETE
        keyword_rts "CONT", CONT
        keyword_rts "MERGE", MERGE, TOKEN_MERGE
        ; RANDOMIZE, WHILE/WEND and OPTION BASE came with BASIC-80 5.0
        ; (rnd.asm, flow1.asm); both dialects have them (batch M).
        ; WEND must follow WHILE: blk_scan takes the closing token as
        ; the opening one + 1 (as NEXT follows FOR).
        keyword_rts "RANDOMIZE", RANDOMIZE
        keyword_rts "WHILE", WHILE, TOKEN_WHILE
        keyword_rts "WEND", WEND, TOKEN_WEND
        keyword_rts "OPTION", OPTION
        .assert TOKEN_WEND == TOKEN_WHILE + 1, "blk_scan: WEND follows WHILE"
        ; Last: the statements above keep the tokens they had before
        ; these came back, and the cruncher, which tries
        ; the names in order, reaches those older words before these.
        keyword_rts "AUTO", AUTO, TOKEN_AUTO    ; typed.asm
        keyword_rts "WAIT", WAIT                ; poke.asm
        keyword_rts "POKE", POKE                ; poke.asm
        ; BLOAD and BSAVE (loadsave.asm): both dialects.
        keyword_rts "BLOAD", BLOAD
        keyword_rts "BSAVE", BSAVE
        ; CHAIN and COMMON (chain.asm): batch M, both dialects.
        keyword_rts "CHAIN", CHAIN
        keyword_rts "COMMON", DATA, TOKEN_COMMON ; CHAIN reads it; run,
                                                ; it is passed over
        ; GW-BASIC's screen statements (screen.asm).
        keyword_rts "CLS", CLS
        keyword_rts "COLOR", COLOR, TOKEN_COLOR ; PRINT's COLOR( too
        keyword_rts "LOCATE", LOCATE
        ; And the screen's (gfx.asm). SCREEN is a word of VIEW and WINDOW
        ; too.
        keyword_rts "SCREEN", SCREEN, TOKEN_SCREEN
        keyword_rts "PALETTE", PALETTE, TOKEN_PALETTE ; and PALETTE(
        keyword_rts "PCOPY", PCOPY
        keyword_rts "PSET", PSET, TOKEN_PSET    ; PUT's actions too
        keyword_rts "PRESET", PRESET, TOKEN_PRESET
        keyword_rts "VIEW", VIEW
        keyword_rts "WINDOW", WINDOW
        keyword_rts "CIRCLE", CIRCLE
        keyword_rts "PAINT", PAINT
        keyword_rts "DRAW", DRAW
        ; The sound's (basic-g.rst, Sound; sound.asm). INSTRUMENT is a
        ; statement, so the cruncher finds it before the function
        ; INSTR. PLAY is a function (PLAY(n)), and its statements come
        ; through MIDSTMT (events.asm TIMER_STMT).
        keyword_rts "SFX", SFX_STMT
        keyword_rts "INSTRUMENT", INSTR_STMT
.if PAGER_TEST
        keyword_rts "PGT", PGT                  ; the test build's (pgtest.asm)
.end
        .assert TOKEN_NEXT == TOKEN_FOR + 1, "for_scan: NEXT follows FOR"

; Syntax words and operators: one-byte tokens with no address. The run
; from + to < is FRMEVL's: + - * / ^ AND OR XOR EQV IMP MOD \ take
; MATHTBL's entries in order, and > = < follow.
        keyword "TAB(", TOKEN_TAB
        keyword "TO", TOKEN_TO
        keyword "FN", TOKEN_FN
        keyword "SPC(", TOKEN_SPC
        keyword "THEN", TOKEN_THEN
        keyword "NOT", TOKEN_NOT
        keyword "STEP", TOKEN_STEP
        keyword "+", TOKEN_PLUS
        keyword "-", TOKEN_MINUS
        keyword "*"
        keyword "/"
        keyword "^"
        keyword "AND", TOKEN_AND
        keyword "OR", TOKEN_OR
        keyword "XOR", TOKEN_XOR
        keyword "EQV"
        keyword "IMP"
        keyword "MOD"
        keyword "\\", TOKEN_BACKSLASH
        keyword ">", TOKEN_GREATER
        keyword "=", TOKEN_EQUAL
        keyword "<", TOKEN_LESS
        keyword "USING", TOKEN_USING
        keyword "GO", TOKEN_GO                  ; GO TO and GO SUB
        keyword "OFF", TOKEN_OFF                ; TIMER OFF (events.asm)
        .assert TOKEN_GREATER == TOKEN_BACKSLASH + 1, "FRMEVL: > follows the backslash"
        .assert TOKEN_BACKSLASH - TOKEN_PLUS == 11, "FRMEVL: + - * / ^ AND OR XOR EQV IMP MOD backslash"

; Functions: $FF, then a token byte from $80. UNARY reads one argument
; in parentheses up to LEFT$, a string and a number from LEFT$ to MID$.
; UNARY gives a double argument as it is to all but CSNG and MKS$, which
; get the nearest single: keep the groups together. An
; integer argument is made a single for CDBL up to MKS$, and given as it
; is to INT, ABS, FIX and the rest (eval.asm, fn_check). A string argument goes
; only to FRE through CVD (FRE, POS, LEN to ASC, CVI to CVD), else Type
; mismatch before the function runs (fn_check): keep that group together.
        keyword_fn "INT", INT_FN, TOKEN_FN1
        keyword_fn "ABS", ABS
        keyword_fn "FIX", FIX_FN
        keyword_fn "CDBL", CDBLF, TOKEN_CDBL
        keyword_fn "STR$", STR
        keyword_fn "MKD$", MKD_FN
        keyword_fn "SQR", SQR
        keyword_fn "LOG", LOG
        keyword_fn "EXP", EXP
        keyword_fn "COS", COS
        keyword_fn "SIN", SIN
        keyword_fn "TAN", TAN
        keyword_fn "ATN", ATN
        keyword_fn "CSNG", CSNG_FN, TOKEN_CSNG
        keyword_fn "MKS$", MKS_FN
        ; PLAY(n), the music left (basic-g.rst, PLAY(n)): n a number, a
        ; dummy, made a single as CSNG's; 0 while no sound is read. Its
        ; statements, PLAY, PLAY ON / OFF / STOP, come through MIDSTMT
        ; (events.asm TIMER_STMT), ON PLAY through ON (tick.asm).
        keyword_fn "PLAY", PLAY_FN, TOKEN_PLAY ; (float.asm)
        keyword_fn "SGN", SGN, TOKEN_SGN
        keyword_fn "FRE", FRE, TOKEN_FRE
        keyword_fn "POS", POS, TOKEN_POS
        keyword_fn "LEN", LEN, TOKEN_LEN
        keyword_fn "VAL", VAL
        keyword_fn "ASC", ASC
        keyword_fn "CVI", CVI_FN
        keyword_fn "CVS", CVS_FN
        keyword_fn "CVD", CVD_FN, TOKEN_CVD
        keyword_fn "CHR$", CHRSTR
        keyword_fn "EOF", EOF_FN
        keyword_fn "LOC", LOC_FN
        keyword_fn "LOF", LOF_FN
        keyword_fn "MKI$", MKI_FN
        keyword_fn "CINT", CINT_FN
        keyword_fn "HEX$", HEX_FN
        keyword_fn "OCT$", OCT_FN
        keyword_fn "SPACE$", SPACE_FN
        keyword_fn "PEEK", PEEK                 ; poke.asm
        keyword_fn "LEFT$", LEFTSTR, TOKEN_LEFTSTR
        keyword_fn "RIGHT$", RIGHTSTR
        keyword_fn "MID$", MIDSTR, TOKEN_MIDSTR
        ; From INSTR on, a function reads its own arguments: UNARY jumps
        ; to it with A the character after the name. RND and
        ; TIMER may have none; DATE$, TIME$, INKEY$, CSRLIN, ERR and ERL take
        ; none.
        keyword_fn "INSTR", INSTR_FN, TOKEN_INSTR
        keyword_fn "STRING$", STRING_FN
        keyword_fn "RND", RND_FN
        keyword_fn "TIMER", TIMER_FN, TOKEN_TIMER ; or alone (timer.asm);
                                                ; ON TIMER, TIMER ON (events.asm)
        keyword_fn "DATE$", DATE_FN ; clock.asm
        keyword_fn "TIME$", TIME_FN
        keyword_fn "INKEY$", INKEY_FN           ; console.asm
        keyword_fn "VSYNC", VSYNC_FN, TOKEN_VSYNC ; or alone; ON VSYNC,
                                                ; VSYNC ON (tick.asm)
        ; The input devices (tick.asm): each a function, its ON event GOSUB
        ; through ON and its ON / OFF / STOP through MIDSTMT, as VSYNC's.
        ; VSYNC to TABLET in their events' order (defines.asm).
        keyword_fn "KEYBOARD", KEYBOARD_FN, TOKEN_KEYBOARD
        keyword_fn "GAMEPAD", GAMEPAD_FN, TOKEN_GAMEPAD
        keyword_fn "TABLET", TABLET_FN, TOKEN_TABLET
        keyword_fn "POINT", POINT_FN            ; gfx.asm
        keyword_fn "PMAP", PMAP_FN
        keyword_fn "CSRLIN", CSRLIN_FN          ; misc2.asm
        keyword_fn "ERR", ERR_FN, TOKEN_ERR     ; eval.asm
        keyword_fn "ERL", ERL_FN, TOKEN_ERL

.in VECTORS
TOKEN_ADDRESS_TABLE:
        .word   [vec for key, vec in statements]
UNFNC:
        .word   [vec for key, vec in functions]
.end
.in KEYWORDS
TOKEN_NAME_TABLE:
        .byte   [htasc(key) for key, vec in statements]
SYNTAX_NAME_TABLE:                              ; (token_name's start)
        .byte   [htasc(key) for key in syntax_words]
        .byte   0                               ; the one-byte names end
FUNCTION_NAME_TABLE:
        .byte   [htasc(key) for key, vec in functions]
        .byte   0
.end
NUM_TOKENS = len(statements)                    ; statements with an address
NUM_ONE_BYTE = len(statements) + len(syntax_words)
NUM_FUNCTIONS = len(functions)
        .assert NUM_ONE_BYTE <= $7F, "one-byte tokens are $80..$FE"
        .assert NUM_FUNCTIONS <= $80, "function tokens are $FF $80..$FF"
        .assert TOKEN_FN1 == $80, "UNARY: INT is the first function"

; ============================================================
; Math operator dispatch table (used by FRMEVL).
; Format: precedence byte, then 2-byte routine address (-1 because
; the dispatch RTS-jumps via the address).
; ============================================================

        .segment VECTORS
MATHTBL:
        ; Precedences as GW-BASIC's OPTAB (GWDATA.ASM 266-286), the order
        ; of the Altair 4.0 manual's table: ^ 127, unary - 125, * / 124,
        ; \ 123, MOD 122, + - 121, relations 100, NOT 90, AND 80, OR 70,
        ; XOR 60, EQV 50, IMP 40.
        ; + - * / ^ see first whether both sides are integers, or a side
        ; a double (eval.asm).
        .byte $79
        .word op_add-1
        .byte $79
        .word op_sub-1
        .byte $7C
        .word op_mul-1
        .byte $7C
        .word op_div-1
        .byte $7F
        .word op_pwr-1
        .byte $50
        .word TAND-1
        .byte $46
        .word OR-1
        .byte $3C
        .word XOR_OP-1
        .byte $32
        .word EQV_OP-1
        .byte $28
        .word IMP_OP-1
        .byte $7A
        .word MOD_OP-1
        .byte $7B
        .word IDIV_OP-1
MATH_NEG = * - MATHTBL
        .byte $7D
        .word NEGOP-1
MATH_NOT = * - MATHTBL
        .byte $5A
        .word EQUOP-1
MATH_REL = * - MATHTBL
        .byte $64
        .word RELOPS-1
