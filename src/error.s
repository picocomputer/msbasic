; The error messages, one table for every dialect: GW-BASIC's numbers and
; GW-BASIC's words, as the GW-BASIC 1983 source (GWDATA.ASM, ERRTAB) has
; them; 29-30 and 68-75 as the GW-BASIC 3.2x User's Guide, Appendix A has
; them. Dialect 5 prints the words as they are here. Dialect 4 prints
; them in upper case, the old way: "?SYNTAX ERROR".
; Only errors some build raises, or a later step will (29, 30), have
; words. A number missing here (24, 25, 27, 28, 31-49, 51, 56, 59, 60,
; 65, 69-74, 77 up) is "Unprintable error", as in GW-BASIC. Left out:
; 24, 25, 27 and 69 (no COM or LPT devices), 70-72 (the RIA reports
; write-protect and not-ready as 75 and 68), 51 (GW-BASIC never raises
; it), 73 (no feature stubs), 74 (the OS reports a rename across
; drives as itself decides). OS errors come through one table
; (os_error in file.s), with no exceptions. 75 and 76 are GW-BASIC
; 3.23's words.

init_error_table

define_error ERR_NOFOR,       1, "NEXT without FOR"
define_error ERR_SYNTAX,      2, "Syntax error"
define_error ERR_NOGOSUB,     3, "RETURN without GOSUB"
define_error ERR_NODATA,      4, "Out of DATA"
define_error ERR_ILLQTY,      5, "Illegal function call"
define_error ERR_OVERFLOW,    6, "Overflow"
define_error ERR_MEMFULL,     7, "Out of memory"
define_error ERR_UNDEFSTAT,   8, "Undefined line number"
define_error ERR_BADSUBS,     9, "Subscript out of range"
define_error ERR_REDIMD,     10, "Duplicate Definition"
define_error ERR_ZERODIV,    11, "Division by zero"
define_error ERR_ILLDIR,     12, "Illegal direct"
define_error ERR_BADTYPE,    13, "Type mismatch"
define_error ERR_STRSPACE,   14, "Out of string space"
define_error ERR_STRLONG,    15, "String too long"
define_error ERR_FRMCPX,     16, "String formula too complex"
define_error ERR_CANTCONT,   17, "Can't continue"
define_error ERR_UNDEFFN,    18, "Undefined user function"
define_error ERR_NORESUME,   19, "No RESUME"
define_error ERR_RESUMEWO,   20, "RESUME without error"
define_error ERR_UNPRINT,    21, "Unprintable error"
define_error ERR_MISSOP,     22, "Missing operand"
define_error ERR_LBO,        23, "Line buffer overflow"
define_error ERR_NONEXT,     26, "FOR Without NEXT"
define_error ,               29, "WHILE without WEND"
define_error ,               30, "WEND without WHILE"
define_error ERR_FIELDOV,    50, "FIELD overflow"
define_error ERR_BADFILENUM, 52, "Bad file number"
define_error ERR_NOTFOUND,   53, "File not found"
define_error ERR_BADMODE,    54, "Bad file mode"
define_error ERR_FILEOPEN,   55, "File already open"
define_error ERR_DEVIO,      57, "Device I/O error"
define_error ERR_FILEEXISTS, 58, "File already exists"
define_error ERR_DISKFULL,   61, "Disk full"
define_error ERR_INPAST,     62, "Input past end"
define_error ERR_BADREC,     63, "Bad record number"
define_error ERR_BADNAME,    64, "Bad file name"
define_error ERR_DIRECTFILE, 66, "Direct statement in file"
define_error ERR_TOOMANY,    67, "Too many files"
define_error ERR_DEVUNAVAIL, 68, "Device Unavailable"
define_error ERR_ACCESS,     75, "Path/File access error"
define_error ERR_PATHNF,     76, "Path not found"

end_error_table
