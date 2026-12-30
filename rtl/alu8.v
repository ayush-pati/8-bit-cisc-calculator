//============================================================================
// alu8.v  -  8-bit arithmetic and logic unit of the AP-8 microprocessor
//
//   fulladd : one-bit full adder built from gates               (Chapter 3)
//   addern  : n-bit ripple-carry adder (generate loop)          (Chapter 3/4)
//   alu8    : adder/subtractor + logic unit + result multiplexer + flags
//
// Operation select code Op (= bits 6..4 of an ALU-class opcode):
//      000 ADD   F = X + Y              100 AND   F = X & Y
//      001 ADC   F = X + Y + CY         101 OR    F = X | Y
//      010 SUB   F = X - Y              110 XOR   F = X ^ Y
//      011 SBB   F = X - Y - CY         111 CMP   F = X - Y (flags only)
//
// Operand selection:
//      IncDec = 0 :  X = accumulator A,  Y = operand latch TMP
//      IncDec = 1 :  X = TMP,            Y = 00000001      (INR / DCR)
//
// Subtraction uses the 2's-complement method of Section 3.3:
//      X - Y = X + (NOT Y) + 1
// so one adder serves both operations.  The XOR gates invert Y when Sub = 1.
// For a subtraction the carry flag is the BORROW, i.e. the complement of the
// adder's carry-out (CY = 1 when X < Y, treating both as unsigned numbers).
//============================================================================
`timescale 1ns/1ps

//----------------------------------------------------------------------------
// Full adder:  s = x XOR y XOR Cin,   Cout = xy + xCin + yCin
//----------------------------------------------------------------------------
module fulladd
(
    input  wire Cin, x, y,
    output wire s, Cout
);
    wire z1, z2, z3;

    xor (s, x, y, Cin);
    and (z1, x, y);
    and (z2, x, Cin);
    and (z3, y, Cin);
    or  (Cout, z1, z2, z3);

endmodule

//----------------------------------------------------------------------------
// n-bit ripple-carry adder made of n full adders.
//----------------------------------------------------------------------------
module addern #(parameter n = 8)
(
    input  wire         carryin,
    input  wire [n-1:0] X, Y,
    output wire [n-1:0] S,
    output wire         carryout
);
    wire [n:0] C;                 // C[k] is the carry into stage k
    genvar k;

    assign C[0]     = carryin;
    assign carryout = C[n];

    generate
        for (k = 0; k < n; k = k + 1)
        begin: stage
            fulladd fa (C[k], X[k], Y[k], S[k], C[k+1]);
        end
    endgenerate

endmodule

//----------------------------------------------------------------------------
// The ALU.
//----------------------------------------------------------------------------
module alu8
(
    input  wire [7:0] A,          // accumulator
    input  wire [7:0] TMP,        // operand latch
    input  wire [2:0] Op,         // operation select (see table above)
    input  wire       IncDec,     // 1 : compute TMP + 1 or TMP - 1
    input  wire       CYin,       // present value of the carry flag
    output reg  [7:0] F,          // result
    output wire       CYout,      // new carry (borrow) flag
    output wire       Zout,       // new zero flag  : F = 00h
    output wire       Sout        // new sign flag  : F[7]
);
    wire [7:0] X, Y;              // the two operands after selection
    wire [7:0] Yx;                // Y, inverted for subtraction
    wire [7:0] Sum;               // adder output
    wire       Arith;             // 1 for ADD ADC SUB SBB CMP
    wire       Sub;               // 1 for SUB SBB CMP
    wire       UseCY;             // 1 for ADC SBB
    wire       c0;                // carry into the adder
    wire       c8;                // carry out of the adder

    // operand multiplexers
    assign X = IncDec ? TMP   : A;
    assign Y = IncDec ? 8'h01 : TMP;

    // decode the operation code
    assign Arith = ~Op[2] | (Op == 3'b111);
    assign Sub   = (~Op[2] & Op[1]) | (Op == 3'b111);
    assign UseCY = ~Op[2] & Op[0];

    // adder / subtractor
    //   ADD: c0 = 0    ADC: c0 = CY    SUB,CMP: c0 = 1    SBB: c0 = NOT CY
    assign Yx = Y ^ {8{Sub}};
    assign c0 = Sub ^ (UseCY & CYin);

    addern #(8) adder (c0, X, Yx, Sum, c8);

    // result multiplexer (adder output or one of the three logic functions)
    always @(Op, X, Y, Sum)
        case (Op)
            3'b100:  F = X & Y;
            3'b101:  F = X | Y;
            3'b110:  F = X ^ Y;
            default: F = Sum;
        endcase

    // flags
    assign CYout = Arith & (c8 ^ Sub);     // logic operations clear the carry
    assign Zout  = (F == 8'h00);
    assign Sout  = F[7];

endmodule
