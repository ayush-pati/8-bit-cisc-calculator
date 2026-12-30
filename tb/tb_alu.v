//============================================================================
// tb_alu.v  -  testbench for the arithmetic and logic unit (alu8)
//
// Part 1  a few hand-picked cases, printed one per line (and dumped to the
//         waveform file) so that the working of each operation can be seen.
// Part 2  EXHAUSTIVE test: all 8 operations x both values of the carry flag
//         x all 256 x 256 operand pairs = 1 048 576 cases, plus the 512
//         increment / decrement cases.  The result and the three flags are
//         compared with values computed here in a different way (9-bit
//         arithmetic with the + and - operators).
//
// Run:  iverilog -g2005 -o tb_alu.vvp tb_alu.v ../rtl/alu8.v
//       vvp tb_alu.vvp
//============================================================================
`timescale 1ns/1ps

module tb_alu;

    // inputs of the unit under test
    reg  [7:0] A, TMP;
    reg  [2:0] Op;
    reg        IncDec, CYin;
    // outputs of the unit under test
    wire [7:0] F;
    wire       CYout, Zout, Sout;

    // expected values
    reg  [8:0] R;                 // 9-bit reference result (bit 8 = carry / borrow)
    reg  [7:0] Fexp;
    reg        Cexp;

    integer a, b, op, c, errors, tests;

    alu8 dut (.A(A), .TMP(TMP), .Op(Op), .IncDec(IncDec), .CYin(CYin),
              .F(F), .CYout(CYout), .Zout(Zout), .Sout(Sout));

    //------------------------------------------------------------------
    // reference model: what the ALU should give for the present inputs
    //------------------------------------------------------------------
    task reference;
    begin
        if (IncDec)
        begin
            if (Op == 3'b010) R = {1'b0, TMP} - 9'd1;        // DCR
            else              R = {1'b0, TMP} + 9'd1;        // INR
        end
        else
            case (Op)
                3'b000: R = {1'b0, A} + {1'b0, TMP};                     // ADD
                3'b001: R = {1'b0, A} + {1'b0, TMP} + {8'b0, CYin};      // ADC
                3'b010: R = {1'b0, A} - {1'b0, TMP};                     // SUB
                3'b011: R = {1'b0, A} - {1'b0, TMP} - {8'b0, CYin};      // SBB
                3'b100: R = {1'b0, A & TMP};                             // AND
                3'b101: R = {1'b0, A | TMP};                             // OR
                3'b110: R = {1'b0, A ^ TMP};                             // XOR
                3'b111: R = {1'b0, A} - {1'b0, TMP};                     // CMP
            endcase
        Fexp = R[7:0];
        Cexp = R[8];
    end
    endtask

    //------------------------------------------------------------------
    // apply the inputs, wait, compare
    //------------------------------------------------------------------
    task check;
    begin
        #5;
        reference;
        tests = tests + 1;
        if (F !== Fexp || CYout !== Cexp || Zout !== (Fexp == 8'h00) || Sout !== Fexp[7])
        begin
            errors = errors + 1;
            if (errors <= 10)
                $display("ERROR Op=%b IncDec=%b A=%h TMP=%h CYin=%b : F=%h CY=%b Z=%b S=%b, expected F=%h CY=%b",
                         Op, IncDec, A, TMP, CYin, F, CYout, Zout, Sout, Fexp, Cexp);
        end
        #5;
    end
    endtask

    // one printed line of Part 1
    task show;
        input [2:0]  o;
        input [7:0]  x, y;
        input        ci;
        input [31:0] name;        // four characters
    begin
        Op = o;  A = x;  TMP = y;  CYin = ci;  IncDec = 1'b0;
        check;
        $display("  %s  A=%h  TMP=%h  CYin=%b  ->  F=%h  CY=%b Z=%b S=%b",
                 name, A, TMP, CYin, F, CYout, Zout, Sout);
    end
    endtask

    initial
    begin
        $dumpfile("tb_alu.vcd");
        $dumpvars(0, tb_alu);
        errors = 0;  tests = 0;

        $display("--------------------------------------------------------------");
        $display(" tb_alu : Part 1 - selected cases");
        $display("--------------------------------------------------------------");
        show(3'b000, 8'h12, 8'h34, 1'b0, "ADD ");     // 12h + 34h = 46h
        show(3'b000, 8'hFF, 8'h01, 1'b0, "ADD ");     // carry out, zero result
        show(3'b000, 8'h7F, 8'h01, 1'b0, "ADD ");     // sign bit becomes 1
        show(3'b001, 8'h10, 8'h20, 1'b1, "ADC ");     // 10h + 20h + 1 = 31h
        show(3'b010, 8'h34, 8'h12, 1'b0, "SUB ");     // 34h - 12h = 22h, no borrow
        show(3'b010, 8'h05, 8'h0A, 1'b0, "SUB ");     // 5 - 10 = FBh, borrow (negative)
        show(3'b010, 8'h80, 8'h80, 1'b0, "SUB ");     // equal operands: zero
        show(3'b011, 8'h00, 8'h00, 1'b1, "SBB ");     // 0 - 0 - 1 = FFh, borrow
        show(3'b100, 8'hF0, 8'h3C, 1'b1, "AND ");     // 30h, carry cleared
        show(3'b101, 8'hF0, 8'h0C, 1'b1, "OR  ");     // FCh
        show(3'b110, 8'hFF, 8'h0F, 1'b1, "XOR ");     // F0h
        show(3'b111, 8'h13, 8'h10, 1'b0, "CMP ");     // A >= TMP : CY = 0
        show(3'b111, 8'h0F, 8'h10, 1'b0, "CMP ");     // A <  TMP : CY = 1
        show(3'b111, 8'h13, 8'h13, 1'b0, "CMP ");     // A =  TMP : Z = 1

        IncDec = 1'b1;  A = 8'h55;  CYin = 1'b0;
        Op = 3'b000;  TMP = 8'hFF;  check;
        $display("  INR   TMP=%h          ->  F=%h  Z=%b S=%b", TMP, F, Zout, Sout);
        Op = 3'b010;  TMP = 8'h00;  check;
        $display("  DCR   TMP=%h          ->  F=%h  Z=%b S=%b", TMP, F, Zout, Sout);

        $display("--------------------------------------------------------------");
        $display(" tb_alu : Part 2 - exhaustive test (waveform dump switched off)");
        $display("--------------------------------------------------------------");
        $dumpoff;
        IncDec = 1'b0;
        for (op = 0; op < 8; op = op + 1)
            for (c = 0; c < 2; c = c + 1)
                for (a = 0; a < 256; a = a + 1)
                    for (b = 0; b < 256; b = b + 1)
                    begin
                        Op = op;  CYin = c;  A = a;  TMP = b;
                        check;
                    end
        IncDec = 1'b1;
        for (op = 0; op < 4; op = op + 2)             // Op = 000 (INR) and 010 (DCR)
            for (b = 0; b < 256; b = b + 1)
            begin
                Op = op;  CYin = 1'b0;  A = 8'hAA;  TMP = b;
                check;
            end

        $display(" %0d test cases, %0d errors", tests, errors);
        if (errors == 0) $display(" RESULT: tb_alu PASSED");
        else             $display(" RESULT: tb_alu FAILED");
        $finish;
    end

endmodule
