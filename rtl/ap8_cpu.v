//============================================================================
// ap8_cpu.v  -  AP-8 : an 8-bit simplified-CISC microprocessor (top level)
//
//   8-bit data bus, 16-bit address bus (64 KB of memory, 256 I/O ports)
//   Variable-length instructions (1, 2 or 3 bytes), 4 to 16 T-states each
//   Arithmetic directly on memory operands, multi-cycle MUL instruction
//   Two vectored, maskable interrupt inputs with acknowledge outputs
//
// This module only joins the two halves of the processor,
//      ap8_control   (control unit: decoder, sequencer, interrupt logic)
//      ap8_datapath  (registers, internal bus, ALU, multiplier, PC, SP)
// and contains the tri-state drivers of the external data bus.
//
// PIN DESCRIPTION
//   Clock      in   system clock; every T-state is one clock period
//   Resetn     in   active-low reset: PC = 0000h, interrupts disabled
//   Addr[15:0] out  address bus
//   Data[7:0]  i/o  data bus (driven by the processor only in write cycles)
//   RD_n       out  read strobe,  low during T2 of a read cycle
//   WR_n       out  write strobe, low during T2 of a write cycle
//   IO_M       out  1 = I/O cycle (IN, OUT),  0 = memory cycle
//   INT0, INT1 in   interrupt requests, active high, INT0 has priority
//   INTA0_n,   out  interrupt acknowledge for level 0 / level 1,
//   INTA1_n         low during T2 of the acknowledge cycle
//   HALT       out  1 while the processor is stopped by HLT
//============================================================================
`timescale 1ns/1ps

module ap8_cpu
(
    input  wire        Clock,
    input  wire        Resetn,
    output wire [15:0] Addr,
    inout  wire [7:0]  Data,
    output wire        RD_n,
    output wire        WR_n,
    output wire        IO_M,
    input  wire        INT0,
    input  wire        INT1,
    output wire        INTA0_n,
    output wire        INTA1_n,
    output wire        HALT
);
    // control signals (control unit -> data-path)
    wire [3:0] BusSel;
    wire [1:0] AddrSel;
    wire       LdA, LdB, LdC, LdH, LdL, LdW, LdZ, LdTMP, LdIR;
    wire       LdF_ALU, LdF_SZ, LdF_BUS, LdF_MUL;
    wire       PCinc, PCld, PCvec, SPinc, SPdec, SPld, HLinc;
    wire [2:0] AluOp;
    wire       AluIncDec, MulStart, IntSel;
    // status signals (data-path -> control unit)
    wire [7:0] IR;
    wire       FS, FZ, FC, MulDone;
    // external bus control
    wire       Rd, Wr, IoM, Inta, DbusOE;
    wire [7:0] BusOut;

    ap8_control control
    (
        .Clock(Clock), .Resetn(Resetn),
        .IR(IR), .FS(FS), .FZ(FZ), .FC(FC), .MulDone(MulDone),
        .INT0(INT0), .INT1(INT1),
        .BusSel(BusSel), .AddrSel(AddrSel),
        .LdA(LdA), .LdB(LdB), .LdC(LdC), .LdH(LdH), .LdL(LdL),
        .LdW(LdW), .LdZ(LdZ), .LdTMP(LdTMP), .LdIR(LdIR),
        .LdF_ALU(LdF_ALU), .LdF_SZ(LdF_SZ), .LdF_BUS(LdF_BUS), .LdF_MUL(LdF_MUL),
        .PCinc(PCinc), .PCld(PCld), .PCvec(PCvec),
        .SPinc(SPinc), .SPdec(SPdec), .SPld(SPld), .HLinc(HLinc),
        .AluOp(AluOp), .AluIncDec(AluIncDec), .MulStart(MulStart),
        .IntSel(IntSel),
        .Rd(Rd), .Wr(Wr), .IoM(IoM), .Inta(Inta), .DbusOE(DbusOE),
        .Halt(HALT)
    );

    ap8_datapath datapath
    (
        .Clock(Clock), .Resetn(Resetn),
        .DataIn(Data), .BusOut(BusOut), .Addr(Addr),
        .BusSel(BusSel), .AddrSel(AddrSel),
        .LdA(LdA), .LdB(LdB), .LdC(LdC), .LdH(LdH), .LdL(LdL),
        .LdW(LdW), .LdZ(LdZ), .LdTMP(LdTMP), .LdIR(LdIR),
        .LdF_ALU(LdF_ALU), .LdF_SZ(LdF_SZ), .LdF_BUS(LdF_BUS), .LdF_MUL(LdF_MUL),
        .PCinc(PCinc), .PCld(PCld), .PCvec(PCvec),
        .SPinc(SPinc), .SPdec(SPdec), .SPld(SPld), .HLinc(HLinc),
        .AluOp(AluOp), .AluIncDec(AluIncDec), .MulStart(MulStart),
        .IRq(IR), .FS(FS), .FZ(FZ), .FC(FC), .MulDone(MulDone),
        .IntSel(IntSel)
    );

    // tri-state drivers of the external data bus (Section 7.1.1):
    // the processor drives the bus only during T2 and T3 of a write cycle
    assign Data = DbusOE ? BusOut : 8'bz;

    // active-low strobes
    assign RD_n    = ~Rd;
    assign WR_n    = ~Wr;
    assign IO_M    = IoM;
    assign INTA0_n = ~(Inta & ~IntSel);
    assign INTA1_n = ~(Inta &  IntSel);

endmodule
