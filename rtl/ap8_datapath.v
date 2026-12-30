//============================================================================
// ap8_datapath.v  -  data-path of the AP-8 8-bit CISC microprocessor
//
// Structure
//   * ONE 8-bit internal data bus ("Bus").  It is built with a multiplexer
//     (Section 7.1.2): the control unit sends a 4-bit code BusSel that picks
//     the single source placed on the bus in the present clock cycle.
//   * Every 8-bit register takes its data from this bus and has its own
//     load-enable signal (LdA, LdB, ...).  A register transfer such as
//     "B <- A" is done by selecting A as the bus source and asserting LdB.
//   * A 16-bit address multiplexer chooses which address register drives the
//     external address bus: PC, SP, HL or the temporary pair WZ.
//
// Registers
//   A        accumulator                       B, C     general purpose
//   H, L     memory pointer HL (reg16)         TMP      ALU operand latch
//   W, Z     temporary address pair            IR       instruction register
//   PC       program counter (reg16)           SP       stack pointer (reg16)
//   S, Z, CY flag flip-flops
//
// The codes below MUST be the same as in ap8_control.v.
//============================================================================
`timescale 1ns/1ps

module ap8_datapath
(
    input  wire        Clock,
    input  wire        Resetn,

    // ---- external data bus (the tri-state drivers are in ap8_cpu.v) ----
    input  wire [7:0]  DataIn,    // value present on the external data bus
    output wire [7:0]  BusOut,    // internal bus, sent out during a write cycle
    output reg  [15:0] Addr,      // external address bus

    // ---- control signals from the control unit ----
    input  wire [3:0]  BusSel,    // internal-bus source select
    input  wire [1:0]  AddrSel,   // address-bus source select
    input  wire        LdA, LdB, LdC, LdH, LdL, LdW, LdZ, LdTMP, LdIR,
    input  wire        LdF_ALU,   // S, Z, CY <- ALU flags
    input  wire        LdF_SZ,    // S, Z     <- ALU flags (INR / DCR)
    input  wire        LdF_BUS,   // S, Z, CY <- internal bus (POP F)
    input  wire        LdF_MUL,   // S, Z, CY <- multiplier flags
    input  wire        PCinc, PCld, PCvec,
    input  wire        SPinc, SPdec, SPld,
    input  wire        HLinc,
    input  wire [2:0]  AluOp,
    input  wire        AluIncDec,
    input  wire        MulStart,

    // ---- status signals to the control unit ----
    output wire [7:0]  IRq,       // instruction register contents
    output reg         FS, FZ, FC,// sign, zero and carry flags
    output wire        MulDone,
    input  wire        IntSel     // 0: interrupt level 0, 1: level 1
);
    // internal-bus source codes
    parameter [3:0] BS_A   = 4'd0,  BS_B   = 4'd1,  BS_C   = 4'd2,  BS_TMP = 4'd3,
                    BS_F   = 4'd4,  BS_PCH = 4'd5,  BS_PCL = 4'd6,  BS_ALU = 4'd7,
                    BS_DIN = 4'd8,  BS_PL  = 4'd9,  BS_PH  = 4'd10, BS_INT = 4'd11;
    // address-bus source codes
    parameter [1:0] AS_PC = 2'd0, AS_SP = 2'd1, AS_HL = 2'd2, AS_WZ = 2'd3;

    reg  [7:0]  Bus;              // the internal data bus
    wire [7:0]  A, B, C, TMP, W, Z;
    wire [15:0] PC, SP, HL;
    wire [7:0]  AluF;             // ALU result
    wire        AluC, AluZ, AluS; // ALU flag outputs
    wire [15:0] P;                // multiplier product
    wire [15:0] Vector;           // interrupt vector address
    wire [7:0]  PCinH, PCinL;     // value loaded into PC

    //------------------------------------------------------------------
    // Internal data bus: a 12-input, 8-bit-wide multiplexer
    //------------------------------------------------------------------
    always @(*)
        case (BusSel)
            BS_A:    Bus = A;
            BS_B:    Bus = B;
            BS_C:    Bus = C;
            BS_TMP:  Bus = TMP;
            BS_F:    Bus = {FS, FZ, 5'b00000, FC};       // flag byte  S Z 0 0 0 0 0 CY
            BS_PCH:  Bus = PC[15:8];
            BS_PCL:  Bus = PC[7:0];
            BS_ALU:  Bus = AluF;
            BS_DIN:  Bus = DataIn;                       // byte read from memory or I/O
            BS_PL:   Bus = P[7:0];                       // product, low byte
            BS_PH:   Bus = P[15:8];                      // product, high byte
            BS_INT:  Bus = {7'b0000111, IntSel};         // forced opcode 0Eh / 0Fh
            default: Bus = 8'h00;
        endcase

    assign BusOut = Bus;

    //------------------------------------------------------------------
    // 8-bit registers, all loaded from the internal bus
    //------------------------------------------------------------------
    regn #(8) reg_A   (Bus, LdA,   Clock, Resetn, A);
    regn #(8) reg_B   (Bus, LdB,   Clock, Resetn, B);
    regn #(8) reg_C   (Bus, LdC,   Clock, Resetn, C);
    regn #(8) reg_TMP (Bus, LdTMP, Clock, Resetn, TMP);
    regn #(8) reg_W   (Bus, LdW,   Clock, Resetn, W);
    regn #(8) reg_Z   (Bus, LdZ,   Clock, Resetn, Z);
    regn #(8) reg_IR  (Bus, LdIR,  Clock, Resetn, IRq);

    //------------------------------------------------------------------
    // 16-bit address registers
    //------------------------------------------------------------------
    // PC: counts up after every program byte; loaded from WZ by JMP, CALL,
    //     RET; loaded with a fixed vector on interrupt entry.
    //     Vector = 0008h for level 0, 0010h for level 1 (IR bit 0 = level).
    assign Vector = IRq[0] ? 16'h0010 : 16'h0008;
    assign PCinH  = PCvec ? Vector[15:8] : W;
    assign PCinL  = PCvec ? Vector[7:0]  : Z;

    reg16 reg_PC (PCinH, PCinL, PCld | PCvec, PCld | PCvec, PCinc, 1'b0,
                  Clock, Resetn, PC);

    // SP: loaded from WZ (LXI SP), counts down for a push, up for a pop
    reg16 reg_SP (W, Z, SPld, SPld, SPinc, SPdec, Clock, Resetn, SP);

    // HL: each half loaded from the internal bus (LXI H), counts up (INX H)
    reg16 reg_HL (Bus, Bus, LdH, LdL, HLinc, 1'b0, Clock, Resetn, HL);

    //------------------------------------------------------------------
    // Address multiplexer (4-to-1, 16 bits wide)
    //------------------------------------------------------------------
    always @(*)
        case (AddrSel)
            AS_PC:   Addr = PC;
            AS_SP:   Addr = SP;
            AS_HL:   Addr = HL;
            default: Addr = {W, Z};
        endcase

    //------------------------------------------------------------------
    // Arithmetic and logic unit, and the multiplier
    //------------------------------------------------------------------
    alu8 alu (A, TMP, AluOp, AluIncDec, FC, AluF, AluC, AluZ, AluS);

    mul8 mul (Clock, Resetn, MulStart, A, B, P, MulDone);

    //------------------------------------------------------------------
    // Flag flip-flops
    //------------------------------------------------------------------
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            FS <= 1'b0;  FZ <= 1'b0;  FC <= 1'b0;
        end
        else if (LdF_ALU)                   // arithmetic / logic instruction
        begin
            FS <= AluS;  FZ <= AluZ;  FC <= AluC;
        end
        else if (LdF_SZ)                    // INR, DCR: carry is not changed
        begin
            FS <= AluS;  FZ <= AluZ;
        end
        else if (LdF_BUS)                   // POP F
        begin
            FS <= Bus[7];  FZ <= Bus[6];  FC <= Bus[0];
        end
        else if (LdF_MUL)                   // MUL
        begin
            FS <= P[15];                    // sign of the 16-bit product
            FZ <= (P == 16'h0000);          // product is zero
            FC <= (P[15:8] != 8'h00);       // product does not fit in 8 bits
        end

endmodule
