//============================================================================
// tb_cpu_arith.v  -  testbench: ARITHMETIC OPERATIONS on the AP-8 processor
//
// The processor (with its Flash ROM and SRAM) runs the program
// fw/test_arith.asm.  That program performs ADD, ADC, SUB, SBB, CMP, AND, OR,
// XOR, INR, DCR and MUL in every addressing mode and, after each operation,
// sends the result to output port 00h and the flag byte to port 01h (for MUL
// the high byte of the product goes to port 02h).
//
// The testbench waits for each output-port write on the bus and compares it
// with the value worked out by hand (written next to each check below).
//
// Flag byte:  bit 7 = S (sign), bit 6 = Z (zero), bit 0 = CY (carry/borrow)
//             80h = S,  40h = Z,  01h = CY,  41h = Z+CY,  81h = S+CY
//
// Run:  see run_all.sh   (ROM model used: fw/test_arith_rom.v)
//============================================================================
`timescale 1ns/1ps

module tb_cpu_arith;

    reg         Clock, Resetn;
    wire [7:0]  Out0, Out1, Out2, Out3;
    wire [15:0] A;
    wire [7:0]  D;
    wire        RD_n, WR_n, IO_M, INTA0_n, INTA1_n, Halt, Irq0, Irq1;

    integer checks, errors;

    cpu_testbed tbd
    (
        .Clock(Clock), .Resetn(Resetn),
        .In0(8'h00), .In1(8'h00), .In2(8'h00), .In3(8'h00),
        .Out0(Out0), .Out1(Out1), .Out2(Out2), .Out3(Out3),
        .SetInt0(1'b0), .SetInt1(1'b0), .Irq0(Irq0), .Irq1(Irq1),
        .A(A), .D(D), .RD_n(RD_n), .WR_n(WR_n), .IO_M(IO_M),
        .INTA0_n(INTA0_n), .INTA1_n(INTA1_n), .Halt(Halt)
    );

    // 2 MHz clock
    initial Clock = 1'b0;
    always #250 Clock = ~Clock;

    //------------------------------------------------------------------
    // wait for the next OUT instruction and check its port and data
    // (WR_n is low during T2; the bus is examined at the end of T2)
    //------------------------------------------------------------------
    task expect_out;
        input [7:0]      port;
        input [7:0]      value;
        input [8*48:1]   text;
    begin
        @(posedge Clock);
        while (!(IO_M && !WR_n))
            @(posedge Clock);
        checks = checks + 1;
        if (A[7:0] !== port || D !== value)
        begin
            errors = errors + 1;
            $display("  FAIL  port %h = %h (expected port %h = %h)  %0s", A[7:0], D, port, value, text);
        end
        else
            $display("  ok    port %h = %h   %0s", A[7:0], D, text);
    end
    endtask

    // result on port 00h, then flags on port 01h
    task expect_rf;
        input [7:0]      result;
        input [7:0]      flags;
        input [8*48:1]   text;
    begin
        expect_out(8'h00, result, text);
        expect_out(8'h01, flags,  "   flags");
    end
    endtask

    // product: low byte on port 00h, high byte on port 02h, flags on port 01h
    task expect_mul;
        input [15:0]     product;
        input [7:0]      flags;
        input [8*48:1]   text;
    begin
        expect_out(8'h00, product[7:0],  text);
        expect_out(8'h02, product[15:8], "   high byte of the product");
        expect_out(8'h01, flags,         "   flags");
    end
    endtask

    initial
    begin
        $dumpfile("tb_cpu_arith.vcd");
        $dumpvars(1, tb_cpu_arith);            // bus signals at the top level
        $dumpvars(0, tb_cpu_arith.tbd.cpu);    // everything inside the processor
        checks = 0;  errors = 0;
        Resetn = 1'b0;
        #1100 Resetn = 1'b1;

        $display("--------------------------------------------------------------");
        $display(" tb_cpu_arith : arithmetic and logic instructions");
        $display("--------------------------------------------------------------");
        $display(" ADD");
        expect_rf(8'h46, 8'h00, "ADD B      12h + 34h = 46h");
        expect_rf(8'h00, 8'h41, "ADD C      FFh + 01h = 00h, carry, zero");
        expect_rf(8'h80, 8'h80, "ADD A      40h + 40h = 80h, sign");
        expect_rf(8'h40, 8'h00, "ADD M      1Bh + [HL]=25h = 40h");
        expect_rf(8'h80, 8'h80, "ADD #01h   7Fh + 01h = 80h");
        expect_rf(8'h10, 8'h01, "ADD 8011h  F0h + 20h = 10h, carry");
        $display(" ADC  (16-bit sum 12F0h + 0320h = 1610h)");
        expect_rf(8'h10, 8'h01, "ADD #20h   low bytes  F0h + 20h = 10h, carry");
        expect_rf(8'h16, 8'h00, "ADC #03h   high bytes 12h + 03h + 1 = 16h");
        $display(" SUB");
        expect_rf(8'h22, 8'h00, "SUB B      34h - 12h = 22h");
        expect_rf(8'hFB, 8'h81, "SUB #0Ah   05h - 0Ah = FBh, borrow, sign");
        expect_rf(8'h60, 8'h00, "SUB 8011h  80h - 20h = 60h");
        expect_rf(8'h00, 8'h40, "SUB M      25h - 25h = 00h, zero");
        $display(" SBB");
        expect_rf(8'hFF, 8'h81, "SBB #00h   00h - 00h - borrow = FFh");
        $display(" CMP  (A is not changed)");
        expect_rf(8'h13, 8'h00, "CMP #10h   13h > 10h : CY=0 Z=0");
        expect_rf(8'h13, 8'h40, "CMP #13h   13h = 13h : Z=1");
        expect_rf(8'h13, 8'h81, "CMP #20h   13h < 20h : CY=1");
        $display(" AND, OR, XOR");
        expect_rf(8'h30, 8'h00, "AND #3Ch   F0h AND 3Ch = 30h");
        expect_rf(8'hFC, 8'h80, "OR B       F0h OR 0Ch = FCh");
        expect_rf(8'h00, 8'h40, "XOR A      FFh XOR FFh = 00h");
        $display(" INR, DCR  (carry flag keeps its value 1)");
        expect_rf(8'h00, 8'h41, "INR B      FFh + 1 = 00h, zero");
        expect_rf(8'hFF, 8'h81, "DCR C      00h - 1 = FFh, sign");
        expect_rf(8'h26, 8'h01, "INR M      [8010h] 25h -> 26h");
        expect_rf(8'h24, 8'h01, "DCR M x2   [8010h] 26h -> 24h");
        $display(" MUL  (B:A = A x B, 13 T-states)");
        expect_mul(16'h03A8, 8'h01, "MUL        12h x 34h = 03A8h");
        expect_mul(16'hFE01, 8'h81, "MUL        FFh x FFh = FE01h");
        expect_mul(16'h008F, 8'h00, "MUL        0Dh x 0Bh = 008Fh");
        expect_mul(16'h0000, 8'h40, "MUL        00h x 7Ch = 0000h, zero");
        expect_mul(16'h0100, 8'h01, "MUL        10h x 10h = 0100h");
        expect_out(8'h03, 8'hAA, "end-of-program marker");

        // the program must now stop in HLT
        repeat (20) @(posedge Clock);
        checks = checks + 1;
        if (Halt !== 1'b1)
        begin
            errors = errors + 1;
            $display("  FAIL  processor did not reach HLT");
        end
        else
            $display("  ok    processor halted at PC = %h", tbd.cpu.datapath.PC);

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display(" RESULT: tb_cpu_arith PASSED");
        else             $display(" RESULT: tb_cpu_arith FAILED");
        $finish;
    end

    // safety net: stop if the program never finishes
    initial
    begin
        #5000000;
        $display(" RESULT: tb_cpu_arith FAILED (time-out)");
        $finish;
    end

endmodule
