//============================================================================
// calc_system.v  -  the complete hexadecimal calculator (system level)
//
// This module is the Verilog form of the system-level schematic.  It wires
// together, exactly as on the board:
//
//      U1  ap8_cpu      the AP-8 microprocessor
//      U2  flash_rom    32K x 8 Flash ROM  (program)      0000h - 7FFFh
//      U3  sram6116     2K x 8 static RAM  (data, stack)  8000h - 87FFh
//      U4  dec138       memory address decoder
//      U5  dec138       I/O port decoder
//      U6  keypad_if    keypad scanner            -> interrupt INT1
//      U7  button_irq   CLEAR push-button         -> interrupt INT0
//      U8  display_if   4-digit seven-segment display logic
//      clkdiv2, reset_sync, tickgen : clock source, reset circuit, time base
//
// EXTERNAL BUS
//      A[15:0]  address bus (driven by the processor only)
//      D[7:0]   data bus (tri-state; processor, ROM, RAM and the key port
//               drive it at different times)
//      RD_n, WR_n, IO_M : control bus
//
// MEMORY MAP (full decoding, no mirror addresses)
//      ROM_CE_n = A15 + IO_M                  -> 0000h..7FFFh, memory cycles only
//      RAM_CS_n = Y0 of U4 : A15=1, A14=0, A13=A12=A11=0, IO_M=0 -> 8000h..87FFh
//
// I/O PORT MAP (IO_M = 1; port number on A2..A0)
//      port 00h  read  : key code           write : display value, low byte
//      port 01h                              write : display value, high byte
//      port 02h                              write : display control
//
// Parameters (the default values are those of the real circuit; the
// testbenches use smaller values so that simulations are short):
//      DIVBITS  tick period = 2^DIVBITS clock periods
//      DBTICKS  debounce time in ticks
//============================================================================
`timescale 1ns/1ps

module calc_system #(parameter DIVBITS = 11, DBTICKS = 16)
(
    input  wire       Osc,        // 4 MHz crystal oscillator
    input  wire       RstIn_n,    // reset circuit output (RC + Schmitt trigger), active low
    input  wire [4:0] KRow_n,     // keypad row lines
    output wire [3:0] KCol_n,     // keypad column lines
    input  wire       ClrBtn_n,   // CLEAR push-button, active low
    output wire [6:0] Seg,        // display segments a..g, active high
    output wire [3:0] Dig,        // display digit enables, active high
    output wire       Halt        // processor is waiting for a key (HLT)
);
    // clock and reset
    wire        Clock, Resetn, Tick;
    // external bus
    wire [15:0] A;
    tri  [7:0]  D;
    wire        RD_n, WR_n, IO_M;
    // chip selects
    wire        ROM_CE_n, RAM_CS_n;
    wire [7:0]  MemSel_n, IoSel_n;
    // interrupts
    wire        INT0, INT1, INTA0_n, INTA1_n;
    // I/O ports
    wire [4:0]  KeyCode;
    wire        KeyRd, WrLo, WrHi, WrCtl;

    //------------------------------------------------------------------
    // Clock source and reset circuit
    //------------------------------------------------------------------
    clkdiv2    clock_div  (Osc, RstIn_n, Clock);
    reset_sync reset_ckt  (Clock, RstIn_n, Resetn);
    tickgen #(DIVBITS) time_base (Clock, Resetn, Tick);

    //------------------------------------------------------------------
    // U1 : the microprocessor
    //------------------------------------------------------------------
    ap8_cpu U1
    (
        .Clock(Clock), .Resetn(Resetn),
        .Addr(A), .Data(D), .RD_n(RD_n), .WR_n(WR_n), .IO_M(IO_M),
        .INT0(INT0), .INT1(INT1), .INTA0_n(INTA0_n), .INTA1_n(INTA1_n),
        .HALT(Halt)
    );

    //------------------------------------------------------------------
    // U4 : memory address decoder
    //      C B A = A13 A12 A11,  G1 = A15,  G2A_n = A14,  G2B_n = IO_M
    //      Y0 is low only for 1000 0xxx xxxx xxxx in a memory cycle
    //------------------------------------------------------------------
    dec138 U4 (A[13:11], A[15], A[14], IO_M, MemSel_n);

    assign RAM_CS_n = MemSel_n[0];
    assign ROM_CE_n = A[15] | IO_M;          // one OR gate

    //------------------------------------------------------------------
    // U2 : Flash ROM,  U3 : static RAM
    //------------------------------------------------------------------
    flash_rom U2 (.A(A[14:0]), .CE_n(ROM_CE_n), .OE_n(RD_n), .D(D));

    sram6116  U3 (.A(A[10:0]), .D(D), .CS_n(RAM_CS_n), .OE_n(RD_n), .WE_n(WR_n));

    //------------------------------------------------------------------
    // U5 : I/O port decoder (enabled only in I/O cycles)
    //      C B A = A2 A1 A0,  G1 = IO_M,  G2A_n = G2B_n = 0
    //------------------------------------------------------------------
    dec138 U5 (A[2:0], IO_M, 1'b0, 1'b0, IoSel_n);

    assign KeyRd = ~(IoSel_n[0] | RD_n);     // read  port 00h
    assign WrLo  = ~(IoSel_n[0] | WR_n);     // write port 00h
    assign WrHi  = ~(IoSel_n[1] | WR_n);     // write port 01h
    assign WrCtl = ~(IoSel_n[2] | WR_n);     // write port 02h

    //------------------------------------------------------------------
    // U6 : keypad interface, interrupt source 1
    //------------------------------------------------------------------
    keypad_if #(DBTICKS) U6
    (
        .Clock(Clock), .Resetn(Resetn), .Tick(Tick),
        .Row_n(KRow_n), .Col_n(KCol_n),
        .IntAck(~INTA1_n), .KeyCode(KeyCode), .KeyIrq(INT1)
    );

    // input port 00h: tri-state buffer that puts the key code on the data bus
    assign D = KeyRd ? {3'b000, KeyCode} : 8'bz;

    //------------------------------------------------------------------
    // U7 : CLEAR push-button, interrupt source 0 (higher priority)
    //------------------------------------------------------------------
    button_irq #(DBTICKS) U7
    (
        .Clock(Clock), .Resetn(Resetn), .Tick(Tick),
        .Btn_n(ClrBtn_n), .IntAck(~INTA0_n), .Irq(INT0)
    );

    //------------------------------------------------------------------
    // U8 : display interface (output ports 00h, 01h, 02h)
    //------------------------------------------------------------------
    display_if U8
    (
        .Clock(Clock), .Resetn(Resetn), .Tick(Tick),
        .Din(D), .WrLo(WrLo), .WrHi(WrHi), .WrCtl(WrCtl),
        .Seg(Seg), .Dig(Dig)
    );

endmodule
