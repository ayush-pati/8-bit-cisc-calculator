;=============================================================================
; test_int.asm  -  AP-8 test program for RESET and INTERRUPTS
;
; Used by the testbench tb_cpu_reset_int.v.  The main program writes progress
; markers 01h, 02h, ... to output port 00h.  Each interrupt service routine
; writes one marker when it starts and another when it ends:
;       level 0 (INT0, vector 0008h) : A0h, A1h  on port 01h
;       level 1 (INT1, vector 0010h) : B1h, B2h  on port 02h
; The testbench raises the interrupt requests at chosen moments and checks
; the ORDER in which the markers appear.
;=============================================================================
P_MAIN   EQU 00h
P_ISR0   EQU 01h
P_ISR1   EQU 02h

         ORG  0000h
         JMP  START         ; reset vector
         ORG  0008h
         JMP  ISR0          ; interrupt vector, level 0
         ORG  0010h
         JMP  ISR1          ; interrupt vector, level 1

         ORG  0020h
START:   LXI  SP,#8800h
         MVI  C,#00h

; ---- phase 1 : after reset the interrupts are disabled -----------------------
         MVI  A,#01h
         OUT  P_MAIN        ; marker 01 : (testbench now requests INT1)
         NOP
         NOP
         NOP
         NOP
         MVI  A,#02h
         OUT  P_MAIN        ; marker 02 : still no interrupt was served
         EI                 ; enable -> the waiting request is served now
AFT_EI:  MVI  A,#03h
         OUT  P_MAIN        ; marker 03 : (testbench requests INT0 and INT1 together)
         NOP
         NOP
         NOP
         NOP
         NOP
         NOP

; ---- phase 2 : DI masks the requests ------------------------------------------
         DI
         MVI  A,#04h
         OUT  P_MAIN        ; marker 04 : (testbench requests INT1)
         NOP
         NOP
         NOP
         NOP
         MVI  A,#05h
         OUT  P_MAIN        ; marker 05 : not served yet
         EI

; ---- phase 3 : HLT waits for an interrupt --------------------------------------
         MVI  A,#06h
         OUT  P_MAIN        ; marker 06
         HLT                ; (testbench waits, then requests INT1)
AFT_HLT: MVI  A,#07h
         OUT  P_MAIN        ; marker 07 : execution continued after HLT

; ---- phase 4 : an interrupt arrives in the middle of a long instruction --------
         MVI  A,#0FFh
         MVI  B,#0FFh
         OUT  P_MAIN        ; marker FF : (testbench requests INT0 during the MUL)
         MUL                ; 13 T-states; it must finish before the interrupt
AFT_MUL: OUT  P_MAIN        ; low byte of the product  : 01h
         MOV  A,B
         OUT  P_MAIN        ; high byte of the product : FEh

; ---- phase 5 : endless loop (the testbench applies RESET here) ------------------
         MVI  A,#08h
         OUT  P_MAIN        ; marker 08
LOOP:    INR  C
         JMP  LOOP

;-----------------------------------------------------------------------------
; Interrupt service routines.  Both save and restore A and the flags.
;-----------------------------------------------------------------------------
ISR0:    PUSH A
         PUSH F
         MVI  A,#0A0h
         OUT  P_ISR0        ; level 0 started
         MVI  A,#0A1h
         OUT  P_ISR0        ; level 0 finished
         POP  F
         POP  A
         RETI

ISR1:    PUSH A
         PUSH F
         MVI  A,#0B1h
         OUT  P_ISR1        ; level 1 started
         NOP
         NOP
         NOP
         NOP
         NOP
         NOP
         MVI  A,#0B2h
         OUT  P_ISR1        ; level 1 finished
         POP  F
         POP  A
         RETI
