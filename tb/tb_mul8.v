//============================================================================
// tb_mul8.v  -  testbench for the shift-and-add multiplier (mul8)
//
// Part 1  one multiplication (0Dh x 0Bh = 13 x 11 = 143 = 008Fh) traced
//         clock by clock, to show the add-and-shift steps.
// Part 2  EXHAUSTIVE test: all 256 x 256 = 65 536 operand pairs.  For each
//         pair the testbench checks
//           - the 16-bit product (against the * operator),
//           - that Done arrives exactly 9 clocks after Start
//             (8 add-and-shift cycles + 1 cycle in state DONE),
//           - that the product is still there one clock later.
//
// Run:  iverilog -g2005 -o tb_mul8.vvp tb_mul8.v ../rtl/mul8.v
//       vvp tb_mul8.vvp
//============================================================================
`timescale 1ns/1ps

module tb_mul8;

    reg         Clock, Resetn, Start;
    reg  [7:0]  Mplier, Mcand;
    wire [15:0] P;
    wire        Done;

    integer a, b, errors, tests, cycles;
    reg     trace;                // 1 : print every clock cycle

    mul8 dut (.Clock(Clock), .Resetn(Resetn), .Start(Start),
              .Mplier(Mplier), .Mcand(Mcand), .P(P), .Done(Done));

    // 2 MHz clock: period 500 ns
    initial Clock = 1'b0;
    always #250 Clock = ~Clock;

    // print the internal registers after every clock edge (Part 1 only)
    always @(posedge Clock)
        if (trace)
            #1 $display("   t=%5d ns  state=%b  Count=%0d  RM=%h  PH=%h PL=%h  Done=%b",
                        $time, dut.y, dut.Count, dut.RM, dut.PH, dut.PL, Done);

    //------------------------------------------------------------------
    // do one multiplication and check it
    //------------------------------------------------------------------
    task multiply;
        input [7:0] x, y;
    begin
        @(negedge Clock);
        Mplier = x;  Mcand = y;  Start = 1'b1;       // Start for one clock cycle
        @(negedge Clock);
        Start = 1'b0;
        cycles = 1;
        while (!Done)
        begin
            @(negedge Clock);
            cycles = cycles + 1;
        end
        tests = tests + 1;
        if (P !== x * y || cycles !== 9)
        begin
            errors = errors + 1;
            if (errors <= 10)
                $display("ERROR %h x %h : P=%h after %0d clocks, expected %h after 9",
                         x, y, P, cycles, x * y);
        end
        @(negedge Clock);                            // product must be held
        if (P !== x * y || Done !== 1'b0)
        begin
            errors = errors + 1;
            if (errors <= 10) $display("ERROR %h x %h : product not held", x, y);
        end
    end
    endtask

    initial
    begin
        $dumpfile("tb_mul8.vcd");
        $dumpvars(0, tb_mul8);
        errors = 0;  tests = 0;  trace = 1'b0;
        Start = 1'b0;  Mplier = 8'h00;  Mcand = 8'h00;
        Resetn = 1'b0;
        #600 Resetn = 1'b1;

        $display("--------------------------------------------------------------");
        $display(" tb_mul8 : Part 1 - 0Dh x 0Bh traced (multiplier 0Dh = 00001101b)");
        $display("--------------------------------------------------------------");
        trace = 1'b1;
        multiply(8'h0D, 8'h0B);
        trace = 1'b0;
        $display("   product P = %h (decimal %0d)", P, P);

        multiply(8'hFF, 8'hFF);
        $display("   FFh x FFh = %h", P);
        multiply(8'h12, 8'h34);
        $display("   12h x 34h = %h", P);
        multiply(8'h00, 8'h7C);
        $display("   00h x 7Ch = %h", P);

        $display("--------------------------------------------------------------");
        $display(" tb_mul8 : Part 2 - exhaustive test (waveform dump switched off)");
        $display("--------------------------------------------------------------");
        $dumpoff;
        for (a = 0; a < 256; a = a + 1)
            for (b = 0; b < 256; b = b + 1)
                multiply(a, b);

        $display(" %0d multiplications, %0d errors", tests, errors);
        if (errors == 0) $display(" RESULT: tb_mul8 PASSED");
        else             $display(" RESULT: tb_mul8 FAILED");
        $finish;
    end

endmodule
