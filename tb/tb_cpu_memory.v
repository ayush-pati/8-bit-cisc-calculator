//============================================================================
// tb_cpu_memory.v  -  testbench: MEMORY ACCESS (Flash ROM, SRAM, stack)
//
// The processor runs fw/test_mem.asm.  Three things are verified:
//
//  A. FUNCTION.  Every write cycle that the processor performs (memory or
//     I/O) is compared, in order, with the expected address and data.  This
//     covers direct addressing (STA/LDA), register-indirect addressing
//     (MOV M / MVI M with HL), a fill loop, the stack (PUSH/POP), nested
//     CALL/RET with the return addresses that are pushed, a write to the
//     read-only Flash ROM, and the last RAM address 87FFh.
//
//  B. BUS PROTOCOL.  A checker watches the bus all the time:
//       - RD_n and WR_n are never low together
//       - the ROM and the RAM are never selected together
//       - the address does not change while a strobe is low
//       - the data bus carries a valid byte when it is sampled
//
//  C. TIMING.  The checker measures, over the whole run, the smallest
//     set-up, pulse-width and hold times seen on the bus and compares them
//     with what the memory chips need (70 ns parts):
//         address set-up before WR_n falls     tAS  >= 15 ns
//         WR_n pulse width                     tWP  >= 40 ns
//         data set-up before WR_n rises        tDW  >= 30 ns
//         data hold after WR_n rises           tDH  >=  5 ns
//         address hold after WR_n rises        tWR  >=  5 ns
//         read data valid before it is sampled       >  0 ns
//
// Run:  see run_all.sh   (ROM model used: fw/test_mem_rom.v)
//============================================================================
`timescale 1ns/1ps

module tb_cpu_memory;

    reg         Clock, Resetn;
    wire [7:0]  Out0, Out1, Out2, Out3;
    wire [15:0] A;
    wire [7:0]  D;
    wire        RD_n, WR_n, IO_M, INTA0_n, INTA1_n, Halt, Irq0, Irq1;

    integer checks, errors, k;

    // measurements made by the bus checker (times in ns)
    integer t_addr, t_data, t_wr_fall, t_wr_rise;
    integer min_as, min_wp, min_dw, min_dh, min_ah, min_rds, min_acc;
    integer n_romrd, n_ramrd, n_ramwr, n_romwr, n_iowr;
    reg [15:0] a_at_strobe;
    reg        chk_dh, chk_ah;    // a write has just ended: measure the hold times

    cpu_testbed tbd
    (
        .Clock(Clock), .Resetn(Resetn),
        .In0(8'h00), .In1(8'h00), .In2(8'h00), .In3(8'h00),
        .Out0(Out0), .Out1(Out1), .Out2(Out2), .Out3(Out3),
        .SetInt0(1'b0), .SetInt1(1'b0), .Irq0(Irq0), .Irq1(Irq1),
        .A(A), .D(D), .RD_n(RD_n), .WR_n(WR_n), .IO_M(IO_M),
        .INTA0_n(INTA0_n), .INTA1_n(INTA1_n), .Halt(Halt)
    );

    initial Clock = 1'b0;
    always #250 Clock = ~Clock;                     // 2 MHz

    //==================================================================
    // B and C : bus protocol checker and timing measurement
    //==================================================================
    // the address must not change in the middle of a strobe.  (At the clock
    // edge that ENDS a read the strobe goes high and the address may advance
    // at the same moment, so the strobes are examined 1 ns after the change.)
    always @(A)
    begin
        if (chk_ah)
        begin
            if ($time - t_wr_rise < min_ah) min_ah = $time - t_wr_rise;
            chk_ah = 1'b0;
        end
        t_addr = $time;
        #1;
        if (Resetn && (!RD_n || !WR_n))
        begin
            errors = errors + 1;
            $display("  PROTOCOL ERROR at %0d ns: address changed while a strobe is low", $time);
        end
    end

    always @(D)
    begin
        if (chk_dh)
        begin
            if ($time - t_wr_rise < min_dh) min_dh = $time - t_wr_rise;
            chk_dh = 1'b0;
        end
        t_data = $time;
    end

    always @(negedge WR_n)
        if (Resetn)
        begin
            t_wr_fall = $time;
            if ($time - t_addr < min_as) min_as = $time - t_addr;
        end

    always @(posedge WR_n)
        if (Resetn)
        begin
            t_wr_rise = $time;
            if ($time - t_wr_fall < min_wp) min_wp = $time - t_wr_fall;
            if ($time - t_data    < min_dw) min_dw = $time - t_data;
            chk_dh = 1'b1;  chk_ah = 1'b1;
            if (^D === 1'bx)
            begin
                errors = errors + 1;
                $display("  PROTOCOL ERROR at %0d ns: data not valid at the end of a write", $time);
            end
            // count the write cycles and print those that go to memory
            if (IO_M)            n_iowr  = n_iowr  + 1;
            else if (A[15])      n_ramwr = n_ramwr + 1;
            else                 n_romwr = n_romwr + 1;
        end

    // a read: the processor stores the byte at the clock edge that ends T2,
    // i.e. at a rising clock edge at which RD_n is still low
    always @(posedge Clock)
        if (Resetn && !RD_n)
        begin
            if ($time - t_data < min_rds) min_rds = $time - t_data;
            if ($time - t_addr < min_acc) min_acc = $time - t_addr;
            if (^D === 1'bx)
            begin
                errors = errors + 1;
                $display("  PROTOCOL ERROR at %0d ns: data not valid when it is read (A=%h)", $time, A);
            end
            if (!IO_M)
            begin
                if (A[15]) n_ramrd = n_ramrd + 1;
                else       n_romrd = n_romrd + 1;
            end
        end

    always @(RD_n, WR_n, tbd.ROM_CE_n, tbd.RAM_CS_n)
        if (Resetn)
        begin
            if (!RD_n && !WR_n)
            begin
                errors = errors + 1;
                $display("  PROTOCOL ERROR at %0d ns: RD_n and WR_n both low", $time);
            end
            if (!tbd.ROM_CE_n && !tbd.RAM_CS_n)
            begin
                errors = errors + 1;
                $display("  PROTOCOL ERROR at %0d ns: ROM and RAM both selected", $time);
            end
        end

    //==================================================================
    // A : expected write cycles, in the order in which they must occur
    //==================================================================
    task expect_wr;
        input            io;      // 1 : I/O write (OUT),  0 : memory write
        input [15:0]     addr;    // memory address, or port number in the low byte
        input [7:0]      value;
        input [8*46:1]   text;
    begin
        @(posedge Clock);
        while (WR_n)
            @(posedge Clock);
        checks = checks + 1;
        if (IO_M !== io || D !== value || (io ? (A[7:0] !== addr[7:0]) : (A !== addr)))
        begin
            errors = errors + 1;
            $display("  FAIL  %0s write %h <- %h, expected %0s write %h <- %h   %0s",
                     IO_M ? "I/O" : "MEM", A, D, io ? "I/O" : "MEM", addr, value, text);
        end
        else if (io)
            $display("  ok    OUT port %h <- %h        %0s", A[7:0], D, text);
        else
            $display("  ok    MEM [%h] <- %h          %0s", A, D, text);
    end
    endtask

    initial
    begin
        $dumpfile("tb_cpu_memory.vcd");
        $dumpvars(1, tb_cpu_memory);            // bus signals at the top level
        $dumpvars(0, tb_cpu_memory.tbd.cpu);    // everything inside the processor
        checks = 0;  errors = 0;
        t_addr = 0;  t_data = 0;  t_wr_fall = 0;  t_wr_rise = 0;
        min_as = 100000;  min_wp = 100000;  min_dw = 100000;  min_dh = 100000;
        min_ah = 100000;  min_rds = 100000; min_acc = 100000;
        n_romrd = 0;  n_ramrd = 0;  n_ramwr = 0;  n_romwr = 0;  n_iowr = 0;
        chk_dh = 1'b0;  chk_ah = 1'b0;
        Resetn = 1'b0;
        #1100 Resetn = 1'b1;

        $display("--------------------------------------------------------------");
        $display(" tb_cpu_memory : A. write cycles seen on the bus");
        $display("--------------------------------------------------------------");
        $display(" 1. direct addressing");
        expect_wr(0, 16'h8040, 8'h5A, "STA 8040h");
        expect_wr(1, 16'h0000, 8'h5A, "LDA 8040h read it back");
        $display(" 2. register-indirect addressing (pointer HL)");
        expect_wr(0, 16'h8040, 8'hC3, "MOV M,B   HL = 8040h");
        expect_wr(1, 16'h0000, 8'hC3, "MOV A,M");
        expect_wr(0, 16'h8041, 8'h77, "MVI M,#77h  HL = 8041h");
        expect_wr(1, 16'h0000, 8'h77, "MOV C,M");
        expect_wr(1, 16'h0000, 8'hC3, "LDA 8040h still C3h");
        $display(" 3. loop: fill 8100h..810Fh with 10h..1Fh, then add them");
        for (k = 0; k < 16; k = k + 1)
            expect_wr(0, 16'h8100 + k, 8'h10 + k, "MOV M,A in the FILL loop");
        expect_wr(1, 16'h0000, 8'h78, "sum of the 16 bytes = 178h");
        expect_wr(1, 16'h0000, 8'h1F, "LDA 810Fh");
        $display(" 4. the stack (SP starts at 8800h and is decremented first)");
        expect_wr(0, 16'h87FF, 8'h11, "PUSH A");
        expect_wr(0, 16'h87FE, 8'h22, "PUSH B");
        expect_wr(0, 16'h87FD, 8'h33, "PUSH C");
        expect_wr(1, 16'h0000, 8'h33, "POP A  (last in, first out)");
        expect_wr(1, 16'h0000, 8'h22, "POP A");
        expect_wr(1, 16'h0000, 8'h11, "POP A");
        $display(" 5. nested subroutines (return addresses 005Dh and 007Fh)");
        expect_wr(0, 16'h87FF, 8'h00, "CALL SUBA pushes PC high");
        expect_wr(0, 16'h87FE, 8'h5D, "CALL SUBA pushes PC low");
        expect_wr(0, 16'h87FD, 8'h00, "CALL SUBB pushes PC high");
        expect_wr(0, 16'h87FC, 8'h7F, "CALL SUBB pushes PC low");
        expect_wr(1, 16'h0000, 8'h31, "01h + 10h + 20h after both RETs");
        $display(" 6. the Flash ROM cannot be written");
        expect_wr(0, 16'h0200, 8'h99, "STA 0200h (ROM address)");
        expect_wr(1, 16'h0000, 8'hE7, "LDA 0200h still reads E7h");
        $display(" 7. last RAM location");
        expect_wr(0, 16'h87FF, 8'hA5, "STA 87FFh");
        expect_wr(1, 16'h0000, 8'hA5, "LDA 87FFh");
        expect_wr(1, 16'h0003, 8'hAA, "end-of-program marker");

        repeat (20) @(posedge Clock);
        checks = checks + 1;
        if (Halt !== 1'b1 || tbd.cpu.datapath.SP !== 16'h8800)
        begin
            errors = errors + 1;
            $display("  FAIL  HALT=%b SP=%h (expected halted with SP=8800)", Halt, tbd.cpu.datapath.SP);
        end
        else
            $display("  ok    processor halted, stack pointer back at %h", tbd.cpu.datapath.SP);

        $display("--------------------------------------------------------------");
        $display(" tb_cpu_memory : B. bus cycles counted");
        $display("--------------------------------------------------------------");
        $display("  ROM reads %0d   RAM reads %0d   RAM writes %0d   ROM write attempts %0d   I/O writes %0d",
                 n_romrd, n_ramrd, n_ramwr, n_romwr, n_iowr);
        $display("--------------------------------------------------------------");
        $display(" tb_cpu_memory : C. smallest times measured on the bus (clock period 500 ns)");
        $display("--------------------------------------------------------------");
        $display("  address valid  -> WR_n falls   %4d ns   (need tAS >= 15 ns)", min_as);
        $display("  WR_n low                       %4d ns   (need tWP >= 40 ns)", min_wp);
        $display("  data valid     -> WR_n rises   %4d ns   (need tDW >= 30 ns)", min_dw);
        $display("  WR_n rises     -> data changes %4d ns   (need tDH >=  5 ns)", min_dh);
        $display("  WR_n rises     -> addr changes %4d ns   (need tWR >=  5 ns)", min_ah);
        $display("  address valid  -> data sampled %4d ns   (memory needs tACC = 70 ns)", min_acc);
        $display("  read data valid-> data sampled %4d ns   (must be > 0)", min_rds);
        checks = checks + 1;
        if (min_as < 15 || min_wp < 40 || min_dw < 30 || min_dh < 5 || min_ah < 5 ||
            min_acc < 70 || min_rds <= 0)
        begin
            errors = errors + 1;
            $display("  FAIL  a timing requirement is not met");
        end
        else
            $display("  ok    all timing requirements are met");

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display(" RESULT: tb_cpu_memory PASSED");
        else             $display(" RESULT: tb_cpu_memory FAILED");
        $finish;
    end

    initial
    begin
        #5000000;
        $display(" RESULT: tb_cpu_memory FAILED (time-out)");
        $finish;
    end

endmodule
