; The error messages, one table for every dialect: GW-BASIC's numbers and
; GW-BASIC's words, as the GW-BASIC 1983 source (GWDATA.ASM, ERRTAB) has
; them; 29-30 and 68-76 as the GW-BASIC 3.2x User's Guide, Appendix A has
; them. Dialect 5 prints the words as they are here. Dialect 4 prints
; them in upper case, the old way: "?SYNTAX ERROR".
; A number missing here (28, 31-49, 56, 59, 60, 65, 77 up) is
; "Unprintable error", as in GW-BASIC.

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
define_error ,               22, "Missing operand"
define_error ,               23, "Line buffer overflow"
define_error ,               24, "Device Timeout"
define_error ,               25, "Device Fault"
define_error ,               26, "FOR Without NEXT"
define_error ,               27, "Out of Paper"
define_error ,               29, "WHILE without WEND"
define_error ,               30, "WEND without WHILE"
define_error ,               50, "FIELD overflow"
define_error ,               51, "Internal error"
define_error ERR_BADFILENUM, 52, "Bad file number"
define_error ERR_NOTFOUND,   53, "File not found"
define_error ERR_BADMODE,    54, "Bad file mode"
define_error ERR_FILEOPEN,   55, "File already open"
define_error ERR_DEVIO,      57, "Device I/O error"
define_error ,               58, "File already exists"
define_error ,               61, "Disk full"
define_error ERR_INPAST,     62, "Input past end"
define_error ,               63, "Bad record number"
define_error ERR_BADNAME,    64, "Bad file name"
define_error ERR_DIRECTFILE, 66, "Direct statement in file"
define_error ,               67, "Too many files"
define_error ,               68, "Device Unavailable"
define_error ,               69, "Communication buffer overflow"
define_error ,               70, "Permission Denied"
define_error ,               71, "Disk not Ready"
define_error ,               72, "Disk media error"
define_error ,               73, "Advanced Feature"
define_error ,               74, "Rename across disks"
define_error ,               75, "Path/File access error"
define_error ,               76, "Path not found"

end_error_table
