; The error messages, one table for every dialect: GW-BASIC 3.23's numbers
; and words, as ERROR n prints them there. The words come in two parts:
; the first, and the " error" that ends some of them. Dialect 5 prints
; both parts as they are here ("Syntax error"). Dialect 4 prints the
; first part in upper case between "?" and " ERROR", the old way:
; "?SYNTAX ERROR", "?NEXT WITHOUT FOR ERROR". define_error (macros.s)
; builds each dialect's table in its printed form.
; Only errors BASIC can raise, itself or from the OS (os_error's errno
; table, file.s, with no exceptions), have words. Any other number is
; "Unprintable error", as GW-BASIC prints for a number it has no words
; for.
; The table stores each piece of text err_pieces lists once: a message
; holds a byte 1-31 in its place, the piece's number in the list
; (macros.s define_error makes the table; err_words prints it). The
; pieces are the commonest parts of the dialect's words, longest first;
; the list only makes the table smaller, any list prints the same.
.macro err_pieces op
.if DIALECT = 4
        op      "UNDEFINED "
        op      " FUNCTION"
        op      "NOT FOUND"
        op      " WITHOUT"
        op      "ALREADY "
        op      "OUT OF "
        op      "STRING "
        op      "VERFLOW"
        op      "DEVICE "
        op      "ILLEGAL"
        op      "NUMBER"
        op      "RESUME"
        op      "DIRECT"
        op      "FILE "
        op      "WHILE"
        op      "BAD "
        op      "TOO "
        op      "NEXT"
        op      "FOR"
        op      "END"
        op      "SUB"
        op      "IN"
        op      "LE"
        op      "AT"
        op      "IS"
        op      "E "
        op      "ON"
        op      "AN"
        op      "T "
        op      "ER"
        op      "FI"
.else
        op      "Undefined "
        op      " without "
        op      "not found"
        op      "already "
        op      "verflow"
        op      "Illegal"
        op      "ut of "
        op      "number"
        op      "tring "
        op      "RESUME"
        op      "WHILE"
        op      "Devic"
        op      " func"
        op      "ile "
        op      "rror"
        op      "Bad "
        op      "tion"
        op      "WEND"
        op      "NEXT"
        op      "rec"
        op      "oo "
        op      "FOR"
        op      "in"
        op      " f"
        op      "e "
        op      "t "
        op      "at"
        op      "is"
        op      "le"
        op      "an"
        op      " o"
.endif
.endmacro

init_error_table

define_error ERR_NOFOR,       1, "NEXT without FOR"
define_error ERR_SYNTAX,      2, "Syntax", " error"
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
define_error ERR_RESUMEWO,   20, "RESUME without", " error"
define_error ERR_UNPRINT,    21, "Unprintable", " error"
define_error ERR_MISSOP,     22, "Missing operand"
define_error ERR_LBO,        23, "Line buffer overflow"
define_error ERR_NONEXT,     26, "FOR Without NEXT"
define_error ERR_NOWEND,     29, "WHILE without WEND"
define_error ERR_NOWHILE,    30, "WEND without WHILE"
define_error ERR_FIELDOV,    50, "FIELD overflow"
define_error ERR_BADFILENUM, 52, "Bad file number"
define_error ERR_NOTFOUND,   53, "File not found"
define_error ERR_BADMODE,    54, "Bad file mode"
define_error ERR_FILEOPEN,   55, "File already open"
define_error ERR_DEVIO,      57, "Device I/O", " Error"
define_error ERR_FILEEXISTS, 58, "File already exists"
define_error ERR_DISKFULL,   61, "Disk full"
define_error ERR_INPAST,     62, "Input past end"
define_error ERR_BADREC,     63, "Bad record number"
define_error ERR_BADNAME,    64, "Bad file name"
define_error ERR_DIRECTFILE, 66, "Direct statement in file"
define_error ERR_TOOMANY,    67, "Too many files"
define_error ERR_DEVUNAVAIL, 68, "Device Unavailable"
define_error ERR_ACCESS,     75, "Path/File Access", " Error"
define_error ERR_PATHNF,     76, "Path not found"

end_error_table
