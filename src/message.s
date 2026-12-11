.segment "CODE"

; Dialect 4 prints messages the old way, in upper case: "?SYNTAX ERROR IN
; 10", "OK", "BREAK IN 10". Dialect 5 prints them as GW-BASIC does:
; "Syntax error in 10", "Ok", "Break in 10".
.if DIALECT = 4
QT_ERROR:
    .byte   " ERROR", 0

QT_IN:
    .byte   " IN", 0

QT_OK:
    .byte   CR, LF, "OK", CR, LF, 0

QT_BREAK:
    .byte   CR, LF, "BREAK", 0
.else
QT_IN:
    .byte   " in", 0

QT_OK:
    .byte   CR, LF, "Ok", CR, LF, 0

QT_BREAK:
    .byte   CR, LF, "Break", 0
.endif
