; Made by tools/fpconst (see there); not edited by hand.
; A number: the exponent, then the mantissa with the sign for its top bit. A series:
; the count of terms less one, then its coefficients, the highest power first; a
; double's is two, the first in singles (fparith.s poly).
k_one = 0
k_ex0 = 0
k_ex1 = 1
k_ex2 = 2
k_ex3 = 3
k_ex4 = 4
k_ex5 = 5
k_ex6 = 6
k_ex7 = 7
k_at1 = 8
k_at2 = 9
k_at3 = 10
k_at4 = 11
k_2pi = 12
k_ln2 = 13
k_l2e = 14
k_e1 = 15
k_e2 = 16
k_e4 = 17
k_e8 = 18
k_e16 = 19
k_e32 = 20
ktl:
p_sin: .byte <unsafe(ps_sin),<unsafe(pd_sin)
p_cos: .byte <unsafe(ps_cos),<unsafe(pd_cos)
p_tan: .byte <unsafe(ps_tan),<unsafe(pd_tan)
p_atn: .byte <unsafe(ps_atn),<unsafe(pd_atn)
p_log: .byte <unsafe(ps_log),<unsafe(pd_log)
p_exp: .byte <unsafe(ps_exp),<unsafe(pd_exp)
kth:
 .byte >unsafe(ps_sin),>unsafe(pd_sin)
 .byte >unsafe(ps_cos),>unsafe(pd_cos)
 .byte >unsafe(ps_tan),>unsafe(pd_tan)
 .byte >unsafe(ps_atn),>unsafe(pd_atn)
 .byte >unsafe(ps_log),>unsafe(pd_log)
 .byte >unsafe(ps_exp),>unsafe(pd_exp)
; The series and the constants are in XRAM, the asset dialect-<label>y (fparith.s
; ldb reads them through portal 1).
.in FPX
ps_sin: .byte 3 ; error 2^-28.2
        .byte $79,$96,$C9,$81,$11
        .byte $7D,$23,$2F,$48,$F7
        .byte $80,$A5,$5D,$DC,$80
        .byte $81,$49,$0F,$DA,$97
ps_tan: .byte 4 ; error 2^-28.4
        .byte $79,$C0,$0D,$1A,$66
        .byte $7B,$A4,$30,$6D,$4A
        .byte $7D,$B0,$6D,$8F,$BD
        .byte $80,$86,$0A,$88,$39
        .byte $80,$22,$F9,$83,$62
ps_atn: .byte 2 ; error 2^-25.8
        .byte $7E,$49,$6A,$6D,$95
        .byte $7F,$AA,$A8,$23,$74
        .byte $80,$7F,$FF,$FF,$B8
ps_log: .byte 3 ; error 2^-28.9
        .byte $7F,$5D,$10,$81,$3F
        .byte $80,$13,$A3,$79,$50
        .byte $80,$76,$38,$73,$37
        .byte $82,$38,$AA,$3B,$29
ps_exp: .byte 3 ; error 2^-28.6
        .byte $7A,$1D,$99,$24,$A3
        .byte $7C,$63,$5D,$BC,$E8
        .byte $7E,$75,$FD,$EF,$E8
        .byte $80,$31,$72,$17,$ED
ps_cos: .byte 4 ; error 2^-34.3
        .byte $76,$6C,$E1,$B2,$74
        .byte $7B,$AA,$E2,$BD,$83
        .byte $7F,$01,$E0,$EE,$0E
        .byte $81,$9D,$E9,$E6,$3A
k_s:
        .byte $81,$00,$00,$00,$00
        .byte $81,$0B,$95,$C1,$E4
        .byte $81,$18,$37,$F0,$52
        .byte $81,$25,$FE,$D6,$AA
        .byte $81,$35,$04,$F3,$34
        .byte $81,$45,$67,$2A,$11
        .byte $81,$57,$44,$FC,$CB
        .byte $81,$6A,$C0,$C6,$E8
        .byte $7E,$7A,$DB,$AF,$C9
        .byte $7F,$6D,$63,$38,$2B
        .byte $80,$24,$BC,$7D,$19
        .byte $80,$49,$0F,$DA,$A2
        .byte $80,$22,$F9,$83,$6E
        .byte $80,$31,$72,$17,$F8
        .byte $81,$38,$AA,$3B,$29
        .byte $84,$20,$00,$00,$00
        .byte $87,$48,$00,$00,$00
        .byte $8E,$1C,$40,$00,$00
        .byte $9B,$3E,$BC,$20,$00
        .byte $B6,$0E,$1B,$C9,$BF
        .byte $EB,$1D,$C5,$AD,$A8
pd_cos: .byte 2 ; error 2^-64.8
        .byte $65,$D9,$32,$66,$48
        .byte $6B,$7C,$E6,$20,$AA
        .byte $71,$D3,$68,$F6,$3D
        .byte 5
        .byte $76,$70,$FA,$83,$41,$AB,$2D,$47,$EE
        .byte $7B,$AA,$E9,$E3,$F1,$E4,$87,$E9,$4E
        .byte $7F,$01,$E0,$F8,$40,$DA,$D5,$61,$B6
        .byte $81,$9D,$E9,$E6,$4D,$F2,$2E,$F2,$43
k_d:
        .byte $81,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $81,$0B,$95,$C1,$E3,$EA,$8B,$D6,$E7
        .byte $81,$18,$37,$F0,$51,$8D,$B8,$A9,$6F
        .byte $81,$25,$FE,$D6,$A9,$B1,$51,$38,$EA
        .byte $81,$35,$04,$F3,$33,$F9,$DE,$64,$84
        .byte $81,$45,$67,$2A,$11,$55,$06,$DA,$DD
        .byte $81,$57,$44,$FC,$CA,$D6,$9D,$6A,$F4
        .byte $81,$6A,$C0,$C6,$E7,$DD,$24,$39,$2F
        .byte $7E,$7A,$DB,$AF,$C9,$64,$06,$EB,$15
        .byte $7F,$6D,$63,$38,$2B,$0D,$DA,$7B,$45
        .byte $80,$24,$BC,$7D,$19,$34,$F7,$09,$24
        .byte $80,$49,$0F,$DA,$A2,$21,$68,$C2,$35
        .byte $80,$22,$F9,$83,$6E,$4E,$44,$15,$2A
        .byte $80,$31,$72,$17,$F7,$D1,$CF,$79,$AC
        .byte $81,$38,$AA,$3B,$29,$5C,$17,$F0,$BC
        .byte $84,$20,$00,$00,$00,$00,$00,$00,$00
        .byte $87,$48,$00,$00,$00,$00,$00,$00,$00
        .byte $8E,$1C,$40,$00,$00,$00,$00,$00,$00
        .byte $9B,$3E,$BC,$20,$00,$00,$00,$00,$00
        .byte $B6,$0E,$1B,$C9,$BF,$04,$00,$00,$00
        .byte $EB,$1D,$C5,$AD,$A8,$2B,$70,$B5,$9E
pd_sin: .byte 2 ; error 2^-68.9
        .byte $62,$B6,$2C,$66,$13
        .byte $68,$74,$77,$63,$CE
        .byte $6E,$F1,$83,$A5,$A1
        .byte 5
        .byte $74,$28,$3C,$1A,$42,$E1,$6A,$D0,$6F
        .byte $79,$99,$69,$66,$73,$15,$5D,$E8,$DA
        .byte $7D,$23,$35,$E3,$3B,$AD,$56,$C6,$EA
        .byte $80,$A5,$5D,$E7,$31,$2D,$F2,$95,$DA
        .byte $81,$49,$0F,$DA,$A2,$21,$68,$C2,$35
pd_tan: .byte 3 ; error 2^-64.1
        .byte $6D,$E7,$E0,$F3,$25
        .byte $6F,$98,$0D,$D5,$6F
        .byte $71,$A3,$EC,$93,$77
        .byte $73,$A2,$EF,$2E,$92
        .byte 7
        .byte $75,$A3,$04,$37,$C0,$A4,$63,$18,$6E
        .byte $77,$A3,$22,$FF,$C4,$23,$E3,$EA,$D0
        .byte $79,$A3,$A3,$A0,$83,$29,$A2,$BD,$66
        .byte $7B,$A5,$CD,$17,$9A,$04,$BF,$C0,$E5
        .byte $7D,$B0,$64,$29,$CE,$0E,$F2,$19,$4D
        .byte $80,$86,$0A,$91,$C1,$6B,$9B,$28,$9F
        .byte $80,$22,$F9,$83,$6E,$4E,$44,$15,$29
pd_atn: .byte 2 ; error 2^-59.0
        .byte $7D,$16,$47,$18,$17
        .byte $7D,$BA,$06,$F3,$6E
        .byte $7D,$63,$8D,$CD,$4D
        .byte 4
        .byte $7E,$92,$49,$24,$47,$1B,$72,$62,$E7
        .byte $7E,$4C,$CC,$CC,$CC,$9A,$B9,$E1,$3A
        .byte $7F,$AA,$AA,$AA,$AA,$AA,$A4,$69,$16
        .byte $80,$7F,$FF,$FF,$FF,$FF,$FF,$FF,$DF
pd_log: .byte 2 ; error 2^-65.3
        .byte $7E,$43,$F6,$76,$5C
        .byte $7E,$43,$B8,$DE,$87
        .byte $7E,$63,$51,$59,$40
        .byte 6
        .byte $7F,$06,$4D,$2C,$9F,$90,$35,$A5,$04
        .byte $7F,$24,$25,$8A,$24,$C6,$17,$75,$31
        .byte $7F,$53,$0B,$B1,$53,$83,$2B,$45,$3C
        .byte $80,$13,$BB,$62,$87,$7C,$FE,$D6,$FD
        .byte $80,$76,$38,$4E,$E1,$D0,$1F,$E2,$E2
        .byte $82,$38,$AA,$3B,$29,$5C,$17,$F0,$BE
pd_exp: .byte 3 ; error 2^-62.2
        .byte $6D,$31,$62,$6F,$24
        .byte $70,$7F,$E9,$68,$7C
        .byte $74,$21,$84,$89,$78
        .byte $77,$2E,$C3,$FF,$38
        .byte 4
        .byte $7A,$1D,$95,$5B,$7D,$D2,$78,$EE,$94
        .byte $7C,$63,$58,$46,$B8,$25,$0C,$D1,$00
        .byte $7E,$75,$FD,$EF,$FC,$16,$2C,$75,$3C
        .byte $80,$31,$72,$17,$F7,$D1,$CF,$79,$A8
.end
