.zeropage

.if DIALECT = 5
RNDSEED:       .res 3          ; GW-BASIC's 24-bit X (rnd.s)
.else
RNDSEED:       .res BYTES_FP
.endif
LINNUM:        .res 2
CHARAC:        .res 1
ENDCHR:        .res 1
EOLPNTR:       .res 1
DIMFLG:        .res 1
VALTYP:        .res 2
DATAFLG:       .res 1
SUBFLG:        .res 1
INPUTFLG:      .res 1
CPRMASK:       .res 1
Z14:           .res 1
CURDVC:        .res 1
POSX:          .res 1
TEMPPT:        .res 1
LASTPT:        .res 2
TEMPST:        .res 3*NUMTMP
INDEX:         .res 2
DEST:          .res 2
RESULT:        .res BYTES_FP
RESULT_LAST  = RESULT + BYTES_FP-1
VARTAB:        .res 2
ARYTAB:        .res 2
STREND:        .res 2
FRETOP:        .res 2
FRESPC:        .res 2
CURLIN:        .res 2
OLDLIN:        .res 2
OLDTEXT:       .res 2
Z8C:           .res 2
DATPTR:        .res 2
INPTR:         .res 2
VARNAM:        .res 2
VARPNT:        .res 2
FORPNT:        .res 2
LASTOP:        .res 2
TXPSV:         .res 2
CPRTYP:        .res 1
FNCNAM:
TEMP3:         .res 2 ; spans +DSCPTR (a 4-byte FP temp)
TOKBASE      = TEMP3 ; tokenizer: the keyword name it tries (program.s).
                     ; TEMP3's only other writers are FPWRT and TAN —
                     ; expression evaluation, never live during
                     ; PARSE_INPUT_LINE or LIST. LIST's numbers go
                     ; through FOUT and FIN, which touch no TEMPs.
DSCPTR:        .res 2
DSCLEN:        .res 2
JMPADRS      = DSCLEN + 1
Z52:           .res 1
ARGEXTENSION:  .res 1
TEMP1:         .res 1 ; spans +HIGHDS+HIGHTR
inbuf_off    = TEMP1 ; chrout_buf's INBUF write offset (extra.s)
TEMP1X       = TEMP1+(5-BYTES_FP) ; FP rounding scratch (float.s, trig.s)
; TEMP1's users are mutually exclusive. FP's 4-byte rounding scratch
; (TEMP1X..TEMP1X+BYTES_FP-1 = HIGHDS..HIGHTR+1) is written only by
; POLYNOMIAL_ODD and TAN — expression evaluation; it no longer
; reaches TEMP1 itself, and FOUT touches no TEMPs anyway, so the
; LINPRTNS call inside tab completion's LIST capture can't clobber
; inbuf_off.
; LOAD's per-line counter (loadsave.s, init.s) is live only while
; getln_vec is hooked to lsav_load_chrin, where tab completion can't
; fire; line insertion between LOADed lines is safe because BLT uses
; HIGHDS/HIGHTR (TEMP1+1..+4, not TEMP1) and REASON saves/restores
; TEMP1..FAC-1 around GARBAG.
HIGHDS:        .res 2
HIGHTR:        .res 2
TEMP2:         .res 1 ; spans +INDX+LOWTR
TOKBASE_TOKEN = TEMP2 ; tokenizer: which list, $00 or $FF (program.s).
LSTATE       = TEMP2 ; LIST: tokens, DATA, string or remark (program.s).
                      ; TEMP2's only other writer is the POLYNOMIAL
                      ; series loop — never live while tokenizing or
                      ; listing (the keyword search calls only
                      ; dialect_upper; the cruncher's FIN, and LIST's
                      ; numbers through num_list, FOUT's digits read back
                      ; by FIN, never reach it).
INDX:
TMPEXP:        .res 1
EXPON:         .res 1
LOWTR:
LOWTRX:        .res 1
EXPSGN:        .res 1
FAC:           .res BYTES_FP
FAC_LAST     = FAC + BYTES_FP-1
.if DOUBLES
FACLO:         .res BYTES_DBL-BYTES_FP  ; a double's low mantissa bytes:
                                        ; FAC+1 to FAC+7 is its mantissa
.endif
FACSIGN:       .res 1
SERLEN:        .res 1
SHIFTSIGNEXT:  .res 1
ARG:           .res BYTES_FP
ARG_LAST     = ARG + BYTES_FP-1
.if DOUBLES
ARGLO:         .res BYTES_DBL-BYTES_FP
.endif
ARGSIGN:       .res 1
STRNG1:        .res 2
SGNCPR       = STRNG1
FACEXTENSION = STRNG1+1
STRNG2:        .res 2
fp_sticky:     .res 1   ; not 0: bits fell off below FACEXTENSION in the
                        ; arithmetic now under way (float.s, ROUND_FAC)
pw_sp:         .res 1   ; X^Y with Y < 0: the SP OVERFLOW unwinds to, so
                        ; X^|Y| overflowing makes X^Y 0; 0 = not armed

.if DOUBLES
ARGTYP:        .res 1   ; the left operand's VALTYP, with ARG (eval.s)
DRES:          .res BYTES_DBL ; a double product or quotient (double.s)
.endif

tty_fd:        .res 1   ; fd for RP6502 tty: device
con_fd:        .res 1   ; fd for RP6502 con: device
out_fd:        .res 1   ; current output fd; tty_fd by default
in_fd:         .res 1   ; current input fd; tty_fd by default
lsav_fd:       .res 1   ; SAVE/LOAD active fd
getln_vec:     .res 2   ; GETLN indirection; CHRIN by default, swapped by LOAD
chrout_vec:    .res 2   ; CHROUT dispatch target: chrout_fd (default), chrout_buf
                        ; (tab completion), or chrout_pager (LIST --More-- hook).
more_height:   .res 1   ; LIST pager: terminal rows
more_width:    .res 1   ; LIST pager: terminal cols
more_rows_left:.res 1   ; LIST pager: rows of headroom before next --More--
more_col:      .res 1   ; LIST pager: tracked column 0..more_width
input_fin_sp:  .res 1   ; INPUT's SP while FIN parses a reply, so OVERFLOW
                        ; can unwind to ?REDO FROM START; 0 = not armed
auto_run:      .res 1   ; cold-boot auto-load + RUN state machine
                        ;   0   = idle (normal LOAD)
                        ;   1   = auto-load mode (file read in progress)
                        ;   2..4 = post-EOF emitting "UN\r" through INLIN
                        ;          (the 'R' is emitted directly from
                        ;          the EOF→start_auto_run handoff)

; Error trapping (ON ERROR GOTO, RESUME, ERR, ERL), as GW-BASIC keeps it.
SAVTXT:        .res 2   ; TXTPTR at the start of the statement running now
SAVSTK:        .res 1   ; SP at the start of that statement: a trapped
                        ; error unwinds to it, so FOR and GOSUB survive
TRAPPTR:       .res 2   ; ON ERROR GOTO line's address less 1 (a TXTPTR);
                        ; high byte 0 = no trap (program text is at $0200 up)
ONEFLG:        .res 1   ; bit 7 set while a trap's handler runs
ERRNUM:        .res 1   ; ERR
ERRLIN:        .res 2   ; ERL; $FFFF for a direct statement
ERRTXT:        .res 2   ; SAVTXT of the statement that failed, for RESUME
trcflg:        .res 1   ; bit 7: TRON's trace is on
fn_p:          .res 2   ; FN calls (misc2.s): the definition's text,
fn_c:          .res 2   ; the caller's text,
fn_a:          .res 2   ; a parameter's name,
fn_n:          .res 1   ; the arguments counted,
fn_cur:        .res 1   ; the running call's parameters: how many,
fn_blk:        .res 1   ; and where the first is (SP-1)
FNSTK:         .res 1   ; every FN entry on the stack, linked, newest
                        ; first, 0 = none: GARBAG's roots
fn_sdsc:       .res 3   ; a string argument's descriptor, made its own
val_end:       .res 2   ; the byte VAL zeroed after its string, high
val_byte:      .res 1   ; byte 0 = none: an error puts it back
rb_ptr:        .res 2   ; a random file's record buffer, for PRINT #,
                        ; WRITE #, INPUT # and LINE INPUT # on it (file.s)
.if DIALECT = 5
ovf_mode:      .res 1   ; overflow messages: 0 print every one; 1 print
                        ; one, then 2: print no more (GW-BASIC's FLGOVC)
.endif
