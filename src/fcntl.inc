; The modes of open, for a table and for the calls that are made by hand.
O_RDONLY        = open_file.O_RDONLY
O_WRONLY        = open_file.O_WRONLY
O_RDWR          = open_file.O_RDWR
O_CREAT         = open_file.O_CREAT
O_TRUNC         = open_file.O_TRUNC
O_APPEND        = open_file.O_APPEND

; f_lseek with cc65's numbers: 0 is SEEK_CUR, 1 is SEEK_END and 2 is SEEK_SET.
; f_tell (file.asm) needs the 0.
LSEEK_CC65      = $1A
