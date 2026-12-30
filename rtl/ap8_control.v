//============================================================================
// ap8_control.v  -  hard-wired control unit of the AP-8 microprocessor
//
// TIMING STRUCTURE (two levels)
//   T-state        one clock period.  Kept in a 4-bit ring counter T[4:1]
//                  (one-hot: exactly one bit is 1).
//   Machine cycle  one access of the external bus.  Kept in a 5-bit ring
//                  counter M[5:1] (one-hot).
//                    M1      = opcode fetch,  4 T-states (T1..T4)
//                    M2..M5  = 3 T-states each (T1..T3)
//   Inside every machine cycle:
//        T1  the address is placed on the address bus
//        T2  RD_n or WR_n is low; a byte that is read is stored at the END of T2
//        T3  the strobe is high again (address/data hold); internal transfer
//        T4  (M1 only) second internal transfer step
//
// HOW THE CONTROL SIGNALS ARE PRODUCED
//   As in the simple processor of Section 7.2, every control signal is a
//   function of "which instruction" (decoded from IR) and "which time step"
//   (here M and T).  All signals are first given the value 0; the if/case
//   statements below then assert only the signals needed in each step.
//
// INSTRUCTION SEQUENCER
//   End  = 1 in the last T-state of an instruction: go back to M1.T1.
//   Hold = 1 freezes M and T (wait states of MUL, and the HALT state).
//
// INTERRUPTS
//   INT0 (higher priority) and INT1 are level-sensitive requests.  They are
//   examined once per instruction, in its last T-state.  If the interrupt
//   enable flip-flop IE is 1 and a request is present, the next M1 becomes
//   an INTERRUPT-ACKNOWLEDGE cycle: no opcode is read, INTAk_n goes low in
//   T2 and the opcode 0Eh (level 0) or 0Fh (level 1) is forced into IR.
//   That opcode pushes PC, clears IE and loads PC with the vector address
//   0008h or 0010h.
//
// The BS_ and AS_ codes MUST be the same as in ap8_datapath.v.
//============================================================================
`timescale 1ns/1ps

module ap8_control
(
    input  wire       Clock,
    input  wire       Resetn,

    // ---- status inputs ----
    input  wire [7:0] IR,         // instruction register
    input  wire       FS, FZ, FC, // flags
    input  wire       MulDone,    // multiplier has finished
    input  wire       INT0, INT1, // interrupt request pins

    // ---- control signals to the data-path ----
    output reg  [3:0] BusSel,
    output reg  [1:0] AddrSel,
    output wire       LdA, LdB, LdC,
    output reg        LdH, LdL, LdW, LdZ, LdTMP, LdIR,
    output reg        LdF_ALU, LdF_SZ, LdF_BUS, LdF_MUL,
    output reg        PCinc, PCld, PCvec,
    output reg        SPinc, SPdec, SPld,
    output reg        HLinc,
    output reg  [2:0] AluOp,
    output reg        AluIncDec,
    output reg        MulStart,
    output wire       IntSel,     // which interrupt level is being served

    // ---- external bus control ----
    output reg        Rd,         // 1 : read strobe active   (RD_n = 0)
    output reg        Wr,         // 1 : write strobe active  (WR_n = 0)
    output reg        IoM,        // 1 : I/O cycle, 0 : memory cycle
    output reg        Inta,       // 1 : interrupt acknowledge strobe
    output reg        DbusOE,     // 1 : processor drives the data bus
    output wire       Halt        // 1 : processor is halted
);
    // internal-bus source codes
    parameter [3:0] BS_A   = 4'd0,  BS_B   = 4'd1,  BS_C   = 4'd2,  BS_TMP = 4'd3,
                    BS_F   = 4'd4,  BS_PCH = 4'd5,  BS_PCL = 4'd6,  BS_ALU = 4'd7,
                    BS_DIN = 4'd8,  BS_PL  = 4'd9,  BS_PH  = 4'd10, BS_INT = 4'd11;
    // address-bus source codes
    parameter [1:0] AS_PC = 2'd0, AS_SP = 2'd1, AS_HL = 2'd2, AS_WZ = 2'd3;

    reg  [4:1] T;                 // T-state ring counter   (T[1] = T1 ...)
    reg  [5:1] M;                 // machine-cycle ring counter (M[1] = M1 ...)
    reg        End, Hold;         // sequencer controls
    reg        IE;                // interrupt-enable flip-flop
    reg        IEset, IEclr;
    reg        IntPend;           // 1 : the next M1 is an interrupt acknowledge
    reg        IntLevel;          // level latched together with IntPend
    reg        i0a, i0b, i1a, i1b;// two-flip-flop synchronisers for INT0, INT1
    wire       IntReq;

    reg        LdAx;              // load A (explicit)
    reg        LdReg;             // load the register selected by RegSel
    reg  [1:0] RegSel;            // 00 A, 01 B, 10 C
    reg        Exec;              // perform the ALU operation in this T-state
    reg        GetZ, GetW;        // read the next program byte into Z / W
    reg        CondTrue;          // jump condition is satisfied

    //------------------------------------------------------------------
    // Instruction decoder
    //   IR[7:4] = instruction group, IR[3:2] = dd, IR[1:0] = ss,
    //   IR[3:0] = addressing mode of an ALU instruction
    //   register codes: 00 A, 01 B, 10 C, 11 M (memory byte addressed by HL)
    //------------------------------------------------------------------
    wire [3:0] grp  = IR[7:4];
    wire [1:0] dd   = IR[3:2];
    wire [1:0] ss   = IR[1:0];
    wire [3:0] mode = IR[3:0];

    wire iHLT  = (IR == 8'h01);
    wire iEI   = (IR == 8'h02);
    wire iDI   = (IR == 8'h03);
    wire iMUL  = (IR == 8'h04);
    wire iINT  = (IR[7:1] == 7'b0000111);          // 0Eh, 0Fh : interrupt entry
    wire iMOV  = (grp == 4'h1);                    // 0001 dd ss
    wire iMVI  = (grp == 4'h2) & (ss == 2'b00);    // 0010 dd 00
    wire iINR  = (grp == 4'h3) & (ss == 2'b00);    // 0011 dd 00
    wire iDCR  = (grp == 4'h3) & (ss == 2'b01);    // 0011 dd 01
    wire iLDA  = (IR == 8'h40);
    wire iSTA  = (IR == 8'h41);
    wire iLXIH = (IR == 8'h42);
    wire iLXIS = (IR == 8'h43);
    wire iINX  = (IR == 8'h44);
    wire iPUSH = (grp == 4'h5) & (ss == 2'b00);    // 0101 rr 00
    wire iPOP  = (grp == 4'h5) & (ss == 2'b01);    // 0101 rr 01
    wire iJcc  = (grp == 4'h6) & ~IR[3];           // 0110 0ccc
    wire iCALL = (IR == 8'h70);
    wire iRET  = (IR == 8'h71);
    wire iRETI = (IR == 8'h72);
    wire iIN   = (IR == 8'h73);
    wire iOUT  = (IR == 8'h74);
    wire iALU  = IR[7] & (mode <= 4'd5);           // 1 ooo mmmm
    // every other code behaves as NOP

    //------------------------------------------------------------------
    // Jump condition (IR[2:0] of a Jcc instruction)
    //------------------------------------------------------------------
    always @(IR, FS, FZ, FC)
        case (IR[2:0])
            3'b000:  CondTrue = 1'b1;      // JMP  always
            3'b001:  CondTrue = FZ;        // JZ   result was zero
            3'b010:  CondTrue = ~FZ;       // JNZ
            3'b011:  CondTrue = FC;        // JC   carry / borrow
            3'b100:  CondTrue = ~FC;       // JNC
            3'b101:  CondTrue = FS;        // JM   minus (bit 7 = 1)
            3'b110:  CondTrue = ~FS;       // JP   plus
            default: CondTrue = 1'b0;
        endcase

    //------------------------------------------------------------------
    // Control-signal generation (combinational)
    //------------------------------------------------------------------
    always @(*)
    begin
        // ---- default values: nothing is asserted ----
        BusSel = BS_A;   AddrSel = AS_PC;
        LdAx = 1'b0;     LdReg = 1'b0;    RegSel = dd;
        LdH = 1'b0;      LdL = 1'b0;      LdW = 1'b0;     LdZ = 1'b0;
        LdTMP = 1'b0;    LdIR = 1'b0;
        LdF_ALU = 1'b0;  LdF_SZ = 1'b0;   LdF_BUS = 1'b0; LdF_MUL = 1'b0;
        PCinc = 1'b0;    PCld = 1'b0;     PCvec = 1'b0;
        SPinc = 1'b0;    SPdec = 1'b0;    SPld = 1'b0;    HLinc = 1'b0;
        AluOp = IR[6:4]; AluIncDec = 1'b0;
        MulStart = 1'b0; IEset = 1'b0;    IEclr = 1'b0;
        Rd = 1'b0;       Wr = 1'b0;       IoM = 1'b0;     Inta = 1'b0;
        DbusOE = 1'b0;   End = 1'b0;      Hold = 1'b0;
        Exec = 1'b0;     GetZ = 1'b0;     GetW = 1'b0;

        if (M[1] & (T[1] | T[2]))
        begin
            //==========================================================
            // M1, T1-T2 : OPCODE FETCH  (or interrupt acknowledge)
            //   T1: address bus = PC
            //   T2: RD_n low; at the end of T2  IR <- data bus, PC <- PC + 1
            //==========================================================
            AddrSel = AS_PC;
            if (T[2])
            begin
                LdIR = 1'b1;
                if (IntPend)
                begin
                    Inta = 1'b1;  BusSel = BS_INT;          // IR <- 0Eh / 0Fh
                end
                else
                begin
                    Rd = 1'b1;  BusSel = BS_DIN;  PCinc = 1'b1;
                end
            end
        end

        //==============================================================
        // From M1.T3 onwards the new instruction is in IR.
        //==============================================================

        //---------------- arithmetic / logic group : 1 ooo mmmm ----------
        else if (iALU)
            case (mode)
                4'd0, 4'd1, 4'd2:                 // operand = register A, B or C
                begin
                    if (M[1] & T[3]) begin BusSel = {2'b00, mode[1:0]}; LdTMP = 1'b1; end
                    if (M[1] & T[4]) begin Exec = 1'b1; End = 1'b1; end
                end
                4'd3:                             // operand = memory byte [HL]
                    if (M[2])
                    begin
                        AddrSel = AS_HL;
                        if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdTMP = 1'b1; end
                        if (T[3]) begin Exec = 1'b1; End = 1'b1; end
                    end
                4'd4:                             // operand = immediate byte
                    if (M[2])
                    begin
                        AddrSel = AS_PC;
                        if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdTMP = 1'b1; PCinc = 1'b1; end
                        if (T[3]) begin Exec = 1'b1; End = 1'b1; end
                    end
                default:                          // 5 : operand = memory byte [addr]
                begin
                    if (M[2]) GetZ = 1'b1;        // address low byte
                    if (M[3]) GetW = 1'b1;        // address high byte
                    if (M[4])
                    begin
                        AddrSel = AS_WZ;
                        if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdTMP = 1'b1; end
                        if (T[3]) begin Exec = 1'b1; End = 1'b1; end
                    end
                end
            endcase

        //---------------- MOV d,s : 0001 dd ss --------------------------
        else if (iMOV)
        begin
            if ((dd != 2'b11) & (ss != 2'b11))    // register <- register
            begin
                if (M[1] & T[3]) begin BusSel = {2'b00, ss}; LdReg = 1'b1; end
                if (M[1] & T[4]) End = 1'b1;
            end
            else if (dd != 2'b11)                 // register <- memory [HL]
            begin
                if (M[2])
                begin
                    AddrSel = AS_HL;
                    if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdReg = 1'b1; end
                    if (T[3]) End = 1'b1;
                end
            end
            else if (ss != 2'b11)                 // memory [HL] <- register
            begin
                if (M[2])
                begin
                    AddrSel = AS_HL;  BusSel = {2'b00, ss};
                    if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                    if (T[3]) begin DbusOE = 1'b1; End = 1'b1; end
                end
            end
            else                                  // code 1Fh is not used
                if (M[1] & T[4]) End = 1'b1;
        end

        //---------------- MVI d,#n : 0010 dd 00 -------------------------
        else if (iMVI)
        begin
            if (M[2])                             // read the immediate byte
            begin
                AddrSel = AS_PC;
                if (T[2])
                begin
                    Rd = 1'b1;  BusSel = BS_DIN;  PCinc = 1'b1;
                    if (dd != 2'b11) LdReg = 1'b1;
                    else             LdTMP = 1'b1;
                end
                if (T[3] & (dd != 2'b11)) End = 1'b1;
            end
            if (M[3])                             // MVI M : write TMP to [HL]
            begin
                AddrSel = AS_HL;  BusSel = BS_TMP;
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; End = 1'b1; end
            end
        end

        //---------------- INR d / DCR d : 0011 dd 0u --------------------
        else if (iINR | iDCR)
        begin
            AluIncDec = 1'b1;                     // ALU computes TMP + 1 or TMP - 1
            if (iDCR) AluOp = 3'b010;
            else      AluOp = 3'b000;
            if (dd != 2'b11)                      // register
            begin
                if (M[1] & T[3]) begin BusSel = {2'b00, dd}; LdTMP = 1'b1; end
                if (M[1] & T[4]) begin BusSel = BS_ALU; LdReg = 1'b1; LdF_SZ = 1'b1; End = 1'b1; end
            end
            else                                  // memory byte [HL]: read - modify - write
            begin
                if (M[2])
                begin
                    AddrSel = AS_HL;
                    if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdTMP = 1'b1; end
                    if (T[3]) begin BusSel = BS_ALU; LdTMP = 1'b1; LdF_SZ = 1'b1; end
                end
                if (M[3])
                begin
                    AddrSel = AS_HL;  BusSel = BS_TMP;
                    if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                    if (T[3]) begin DbusOE = 1'b1; End = 1'b1; end
                end
            end
        end

        //---------------- LDA addr --------------------------------------
        else if (iLDA)
        begin
            if (M[2]) GetZ = 1'b1;
            if (M[3]) GetW = 1'b1;
            if (M[4])
            begin
                AddrSel = AS_WZ;
                if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdAx = 1'b1; end
                if (T[3]) End = 1'b1;
            end
        end

        //---------------- STA addr --------------------------------------
        else if (iSTA)
        begin
            if (M[2]) GetZ = 1'b1;
            if (M[3]) GetW = 1'b1;
            if (M[4])
            begin
                AddrSel = AS_WZ;  BusSel = BS_A;
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; End = 1'b1; end
            end
        end

        //---------------- LXI H,#nn -------------------------------------
        else if (iLXIH)
        begin
            if (M[2] | M[3])
            begin
                AddrSel = AS_PC;
                if (T[2])
                begin
                    Rd = 1'b1;  BusSel = BS_DIN;  PCinc = 1'b1;
                    if (M[2]) LdL = 1'b1;         // low byte first
                    else      LdH = 1'b1;
                end
            end
            if (M[3] & T[3]) End = 1'b1;
        end

        //---------------- LXI SP,#nn ------------------------------------
        else if (iLXIS)
        begin
            if (M[2]) GetZ = 1'b1;
            if (M[3]) GetW = 1'b1;
            if (M[3] & T[3]) begin SPld = 1'b1; End = 1'b1; end   // SP <- WZ
        end

        //---------------- INX H -----------------------------------------
        else if (iINX)
        begin
            if (M[1] & T[3]) HLinc = 1'b1;
            if (M[1] & T[4]) End = 1'b1;
        end

        //---------------- PUSH r : 0101 rr 00 ---------------------------
        else if (iPUSH)
        begin
            if (M[1] & T[4]) SPdec = 1'b1;        // SP <- SP - 1
            if (M[2])                             // [SP] <- r
            begin
                AddrSel = AS_SP;
                if (dd == 2'b11) BusSel = BS_F;   // rr = 11 : flag byte
                else             BusSel = {2'b00, dd};
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; End = 1'b1; end
            end
        end

        //---------------- POP r : 0101 rr 01 ----------------------------
        else if (iPOP)
        begin
            if (M[2])                             // r <- [SP], SP <- SP + 1
            begin
                AddrSel = AS_SP;
                if (T[2])
                begin
                    Rd = 1'b1;  BusSel = BS_DIN;
                    if (dd == 2'b11) LdF_BUS = 1'b1;
                    else             LdReg = 1'b1;
                end
                if (T[3]) begin SPinc = 1'b1; End = 1'b1; end
            end
        end

        //---------------- JMP / Jcc addr : 0110 0ccc --------------------
        else if (iJcc)
        begin
            if (M[2]) GetZ = 1'b1;
            if (M[3]) GetW = 1'b1;
            if (M[3] & T[3])
            begin
                if (CondTrue) PCld = 1'b1;        // PC <- WZ
                End = 1'b1;
            end
        end

        //---------------- CALL addr -------------------------------------
        else if (iCALL)
        begin
            if (M[2]) GetZ = 1'b1;
            if (M[3]) GetW = 1'b1;
            if (M[3] & T[3]) SPdec = 1'b1;
            if (M[4])                             // push PC high
            begin
                AddrSel = AS_SP;  BusSel = BS_PCH;
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; SPdec = 1'b1; end
            end
            if (M[5])                             // push PC low, then jump
            begin
                AddrSel = AS_SP;  BusSel = BS_PCL;
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; PCld = 1'b1; End = 1'b1; end
            end
        end

        //---------------- RET / RETI ------------------------------------
        else if (iRET | iRETI)
        begin
            if (M[2])                             // pop PC low into Z
            begin
                AddrSel = AS_SP;
                if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdZ = 1'b1; end
                if (T[3]) SPinc = 1'b1;
            end
            if (M[3])                             // pop PC high into W
            begin
                AddrSel = AS_SP;
                if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdW = 1'b1; end
                if (T[3])
                begin
                    SPinc = 1'b1;  PCld = 1'b1;  End = 1'b1;
                    if (iRETI) IEset = 1'b1;      // re-enable interrupts
                end
            end
        end

        //---------------- IN port / OUT port ----------------------------
        else if (iIN | iOUT)
        begin
            if (M[2])                             // port number -> W and Z
            begin
                GetZ = 1'b1;  GetW = 1'b1;
            end
            if (M[3])                             // I/O machine cycle
            begin
                AddrSel = AS_WZ;  IoM = 1'b1;
                if (iIN)
                begin
                    if (T[2]) begin Rd = 1'b1; BusSel = BS_DIN; LdAx = 1'b1; end
                    if (T[3]) End = 1'b1;
                end
                else
                begin
                    BusSel = BS_A;
                    if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                    if (T[3]) begin DbusOE = 1'b1; End = 1'b1; end
                end
            end
        end

        //---------------- MUL : B:A <- A x B ----------------------------
        else if (iMUL)
        begin
            if (M[1] & T[3]) MulStart = 1'b1;     // multiplier loads A and B
            if (M[1] & T[4])
            begin
                if (!MulDone) Hold = 1'b1;        // wait states while it runs
                else begin BusSel = BS_PL; LdAx = 1'b1; end      // A <- low byte
            end
            if (M[2] & T[1])                      // B <- high byte, set flags
            begin
                BusSel = BS_PH;  RegSel = 2'b01;  LdReg = 1'b1;
                LdF_MUL = 1'b1;  End = 1'b1;
            end
        end

        //---------------- EI / DI ---------------------------------------
        else if (iEI | iDI)
        begin
            if (M[1] & T[3]) begin IEset = iEI; IEclr = iDI; end
            if (M[1] & T[4]) End = 1'b1;
        end

        //---------------- HLT -------------------------------------------
        else if (iHLT)
        begin
            if (M[1] & T[4])
            begin
                if (IE & IntReq) End = 1'b1;      // an interrupt ends the halt
                else             Hold = 1'b1;     // otherwise stay here
            end
        end

        //---------------- interrupt entry : 0Eh / 0Fh -------------------
        else if (iINT)
        begin
            if (M[1] & T[3]) IEclr = 1'b1;        // no nested interrupts
            if (M[1] & T[4]) SPdec = 1'b1;
            if (M[2])                             // push PC high
            begin
                AddrSel = AS_SP;  BusSel = BS_PCH;
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; SPdec = 1'b1; end
            end
            if (M[3])                             // push PC low, PC <- vector
            begin
                AddrSel = AS_SP;  BusSel = BS_PCL;
                if (T[2]) begin Wr = 1'b1; DbusOE = 1'b1; end
                if (T[3]) begin DbusOE = 1'b1; PCvec = 1'b1; End = 1'b1; end
            end
        end

        //---------------- NOP and unused codes --------------------------
        else
        begin
            if (M[1] & T[4]) End = 1'b1;
        end

        //==============================================================
        // Steps shared by several instructions
        //==============================================================
        // read the next program byte into Z and/or W :  Z/W <- [PC], PC <- PC + 1
        if (GetZ | GetW)
        begin
            AddrSel = AS_PC;
            if (T[2])
            begin
                Rd = 1'b1;  BusSel = BS_DIN;  PCinc = 1'b1;
                LdZ = GetZ;  LdW = GetW;
            end
        end

        // execute an ALU-group instruction :  A <- A op TMP, flags <- result
        if (Exec)
        begin
            BusSel  = BS_ALU;
            LdF_ALU = 1'b1;
            if (IR[6:4] != 3'b111) LdAx = 1'b1;   // CMP changes only the flags
        end
    end

    // register-load decoder: LdReg loads the register chosen by RegSel
    assign LdA = LdAx | (LdReg & (RegSel == 2'b00));
    assign LdB =         LdReg & (RegSel == 2'b01);
    assign LdC =         LdReg & (RegSel == 2'b10);

    assign Halt = iHLT & M[1] & T[4];

    //------------------------------------------------------------------
    // Instruction sequencer: the two ring counters
    //------------------------------------------------------------------
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            T <= 4'b0001;  M <= 5'b00001;                  // M1.T1
        end
        else if (Hold)
            ;                                              // wait: no change
        else if (End)
        begin
            T <= 4'b0001;  M <= 5'b00001;                  // next instruction
        end
        else if (T[4] | (T[3] & ~M[1]))
        begin
            T <= 4'b0001;  M <= {M[4:1], 1'b0};            // next machine cycle
        end
        else
            T <= {T[3:1], 1'b0};                           // next T-state

    //------------------------------------------------------------------
    // Interrupt logic
    //------------------------------------------------------------------
    // synchronisers (Section 7.8.3): the request pins may change at any time
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            i0a <= 1'b0;  i0b <= 1'b0;  i1a <= 1'b0;  i1b <= 1'b0;
        end
        else
        begin
            i0a <= INT0;  i0b <= i0a;
            i1a <= INT1;  i1b <= i1a;
        end

    assign IntReq = i0b | i1b;

    // interrupt-enable flip-flop: set by EI and RETI, cleared by DI, by
    // reset and when an interrupt is accepted
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)    IE <= 1'b0;
        else if (IEclr) IE <= 1'b0;
        else if (IEset) IE <= 1'b1;

    // request sampled in the last T-state of every instruction
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            IntPend <= 1'b0;  IntLevel <= 1'b0;
        end
        else if (End)
        begin
            IntPend  <= IE & IntReq;
            IntLevel <= ~i0b;                  // INT0 has priority over INT1
        end
        else if (M[1] & T[2])
            IntPend <= 1'b0;                   // acknowledge has been given

    assign IntSel = IntLevel;

endmodule
