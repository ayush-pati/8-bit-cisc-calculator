;=============================================================================
; test_mem.asm  -  AP-8 test program for MEMORY ACCESS
;
; Used by the testbench tb_cpu_memory.v.  Values read back from the memory
; are sent to output port 00h, where the testbench checks them.
;
;   1. direct addressing            STA / LDA
;   2. register-indirect addressing MOV M,r / MOV r,M / MVI M with pointer HL
;   3. a loop that fills 16 bytes and a loop that adds them up
;   4. the stack                    PUSH / POP (last in, first out)
;   5. subroutines                  CALL / RET, two levels deep
;   6. the Flash ROM is read-only   a write to a ROM address changes nothing
;   7. the last RAM location        87FFh
;=============================================================================
P_RES    EQU 00h
P_END    EQU 03h
BUF      EQU 8100h          ; 16-byte buffer
CELL     EQU 8040h
LAST     EQU 87FFh          ; last byte of the 2K RAM
ROMBYTE  EQU 0200h          ; a location inside the Flash ROM

         ORG  0000h
         LXI  SP,#8800h

; ---- 1. direct addressing -----------------------------------------------------
         MVI  A,#5Ah
         STA  CELL          ; memory write to 8040h
         MVI  A,#00h
         LDA  CELL          ; memory read from 8040h
         OUT  P_RES         ; expect 5Ah

; ---- 2. register-indirect addressing ------------------------------------------
         LXI  H,#CELL
         MVI  B,#0C3h
         MOV  M,B           ; [8040h] = C3h
         MOV  A,M
         OUT  P_RES         ; expect C3h
         INX  H             ; HL = 8041h
         MVI  M,#77h        ; [8041h] = 77h
         MOV  C,M
         MOV  A,C
         OUT  P_RES         ; expect 77h
         LDA  CELL          ; the first byte is still there
         OUT  P_RES         ; expect C3h

; ---- 3. fill BUF[0..15] with 10h,11h,...,1Fh and add them up ------------------
         LXI  H,#BUF
         MVI  B,#10h        ; loop counter
         MVI  A,#10h        ; first value
FILL:    MOV  M,A
         INR  A
         INX  H
         DCR  B
         JNZ  FILL
         LXI  H,#BUF
         MVI  B,#10h
         MVI  A,#00h
SUM:     ADD  M             ; add a memory byte to A
         INX  H
         DCR  B
         JNZ  SUM
         OUT  P_RES         ; 10h+11h+...+1Fh = 178h -> low byte 78h
         LDA  BUF+15
         OUT  P_RES         ; expect 1Fh (last byte of the buffer)

; ---- 4. the stack ---------------------------------------------------------------
         MVI  A,#11h
         MVI  B,#22h
         MVI  C,#33h
         PUSH A             ; written to 87FFh
         PUSH B             ; written to 87FEh
         PUSH C             ; written to 87FDh
         POP  A             ; A = 33h  (last in, first out)
         OUT  P_RES
         POP  A             ; A = 22h
         OUT  P_RES
         POP  A             ; A = 11h
         OUT  P_RES

; ---- 5. subroutines, two levels ------------------------------------------------
         MVI  A,#01h
         CALL SUBA          ; SUBA adds 10h and calls SUBB, which adds 20h
         OUT  P_RES         ; expect 31h

; ---- 6. a write to the Flash ROM has no effect ---------------------------------
         MVI  A,#99h
         STA  ROMBYTE       ; WR_n pulses, but the ROM has no write input
         LDA  ROMBYTE
         OUT  P_RES         ; expect E7h (the byte stored in the ROM)

; ---- 7. the last RAM location ---------------------------------------------------
         MVI  A,#0A5h
         STA  LAST
         MVI  A,#00h
         LDA  LAST
         OUT  P_RES         ; expect A5h

         MVI  A,#0AAh
         OUT  P_END         ; end marker
         HLT

SUBA:    ADD  #10h
         CALL SUBB
         RET
SUBB:    ADD  #20h
         RET

         ORG  ROMBYTE
         DB   0E7h          ; constant data byte in the ROM
