; Warm-up: initialise R0..R3 = 1,2,3,4 using only the +1/-1 immediates,
; then compute 1+2+3+4 and show it on OutReg (HEX3:HEX2).

MOV  R0, #1        ; R0 = 1
MOV  R1, #1        ; R1 = 1
ADD  R1, R1        ; R1 = 2
MOV  R2, #1        ; R2 = 1
ADD  R2, R1        ; R2 = 3
MOV  R3, #1        ; R3 = 1
ADD  R3, R2        ; R3 = 4

ADD  R0, R1        ; R0 = 1+2 = 3
ADD  R0, R2        ; R0 = 3+3 = 6
ADD  R0, R3        ; R0 = 6+4 = 10 (0x0A)

MOV  R3, #-1       ; R3 = 0xFF  (address >= 128 selects OutReg)
STORE R0, [R3]     ; OutReg = R0 = 0x0A
