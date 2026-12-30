//============================================================================
// glue.v  -  small support circuits of the calculator system
//
//   dec138      3-to-8 decoder with three enables (same function as a 74LS138)
//   clkdiv2     divide-by-two flip-flop: crystal oscillator -> system clock
//   reset_sync  reset synchroniser: asynchronous assert, synchronous release
//   tickgen     clock divider giving a one-clock-wide "tick" for the keypad
//               scan, the debounce timers and the display multiplexing
//============================================================================
`timescale 1ns/1ps

//----------------------------------------------------------------------------
// 3-to-8 decoder, active-low outputs.  Enabled when G1 = 1, G2A_n = 0 and
// G2B_n = 0; then output number Sel is 0 and all the others are 1.
//----------------------------------------------------------------------------
module dec138
(
    input  wire [2:0] Sel,        // select inputs  C B A  (C = Sel[2] is the MSB)
    input  wire       G1,         // enable, active high
    input  wire       G2A_n,      // enable, active low
    input  wire       G2B_n,      // enable, active low
    output reg  [7:0] Y_n         // outputs, active low
);
    integer k;

    always @(Sel, G1, G2A_n, G2B_n)
        for (k = 0; k < 8; k = k + 1)
            if ((Sel == k) & G1 & ~G2A_n & ~G2B_n)
                Y_n[k] = 1'b0;
            else
                Y_n[k] = 1'b1;

endmodule

//----------------------------------------------------------------------------
// Divide-by-two (T flip-flop): the 4 MHz crystal oscillator gives a 2 MHz
// system clock with an exact 50 % duty cycle.
//----------------------------------------------------------------------------
module clkdiv2
(
    input  wire Osc,              // crystal oscillator output
    input  wire Rst_n,            // asynchronous reset, active low
    output reg  Clock             // system clock = Osc / 2
);

    always @(posedge Osc, negedge Rst_n)
        if (!Rst_n) Clock <= 1'b0;
        else        Clock <= ~Clock;

endmodule

//----------------------------------------------------------------------------
// Reset synchroniser.  The reset push-button / power-on RC circuit is not
// related to the clock.  The reset is applied at once (asynchronously), but
// it is released only after two clock edges, so that every flip-flop in the
// system leaves reset in the same clock cycle (Section 7.8.3).
//----------------------------------------------------------------------------
module reset_sync
(
    input  wire Clock,
    input  wire RstIn_n,          // from the reset circuit, active low
    output wire Resetn            // system reset, active low
);
    reg q1, q2;

    always @(posedge Clock, negedge RstIn_n)
        if (!RstIn_n)
        begin
            q1 <= 1'b0;  q2 <= 1'b0;
        end
        else
        begin
            q1 <= 1'b1;  q2 <= q1;
        end

    assign Resetn = q2;

endmodule

//----------------------------------------------------------------------------
// Tick generator: a free-running DIVBITS-bit counter.  Tick is 1 for one
// clock period each time the counter is all ones, i.e. once every
// 2^DIVBITS clocks.   2 MHz / 2^11 = 976.6 Hz  (period 1.024 ms).
//----------------------------------------------------------------------------
module tickgen #(parameter DIVBITS = 11)
(
    input  wire Clock,
    input  wire Resetn,
    output wire Tick
);
    reg [DIVBITS-1:0] Q;

    always @(posedge Clock, negedge Resetn)
        if (!Resetn) Q <= 0;
        else         Q <= Q + 1'b1;

    assign Tick = &Q;

endmodule
