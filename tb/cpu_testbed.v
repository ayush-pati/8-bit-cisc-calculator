//============================================================================
// cpu_testbed.v  -  a small "board" used by the processor testbenches
//
// It surrounds the AP-8 with the same memories and the same address decoding
// as the calculator (Flash ROM at 0000h, SRAM at 8000h), but replaces the
// keypad and the display by things a testbench can control directly:
//
//      output ports 00h..03h : four 8-bit registers  Out0..Out3
//      input  ports 00h..03h : four 8-bit values     In0..In3 (from the testbench)
//      interrupt requests    : two flip-flops, set by a pulse on SetInt0 /
//                              SetInt1 and cleared by the processor's
//                              acknowledge (INTA0_n / INTA1_n)
//
// The bus signals are brought out so that the testbench can watch them.
//============================================================================
`timescale 1ns/1ps

module cpu_testbed
(
    input  wire        Clock,
    input  wire        Resetn,
    input  wire [7:0]  In0, In1, In2, In3,
    output wire [7:0]  Out0, Out1, Out2, Out3,
    input  wire        SetInt0, SetInt1,
    output reg         Irq0, Irq1,
    output wire [15:0] A,
    output wire [7:0]  D,
    output wire        RD_n, WR_n, IO_M,
    output wire        INTA0_n, INTA1_n,
    output wire        Halt
);
    wire [7:0] MemSel_n, IoSel_n;
    wire       ROM_CE_n, RAM_CS_n;
    wire       IoRd;
    reg  [7:0] InVal;

    ap8_cpu cpu
    (
        .Clock(Clock), .Resetn(Resetn),
        .Addr(A), .Data(D), .RD_n(RD_n), .WR_n(WR_n), .IO_M(IO_M),
        .INT0(Irq0), .INT1(Irq1), .INTA0_n(INTA0_n), .INTA1_n(INTA1_n),
        .HALT(Halt)
    );

    // memory decoding, identical to calc_system.v
    dec138 memdec (A[13:11], A[15], A[14], IO_M, MemSel_n);
    assign RAM_CS_n = MemSel_n[0];
    assign ROM_CE_n = A[15] | IO_M;

    flash_rom rom (.A(A[14:0]), .CE_n(ROM_CE_n), .OE_n(RD_n), .D(D));
    sram6116  ram (.A(A[10:0]), .D(D), .CS_n(RAM_CS_n), .OE_n(RD_n), .WE_n(WR_n));

    // I/O decoding, identical to calc_system.v
    dec138 iodec (A[2:0], IO_M, 1'b0, 1'b0, IoSel_n);

    // four output ports
    regn #(8) out0 (D, ~(IoSel_n[0] | WR_n), Clock, Resetn, Out0);
    regn #(8) out1 (D, ~(IoSel_n[1] | WR_n), Clock, Resetn, Out1);
    regn #(8) out2 (D, ~(IoSel_n[2] | WR_n), Clock, Resetn, Out2);
    regn #(8) out3 (D, ~(IoSel_n[3] | WR_n), Clock, Resetn, Out3);

    // four input ports (tri-state buffers onto the data bus)
    always @(A, In0, In1, In2, In3)
        case (A[1:0])
            2'b00:   InVal = In0;
            2'b01:   InVal = In1;
            2'b10:   InVal = In2;
            default: InVal = In3;
        endcase

    assign IoRd = IO_M & ~RD_n & ~A[2];
    assign D    = IoRd ? InVal : 8'bz;

    // interrupt-request flip-flops
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)       Irq0 <= 1'b0;
        else if (SetInt0)  Irq0 <= 1'b1;
        else if (!INTA0_n) Irq0 <= 1'b0;

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)       Irq1 <= 1'b0;
        else if (SetInt1)  Irq1 <= 1'b1;
        else if (!INTA1_n) Irq1 <= 1'b0;

endmodule
