//============================================================================
// regs.v  -  storage building blocks of the AP-8 microprocessor
//
//   regn   : n-bit register with a load-enable input            (Chapter 5)
//   reg16  : 16-bit address register made of two 8-bit halves that can be
//            loaded separately, incremented or decremented      (Chapter 5)
//
// Every flip-flop in the processor is positive-edge triggered, is clocked by
// the single system clock and has an asynchronous active-low reset.  A
// register changes only when its enable input is 1; the clock itself is
// never gated.
//============================================================================
`timescale 1ns/1ps

//----------------------------------------------------------------------------
// n-bit register with enable.
//   E = 1 : Q takes the value of R at the next positive clock edge
//   E = 0 : Q keeps its present value (2-to-1 multiplexer feedback path)
//----------------------------------------------------------------------------
module regn #(parameter n = 8)
(
    input  wire [n-1:0] R,        // data input (from the internal bus)
    input  wire         E,        // load enable
    input  wire         Clock,
    input  wire         Resetn,   // asynchronous reset, active low
    output reg  [n-1:0] Q
);

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
            Q <= 0;
        else if (E)
            Q <= R;

endmodule

//----------------------------------------------------------------------------
// 16-bit address register (used three times: PC, SP and HL).
//   LdH / LdL : load the high / low byte from DH / DL
//   Inc       : Q <- Q + 1      (up-counter)
//   Dec       : Q <- Q - 1      (down-counter)
// Loading has priority over counting.  With all controls at 0 the register
// holds its value.
//----------------------------------------------------------------------------
module reg16
(
    input  wire [7:0]  DH, DL,    // byte-wide data inputs
    input  wire        LdH, LdL,  // load high byte, load low byte
    input  wire        Inc, Dec,  // count up, count down
    input  wire        Clock,
    input  wire        Resetn,
    output reg  [15:0] Q
);

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
            Q <= 16'h0000;
        else if (LdH | LdL)
        begin
            if (LdH) Q[15:8] <= DH;
            if (LdL) Q[7:0]  <= DL;
        end
        else if (Inc)
            Q <= Q + 16'h0001;
        else if (Dec)
            Q <= Q - 16'h0001;

endmodule
