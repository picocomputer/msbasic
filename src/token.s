        init_token_tables

        keyword_rts "END", END
        keyword_rts "FOR", FOR, TOKEN_FOR
        keyword_rts "NEXT", NEXT, TOKEN_NEXT
        keyword_rts "DATA", DATA
        keyword_rts "INPUT", INPUT, TOKEN_INPUT
        keyword_rts "DIM", DIM
        keyword_rts "READ", READ
        keyword_rts "LET", LET
        keyword_rts "GOTO", GOTO, TOKEN_GOTO
        keyword_rts "RUN", RUN
        keyword_rts "IF", IF
        keyword_rts "RESTORE", RESTORE
        keyword_rts "GOSUB", GOSUB, TOKEN_GOSUB
        keyword_rts "RETURN", POP
        keyword_rts "REM", REM, TOKEN_REM
        keyword_rts "STOP", STOP
        keyword_rts "ON", ON
        keyword_rts "WAIT", WAIT
        keyword_rts "LOAD", LOAD
        keyword_rts "SAVE", SAVE
        keyword_rts "DEF", DEF
        keyword_rts "POKE", POKE
        keyword_rts "PRINT", PRINT, TOKEN_PRINT
        keyword_rts "CONT", CONT
        keyword_rts "LIST", LIST
        keyword_rts "CLEAR", CLEAR
        keyword_rts "OPEN", OPEN
        keyword_rts "CLOSE", CLOSE
        keyword_rts "GET", GET
        keyword_rts "NEW", NEW
        ; Error trapping. Bin A is searched before bin B, so ERROR is
        ; found before ERR. New tokens go last so no older one moves.
        keyword_rts "ERROR", ERRSTMT, TOKEN_ERROR
        keyword_rts "RESUME", RESUME
        ; Files (see file.s). DATA must stay $83: FINDATA and the
        ; tokenizer test for it by number.
        keyword_rts "LINE", LINE
        keyword_rts "RESET", RESET
.if DIALECT = 5
        keyword_rts "WRITE", WRITE
.endif
        keyword_rts "FIELD", FIELD
        keyword_rts "LSET", LSET
        keyword_rts "RSET", RSET
        keyword_rts "PUT", PUT
        keyword_rts "KILL", KILL
        keyword_rts "NAME", NAME
        keyword_rts "FILES", FILES
        keyword_rts "CHDIR", CHDIR
        keyword_rts "MKDIR", MKDIR
        keyword_rts "RMDIR", RMDIR

        count_tokens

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
        keyword "AND"
        keyword "OR"
        keyword ">", TOKEN_GREATER
        keyword "=", TOKEN_EQUAL
        keyword "<"

        .segment "VECTORS"
UNFNC:

        keyword_addr "SGN", SGN, TOKEN_SGN
        keyword_addr "INT", INT
        keyword_addr "ABS", ABS
        keyword_addr "FRE", FRE
        keyword_addr "POS", POS
        keyword_addr "SQR", SQR
        keyword_addr "RND", RND
        keyword_addr "LOG", LOG
        keyword_addr "EXP", EXP
        keyword_addr "COS", COS
        keyword_addr "SIN", SIN
        keyword_addr "TAN", TAN
        keyword_addr "ATN", ATN
        keyword_addr "PEEK", PEEK
        keyword_addr "LEN", LEN, TOKEN_LEN
        keyword_addr "STR$", STR
        keyword_addr "VAL", VAL
        keyword_addr "ASC", ASC
        keyword_addr "CHR$", CHRSTR
        keyword_addr "CLOCK", CLOCK_FN
        keyword_addr "TIME$", TIMESTR_FN
        ; One-argument functions end here: from LEFT$ on, UNARY reads a
        ; string and a number.
        keyword_addr "EOF", EOF_FN
        keyword_addr "LOC", LOC_FN
        keyword_addr "LOF", LOF_FN
        keyword_addr "MKI$", MKI_FN
        keyword_addr "MKS$", MKS_FN
        keyword_addr "CVI", CVI_FN
        keyword_addr "CVS", CVS_FN
        keyword_addr "CINT", CINT_FN
        ; MKD$ and CVD come with double precision; until then they are
        ; reserved, and a Syntax error, so a type-in that uses them stops.
        keyword_addr "MKD$", SYNERR
        keyword_addr "CVD", SYNERR
        keyword_addr "LEFT$", LEFTSTR, TOKEN_LEFTSTR
        keyword_addr "RIGHT$", RIGHTSTR
        keyword_addr "MID$", MIDSTR

        keyword "GO", TOKEN_GO
        ; ERR and ERL are read like variables, not called like the
        ; functions above, so they come after them (FRM_ELEMENT).
        keyword "ERR", TOKEN_ERR
        keyword "ERL", TOKEN_ERL

        .segment "KEYWORDS_A"
TOKEN_NAME_TABLE_A_END:
        .byte 0
        .assert (TOKEN_NAME_TABLE_A_END - TOKEN_NAME_TABLE_A) < $100, error, "KEYWORDS_A byte overflow"
        .segment "DUMMY_A"
        .assert (* - DUMMY_A_START) <= 64, error, "KEYWORDS_A keyword count > 64"

        .segment "KEYWORDS_B"
TOKEN_NAME_TABLE_B_END:
        .byte 0
        .assert (TOKEN_NAME_TABLE_B_END - TOKEN_NAME_TABLE_B) < $100, error, "KEYWORDS_B byte overflow"
        .segment "DUMMY_B"
        .assert (* - DUMMY_B_START) <= 64, error, "KEYWORDS_B keyword count > 64"

; ============================================================
; Math operator dispatch table (used by FRMEVL).
; Format: precedence byte, then 2-byte routine address (-1 because
; the dispatch RTS-jumps via the address).
; ============================================================

        .segment "VECTORS"
MATHTBL:
        .byte $79
        .word FADDT-1
        .byte $79
        .word FSUBT-1
        .byte $7B
        .word FMULTT-1
        .byte $7B
        .word FDIVT-1
        .byte $7F
        .word FPWRT-1
        .byte $50
        .word TAND-1
        .byte $46
        .word OR-1
        .byte $7D
        .word NEGOP-1
        .byte $5A
        .word EQUOP-1
        .byte $64
        .word RELOPS-1
