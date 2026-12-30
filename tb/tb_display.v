//============================================================================
// tb_display.v  -  testbench: DISPLAY OUTPUT
//                  (seven-segment decoder and result-display logic)
//
//   Part 1  seg7_hex: the segment pattern of each of the 16 digits is
//           printed and compared with the gate-level version seg7_hex_gates
//           (the Karnaugh-map expressions).  They must be identical.
//   Part 2  display_if with selected values: unsigned results, leading-zero
//           blanking, negative (signed) results with the minus sign, and the
//           display switched off.  The testbench "reads" the display the way
//           an eye does: whenever digit line k is active it notes the
//           segment pattern and converts the four patterns back to text.
//   Part 3  multiplexing: only one digit line is active at a time, and the
//           digits are driven in the order 0, 1, 2, 3, each for one tick.
//   Part 4  EXHAUSTIVE: all 65 536 values, unsigned and signed (131 072
//           cases), compared with the text computed here in a different way.
//
// Run:  iverilog -g2005 -o tb_display.vvp tb_display.v ../rtl/display_if.v
//                ../rtl/seg7_hex.v ../rtl/regs.v
//       vvp tb_display.vvp
//============================================================================
`timescale 1ns/1ps

module tb_display;

    reg         Clock, Resetn;
    reg         Tick;
    reg         fast;             // 1 : a tick in every clock cycle (Part 4)
    reg  [7:0]  Din;
    reg         WrLo, WrHi, WrCtl;
    wire [6:0]  Seg;
    wire [3:0]  Dig;

    // Part 1
    reg  [3:0]  Hex;
    wire [6:0]  SegB, SegG;

    // the "eye": last segment pattern seen on each digit
    reg  [6:0]  seen3, seen2, seen1, seen0;

    integer     checks, errors, i, s, tcount, n_bad;
    reg  [31:0] text, expected;   // four characters, left-most digit first
    reg  [3:0]  prev_dig;

    display_if     dut  (.Clock(Clock), .Resetn(Resetn), .Tick(Tick), .Din(Din),
                         .WrLo(WrLo), .WrHi(WrHi), .WrCtl(WrCtl), .Seg(Seg), .Dig(Dig));
    seg7_hex       decB (Hex, SegB);
    seg7_hex_gates decG (Hex, SegG);

    initial Clock = 1'b0;
    always #250 Clock = ~Clock;                 // 2 MHz

    // tick: one clock in four (speeded up), or every clock in fast mode
    always @(negedge Clock)
    begin
        tcount = tcount + 1;
        Tick = fast | (tcount % 4 == 0);
    end

    //------------------------------------------------------------------
    // the eye: note the pattern of whichever digit is lit
    //------------------------------------------------------------------
    always @(posedge Clock)
        case (Dig)
            4'b0001: seen0 = Seg;
            4'b0010: seen1 = Seg;
            4'b0100: seen2 = Seg;
            4'b1000: seen3 = Seg;
            4'b0000: begin seen3 = 7'd0; seen2 = 7'd0; seen1 = 7'd0; seen0 = 7'd0; end
            default: begin
                         errors = errors + 1;
                         $display("  FAIL  more than one digit line active: Dig = %b", Dig);
                     end
        endcase

    //------------------------------------------------------------------
    // segment pattern (a b c d e f g) -> the character a person would read
    //------------------------------------------------------------------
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

    // hexadecimal digit -> character as it appears on the display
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

    // what the display SHOULD show for value v (reference, written without
    // looking at how display_if does it)
    function [31:0] reference;
        input [15:0] v;
        input        sgn;
        reg          neg;
        reg   [15:0] mag;
        reg   [7:0]  c3, c2, c1, c0;
    begin
        neg = sgn & v[15];
        if (neg) mag = 16'd0 - v;
        else     mag = v;
        c0 = hexchar(mag[3:0]);
        if (mag < 16'h0010) c1 = " "; else c1 = hexchar(mag[7:4]);
        if (mag < 16'h0100) c2 = " "; else c2 = hexchar(mag[11:8]);
        if (neg)                 c3 = "-";
        else if (mag < 16'h1000) c3 = " ";
        else                     c3 = hexchar(mag[15:12]);
        reference = {c3, c2, c1, c0};
    end
    endfunction

    //------------------------------------------------------------------
    // tasks
    //------------------------------------------------------------------
    // write one output port, as the processor does in an OUT instruction
    task write_port;
        input [1:0] port;         // 0 = LO, 1 = HI, 2 = CTL
        input [7:0] value;
    begin
        @(negedge Clock);
        Din = value;
        WrLo = (port == 2'd0);  WrHi = (port == 2'd1);  WrCtl = (port == 2'd2);
        @(negedge Clock);
        WrLo = 1'b0;  WrHi = 1'b0;  WrCtl = 1'b0;
    end
    endtask

    // write a 16-bit value and the control byte, then read the display
    task show;
        input [15:0] v;
        input [7:0]  ctl;
    begin
        write_port(2'd0, v[7:0]);
        write_port(2'd1, v[15:8]);
        write_port(2'd2, ctl);
        if (fast) repeat (6)  @(posedge Clock);   // one full scan and a little more
        else      repeat (24) @(posedge Clock);
        #1 text = {seg2char(seen3), seg2char(seen2), seg2char(seen1), seg2char(seen0)};
    end
    endtask

    task expect_text;
        input [15:0]     v;
        input [7:0]      ctl;
        input [31:0]     want;
        input [8*56:1]   note;
    begin
        show(v, ctl);
        checks = checks + 1;
        if (text !== want)
        begin
            errors = errors + 1;
            $display("  FAIL  value %h ctl %b : display \"%s\", expected \"%s\"   %0s", v, ctl[1:0], text, want, note);
        end
        else
            $display("  ok    value %h ctl %b : display \"%s\"   %0s", v, ctl[1:0], text, note);
    end
    endtask

    initial
    begin
        $dumpfile("tb_display.vcd");
        $dumpvars(0, tb_display);
        checks = 0;  errors = 0;  tcount = 0;  fast = 1'b0;  Tick = 1'b0;
        Din = 8'h00;  WrLo = 1'b0;  WrHi = 1'b0;  WrCtl = 1'b0;  Hex = 4'h0;
        seen3 = 7'd0;  seen2 = 7'd0;  seen1 = 7'd0;  seen0 = 7'd0;
        Resetn = 1'b0;
        #1100 Resetn = 1'b1;

        $display("--------------------------------------------------------------");
        $display(" Part 1 : hexadecimal to seven-segment decoder");
        $display("--------------------------------------------------------------");
        $display("   Hex   a b c d e f g   shows   gate-level version");
        for (i = 0; i < 16; i = i + 1)
        begin
            Hex = i;
            #10;
            checks = checks + 1;
            if (SegB !== SegG || seg2char(SegB) !== hexchar(Hex))
                errors = errors + 1;
            $display("    %h    %b %b %b %b %b %b %b     %s     %b  %0s", Hex,
                     SegB[6], SegB[5], SegB[4], SegB[3], SegB[2], SegB[1], SegB[0],
                     seg2char(SegB), SegG, (SegB === SegG) ? "same" : "DIFFERENT");
        end

        $display("--------------------------------------------------------------");
        $display(" Part 2 : result-display logic (ctl bit 1 = ON, bit 0 = SIGNED)");
        $display("--------------------------------------------------------------");
        show(16'h1234, 8'h00);
        checks = checks + 1;
        if (text !== "    " || Dig !== 4'b0000 || Seg !== 7'b0000000)
        begin
            errors = errors + 1;
            $display("  FAIL  display should be dark after reset / with ON = 0");
        end
        else
            $display("  ok    value 1234 ctl 00 : display \"%s\"   ON = 0: all digits dark", text);
        expect_text(16'h0000, 8'h02, "   0", "zero: only the last digit is shown");
        expect_text(16'h0046, 8'h02, "  46", "12h + 34h");
        expect_text(16'h01FE, 8'h02, " 1FE", "FFh + FFh");
        expect_text(16'hFE01, 8'h02, "FE01", "FFh x FFh (unsigned, bit 15 = 1)");
        expect_text(16'h0A0B, 8'h02, " A0b", "a zero in the middle is not blanked");
        expect_text(16'h1000, 8'h02, "1000", "trailing zeros are shown");
        expect_text(16'hCDEF, 8'h02, "CdEF", "letters C d E F");
        expect_text(16'h0005, 8'h03, "   5", "0Ah - 05h : positive, signed mode");
        expect_text(16'hFFFB, 8'h03, "-  5", "05h - 0Ah = -5 : minus sign");
        expect_text(16'hFF01, 8'h03, "- FF", "00h - FFh = -FFh");
        expect_text(16'hFFFF, 8'h03, "-  1", "-1");
        expect_text(16'hFFFB, 8'h02, "FFFb", "the same bits in unsigned mode");
        expect_text(16'hF001, 8'h03, "-FFF", "largest magnitude that fits beside the sign");

        $display("--------------------------------------------------------------");
        $display(" Part 3 : multiplexing (value 1234h, one tick = 4 clocks)");
        $display("--------------------------------------------------------------");
        show(16'h1234, 8'h02);
        n_bad = 0;
        @(posedge Tick);
        @(posedge Clock);  #1;
        prev_dig = Dig;
        for (i = 0; i < 8; i = i + 1)
        begin
            $display("   Dig = %b   Seg = %b   digit shown: %s", Dig, Seg, seg2char(Seg));
            repeat (4) @(posedge Clock);
            #1;
            // the active line must move one place to the left (and wrap around)
            if (Dig !== {prev_dig[2:0], prev_dig[3]}) n_bad = n_bad + 1;
            prev_dig = Dig;
        end
        checks = checks + 1;
        if (n_bad != 0)
        begin
            errors = errors + 1;
            $display("  FAIL  digit lines are not driven in the order 0,1,2,3");
        end
        else
            $display("  ok    digit lines are driven one at a time in the order 0,1,2,3");

        $display("--------------------------------------------------------------");
        $display(" Part 4 : exhaustive test (waveform dump switched off)");
        $display("--------------------------------------------------------------");
        $dumpoff;
        fast = 1'b1;
        n_bad = 0;
        for (s = 0; s < 2; s = s + 1)
            for (i = 0; i < 65536; i = i + 1)
            begin
                show(i, 8'h02 | s);
                expected = reference(i, s);
                if (text !== expected)
                begin
                    n_bad = n_bad + 1;
                    if (n_bad <= 10)
                        $display("  FAIL  value %h signed=%0d : display \"%s\", expected \"%s\"", i[15:0], s, text, expected);
                end
            end
        checks = checks + 1;
        if (n_bad != 0) errors = errors + 1;
        $display("  131072 cases (65536 values, unsigned and signed) : %0d wrong", n_bad);

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display(" RESULT: tb_display PASSED");
        else             $display(" RESULT: tb_display FAILED");
        $finish;
    end

endmodule
