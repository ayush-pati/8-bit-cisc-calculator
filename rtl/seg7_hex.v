//============================================================================
// seg7_hex.v  -  hexadecimal to seven-segment decoder (common-cathode display)
//
// Segment names and the bit order used everywhere in this project:
//
//          a                 Seg[6] = a     Seg[2] = e
//        -----               Seg[5] = b     Seg[1] = f
//     f |     | b            Seg[4] = c     Seg[0] = g
//        --g--               Seg[3] = d
//     e |     | c
//        -----           A segment output of 1 lights the LED, because in a
//          d             COMMON-CATHODE display the cathodes are joined and
//                        each anode is driven high through a resistor.
//
// Two descriptions of the same circuit are given:
//   seg7_hex        behavioural: the truth table written as a case statement
//   seg7_hex_gates  the minimum sum-of-products expressions obtained from
//                   the seven Karnaugh maps, written with gate-level operators
// The testbench tb_display.v proves that both give identical outputs for all
// 16 input values.  The display interface uses seg7_hex.
//============================================================================
`timescale 1ns/1ps

//----------------------------------------------------------------------------
// Behavioural version (truth table).
//----------------------------------------------------------------------------
module seg7_hex
(
    input  wire [3:0] Hex,        // digit value 0h..Fh
    output reg  [6:0] Seg         // segments  a b c d e f g
);

    always @(Hex)
        case (Hex)                //            abcdefg
            4'h0: Seg = 7'b1111110;
            4'h1: Seg = 7'b0110000;
            4'h2: Seg = 7'b1101101;
            4'h3: Seg = 7'b1111001;
            4'h4: Seg = 7'b0110011;
            4'h5: Seg = 7'b1011011;
            4'h6: Seg = 7'b1011111;
            4'h7: Seg = 7'b1110000;
            4'h8: Seg = 7'b1111111;
            4'h9: Seg = 7'b1111011;
            4'hA: Seg = 7'b1110111;      // A
            4'hB: Seg = 7'b0011111;      // b  (lower case, so that it differs from 8)
            4'hC: Seg = 7'b1001110;      // C
            4'hD: Seg = 7'b0111101;      // d  (lower case, so that it differs from 0)
            4'hE: Seg = 7'b1001111;      // E
            default: Seg = 7'b1000111;   // F
        endcase

endmodule

//----------------------------------------------------------------------------
// Gate-level version: minimum sum-of-products from the Karnaugh maps.
// Input variables  w = Hex[3], x = Hex[2], y = Hex[1], z = Hex[0].
//----------------------------------------------------------------------------
module seg7_hex_gates
(
    input  wire [3:0] Hex,
    output wire [6:0] Seg
);
    wire w, x, y, z;

    assign w = Hex[3];
    assign x = Hex[2];
    assign y = Hex[1];
    assign z = Hex[0];

    // a = x'z' + w'y + xy + wz' + w'xz + wx'y'
    assign Seg[6] = (~x & ~z) | (~w & y) | (x & y) | (w & ~z) | (~w & x & z) | (w & ~x & ~y);
    // b = x'z' + w'x' + w'y'z' + w'yz + wy'z
    assign Seg[5] = (~x & ~z) | (~w & ~x) | (~w & ~y & ~z) | (~w & y & z) | (w & ~y & z);
    // c = w'y' + y'z + w'z + w'x + wx'
    assign Seg[4] = (~w & ~y) | (~y & z) | (~w & z) | (~w & x) | (w & ~x);
    // d = wy' + w'x'z' + x'yz + xy'z + xyz'
    assign Seg[3] = (w & ~y) | (~w & ~x & ~z) | (~x & y & z) | (x & ~y & z) | (x & y & ~z);
    // e = x'z' + yz' + wy + wx
    assign Seg[2] = (~x & ~z) | (y & ~z) | (w & y) | (w & x);
    // f = y'z' + xz' + wx' + wy + w'xy'
    assign Seg[1] = (~y & ~z) | (x & ~z) | (w & ~x) | (w & y) | (~w & x & ~y);
    // g = x'y + yz' + wx' + wz + w'xy'
    assign Seg[0] = (~x & y) | (y & ~z) | (w & ~x) | (w & z) | (~w & x & ~y);

endmodule
