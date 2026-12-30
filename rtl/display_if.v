//============================================================================
// display_if.v  -  result-display logic for a 4-digit common-cathode
//                  seven-segment LED display (multiplexed)
//
// The processor writes three output ports:
//      LO  (port 00h)  low  byte of the 16-bit value to show
//      HI  (port 01h)  high byte
//      CTL (port 02h)  bit 1 = ON      1: display on, 0: all digits dark
//                      bit 0 = SIGNED  1: the value is a 2's-complement number
//
// What the logic does with the value V = {HI, LO}:
//   1. SIGN       Neg = SIGNED AND V[15].
//   2. MAGNITUDE  if Neg, the 2's complement is taken:  Mag = (NOT V) + 1,
//                 otherwise Mag = V.  (XOR gates + an incrementer.)
//   3. DIGITS     Mag is split into four hexadecimal digits d3 d2 d1 d0.
//   4. BLANKING   leading zeros are not shown: a digit is blank when it is 0
//                 and every digit to its left is 0.  Digit 0 is always shown.
//   5. MINUS      when Neg = 1 the left-most digit shows "-" (segment g).
//   6. SCANNING   a 2-bit counter selects one digit at a time (every Tick).
//                 The selected digit goes through ONE hex-to-7-segment
//                 decoder to the shared segment lines, and its digit-enable
//                 line switches on the transistor of that digit.
//
// Outputs
//      Seg[6:0] = a b c d e f g, active high (segment anodes, via resistors)
//      Dig[3:0] = digit enables, active high (each drives an NPN transistor
//                 that pulls one common cathode to ground). Dig[3] = left-most.
//
// Note: a negative value uses digit 3 for the sign, so its magnitude must fit
// in three digits (at most FFFh).  In the calculator the only negative
// results come from SUB of two 8-bit numbers, whose magnitude is at most FFh.
//============================================================================
`timescale 1ns/1ps

module display_if
(
    input  wire       Clock,
    input  wire       Resetn,
    input  wire       Tick,       // scan-rate enable (about 1 kHz)
    input  wire [7:0] Din,        // processor data bus
    input  wire       WrLo,       // 1 : write strobe for port LO
    input  wire       WrHi,       // 1 : write strobe for port HI
    input  wire       WrCtl,      // 1 : write strobe for port CTL
    output reg  [6:0] Seg,
    output reg  [3:0] Dig
);
    wire [7:0]  Lo, Hi;           // port registers
    wire [1:0]  Ctl;
    wire        On, Signed;
    wire [15:0] V;                // value to display
    wire        Neg;              // value is negative
    wire [15:0] Mag;              // magnitude
    wire        Blank3, Blank2, Blank1;
    reg  [1:0]  Scan;             // digit being driven: 0 = right-most
    reg  [3:0]  Nibble;           // hexadecimal digit selected by Scan
    reg         Blank, Minus;     // what to show instead of the digit
    wire [6:0]  Pattern;          // decoder output
    integer     k;

    //------------------------------------------------------------------
    // Output-port registers (written from the processor data bus)
    //------------------------------------------------------------------
    regn #(8) port_lo  (Din,      WrLo,  Clock, Resetn, Lo);
    regn #(8) port_hi  (Din,      WrHi,  Clock, Resetn, Hi);
    regn #(2) port_ctl (Din[1:0], WrCtl, Clock, Resetn, Ctl);

    assign On     = Ctl[1];
    assign Signed = Ctl[0];
    assign V      = {Hi, Lo};

    //------------------------------------------------------------------
    // Sign detection and sign-magnitude conversion (2's complementer)
    //------------------------------------------------------------------
    assign Neg = Signed & V[15];
    assign Mag = (V ^ {16{Neg}}) + {15'b0, Neg};     // Neg = 1 :  (NOT V) + 1

    //------------------------------------------------------------------
    // Leading-zero blanking (ripples from the left-most digit)
    //------------------------------------------------------------------
    assign Blank3 = (Mag[15:12] == 4'h0);
    assign Blank2 = Blank3 & (Mag[11:8] == 4'h0);
    assign Blank1 = Blank2 & (Mag[7:4]  == 4'h0);

    //------------------------------------------------------------------
    // Digit scan counter
    //------------------------------------------------------------------
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)   Scan <= 2'b00;
        else if (Tick) Scan <= Scan + 2'b01;

    //------------------------------------------------------------------
    // Digit multiplexer: value, blank flag and minus flag of the digit
    // that is being driven now
    //------------------------------------------------------------------
    always @(Scan, Mag, Neg, Blank1, Blank2, Blank3)
        case (Scan)
            2'b00:   begin Nibble = Mag[3:0];   Blank = 1'b0;          Minus = 1'b0; end
            2'b01:   begin Nibble = Mag[7:4];   Blank = Blank1;        Minus = 1'b0; end
            2'b10:   begin Nibble = Mag[11:8];  Blank = Blank2;        Minus = 1'b0; end
            default: begin Nibble = Mag[15:12]; Blank = Blank3 & ~Neg; Minus = Neg;  end
        endcase

    //------------------------------------------------------------------
    // Seven-segment decoder and output gating
    //------------------------------------------------------------------
    seg7_hex decoder (Nibble, Pattern);

    always @(On, Minus, Blank, Pattern, Scan)
    begin
        if (!On)        Seg = 7'b0000000;        // display off
        else if (Minus) Seg = 7'b0000001;        // "-" : segment g only
        else if (Blank) Seg = 7'b0000000;        // suppressed leading zero
        else            Seg = Pattern;

        for (k = 0; k < 4; k = k + 1)            // 2-to-4 decoder with enable On
            if (Scan == k) Dig[k] = On;
            else           Dig[k] = 1'b0;
    end

endmodule
