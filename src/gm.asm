; The standard instruments, the asset dialect-gm: read by the sound into
; XRAM at XR_GM with the loader's SYS_MODE_XRAM (system.inc). One asset
; for both dialects, built by tools/build_basic.py.
;
; The Fat Man's 2-operator bank, by way of playmidi's src/gm_bank.h
; (gm_melodic, gm_drums), with each carrier's TL set so the sounds are
; level with each other (measured: ISO 226 weighted RMS). Each
; instrument in the bank's order: the modulator's 20, 40, 60, 80 and E0
; registers, the carrier's, then C0 (sound.inc). The bank's note offsets
; are all 0 and are left out. The drums follow the 128: B, the bank's
; melodic drum 35 whole; S, M, C and H, one operator each, picked by ear
; in rhythm mode (drumkit v2). M is drum 45's carrier at ML 1;
; C a ride-like ping on waveform 1; H an open hi-hat. Their pitches are the drum
; part's @BD, @SH and @MC (snd.s SND_INIT).
;
;   SPDX-License-Identifier: MIT
;
;   OPL2 General MIDI patch bank derived from the 2-operator
;   "The Fat Man" bank (K. Weston Phelan & George Alistair Sanger),
;   via libADLMIDI (https://github.com/Wohlstand/libADLMIDI).
;
;   The Fat Man tone data:
;     Copyright (c) 1993-2025 The Fat Man (TM) -- MIT License.
;
; and playmidi's LICENSE on it:
;
;   The General MIDI instrument data in src/gm_bank.h is derived from the
;   2-operator "The Fat Man" FM bank, converted from libADLMIDI's
;   fatman-2op.wopl. That bank is licensed under the MIT License:
;
;     Tone libraries for OPL2 and OPL3 chips produced by The Fat Man.
;     Developed by K. Weston Phelan and George Alistair Sanger.
;     Copyright (c) 1993-2025 The Fat Man (TM).
;
;   libADLMIDI (https://github.com/Wohlstand/libADLMIDI) was used as the
;   source of the bank file and the WOPL format; its WOPL tooling is
;   likewise MIT.
;
; The MIT License's terms (playmidi's LICENSE):
;
;   Permission is hereby granted, free of charge, to any person obtaining
;   a copy of this software and associated documentation files (the
;   "Software"), to deal in the Software without restriction, including
;   without limitation the rights to use, copy, modify, merge, publish,
;   distribute, sublicense, and/or sell copies of the Software, and to
;   permit persons to whom the Software is furnished to do so, subject to
;   the following conditions:
;
;   The above copyright notice and this permission notice shall be
;   included in all copies or substantial portions of the Software.
;
;   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;   EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;   MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;   NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
;   LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
;   OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
;   WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

.include "inc/sound.inc"

; An overlay needs a place in RAM. This one never goes there, so it has
; the address that it has in XRAM.
.region gm_place, at=XR_GM
.overlay gm, in=gm_place, holds=GM
.asset "dialect-gm", word(gm.start), gm

.segment GM
gm_ins:
        .byte   $01, $8F, $F2, $F4, $00, $01, $08, $F2, $F7, $00, $08 ;   0
        .byte   $01, $4B, $F2, $F4, $00, $01, $07, $F2, $F7, $00, $08 ;   1
        .byte   $01, $49, $F2, $F4, $00, $01, $08, $F2, $F6, $00, $08 ;   2
        .byte   $81, $12, $F2, $F7, $00, $41, $07, $F2, $F7, $00, $06 ;   3
        .byte   $01, $57, $F1, $F7, $00, $01, $05, $F2, $F7, $00, $00 ;   4
        .byte   $01, $93, $F1, $F7, $00, $01, $07, $F2, $F7, $00, $00 ;   5
        .byte   $01, $80, $A1, $F2, $00, $16, $04, $F2, $F5, $00, $08 ;   6
        .byte   $01, $92, $C2, $F8, $00, $01, $06, $C2, $F8, $00, $0A ;   7
        .byte   $0C, $5C, $F6, $F4, $00, $81, $01, $F3, $F5, $00, $00 ;   8
        .byte   $07, $97, $F3, $F2, $00, $11, $80, $F2, $F1, $00, $02 ;   9
        .byte   $17, $21, $54, $F4, $00, $01, $04, $F4, $F4, $00, $02 ;  10
        .byte   $98, $62, $F3, $F6, $00, $81, $01, $F2, $F6, $00, $00 ;  11
        .byte   $18, $23, $F6, $F6, $00, $01, $03, $E7, $F7, $00, $00 ;  12
        .byte   $15, $91, $F6, $F6, $00, $01, $05, $F6, $F6, $00, $04 ;  13
        .byte   $45, $59, $D3, $F3, $00, $81, $80, $A3, $F3, $00, $0C ;  14
        .byte   $03, $49, $75, $F5, $01, $81, $80, $B5, $F5, $00, $04 ;  15
        .byte   $71, $92, $F6, $14, $00, $31, $07, $F1, $07, $00, $02 ;  16
        .byte   $72, $14, $C7, $58, $00, $30, $05, $C7, $08, $00, $02 ;  17
        .byte   $70, $44, $AA, $18, $00, $B1, $05, $8A, $08, $00, $04 ;  18
        .byte   $23, $93, $97, $23, $01, $B1, $00, $55, $14, $00, $04 ;  19
        .byte   $61, $13, $97, $04, $01, $B1, $80, $55, $04, $00, $00 ;  20
        .byte   $24, $48, $98, $2A, $01, $B1, $03, $46, $1A, $00, $0C ;  21
        .byte   $61, $13, $91, $06, $01, $21, $04, $61, $07, $00, $0A ;  22
        .byte   $21, $13, $71, $06, $00, $A1, $80, $61, $07, $00, $06 ;  23
        .byte   $02, $9C, $F3, $94, $01, $41, $80, $F3, $C8, $00, $0C ;  24
        .byte   $03, $54, $F3, $9A, $01, $11, $06, $F1, $E7, $00, $0C ;  25
        .byte   $23, $5F, $F1, $3A, $00, $21, $06, $F2, $F8, $00, $00 ;  26
        .byte   $03, $87, $F6, $22, $01, $21, $81, $F3, $F8, $00, $06 ;  27
        .byte   $03, $47, $F9, $54, $00, $21, $05, $F6, $3A, $00, $00 ;  28
        .byte   $23, $4A, $91, $41, $01, $21, $06, $84, $19, $00, $08 ;  29
        .byte   $23, $4A, $95, $19, $01, $21, $06, $94, $19, $00, $08 ;  30
        .byte   $09, $A1, $20, $4F, $00, $84, $81, $D1, $F8, $00, $08 ;  31
        .byte   $21, $1E, $94, $06, $00, $A2, $03, $C3, $A6, $00, $02 ;  32
        .byte   $31, $12, $F1, $28, $00, $31, $06, $F1, $18, $00, $0A ;  33
        .byte   $31, $8D, $F1, $E8, $00, $31, $07, $F1, $78, $00, $0A ;  34
        .byte   $31, $5B, $51, $28, $00, $32, $07, $71, $48, $00, $0C ;  35
        .byte   $01, $8B, $A1, $9A, $00, $21, $40, $F2, $DF, $00, $08 ;  36
        .byte   $21, $8B, $A2, $16, $00, $21, $09, $A1, $DF, $00, $08 ;  37
        .byte   $31, $8B, $F4, $E8, $00, $31, $06, $F1, $78, $00, $0A ;  38
        .byte   $31, $12, $F1, $28, $00, $31, $06, $F1, $18, $00, $0A ;  39
        .byte   $31, $15, $DD, $13, $01, $21, $02, $56, $26, $00, $08 ;  40
        .byte   $31, $16, $DD, $13, $01, $21, $05, $66, $06, $00, $08 ;  41
        .byte   $71, $49, $D1, $1C, $01, $31, $06, $61, $0C, $00, $08 ;  42
        .byte   $21, $4D, $71, $12, $01, $23, $83, $72, $06, $00, $02 ;  43
        .byte   $F1, $40, $F1, $21, $01, $E1, $00, $6F, $16, $00, $02 ;  44
        .byte   $02, $1A, $F5, $75, $01, $01, $80, $85, $35, $00, $00 ;  45
        .byte   $02, $1D, $F5, $75, $01, $01, $80, $F3, $F4, $00, $00 ;  46
        .byte   $10, $41, $F5, $05, $01, $11, $04, $F2, $C3, $00, $02 ;  47
        .byte   $21, $9B, $B1, $25, $01, $A2, $06, $72, $08, $00, $0E ;  48
        .byte   $A1, $98, $7F, $03, $01, $21, $00, $3F, $07, $01, $00 ;  49
        .byte   $A1, $93, $C1, $12, $00, $61, $06, $4F, $05, $00, $0A ;  50
        .byte   $21, $18, $C1, $22, $00, $61, $04, $4F, $05, $00, $0C ;  51
        .byte   $31, $5B, $F4, $15, $00, $72, $82, $8A, $05, $00, $00 ;  52
        .byte   $A1, $90, $74, $39, $00, $61, $06, $71, $67, $00, $00 ;  53
        .byte   $71, $57, $54, $05, $00, $72, $08, $7A, $05, $00, $0C ;  54
        .byte   $90, $00, $54, $63, $00, $41, $03, $A5, $45, $00, $08 ;  55
        .byte   $21, $92, $85, $17, $00, $21, $03, $8F, $09, $00, $0C ;  56
        .byte   $21, $94, $75, $17, $00, $21, $03, $8F, $09, $00, $0C ;  57
        .byte   $21, $94, $76, $15, $00, $61, $04, $82, $37, $00, $0C ;  58
        .byte   $31, $43, $9E, $17, $01, $21, $00, $62, $2C, $01, $02 ;  59
        .byte   $21, $9B, $61, $6A, $00, $21, $05, $7F, $0A, $00, $02 ;  60
        .byte   $61, $8A, $75, $1F, $00, $22, $07, $74, $0F, $00, $08 ;  61
        .byte   $A1, $86, $72, $55, $01, $21, $80, $71, $18, $00, $00 ;  62
        .byte   $21, $4D, $54, $3C, $00, $21, $01, $A6, $1C, $00, $08 ;  63
        .byte   $31, $8F, $93, $02, $01, $61, $05, $72, $0B, $00, $08 ;  64
        .byte   $31, $8E, $93, $03, $01, $61, $05, $72, $09, $00, $08 ;  65
        .byte   $31, $91, $93, $03, $01, $61, $04, $82, $09, $00, $0A ;  66
        .byte   $31, $8E, $93, $0F, $01, $61, $04, $72, $0F, $00, $0A ;  67
        .byte   $21, $4B, $AA, $16, $01, $21, $05, $8F, $0A, $00, $08 ;  68
        .byte   $31, $90, $7E, $17, $01, $21, $00, $8B, $0C, $01, $06 ;  69
        .byte   $31, $81, $75, $19, $01, $32, $07, $61, $19, $00, $00 ;  70
        .byte   $32, $90, $9B, $21, $00, $21, $07, $72, $17, $00, $04 ;  71
        .byte   $E1, $1F, $85, $5F, $00, $E1, $00, $65, $1A, $00, $00 ;  72
        .byte   $E1, $46, $88, $5F, $00, $E1, $00, $65, $1A, $00, $00 ;  73
        .byte   $A1, $9C, $75, $1F, $00, $21, $05, $75, $0A, $00, $02 ;  74
        .byte   $31, $8B, $84, $58, $00, $21, $05, $65, $1A, $00, $00 ;  75
        .byte   $E1, $4C, $66, $56, $00, $A1, $00, $65, $26, $00, $00 ;  76
        .byte   $62, $CB, $76, $46, $00, $A1, $00, $55, $36, $00, $00 ;  77
        .byte   $62, $9C, $57, $07, $00, $A1, $03, $56, $07, $00, $0B ;  78
        .byte   $62, $96, $77, $07, $00, $A1, $03, $76, $07, $00, $0B ;  79
        .byte   $22, $59, $FF, $03, $02, $21, $07, $FF, $0F, $00, $00 ;  80
        .byte   $21, $0E, $FF, $0F, $01, $21, $00, $FF, $0F, $01, $00 ;  81
        .byte   $22, $46, $86, $55, $00, $21, $81, $64, $18, $00, $00 ;  82
        .byte   $21, $45, $66, $12, $00, $A1, $07, $96, $0A, $00, $00 ;  83
        .byte   $21, $8B, $92, $2A, $01, $22, $08, $91, $2A, $00, $00 ;  84
        .byte   $A2, $9E, $DF, $05, $00, $61, $40, $6F, $07, $00, $02 ;  85
        .byte   $20, $1A, $EF, $01, $00, $60, $00, $8F, $06, $02, $00 ;  86
        .byte   $21, $8F, $F1, $29, $00, $21, $82, $F4, $09, $00, $0A ;  87
        .byte   $77, $A5, $53, $94, $00, $A1, $03, $A0, $05, $00, $02 ;  88
        .byte   $61, $1F, $A8, $11, $00, $B1, $80, $25, $03, $00, $0A ;  89
        .byte   $61, $17, $91, $34, $00, $61, $03, $55, $16, $00, $0C ;  90
        .byte   $71, $5D, $54, $01, $00, $72, $08, $6A, $03, $00, $00 ;  91
        .byte   $21, $97, $21, $43, $00, $A2, $05, $42, $35, $00, $08 ;  92
        .byte   $A1, $1C, $A1, $77, $01, $21, $00, $31, $47, $01, $00 ;  93
        .byte   $21, $89, $11, $33, $00, $61, $04, $42, $25, $00, $0A ;  94
        .byte   $A1, $15, $11, $47, $01, $21, $05, $CF, $07, $00, $00 ;  95
        .byte   $3A, $CE, $F8, $F6, $00, $51, $03, $86, $02, $00, $02 ;  96
        .byte   $21, $15, $21, $23, $01, $21, $04, $41, $13, $00, $00 ;  97
        .byte   $06, $5B, $74, $95, $00, $01, $04, $A5, $72, $00, $00 ;  98
        .byte   $22, $92, $B1, $81, $00, $61, $82, $F2, $26, $00, $0C ;  99
        .byte   $41, $4D, $F1, $51, $01, $42, $07, $F2, $F5, $00, $00 ; 100
        .byte   $61, $94, $11, $51, $01, $A3, $81, $11, $13, $00, $06 ; 101
        .byte   $61, $8C, $11, $31, $00, $A1, $81, $1D, $03, $00, $06 ; 102
        .byte   $A4, $4C, $F3, $73, $01, $61, $08, $81, $23, $00, $04 ; 103
        .byte   $02, $85, $D2, $53, $00, $07, $01, $F2, $F6, $01, $00 ; 104
        .byte   $11, $0C, $A3, $11, $01, $13, $80, $A2, $E5, $00, $00 ; 105
        .byte   $11, $06, $F6, $41, $01, $11, $00, $F2, $E6, $02, $04 ; 106
        .byte   $93, $91, $D4, $32, $00, $91, $00, $EB, $11, $01, $08 ; 107
        .byte   $04, $4F, $FA, $56, $00, $01, $03, $C2, $05, $00, $0C ; 108
        .byte   $21, $49, $7C, $20, $00, $22, $01, $6F, $0C, $01, $06 ; 109
        .byte   $31, $85, $DD, $33, $01, $21, $01, $56, $16, $00, $0A ; 110
        .byte   $20, $04, $DA, $05, $02, $21, $83, $8F, $0B, $00, $06 ; 111
        .byte   $05, $6A, $F1, $E5, $00, $03, $82, $C3, $E5, $00, $06 ; 112
        .byte   $07, $15, $EC, $26, $00, $02, $03, $F8, $16, $00, $0A ; 113
        .byte   $05, $9D, $67, $35, $00, $01, $03, $DF, $05, $00, $08 ; 114
        .byte   $18, $96, $FA, $28, $00, $12, $01, $F8, $E5, $00, $0A ; 115
        .byte   $10, $86, $A8, $07, $00, $00, $04, $FA, $03, $00, $06 ; 116
        .byte   $11, $41, $F8, $47, $02, $10, $01, $F3, $03, $00, $04 ; 117
        .byte   $01, $8E, $F1, $06, $02, $10, $03, $F3, $02, $00, $0E ; 118
        .byte   $0E, $00, $1F, $00, $00, $C0, $00, $1F, $FF, $03, $0E ; 119
        .byte   $06, $80, $F8, $24, $00, $03, $80, $56, $84, $02, $0E ; 120
        .byte   $0E, $00, $F8, $00, $00, $D0, $00, $34, $04, $03, $0E ; 121
        .byte   $0E, $00, $F6, $00, $00, $C0, $00, $1F, $02, $03, $0E ; 122
        .byte   $D5, $95, $37, $A3, $00, $DA, $40, $56, $37, $00, $00 ; 123
        .byte   $35, $5C, $B2, $61, $02, $14, $07, $F4, $15, $00, $0A ; 124
        .byte   $0E, $00, $F6, $00, $00, $D0, $00, $4F, $F5, $03, $0E ; 125
        .byte   $26, $00, $FF, $01, $00, $E4, $00, $12, $16, $01, $0E ; 126
        .byte   $00, $00, $F3, $F0, $00, $00, $00, $F6, $C9, $02, $0E ; 127
gm_drum:
        .byte   $10, $44, $F8, $77, $02, $11, $05, $F3, $06, $00, $08 ; B: drum 35
        .byte   $00, $04, $F7, $56, $02 ; S: drumkit's S2
        .byte   $01, $00, $F6, $06, $00 ; M: drumkit's T1
        .byte   $03, $00, $F6, $35, $01 ; C: drumkit's C5
        .byte   $12, $00, $F8, $35, $02 ; H: drumkit's kit C open hat
gm_end:
.assert gm_drum - gm_ins == 128 * GM_INS, "gm.s: 128 instruments"
.assert gm_end - gm_ins == GM_SIZE, "gm.s: GM_SIZE bytes"
