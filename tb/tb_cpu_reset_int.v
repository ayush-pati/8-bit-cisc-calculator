//============================================================================
// tb_cpu_reset_int.v  -  testbench: RESET and INTERRUPTS of the AP-8
//
// The processor runs fw/test_int.asm.  The main program writes the markers
// 01h, 02h ... to port 00h; the service routine of level 0 writes A0h/A1h to
// port 01h and that of level 1 writes B1h/B2h to port 02h.  The testbench
// raises the interrupt requests at chosen moments and checks the order of
// the markers, the acknowledge signals and the return addresses pushed on
// the stack.
//
//   Test 1  reset: bus idle while reset is low; first opcode fetched from 0000h
//   Test 2  interrupts are disabled after reset; a request waits until EI
//   Test 3  priority: INT0 and INT1 together -> level 0 first, then level 1
//   Test 4  DI masks a request; no nesting: INT0 during the level-1 routine
//           is served only after that routine has returned (RETI)
//   Test 5  HLT stops the processor; an interrupt wakes it up and execution
//           continues with the instruction after HLT
//   Test 6  a request that arrives in the middle of MUL (13 T-states) is
//           served only after MUL has finished; the product is not disturbed
//   Test 7  reset in the middle of a running program restarts it from 0000h
//
// Addresses taken from the listing fw/test_int.lst:
//      AFT_EI = 0032h   AFT_HLT = 004Fh   AFT_MUL = 005Ah
//
// Run:  see run_all.sh   (ROM model used: fw/test_int_rom.v)
//============================================================================
`timescale 1ns/1ps

module tb_cpu_reset_int;

    reg         Clock, Resetn;
    reg         SetInt0, SetInt1;
    wire [7:0]  Out0, Out1, Out2, Out3;
    wire [15:0] A;
    wire [7:0]  D;
    wire        RD_n, WR_n, IO_M, INTA0_n, INTA1_n, Halt, Irq0, Irq1;

    integer checks, errors, k;

    // values captured by the interrupt monitor
    integer     n_inta;           // number of acknowledge cycles seen
    reg         level;            // level of the last acknowledge (0 or 1)
    reg  [7:0]  ret_hi, ret_lo;   // return address pushed after the last acknowledge
    integer     cap;              // stack bytes still to capture
    reg  [15:0] ret1;

    cpu_testbed tbd
    (
        .Clock(Clock), .Resetn(Resetn),
        .In0(8'h00), .In1(8'h00), .In2(8'h00), .In3(8'h00),
        .Out0(Out0), .Out1(Out1), .Out2(Out2), .Out3(Out3),
        .SetInt0(SetInt0), .SetInt1(SetInt1), .Irq0(Irq0), .Irq1(Irq1),
        .A(A), .D(D), .RD_n(RD_n), .WR_n(WR_n), .IO_M(IO_M),
        .INTA0_n(INTA0_n), .INTA1_n(INTA1_n), .Halt(Halt)
    );

    initial Clock = 1'b0;
    always #250 Clock = ~Clock;                     // 2 MHz

    //------------------------------------------------------------------
    // interrupt monitor: notes every acknowledge and the two bytes that
    // the processor then pushes on the stack (the return address).
    // The monitor is cleared while the processor is held in reset; it is
    // the only process that writes n_inta, level, cap, ret_hi and ret_lo.
    //------------------------------------------------------------------
    always @(posedge Clock)
        if (!Resetn)
        begin
            n_inta = 0;  cap = 0;  level = 1'b0;
            ret_hi = 8'h00;  ret_lo = 8'h00;
        end
        else
        begin
            if (!INTA0_n || !INTA1_n)
            begin
                n_inta = n_inta + 1;
                level  = INTA0_n;                   // INTA0_n low -> level 0
                cap    = 2;
                if (!INTA0_n && !INTA1_n)
                begin
                    errors = errors + 1;
                    $display("  FAIL  both acknowledge lines are low");
                end
            end
            if (!WR_n && !IO_M && cap > 0)
            begin
                if (cap == 2) ret_hi = D;
                else          ret_lo = D;
                cap = cap - 1;
            end
        end

    //------------------------------------------------------------------
    // tasks
    //------------------------------------------------------------------
    // one check with a message
    task check;
        input            ok;
        input [8*80:1]   text;
    begin
        checks = checks + 1;
        if (ok !== 1'b1)
        begin
            errors = errors + 1;
            $display("  FAIL  %0s", text);
        end
        else
            $display("  ok    %0s", text);
    end
    endtask

    // wait for the next OUT instruction and check port and data
    task expect_out;
        input [7:0]      port;
        input [7:0]      value;
        input [8*80:1]   text;
    begin
        @(posedge Clock);
        while (!(IO_M && !WR_n))
            @(posedge Clock);
        checks = checks + 1;
        if (A[7:0] !== port || D !== value)
        begin
            errors = errors + 1;
            $display("  FAIL  port %h <- %h (expected port %h <- %h)  %0s", A[7:0], D, port, value, text);
        end
        else
            $display("  ok    port %h <- %h   %0s", A[7:0], D, text);
    end
    endtask

    // raise interrupt requests (a one-clock pulse sets the request flip-flops)
    task request;
        input r0, r1;
    begin
        @(negedge Clock);
        SetInt0 = r0;  SetInt1 = r1;
        @(negedge Clock);
        SetInt0 = 1'b0;  SetInt1 = 1'b0;
    end
    endtask

    initial
    begin
        $dumpfile("tb_cpu_reset_int.vcd");
        $dumpvars(1, tb_cpu_reset_int);            // bus and interrupt signals
        $dumpvars(0, tb_cpu_reset_int.tbd.cpu);    // everything inside the processor
        checks = 0;  errors = 0;
        SetInt0 = 1'b0;  SetInt1 = 1'b0;

        $display("--------------------------------------------------------------");
        $display(" Test 1 : reset");
        $display("--------------------------------------------------------------");
        Resetn = 1'b0;
        #900;
        check(RD_n === 1'b1 && WR_n === 1'b1 && INTA0_n === 1'b1 && INTA1_n === 1'b1,
              "while reset is low: RD_n, WR_n, INTA0_n, INTA1_n are all high");
        check(A === 16'h0000 && tbd.cpu.datapath.PC === 16'h0000,
              "while reset is low: PC = 0000h is on the address bus");
        check(tbd.cpu.control.IE === 1'b0, "while reset is low: interrupts are disabled (IE = 0)");
        #200 Resetn = 1'b1;
        @(negedge RD_n);
        check(A === 16'h0000 && IO_M === 1'b0, "first read cycle after reset: memory address 0000h");
        @(posedge Clock);
        check(D === 8'h60, "the byte read there is 60h, the opcode of JMP START");

        $display("--------------------------------------------------------------");
        $display(" Test 2 : interrupts are disabled until EI");
        $display("--------------------------------------------------------------");
        expect_out(8'h00, 8'h01, "main marker 01");
        request(1'b0, 1'b1);
        $display("        ... INT1 requested");
        expect_out(8'h00, 8'h02, "main marker 02: the request was NOT served (IE = 0)");
        check(Irq1 === 1'b1 && n_inta == 0, "INT1 is still waiting, no acknowledge yet");
        expect_out(8'h02, 8'hB1, "level-1 routine starts right after EI");
        check(n_inta == 1 && level === 1'b1, "one acknowledge on INTA1_n");
        check({ret_hi, ret_lo} === 16'h0032, "return address pushed = 0032h (instruction after EI)");
        check(Irq1 === 1'b0, "the acknowledge cleared the request flip-flop");
        check(tbd.cpu.control.IE === 1'b0, "IE = 0 inside the service routine");
        expect_out(8'h02, 8'hB2, "level-1 routine ends");
        expect_out(8'h00, 8'h03, "main marker 03: RETI returned to the main program");
        check(tbd.cpu.control.IE === 1'b1, "IE = 1 again after RETI");

        $display("--------------------------------------------------------------");
        $display(" Test 3 : priority (INT0 and INT1 requested in the same clock)");
        $display("--------------------------------------------------------------");
        request(1'b1, 1'b1);
        expect_out(8'h01, 8'hA0, "level-0 routine starts first");
        check(n_inta == 2 && level === 1'b0, "acknowledge on INTA0_n");
        check(Irq0 === 1'b0 && Irq1 === 1'b1, "INT0 cleared, INT1 still waiting");
        ret1 = {ret_hi, ret_lo};
        expect_out(8'h01, 8'hA1, "level-0 routine ends");
        expect_out(8'h02, 8'hB1, "level-1 routine starts next");
        check(n_inta == 3 && level === 1'b1, "acknowledge on INTA1_n");
        check({ret_hi, ret_lo} === ret1 + 16'd1,
              "one main-program instruction (NOP) ran between the two routines");
        expect_out(8'h02, 8'hB2, "level-1 routine ends");

        $display("--------------------------------------------------------------");
        $display(" Test 4 : DI masks a request; no nesting");
        $display("--------------------------------------------------------------");
        expect_out(8'h00, 8'h04, "main marker 04 (after DI)");
        request(1'b0, 1'b1);
        $display("        ... INT1 requested");
        expect_out(8'h00, 8'h05, "main marker 05: the request was NOT served (DI)");
        expect_out(8'h02, 8'hB1, "level-1 routine starts after EI");
        request(1'b1, 1'b0);
        $display("        ... INT0 requested while the level-1 routine is running");
        expect_out(8'h02, 8'hB2, "level-1 routine ends first: it was not interrupted");
        expect_out(8'h01, 8'hA0, "level-0 routine starts only after RETI");
        expect_out(8'h01, 8'hA1, "level-0 routine ends");
        check(n_inta == 5, "five acknowledge cycles so far");

        $display("--------------------------------------------------------------");
        $display(" Test 5 : HLT and wake-up by an interrupt");
        $display("--------------------------------------------------------------");
        expect_out(8'h00, 8'h06, "main marker 06");
        while (!Halt)
            @(posedge Clock);
        $display("        ... HALT went high");
        k = 0;
        repeat (40)
        begin
            @(posedge Clock);
            if (!RD_n || !WR_n || !Halt) k = k + 1;
        end
        check(k == 0, "40 clocks later: still halted, no bus activity");
        request(1'b0, 1'b1);
        expect_out(8'h02, 8'hB1, "INT1 wakes the processor: level-1 routine starts");
        check(Halt === 1'b0, "HALT is low again");
        check({ret_hi, ret_lo} === 16'h004F, "return address pushed = 004Fh (instruction after HLT)");
        expect_out(8'h02, 8'hB2, "level-1 routine ends");
        expect_out(8'h00, 8'h07, "main marker 07: execution continued after HLT");

        $display("--------------------------------------------------------------");
        $display(" Test 6 : a request during MUL waits for the end of the instruction");
        $display("--------------------------------------------------------------");
        expect_out(8'h00, 8'hFF, "main marker FF (A = B = FFh, MUL is next)");
        repeat (5) @(posedge Clock);
        request(1'b1, 1'b0);
        check(tbd.cpu.datapath.IRq === 8'h04 && tbd.cpu.datapath.mul.y == 2'b01,
              "INT0 requested while the multiplier is running");
        expect_out(8'h01, 8'hA0, "level-0 routine starts");
        check({ret_hi, ret_lo} === 16'h005A, "return address pushed = 005Ah (instruction after MUL)");
        expect_out(8'h01, 8'hA1, "level-0 routine ends");
        expect_out(8'h00, 8'h01, "product low byte  = 01h  (FFh x FFh = FE01h)");
        expect_out(8'h00, 8'hFE, "product high byte = FEh");
        check(n_inta == 7, "seven acknowledge cycles in total");

        $display("--------------------------------------------------------------");
        $display(" Test 7 : reset while the program is running");
        $display("--------------------------------------------------------------");
        expect_out(8'h00, 8'h08, "main marker 08: the program is now in an endless loop");
        repeat (37) @(posedge Clock);
        #137 Resetn = 1'b0;                          // not aligned with the clock
        #1;
        check(RD_n === 1'b1 && WR_n === 1'b1 && A === 16'h0000,
              "reset applied: strobes high at once, address bus = 0000h");
        check(tbd.cpu.control.IE === 1'b0 && tbd.cpu.datapath.C === 8'h00,
              "IE = 0 and the registers are cleared");
        #1200 Resetn = 1'b1;
        @(negedge RD_n);
        check(A === 16'h0000, "first read cycle after reset: address 0000h");
        expect_out(8'h00, 8'h01, "main marker 01: the program started again");

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display(" RESULT: tb_cpu_reset_int PASSED");
        else             $display(" RESULT: tb_cpu_reset_int FAILED");
        $finish;
    end

    initial
    begin
        #5000000;
        $display(" RESULT: tb_cpu_reset_int FAILED (time-out)");
        $finish;
    end

endmodule
