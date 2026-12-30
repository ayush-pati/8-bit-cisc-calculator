//============================================================================
// mul8.v  -  8 x 8 -> 16-bit sequential shift-and-add multiplier
//            (the hardware behind the MUL instruction of the AP-8)
//
// Method (Section 7.4, shift-and-add): look at one multiplier bit per clock
// cycle, add the multiplicand to the partial product when that bit is 1,
// then shift.  This version shifts the PARTIAL PRODUCT to the right instead
// of shifting the multiplicand to the left, so that an 8-bit adder is
// enough (the textbook circuit needs a 2n-bit adder):
//
//      RM       : multiplicand                     (8 bits)
//      {PH,PL}  : 16-bit shift-right register.  PL starts as the multiplier
//                 and PH (the upper half of the partial product) starts at 0.
//      Count    : counts the 8 iterations
//
//      each clock cycle in state RUN:
//          Sum     = PH + (PL[0] ? RM : 0)          9 bits (carry included)
//          {PH,PL} = {Sum, PL[7:1]}                 shift right by one
//
// After 8 cycles {PH,PL} holds the 16-bit product.  The multiplier bits are
// shifted out at the right as the product bits are shifted in at the left.
//
// Control FSM (Moore type):
//      IDLE --Start--> RUN --(8 cycles)--> DONE --> IDLE
//      Done = 1 in state DONE.  The product stays in {PH,PL} until the next
//      Start.
//============================================================================
`timescale 1ns/1ps

module mul8
(
    input  wire        Clock,
    input  wire        Resetn,
    input  wire        Start,     // 1 for one clock cycle: begin a multiplication
    input  wire [7:0]  Mplier,    // multiplier   (accumulator A)
    input  wire [7:0]  Mcand,     // multiplicand (register B)
    output wire [15:0] P,         // product
    output wire        Done       // 1 for one clock cycle when P is ready
);
    parameter [1:0] S_IDLE = 2'b00, S_RUN = 2'b01, S_DONE = 2'b10;

    reg  [1:0] y, Y;              // present state, next state
    reg  [7:0] RM;                // multiplicand register
    reg  [7:0] PH, PL;            // partial product / multiplier
    reg  [2:0] Count;             // iteration counter 0..7
    wire [8:0] Sum;               // PH + (RM or 0), with carry

    // ---------------- control circuit ----------------
    // next-state logic
    always @(y, Start, Count)
        case (y)
            S_IDLE:  if (Start) Y = S_RUN;
                     else       Y = S_IDLE;
            S_RUN:   if (Count == 3'b111) Y = S_DONE;
                     else                 Y = S_RUN;
            S_DONE:  Y = S_IDLE;
            default: Y = S_IDLE;
        endcase

    // state flip-flops
    always @(posedge Clock, negedge Resetn)
        if (!Resetn) y <= S_IDLE;
        else         y <= Y;

    assign Done = (y == S_DONE);

    // ---------------- datapath circuit ----------------
    // add the multiplicand only when the current multiplier bit is 1
    assign Sum = {1'b0, PH} + (PL[0] ? {1'b0, RM} : 9'b000000000);

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            RM <= 8'h00;  PH <= 8'h00;  PL <= 8'h00;  Count <= 3'b000;
        end
        else
            case (y)
                S_IDLE:  if (Start)
                         begin
                             RM    <= Mcand;      // load the operands
                             PL    <= Mplier;
                             PH    <= 8'h00;      // clear the partial product
                             Count <= 3'b000;
                         end
                S_RUN:   begin
                             {PH, PL} <= {Sum, PL[7:1]};   // add and shift right
                             Count    <= Count + 3'b001;
                         end
                default: ;                        // DONE: hold the product
            endcase

    assign P = {PH, PL};

endmodule
