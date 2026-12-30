;=============================================================================
; calc.asm  -  firmware of the 8-bit hexadecimal calculator   (AP-8 assembly)
;
; Keys     : 0-F (hex digits),  +  -  x  =   on the keypad (interrupt INT1)
;            CLEAR push-button                           (interrupt INT0)
; Operands : two 8-bit numbers, typed as hexadecimal digits (00h..FFh).
;            Each new digit is shifted in from the right; the last two count.
; Results  : A + B   0000h..01FEh        A x B   0000h..FE01h
;            A - B   -FFh..+FFh, shown with a minus sign when negative
;
; The program does all its work inside the two interrupt service routines.
; Between key presses the processor is stopped by HLT.
;
; STATE variable:  0 = typing operand A
;                  1 = an operator key was pressed, typing operand B
;                  2 = a result is on the display
;=============================================================================

; ---- I/O ports --------------------------------------------------------------
KEYPORT  EQU 00h            ; IN  : code of the key that was pressed
DISPLO   EQU 00h            ; OUT : value to display, low byte
DISPHI   EQU 01h            ; OUT : value to display, high byte
DISPCTL  EQU 02h            ; OUT : bit 1 = display ON, bit 0 = SIGNED value

; ---- key codes --------------------------------------------------------------
K_ADD    EQU 10h            ; '+'    (codes 00h..0Fh are the digits 0..F)
K_SUB    EQU 11h            ; '-'
K_MUL    EQU 12h            ; 'x'
K_EQU    EQU 13h            ; '='

; ---- variables in the static RAM (8000h..87FFh) ------------------------------
OPA      EQU 8000h          ; first operand
OPB      EQU 8001h          ; second operand
OPER     EQU 8002h          ; operator key code (K_ADD, K_SUB or K_MUL)
STATE    EQU 8003h          ; 0, 1 or 2 (see above)
RESL     EQU 8004h          ; result, low byte
RESH     EQU 8005h          ; result, high byte
STACKTOP EQU 8800h          ; the stack grows downwards from the end of the RAM

;=============================================================================
; Reset and interrupt vectors (fixed addresses in the Flash ROM)
;=============================================================================
         ORG  0000h
RESET:   JMP  START         ; the processor starts here after reset

         ORG  0008h
VEC0:    JMP  ISR_CLR       ; interrupt level 0 : CLEAR button

         ORG  0010h
VEC1:    JMP  ISR_KEY       ; interrupt level 1 : keypad

;=============================================================================
; Main program
;=============================================================================
         ORG  0020h
START:   LXI  SP,#STACKTOP  ; set up the stack
         CALL CLRALL        ; clear the variables, display "0"
         EI                 ; allow interrupts
IDLE:    HLT                ; sleep until a key interrupt arrives
         JMP  IDLE          ; (the service routine returns here)

;-----------------------------------------------------------------------------
; CLRALL : start a new calculation.  Uses A.
;-----------------------------------------------------------------------------
CLRALL:  MVI  A,#00h
         STA  OPA
         STA  OPB
         STA  OPER
         STA  STATE
         STA  RESL
         STA  RESH
         OUT  DISPLO        ; value 0000h
         OUT  DISPHI
         MVI  A,#02h        ; display ON, unsigned
         OUT  DISPCTL
         RET

;=============================================================================
; Interrupt service routine, level 0 : CLEAR button
;=============================================================================
ISR_CLR: CALL CLRALL
         RETI

;=============================================================================
; Interrupt service routine, level 1 : a key was pressed
;=============================================================================
ISR_KEY: IN   KEYPORT       ; A = key code
         CMP  #K_ADD        ; codes below 10h are digits (CY = 1 when A < 10h)
         JC   DIGIT
         CMP  #K_EQU
         JZ   EQUALS

; ---- operator key  + - x  ---------------------------------------------------
OPKEY:   MOV  B,A           ; keep the key code
         LDA  STATE
         CMP  #02h
         JZ   KEYDONE       ; a result is shown: operator keys do nothing
         MOV  A,B
         STA  OPER          ; remember the operation
         MVI  A,#01h
         STA  STATE         ; the next digits belong to operand B
KEYDONE: RETI

; ---- digit key 0..F ---------------------------------------------------------
DIGIT:   MOV  B,A           ; B = the digit
         LDA  STATE
         CMP  #02h
         JNZ  DIG1
         CALL CLRALL        ; a result is shown: this digit starts a new sum
DIG1:    LDA  STATE
         CMP  #01h
         JZ   DIGB
DIGA:    LDA  OPA           ; operand A = (operand A x 16) + digit
         CALL SHIFTIN
         STA  OPA
         JMP  SHOWOP
DIGB:    LDA  OPB           ; operand B = (operand B x 16) + digit
         CALL SHIFTIN
         STA  OPB
SHOWOP:  OUT  DISPLO        ; show the operand that is being typed
         MVI  A,#00h
         OUT  DISPHI
         MVI  A,#02h        ; display ON, unsigned
         OUT  DISPCTL
         RETI

;-----------------------------------------------------------------------------
; SHIFTIN : A = (A shifted left by 4 bits) OR B.   "ADD A" doubles A.
;-----------------------------------------------------------------------------
SHIFTIN: ADD  A             ; x 2
         ADD  A             ; x 4
         ADD  A             ; x 8
         ADD  A             ; x 16
         OR   B             ; put the new digit in the low 4 bits
         RET

; ---- '=' key ----------------------------------------------------------------
EQUALS:  LDA  STATE
         CMP  #01h
         JNZ  KEYDONE       ; '=' is accepted only after an operator key
         LDA  OPER
         CMP  #K_ADD
         JZ   EQADD
         CMP  #K_SUB
         JZ   EQSUB
         CALL MUL8          ; the only other operator is 'x'
         JMP  SHOWRES
EQADD:   CALL ADD8
         JMP  SHOWRES
EQSUB:   CALL SUB8
SHOWRES: LDA  RESL          ; send the 16-bit result to the display ports
         OUT  DISPLO
         LDA  RESH
         OUT  DISPHI
         MOV  A,C           ; C = control byte chosen by the subroutine
         OUT  DISPCTL
         MVI  A,#02h
         STA  STATE         ; a result is on the display
         RETI

;=============================================================================
; Arithmetic subroutines.  Each leaves the 16-bit result in RESH:RESL and the
; display-control byte in C.
;=============================================================================

;-----------------------------------------------------------------------------
; ADD8 : RESH:RESL = OPA + OPB          (0000h..01FEh)
;-----------------------------------------------------------------------------
ADD8:    LDA  OPA
         ADD  OPB           ; A = OPA + OPB, CY = carry out of bit 7
         STA  RESL
         MVI  A,#00h
         ADC  #00h          ; A = 0 + 0 + CY : the ninth bit of the sum
         STA  RESH
         MVI  C,#02h        ; display ON, unsigned
         RET

;-----------------------------------------------------------------------------
; SUB8 : RESH:RESL = OPA - OPB          (16-bit 2's complement, -FFh..+FFh)
;-----------------------------------------------------------------------------
SUB8:    LDA  OPA
         SUB  OPB           ; A = OPA - OPB, CY = borrow (1 when OPA < OPB)
         STA  RESL
         MVI  A,#00h
         SBB  #00h          ; A = 0 - 0 - CY = 00h or FFh : sign extension
         STA  RESH
         MVI  C,#03h        ; display ON, SIGNED (minus sign if negative)
         RET

;-----------------------------------------------------------------------------
; MUL8 : RESH:RESL = OPA x OPB          (0000h..FE01h)
;-----------------------------------------------------------------------------
MUL8:    LDA  OPB
         MOV  B,A           ; B = multiplicand
         LDA  OPA           ; A = multiplier
         MUL                ; B:A = A x B  (shift-and-add inside the processor)
         STA  RESL
         MOV  A,B
         STA  RESH
         MVI  C,#02h        ; display ON, unsigned
         RET
