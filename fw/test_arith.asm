;=============================================================================
; test_arith.asm  -  AP-8 test program for the arithmetic / logic instructions
;
; Used by the testbench tb_cpu_arith.v.  After every operation the subroutine
; REPORT sends the result (register A) to output port 00h and the flag byte
; (S Z 0 0 0 0 0 CY) to output port 01h, where the testbench checks them.
; For MUL the high byte of the product (register B) is sent to port 02h.
;=============================================================================
P_RES    EQU 00h            ; result
P_FLG    EQU 01h            ; flag byte
P_HI     EQU 02h            ; high byte of a product
P_END    EQU 03h            ; end-of-test marker
VAR1     EQU 8010h          ; two RAM variables used as memory operands
VAR2     EQU 8011h

         ORG  0000h
         LXI  SP,#8800h
         MVI  A,#25h
         STA  VAR1          ; [8010h] = 25h
         MVI  A,#20h
         STA  VAR2          ; [8011h] = 20h
         LXI  H,#VAR1       ; HL points to VAR1

; ---- ADD in the four addressing modes ---------------------------------------
         MVI  A,#12h
         MVI  B,#34h
         ADD  B             ; register        12h + 34h = 46h
         CALL REPORT
         MVI  A,#0FFh
         MVI  C,#01h
         ADD  C             ; register        FFh + 01h = 00h, CY = 1, Z = 1
         CALL REPORT
         MVI  A,#40h
         ADD  A             ; register        40h + 40h = 80h, S = 1
         CALL REPORT
         MVI  A,#1Bh
         ADD  M             ; reg. indirect   1Bh + [HL]=25h = 40h
         CALL REPORT
         MVI  A,#7Fh
         ADD  #01h          ; immediate       7Fh + 01h = 80h
         CALL REPORT
         MVI  A,#0F0h
         ADD  VAR2          ; direct          F0h + [8011h]=20h = 10h, CY = 1
         CALL REPORT

; ---- ADC : 16-bit addition 12F0h + 0320h = 1610h -----------------------------
         MVI  A,#0F0h
         ADD  #20h          ; low bytes       F0h + 20h = 10h, CY = 1
         CALL REPORT
         MVI  A,#12h
         ADC  #03h          ; high bytes      12h + 03h + CY = 16h
         CALL REPORT

; ---- SUB in the four addressing modes ----------------------------------------
         MVI  A,#34h
         MVI  B,#12h
         SUB  B             ; register        34h - 12h = 22h
         CALL REPORT
         MVI  A,#05h
         SUB  #0Ah          ; immediate       05h - 0Ah = FBh, CY = 1 (borrow)
         CALL REPORT
         MVI  A,#80h
         SUB  VAR2          ; direct          80h - 20h = 60h
         CALL REPORT
         MVI  A,#25h
         SUB  M             ; reg. indirect   25h - 25h = 00h, Z = 1
         CALL REPORT

; ---- SBB : sign extension of a negative difference ---------------------------
         MVI  A,#05h
         SUB  #0Ah          ; borrow: CY = 1
         MVI  A,#00h
         SBB  #00h          ; 00h - 00h - CY = FFh
         CALL REPORT

; ---- CMP : compare without changing A ---------------------------------------
         MVI  A,#13h
         CMP  #10h          ; A > operand : CY = 0, Z = 0
         CALL REPORT
         MVI  A,#13h
         CMP  #13h          ; A = operand : Z = 1
         CALL REPORT
         MVI  A,#13h
         CMP  #20h          ; A < operand : CY = 1
         CALL REPORT

; ---- logic operations ---------------------------------------------------------
         MVI  A,#0F0h
         AND  #3Ch          ; F0h AND 3Ch = 30h
         CALL REPORT
         MVI  A,#0F0h
         MVI  B,#0Ch
         OR   B             ; F0h OR 0Ch = FCh
         CALL REPORT
         MVI  A,#0FFh
         XOR  A             ; FFh XOR FFh = 00h, Z = 1
         CALL REPORT

; ---- INR / DCR (the carry flag must not change) ------------------------------
         MVI  A,#0FFh
         ADD  #01h          ; sets CY = 1
         MVI  B,#0FFh
         INR  B             ; FFh + 1 = 00h, Z = 1, CY stays 1
         MOV  A,B
         CALL REPORT
         MVI  C,#00h
         DCR  C             ; 00h - 1 = FFh, S = 1, CY stays 1
         MOV  A,C
         CALL REPORT
         INR  M             ; memory operand: [8010h] = 25h + 1 = 26h
         MOV  A,M
         CALL REPORT
         DCR  M             ; [8010h] = 26h - 1 = 25h
         DCR  M             ; [8010h] = 24h
         MOV  A,M
         CALL REPORT

; ---- MUL : B:A = A x B --------------------------------------------------------
         MVI  A,#12h
         MVI  B,#34h
         MUL                ; 12h x 34h = 03A8h
         CALL REPORTM
         MVI  A,#0FFh
         MVI  B,#0FFh
         MUL                ; FFh x FFh = FE01h
         CALL REPORTM
         MVI  A,#0Dh
         MVI  B,#0Bh
         MUL                ; 0Dh x 0Bh = 008Fh
         CALL REPORTM
         MVI  A,#00h
         MVI  B,#7Ch
         MUL                ; 00h x 7Ch = 0000h, Z = 1
         CALL REPORTM
         MVI  A,#10h
         MVI  B,#10h
         MUL                ; 10h x 10h = 0100h
         CALL REPORTM

         MVI  A,#0AAh
         OUT  P_END         ; end marker
         HLT

;-----------------------------------------------------------------------------
; REPORT : port 00h <- A, port 01h <- flags.   A is lost, flags are kept.
;-----------------------------------------------------------------------------
REPORT:  OUT  P_RES
         PUSH F
         POP  A             ; A = flag byte
         OUT  P_FLG
         RET

;-----------------------------------------------------------------------------
; REPORTM : port 00h <- A (low), port 02h <- B (high), port 01h <- flags
;-----------------------------------------------------------------------------
REPORTM: OUT  P_RES
         PUSH F
         MOV  A,B
         OUT  P_HI
         POP  A
         OUT  P_FLG
         RET
