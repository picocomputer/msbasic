; The modes of open, for a table and for the calls that are made by hand.
O_RDONLY        = open.O_RDONLY
O_WRONLY        = open.O_WRONLY
O_RDWR          = open.O_RDWR
O_CREAT         = open.O_CREAT
O_TRUNC         = open.O_TRUNC
O_APPEND        = open.O_APPEND

; f_lseek with cc65's numbers: 0 is SEEK_CUR, 1 is SEEK_END and 2 is SEEK_SET.
; f_tell (file.asm) needs the 0.
LSEEK_CC65      = $1A
