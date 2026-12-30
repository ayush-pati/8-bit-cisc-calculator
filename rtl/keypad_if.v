//============================================================================
// keypad_if.v  -  interface for a 20-key matrix keypad (4 columns x 5 rows)
//
// Key layout and key codes (code = {row number, column number}, 5 bits):
//
//                 col 0   col 1   col 2   col 3
//        row 0      0       1       2       3        codes 00h..03h
//        row 1      4       5       6       7        codes 04h..07h
//        row 2      8       9       A       B        codes 08h..0Bh
//        row 3      C       D       E       F        codes 0Ch..0Fh
//        row 4      +       -       x       =        codes 10h..13h
//
// So a code below 10h IS the hexadecimal digit, and codes 10h..13h are the
// four function keys.  No look-up table is needed.
//
// HOW A KEY IS FOUND (scanning)
//   The four column lines are driven low one at a time (Col_n).  The five row
//   lines have pull-up resistors, so a row line reads 0 only when a key that
//   joins this row to the column being driven is pressed.
//
// BLOCKS
//   1. Synchroniser: two flip-flops on every row line (Section 7.8.3),
//      because a key can be pressed at any time with respect to the clock.
//   2. Priority encoder 5-to-3: gives the number of the active row and
//      AnyKey = 1 when some row is active.
//   3. Scan FSM (Moore type) with a 2-bit column counter and a debounce
//      counter.  It advances once per Tick (about every 1 ms):
//        SCAN   step through the columns until a row answers
//        PRESS  the key must stay down for DBTICKS ticks (contact bounce,
//               Section 7.8.4); then the key code is stored and KeyIrq is set
//        HELD   wait until the key is released
//        REL    the key must stay up for DBTICKS ticks, then scan again
//      One key press therefore gives exactly one interrupt request.
//   4. Interrupt-request flip-flop: set when a key code is stored, cleared
//      by the processor's interrupt acknowledge.
//============================================================================
`timescale 1ns/1ps

module keypad_if #(parameter DBTICKS = 16)
(
    input  wire       Clock,
    input  wire       Resetn,
    input  wire       Tick,       // scan-rate enable, 1 clock wide
    input  wire [4:0] Row_n,      // row lines from the keypad (0 = key pressed)
    output reg  [3:0] Col_n,      // column scan lines (one of them is 0)
    input  wire       IntAck,     // 1 for one clock: request is acknowledged
    output reg  [4:0] KeyCode,    // code of the last key that was pressed
    output reg        KeyIrq      // interrupt request to the processor
);
    parameter [1:0] S_SCAN = 2'b00, S_PRESS = 2'b01, S_HELD = 2'b10, S_REL = 2'b11;

    reg  [4:0] r1, r2;            // synchroniser flip-flops
    wire [4:0] Row;               // synchronised rows, active high
    reg  [2:0] RowNum;            // number of the active row
    reg        AnyKey;            // 1 : a key in the driven column is down
    reg  [1:0] y;                 // FSM state
    reg  [1:0] ColCnt;            // column being driven
    reg  [7:0] DbCnt;             // debounce counter
    wire       DbDone;
    wire       KeyValid;
    integer    k;

    //------------------------------------------------------------------
    // 1. Two-flip-flop synchroniser on the row lines
    //------------------------------------------------------------------
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            r1 <= 5'b11111;  r2 <= 5'b11111;
        end
        else
        begin
            r1 <= Row_n;  r2 <= r1;
        end

    assign Row = ~r2;

    //------------------------------------------------------------------
    // 2. Priority encoder (row 0 has the highest priority)
    //------------------------------------------------------------------
    always @(Row)
    begin
        AnyKey = 1'b1;
        casex (Row)
            5'bxxxx1: RowNum = 3'd0;
            5'bxxx10: RowNum = 3'd1;
            5'bxx100: RowNum = 3'd2;
            5'bx1000: RowNum = 3'd3;
            5'b10000: RowNum = 3'd4;
            default:  begin
                          AnyKey = 1'b0;
                          RowNum = 3'd0;
                      end
        endcase
    end

    //------------------------------------------------------------------
    // 3. Scan and debounce FSM
    //------------------------------------------------------------------
    assign DbDone = (DbCnt == DBTICKS - 1);

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            y <= S_SCAN;  ColCnt <= 2'b00;  DbCnt <= 8'd0;  KeyCode <= 5'b00000;
        end
        else if (Tick)
            case (y)
                S_SCAN:  if (AnyKey)
                         begin
                             y <= S_PRESS;  DbCnt <= 8'd0;       // keep this column
                         end
                         else
                             ColCnt <= ColCnt + 2'b01;           // try the next column
                S_PRESS: if (!AnyKey)
                             y <= S_SCAN;                        // it was only a bounce
                         else if (DbDone)
                         begin
                             KeyCode <= {RowNum, ColCnt};        // accept the key
                             y <= S_HELD;
                         end
                         else
                             DbCnt <= DbCnt + 8'd1;
                S_HELD:  if (!AnyKey)
                         begin
                             y <= S_REL;  DbCnt <= 8'd0;
                         end
                S_REL:   if (AnyKey)
                             y <= S_HELD;                        // bounce on release
                         else if (DbDone)
                             y <= S_SCAN;
                         else
                             DbCnt <= DbCnt + 8'd1;
            endcase

    // 1 for the single clock cycle in which the key code is stored
    assign KeyValid = Tick & (y == S_PRESS) & AnyKey & DbDone;

    // column drivers: 2-to-4 decoder with active-low outputs
    always @(ColCnt)
        for (k = 0; k < 4; k = k + 1)
            if (ColCnt == k) Col_n[k] = 1'b0;
            else             Col_n[k] = 1'b1;

    //------------------------------------------------------------------
    // 4. Interrupt-request flip-flop
    //------------------------------------------------------------------
    always @(posedge Clock, negedge Resetn)
        if (!Resetn)       KeyIrq <= 1'b0;
        else if (KeyValid) KeyIrq <= 1'b1;
        else if (IntAck)   KeyIrq <= 1'b0;

endmodule
