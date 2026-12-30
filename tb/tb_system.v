//============================================================================
// tb_system.v  -  testbench: THE COMPLETE CALCULATOR
//
// calc_system (processor + Flash ROM with the firmware calc.asm + SRAM +
// decoders + keypad interface + CLEAR button + display logic + clock and
// reset circuits) is operated only through its external pins, the way a
// user would operate it:
//      - keys are "pressed" on a model of the 4 x 5 key matrix, with
//        contact bounce on every press and release;
//      - the result is "read" from the multiplexed seven-segment outputs.
//
//   Test 1  power-on reset: the display shows 0
//   Test 2  12 + 34 = 46, checking the display after every key
//   Test 3  addition with a carry into the third digit: FF + FF = 1FE
//   Test 4  subtraction: positive, negative (minus sign) and zero results
//   Test 5  multiplication: FF x FF = FE01, 12 x 34 = 3A8, anything x 0
//   Test 6  entry rules: digits shift in from the right, the operator can be
//           changed, '=' without an operator is ignored, an operator after a
//           result is ignored, a digit after a result starts a new sum
//   Test 7  the CLEAR button (interrupt level 0)
//   Test 8  the RESET button in the middle of an entry
//   Test 9  150 random calculations, compared with the expected value
//
// Time base speeded up for simulation: Tick every 2^3 clocks, debounce
// 3 ticks (the real values 2^11 and 16 are used in tb_system_realtime.v).
//
// Run:  see run_all.sh   (ROM model used: fw/calc_rom.v)
//============================================================================
`timescale 1ns/1ps

module tb_system;

    parameter TICK = 500 * 8;                   // tick period in ns

    reg         Osc, RstIn_n, ClrBtn_n;
    reg  [4:0]  KRow_n;
    wire [3:0]  KCol_n;
    wire [6:0]  Seg;
    wire [3:0]  Dig;
    wire        Halt;

    // key matrix model
    reg         key_down;
    reg  [2:0]  key_row;
    reg  [1:0]  key_col;

    // the "eye": last segment pattern seen on each digit
    reg  [6:0]  seen3, seen2, seen1, seen0;

    integer     checks, errors, i, n_bad, seed;
    integer     n_halt;           // how many times the processor has entered HLT
    reg  [31:0] text;
    reg  [7:0]  ra, rb;
    reg  [1:0]  rop;

    // key codes of the function keys
    parameter [4:0] K_ADD = 5'h10, K_SUB = 5'h11, K_MUL = 5'h12, K_EQU = 5'h13;

    calc_system #(.DIVBITS(3), .DBTICKS(3)) dut
    (
        .Osc(Osc), .RstIn_n(RstIn_n), .KRow_n(KRow_n), .KCol_n(KCol_n),
        .ClrBtn_n(ClrBtn_n), .Seg(Seg), .Dig(Dig), .Halt(Halt)
    );

    initial Osc = 1'b0;
    always #125 Osc = ~Osc;                     // 4 MHz crystal oscillator

    //------------------------------------------------------------------
    // key matrix: a closed key pulls its row line low when its column
    // line is the one being driven low (the rows have pull-up resistors)
    //------------------------------------------------------------------
    always @(key_down, key_row, key_col, KCol_n)
    begin
        KRow_n = 5'b11111;
        if (key_down && KCol_n[key_col] == 1'b0) KRow_n[key_row] = 1'b0;
    end

    // count the times the processor goes (back) to HLT
    always @(posedge Halt) n_halt = n_halt + 1;

    //------------------------------------------------------------------
    // the "eye": remembers the segment pattern last shown on each digit,
    // as a person looking at the multiplexed display sees it.  When no
    // digit line is active (display off) all four digits are dark.
    // This always block is the only process that writes seen3..seen0.
    //------------------------------------------------------------------
    always @(posedge dut.Clock)
        case (Dig)
            4'b0001: seen0 = Seg;
            4'b0010: seen1 = Seg;
            4'b0100: seen2 = Seg;
            4'b1000: seen3 = Seg;
            default: begin seen3 = 7'd0; seen2 = 7'd0; seen1 = 7'd0; seen0 = 7'd0; end
        endcase

    function [7:0] seg2char;
        input [6:0] p;
        case (p)
            7'b1111110: seg2char = "0";    7'b0110000: seg2char = "1";
            7'b1101101: seg2char = "2";    7'b1111001: seg2char = "3";
            7'b0110011: seg2char = "4";    7'b1011011: seg2char = "5";
            7'b1011111: seg2char = "6";    7'b1110000: seg2char = "7";
            7'b1111111: seg2char = "8";    7'b1111011: seg2char = "9";
            7'b1110111: seg2char = "A";    7'b0011111: seg2char = "b";
            7'b1001110: seg2char = "C";    7'b0111101: seg2char = "d";
            7'b1001111: seg2char = "E";    7'b1000111: seg2char = "F";
            7'b0000001: seg2char = "-";    7'b0000000: seg2char = " ";
            default:    seg2char = "?";
        endcase
    endfunction

    function [7:0] hexchar;
        input [3:0] h;
        case (h)
            4'hA:    hexchar = "A";
            4'hB:    hexchar = "b";
            4'hC:    hexchar = "C";
            4'hD:    hexchar = "d";
            4'hE:    hexchar = "E";
            4'hF:    hexchar = "F";
            default: hexchar = 8'h30 + {4'b0000, h};
        endcase
    endfunction

    // text that the display should show for a signed result (range -FFFh .. +FFFFh)
    function [31:0] result_text;
        input        neg;
        input [15:0] mag;
        reg   [7:0]  c3, c2, c1, c0;
    begin
        c0 = hexchar(mag[3:0]);
        if (mag < 16'h0010) c1 = " "; else c1 = hexchar(mag[7:4]);
        if (mag < 16'h0100) c2 = " "; else c2 = hexchar(mag[11:8]);
        if (neg)                 c3 = "-";
        else if (mag < 16'h1000) c3 = " ";
        else                     c3 = hexchar(mag[15:12]);
        result_text = {c3, c2, c1, c0};
    end
    endfunction

    //------------------------------------------------------------------
    // tasks
    //------------------------------------------------------------------
    // press and release one key (code = {row, column}) with contact bounce,
    // and wait until the processor has dealt with it.  The interface may
    // accept the key while the contact is still bouncing, so the task simply
    // waits until the processor has gone back to HLT once more.
    task press;
        input [4:0] code;
        integer     h0;
    begin
        h0 = n_halt;
        key_row = code[4:2];  key_col = code[1:0];
        key_down = 1'b1;  #(TICK * 1.3);                    // bounce on closing
        key_down = 1'b0;  #(TICK * 0.9);
        key_down = 1'b1;  #(TICK * 2.2);
        key_down = 1'b0;  #(TICK * 1.1);
        key_down = 1'b1;                                    // firmly closed
        wait (n_halt > h0);                                 // service routine finished
        #(TICK * 6);
        key_down = 1'b0;  #(TICK * 1.2);                    // bounce on opening
        key_down = 1'b1;  #(TICK * 0.8);
        key_down = 1'b0;                                    // firmly open
        #(TICK * 12);                                       // release is debounced
    end
    endtask

    // type a two-digit hexadecimal number
    task type_byte;
        input [7:0] v;
    begin
        press({1'b0, v[7:4]});
        press({1'b0, v[3:0]});
    end
    endtask

    // press the CLEAR button (with bounce) and wait for the processor
    task press_clear;
        integer     h0;
    begin
        h0 = n_halt;
        ClrBtn_n = 1'b0;  #(TICK * 1.3);
        ClrBtn_n = 1'b1;  #(TICK * 0.9);
        ClrBtn_n = 1'b0;
        wait (n_halt > h0);
        #(TICK * 6);
        ClrBtn_n = 1'b1;
        #(TICK * 12);
    end
    endtask

    // read the four digits
    task read_display;
    begin
        #(TICK * 9);                                        // two full scans
        text = {seg2char(seen3), seg2char(seen2), seg2char(seen1), seg2char(seen0)};
    end
    endtask

    task expect_display;
        input [31:0]     want;
        input [8*56:1]   note;
    begin
        read_display;
        checks = checks + 1;
        if (text !== want)
        begin
            errors = errors + 1;
            $display("  FAIL  display \"%s\", expected \"%s\"   %0s", text, want, note);
        end
        else
            $display("  ok    display \"%s\"   %0s", text, note);
    end
    endtask

    // one complete calculation  a (op) b =  and its check
    //   op : 0 = add, 1 = subtract, 2 = multiply
    task calculate;
        input [7:0] a;
        input [1:0] op;
        input [7:0] b;
        input       quiet;        // 1 : print only if it is wrong
        reg  [31:0] want;
        reg  [15:0] r;
        reg  [7:0]  opch;
    begin
        type_byte(a);
        press(K_ADD + {3'b000, op});
        type_byte(b);
        press(K_EQU);
        case (op)
            2'd0:    begin r = a + b;  want = result_text(1'b0, r);  opch = "+"; end
            2'd1:    begin
                         opch = "-";
                         if (a >= b) begin r = a - b;  want = result_text(1'b0, r); end
                         else        begin r = b - a;  want = result_text(1'b1, r); end
                     end
            default: begin r = a * b;  want = result_text(1'b0, r);  opch = "x"; end
        endcase
        read_display;
        checks = checks + 1;
        if (text !== want)
        begin
            errors = errors + 1;  n_bad = n_bad + 1;
            $display("  FAIL  %h %s %h = : display \"%s\", expected \"%s\"", a, opch, b, text, want);
        end
        else if (!quiet)
            $display("  ok    %h %s %h = : display \"%s\"", a, opch, b, text);
    end
    endtask

    initial
    begin
        $dumpfile("tb_system.vcd");
        $dumpvars(1, tb_system);                // the external pins
        $dumpvars(1, tb_system.dut);            // the buses between the chips
        $dumpvars(1, tb_system.dut.U1.datapath);// processor registers
        $dumpvars(1, tb_system.dut.U1.control); // processor sequencer
        $dumpvars(1, tb_system.dut.U6);         // keypad interface
        $dumpvars(1, tb_system.dut.U7);         // CLEAR button
        $dumpvars(1, tb_system.dut.U8);         // display logic
        checks = 0;  errors = 0;  n_bad = 0;  seed = 224;  n_halt = 0;
        key_down = 1'b0;  key_row = 3'd0;  key_col = 2'd0;  ClrBtn_n = 1'b1;

        $display("--------------------------------------------------------------");
        $display(" Test 1 : power-on reset");
        $display("--------------------------------------------------------------");
        RstIn_n = 1'b0;
        #2000;
        checks = checks + 1;
        if (Dig !== 4'b0000 || Seg !== 7'b0000000)
        begin
            errors = errors + 1;
            $display("  FAIL  display not dark during reset");
        end
        else
            $display("  ok    during reset: all digits dark");
        RstIn_n = 1'b1;
        wait (n_halt > 0);                      // firmware has initialised and waits
        expect_display("   0", "after reset");

        $display("--------------------------------------------------------------");
        $display(" Test 2 : 12 + 34 = 46, display after every key");
        $display("--------------------------------------------------------------");
        press(5'h01);   expect_display("   1", "key 1");
        press(5'h02);   expect_display("  12", "key 2");
        press(K_ADD);   expect_display("  12", "key + (operand A stays on the display)");
        press(5'h03);   expect_display("   3", "key 3");
        press(5'h04);   expect_display("  34", "key 4");
        press(K_EQU);   expect_display("  46", "key =");
        $dumpoff;                               // waveforms are kept for Tests 1 and 2 only

        $display("--------------------------------------------------------------");
        $display(" Test 3 : addition with carry");
        $display("--------------------------------------------------------------");
        calculate(8'hFF, 2'd0, 8'hFF, 1'b0);
        calculate(8'h80, 2'd0, 8'h80, 1'b0);
        calculate(8'h00, 2'd0, 8'h00, 1'b0);

        $display("--------------------------------------------------------------");
        $display(" Test 4 : subtraction with signed results");
        $display("--------------------------------------------------------------");
        calculate(8'h0A, 2'd1, 8'h05, 1'b0);
        calculate(8'h05, 2'd1, 8'h0A, 1'b0);
        calculate(8'h00, 2'd1, 8'hFF, 1'b0);
        calculate(8'h12, 2'd1, 8'h34, 1'b0);
        calculate(8'h80, 2'd1, 8'h80, 1'b0);
        calculate(8'hFF, 2'd1, 8'h00, 1'b0);

        $display("--------------------------------------------------------------");
        $display(" Test 5 : multiplication");
        $display("--------------------------------------------------------------");
        calculate(8'hFF, 2'd2, 8'hFF, 1'b0);
        calculate(8'h12, 2'd2, 8'h34, 1'b0);
        calculate(8'h0D, 2'd2, 8'h0B, 1'b0);
        calculate(8'h7C, 2'd2, 8'h00, 1'b0);
        calculate(8'h10, 2'd2, 8'h10, 1'b0);

        $display("--------------------------------------------------------------");
        $display(" Test 6 : entry rules");
        $display("--------------------------------------------------------------");
        press(5'h01);  press(5'h02);  press(5'h03);
        expect_display("  23", "1 2 3 typed: the last two digits count");
        press(K_ADD);  press(K_SUB);
        press(5'h03);
        press(K_EQU);
        expect_display("  20", "23 + - 3 = : the last operator (-) is used");
        press(K_MUL);
        expect_display("  20", "operator key after a result: ignored");
        press(K_EQU);
        expect_display("  20", "= after a result: ignored");
        press(5'h07);
        expect_display("   7", "digit after a result starts a new calculation");
        press(K_EQU);
        expect_display("   7", "= without an operator: ignored");
        press(K_MUL);  press(5'h06);  press(K_EQU);
        expect_display("  2A", "7 x 6 = 2Ah");

        $display("--------------------------------------------------------------");
        $display(" Test 7 : CLEAR button (interrupt level 0)");
        $display("--------------------------------------------------------------");
        press(5'h0A);  press(5'h0B);  press(K_ADD);  press(5'h0C);
        expect_display("   C", "Ab + C typed");
        press_clear;
        expect_display("   0", "CLEAR pressed");
        calculate(8'h21, 2'd0, 8'h21, 1'b0);

        $display("--------------------------------------------------------------");
        $display(" Test 8 : RESET button in the middle of an entry");
        $display("--------------------------------------------------------------");
        press(5'h0F);  press(5'h0E);  press(K_MUL);
        expect_display("  FE", "FE x typed");
        #777 RstIn_n = 1'b0;
        i = n_halt;
        #3000 RstIn_n = 1'b1;
        wait (n_halt > i);
        expect_display("   0", "after RESET");
        calculate(8'h09, 2'd2, 8'h09, 1'b0);

        $display("--------------------------------------------------------------");
        $display(" Test 9 : 150 random calculations");
        $display("--------------------------------------------------------------");
        n_bad = 0;
        for (i = 0; i < 150; i = i + 1)
        begin
            ra  = $random(seed);
            rb  = $random(seed);
            rop = i % 3;
            calculate(ra, rop, rb, 1'b1);
        end
        $display("  150 random calculations (50 each of + - x) : %0d wrong", n_bad);

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display(" RESULT: tb_system PASSED");
        else             $display(" RESULT: tb_system FAILED");
        $finish;
    end

    initial
    begin
        #2000000000;
        $display(" RESULT: tb_system FAILED (time-out)");
        $finish;
    end

endmodule
