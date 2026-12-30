//============================================================================
// sram6116.v  -  simulation model of the external static RAM
//                (6116 type, e.g. IDT6116SA : 2K x 8, 24 pins)
//
// The model is built the way a RAM was built in class: an ADDRESS DECODER
// selects one WORD, every word is a row of eight D flip-flops, and tri-state
// drivers put the selected word on the shared data lines.
//
// Like a real chip, the 2048 words are arranged as a matrix:
//      A10..A6  ->  5-to-32 decoder  ->  32 pages (rows)        X[31:0]
//      A5..A0   ->  6-to-64 decoder  ->  64 words in each page  Y[63:0]
// A word is selected when its page line AND its word line are both 1.
//
// Pin behaviour (same truth table as the data sheet):
//      CS_n OE_n WE_n   mode        data pins
//       1    x    x     standby     high-Z
//       0    0    1     read        stored byte
//       0    1    1     output off  high-Z
//       0    x    0     write       input; stored at the END of the write
//                                   pulse (rising edge of WE_n)
// Simulation delays (ns), 70 ns speed grade:
//      TAA = 70   address -> data valid      TOE = 50   OE_n -> data valid / float
//============================================================================
`timescale 1ns/1ps

//----------------------------------------------------------------------------
// One 8-bit word: eight D flip-flops and eight tri-state drivers.
// The flip-flops take the input data when the word's write strobe ENDS.
//----------------------------------------------------------------------------
module sram_word
(
    input  wire       Sel,        // this word is addressed
    input  wire       WE,         // write strobe (active high, gated with CS)
    input  wire [7:0] Din,
    output wire [7:0] Dout        // shared column lines
);
    reg  [7:0] Q;
    wire       Wstb;

    assign Wstb = Sel & WE;

    always @(negedge Wstb)
        Q <= Din;

    assign Dout = Sel ? Q : 8'bz;

endmodule

//----------------------------------------------------------------------------
// One page: 64 words that share the column lines of the page.
//----------------------------------------------------------------------------
module sram_page
(
    input  wire        PSel,      // this page is addressed (X decoder output)
    input  wire        WE,
    input  wire [63:0] Y,         // word select lines (Y decoder outputs)
    input  wire [7:0]  Din,
    output wire [7:0]  Dout
);
    tri  [7:0]  Col;              // column lines inside the page
    wire [63:0] Ys;
    wire        Pwe;
    genvar c;

    assign Ys  = Y & {64{PSel}};  // only the addressed page sees the word lines
    assign Pwe = PSel & WE;

    generate
        for (c = 0; c < 64; c = c + 1)
        begin: words
            sram_word word (Ys[c], Pwe, Din, Col);
        end
    endgenerate

    assign Dout = PSel ? Col : 8'bz;

endmodule

//----------------------------------------------------------------------------
// The complete 2K x 8 chip.
//----------------------------------------------------------------------------
module sram6116 #(parameter TAA = 70, TOE = 50)
(
    input  wire [10:0] A,         // address inputs A10..A0
    inout  wire [7:0]  D,         // data pins I/O7..I/O0
    input  wire        CS_n,      // chip select,   active low
    input  wire        OE_n,      // output enable, active low
    input  wire        WE_n       // write enable,  active low
);
    reg  [31:0] X;                // page decoder outputs
    reg  [63:0] Y;                // word decoder outputs
    tri  [7:0]  Q;                // byte read from the selected word
    wire [7:0]  Qd;               // the same byte after the access time
    wire        WE, OE, En;
    integer     k;
    genvar      p;

    // address decoders
    always @(A)
    begin
        for (k = 0; k < 32; k = k + 1)
            X[k] = (A[10:6] == k);
        for (k = 0; k < 64; k = k + 1)
            Y[k] = (A[5:0] == k);
    end

    assign WE = ~CS_n & ~WE_n;
    assign OE = ~CS_n & ~OE_n & WE_n;

    generate
        for (p = 0; p < 32; p = p + 1)
        begin: pages
            sram_page page (X[p], WE, Y, D, Q);
        end
    endgenerate

    // output drivers
    assign #(TAA) Qd = Q;
    assign #(TOE) En = OE;
    assign D = En ? Qd : 8'bz;

endmodule
